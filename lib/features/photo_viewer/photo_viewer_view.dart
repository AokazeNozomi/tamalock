import 'dart:async';
import 'dart:math' as math;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../../app/i18n/strings.g.dart';
import '../../app/theme.dart';
import '../vault/vault_item_action_dialogs.dart';
import '../vault/vault_items_service.dart';
import '../vault/vault_thumbnail_image_provider.dart';
import 'media_viewer_backdrop.dart';
import 'photo_viewer_controller.dart';
import 'photo_viewer_layouts.dart';
import 'photo_viewer_model.dart';
import 'vision_overlay_controller.dart';
import 'vision_overlay_model.dart';

/// Encrypted Liquid Glass Photo Viewer backed by Riverpod
/// [PhotoViewerController] and [VisionOverlayController] (zero filmstrip —
/// quiet borderless `N / Total` counter only in flat HUD).
@RoutePage(name: 'PhotoViewerRoute')
class PhotoViewerView extends ConsumerStatefulWidget {
  const PhotoViewerView({
    super.key,
    required this.boxId,
    required this.photos,
    required this.initialIndex,
    this.galleryIndexOverride,
    this.galleryTotalOverride,
    this.isSlideshowPlayingOverride,
    this.onToggleSlideshowOverride,
    this.onNavigatePrevious,
    this.onNavigateNext,
    this.onItemDeleted,
    this.onZoomChanged,
  });

  final String boxId;
  final List<VaultItem> photos;
  final int initialIndex;
  final int? galleryIndexOverride;
  final int? galleryTotalOverride;
  final bool? isSlideshowPlayingOverride;
  final VoidCallback? onToggleSlideshowOverride;
  final VoidCallback? onNavigatePrevious;
  final VoidCallback? onNavigateNext;
  final VoidCallback? onItemDeleted;
  final ValueChanged<bool>? onZoomChanged;

  @override
  ConsumerState<PhotoViewerView> createState() => _PhotoViewerViewState();
}

class _PhotoViewerViewState extends ConsumerState<PhotoViewerView> {
  late PhotoViewerArgs _args;
  late VisionOverlayArgs _visionArgs;
  late PageController _pageController;
  final ZoomableMediaViewportController _zoomController =
      ZoomableMediaViewportController();
  final GlobalKey _stageKey = GlobalKey();
  bool _isCurrentPhotoZoomed = false;
  final ValueNotifier<double> _dismissDragOffset = ValueNotifier<double>(0.0);
  Timer? _slideshowTimer;
  MediaViewerBackdropScope? _backdropScope;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _backdropScope = MediaViewerBackdropScope.maybeOf(context);
  }

  @override
  void initState() {
    super.initState();
    _args = _buildArgs();
    _visionArgs = _buildVisionArgs();
    final initialPage = widget.photos.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.photos.length - 1);
    _pageController = PageController(initialPage: initialPage);
    Future.microtask(_probeCurrentPhoto);
  }

  PhotoViewerArgs _buildArgs() => PhotoViewerArgs(
    boxId: widget.boxId,
    initialIndex: widget.initialIndex,
    photoIds: [for (final p in widget.photos) p.id],
  );

  VisionOverlayArgs _buildVisionArgs() => VisionOverlayArgs(
    boxId: widget.boxId,
    itemId: widget.galleryIndexOverride != null
        ? widget.photos.firstOrNull?.id
        : null,
    cacheNamespace: 'photo-viewer',
  );

  static bool _samePhotoIds(List<VaultItem> a, List<VaultItem> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  static bool _samePhotoMetadata(List<VaultItem> a, List<VaultItem> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void didUpdateWidget(covariant PhotoViewerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId ||
        !_samePhotoIds(oldWidget.photos, widget.photos)) {
      _stopSlideshow(updateController: false);
      _args = _buildArgs();
      if (oldWidget.boxId != widget.boxId ||
          widget.galleryIndexOverride != null) {
        _visionArgs = _buildVisionArgs();
      }
      _pageController.dispose();
      final initialPage = widget.photos.isEmpty
          ? 0
          : widget.initialIndex.clamp(0, widget.photos.length - 1);
      _pageController = PageController(initialPage: initialPage);
      _isCurrentPhotoZoomed = false;
      Future.microtask(_probeCurrentPhoto);
    } else if (!identical(oldWidget.photos, widget.photos) &&
        !_samePhotoMetadata(oldWidget.photos, widget.photos)) {
      final updatedPhotos = widget.photos;
      Future.microtask(() {
        if (!mounted) return;
        ref
            .read(photoViewerControllerProvider(_args).notifier)
            .syncPhotoMetadata(updatedPhotos);
      });
    }
  }

  PhotoViewerController get _controller =>
      ref.read(photoViewerControllerProvider(_args).notifier);

  VisionOverlayController get _visionController =>
      ref.read(visionOverlayControllerProvider(_visionArgs).notifier);

  void _probeCurrentPhoto() {
    if (!mounted) return;
    final current = ref.read(photoViewerControllerProvider(_args)).currentPhoto;
    if (current == null) return;
    final controller = _controller;
    unawaited(
      _visionController.probe(
        cacheKey: '${widget.boxId}:${current.id}',
        loadImageBytes: () => controller.loadPhotoBytes(current),
      ),
    );
  }

  @override
  void dispose() {
    _backdropScope?.dismissAlpha.value = 1.0;
    _stopSlideshow(updateController: false);
    _dismissDragOffset.dispose();
    _zoomController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _toggleSlideshow() {
    final override = widget.onToggleSlideshowOverride;
    if (override != null) {
      override();
      return;
    }
    final s = ref.read(photoViewerControllerProvider(_args));
    if (s.isSlideshowPlaying) {
      _stopSlideshow();
      return;
    }
    _controller.setSlideshowPlaying(true);
    _slideshowTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      final current = ref.read(photoViewerControllerProvider(_args));
      if (!current.isSlideshowPlaying) return;
      final hasNext =
          widget.galleryIndexOverride != null &&
              widget.galleryTotalOverride != null
          ? widget.galleryIndexOverride! < widget.galleryTotalOverride! - 1
          : current.hasNext;
      if (hasNext) {
        _stepPage(1);
      } else {
        _stopSlideshow();
      }
    });
  }

  void _stopSlideshow({bool updateController = true}) {
    _slideshowTimer?.cancel();
    _slideshowTimer = null;
    if (!updateController ||
        !mounted ||
        widget.onToggleSlideshowOverride != null) {
      return;
    }
    final controller = _controller;
    final s = ref.read(photoViewerControllerProvider(_args));
    if (!controller.isBoxLockedOut && s.isSlideshowPlaying) {
      controller.setSlideshowPlaying(false);
    }
  }

  Future<void> _confirmDelete() async {
    final item = ref.read(photoViewerControllerProvider(_args)).currentPhoto;
    if (item == null) return;
    _stopSlideshow();
    final ok = await showVaultDeleteDialog(
      context: context,
      boxId: widget.boxId,
      title: context.t.photoViewer.deleteTitle,
      message: context.t.photoViewer.deleteMessage(name: item.name),
    );
    if (!ok || !mounted) return;
    final empty = await runVaultActionWithFeedback(
      context,
      _controller.deleteCurrent,
    );
    if (empty == null || !mounted) return;
    if (widget.onItemDeleted != null) {
      widget.onItemDeleted!();
    } else if (empty) {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _promptRename() async {
    final item = ref.read(photoViewerControllerProvider(_args)).currentPhoto;
    if (item == null) return;
    final next = await showVaultRenameDialog(
      context: context,
      boxId: widget.boxId,
      title: context.t.photoViewer.renameTitle,
      currentName: item.name,
    );
    if (!mounted || next == null || next.trim().isEmpty) return;
    await runVaultActionWithFeedback(
      context,
      () => _controller.renameCurrent(next),
    );
  }

  Future<void> _promptMoveToFolder() => showVaultMoveToFolderDialog(
    context: context,
    itemsService: ref.read(vaultItemsServiceProvider),
    boxId: widget.boxId,
    title: context.t.photoViewer.moveTitle,
    onSelectFolder: _controller.moveCurrentToFolder,
  );

  Future<void> _promptCollections() async {
    final item = ref.read(photoViewerControllerProvider(_args)).currentPhoto;
    if (item == null) return;
    await showVaultCollectionsDialog(
      context: context,
      itemsService: ref.read(vaultItemsServiceProvider),
      boxId: widget.boxId,
      itemId: item.id,
      onToggleCollection: _controller.toggleCollectionForCurrent,
    );
  }

  void _stepPage(int delta) {
    unawaited(_visionController.dismiss());
    _zoomController.resetZoom(animate: false);
    if (_isCurrentPhotoZoomed) {
      setState(() => _isCurrentPhotoZoomed = false);
    }
    if (delta < 0 && widget.onNavigatePrevious != null) {
      widget.onNavigatePrevious!();
      return;
    }
    if (delta > 0 && widget.onNavigateNext != null) {
      widget.onNavigateNext!();
      return;
    }
    final s = ref.read(photoViewerControllerProvider(_args));
    final target = (s.currentIndex + delta)
        .clamp(0, math.max(0, s.photos.length - 1))
        .toInt();
    _controller.setIndex(target);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _toggleVision(VisionOverlayMode mode) async {
    final current = ref.read(photoViewerControllerProvider(_args)).currentPhoto;
    if (current == null) return;
    // Reset zoom to 1.0× before presenting VisionKit so hit-targets align.
    if (_zoomController.isZoomed || _isCurrentPhotoZoomed) {
      _zoomController.resetZoom(animate: false);
      setState(() => _isCurrentPhotoZoomed = false);
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    if (!mounted) return;
    final controller = _controller;
    final notice = await _visionController.toggle(
      mode: mode,
      stageKey: _stageKey,
      loadImageBytes: () => controller.loadPhotoBytes(current),
    );
    if (notice != null && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(notice)));
    }
  }

  double _backdropAlphaForOffset(double offset) {
    final dismissFraction = (offset / 280.0).clamp(0.0, 1.0);
    return (1.0 - dismissFraction * 0.65).clamp(0.25, 1.0);
  }

  void _handleDismissDragUpdate(DragUpdateDetails details) {
    final nextOffset = (_dismissDragOffset.value + details.delta.dy).clamp(
      0.0,
      420.0,
    );
    _backdropScope?.dismissAlpha.value = _backdropAlphaForOffset(nextOffset);
    _dismissDragOffset.value = nextOffset;
  }

  void _handleDismissDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0.0;
    if (_dismissDragOffset.value > 120 || velocity > 600) {
      Navigator.of(context).maybePop();
      return;
    }
    _backdropScope?.dismissAlpha.value = 1.0;
    _dismissDragOffset.value = 0.0;
  }

  void _handleDismissDragCancel() {
    _backdropScope?.dismissAlpha.value = 1.0;
    _dismissDragOffset.value = 0.0;
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final topSafe = AppTheme.topChromeSafeInset(context);
    final fold = FoldPostureGeometry.of(context);
    final isApple =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.iOS);

    ref.listen<String?>(
      photoViewerControllerProvider(_args).select((s) => s.currentPhoto?.id),
      (prev, next) {
        if (next == null) {
          _stopSlideshow(updateController: false);
        } else if (prev != next) {
          _probeCurrentPhoto();
        }
      },
    );

    final s = ref.watch(photoViewerControllerProvider(_args));
    final vision = ref.watch(visionOverlayControllerProvider(_visionArgs));
    final controller = _controller;

    final current = s.currentPhoto;
    final bodyChild = current == null
        ? const SizedBox.shrink()
        : _buildViewerBody(
            context: context,
            mq: mq,
            topSafe: topSafe,
            fold: fold,
            state: s,
            vision: vision,
            current: current,
            controller: controller,
          );

    final hasBackdropScope = _backdropScope != null;
    final scaffold = hasBackdropScope
        ? Scaffold(backgroundColor: Colors.transparent, body: bodyChild)
        : ValueListenableBuilder<double>(
            valueListenable: _dismissDragOffset,
            builder: (_, offset, child) => Scaffold(
              backgroundColor: Colors.black.withValues(
                alpha: _backdropAlphaForOffset(offset),
              ),
              body: child,
            ),
            child: bodyChild,
          );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _stepPage(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _stepPage(1),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
        const SingleActivator(LogicalKeyboardKey.space):
            controller.toggleChrome,
        const SingleActivator(LogicalKeyboardKey.keyR):
            controller.rotateClockwise,
        const SingleActivator(LogicalKeyboardKey.keyS): _toggleSlideshow,
        const SingleActivator(LogicalKeyboardKey.delete): _confirmDelete,
        SingleActivator(
          LogicalKeyboardKey.equal,
          meta: isApple,
          control: !isApple,
        ): _zoomController.zoomIn,
        SingleActivator(
          LogicalKeyboardKey.minus,
          meta: isApple,
          control: !isApple,
        ): _zoomController.zoomOut,
        SingleActivator(
          LogicalKeyboardKey.digit0,
          meta: isApple,
          control: !isApple,
        ): () =>
            _zoomController.resetZoom(),
      },
      child: Focus(autofocus: true, child: scaffold),
    );
  }

  Widget _buildViewerBody({
    required BuildContext context,
    required MediaQueryData mq,
    required double topSafe,
    required FoldPostureGeometry fold,
    required PhotoViewerState state,
    required VisionOverlayState vision,
    required VaultItem current,
    required PhotoViewerController controller,
  }) {
    final displayIndex = widget.galleryIndexOverride ?? state.currentIndex;
    final displayTotal = widget.galleryTotalOverride ?? state.photos.length;
    final hasPrevious = widget.onNavigatePrevious != null
        ? displayIndex > 0
        : state.hasPrevious;
    final hasNext = widget.onNavigateNext != null
        ? displayIndex < displayTotal - 1
        : state.hasNext;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final effectiveState = widget.isSlideshowPlayingOverride != null
        ? state.copyWith(isSlideshowPlaying: widget.isSlideshowPlayingOverride!)
        : state;

    final pager = ValueListenableBuilder<double>(
      valueListenable: _dismissDragOffset,
      builder: (_, offset, child) {
        final dismissFraction = (offset / 280.0).clamp(0.0, 1.0);
        return Transform.translate(
          offset: Offset(0, offset),
          child: Transform.scale(
            scale: 1.0 - dismissFraction * 0.14,
            child: child,
          ),
        );
      },
      child: KeyedSubtree(
        key: _stageKey,
        child: PageView.builder(
          controller: _pageController,
          physics:
              state.photos.length <= 1 ||
                  _isCurrentPhotoZoomed ||
                  vision.isActive
              ? const NeverScrollableScrollPhysics()
              : const BouncingScrollPhysics(),
          itemCount: state.photos.length,
          onPageChanged: (idx) {
            unawaited(_visionController.dismiss());
            _zoomController.resetZoom(animate: false);
            if (_isCurrentPhotoZoomed) {
              setState(() => _isCurrentPhotoZoomed = false);
            }
            controller.setIndex(idx);
          },
          itemBuilder: (_, idx) {
            final item = state.photos[idx];
            final isActive = idx == state.currentIndex;
            final quarterTurns = isActive ? state.rotationQuarterTurns : 0;
            final hasDims =
                item.width != null &&
                item.height != null &&
                item.width! > 0 &&
                item.height! > 0;
            final rawAspect = hasDims ? (item.width! / item.height!) : 1.0;
            final effectiveAspect = quarterTurns.isOdd
                ? (1.0 / rawAspect)
                : rawAspect;

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (vision.isActive) {
                  unawaited(_visionController.dismiss());
                } else {
                  controller.toggleChrome();
                }
              },
              child: ZoomableMediaViewport(
                key: ValueKey<String>(item.id),
                controller: isActive ? _zoomController : null,
                enableVerticalDismiss: !fold.isHalfOpened && !vision.isActive,
                onZoomChanged: isActive
                    ? (zoomed) {
                        if (mounted && zoomed != _isCurrentPhotoZoomed) {
                          setState(() => _isCurrentPhotoZoomed = zoomed);
                          widget.onZoomChanged?.call(zoomed);
                        }
                      }
                    : null,
                onDismissDragUpdate: _handleDismissDragUpdate,
                onDismissDragEnd: _handleDismissDragEnd,
                onDismissDragCancel: _handleDismissDragCancel,
                child: LayoutBuilder(
                  builder: (_, constraints) {
                    final maxW =
                        constraints.maxWidth.isFinite &&
                            constraints.maxWidth > 0
                        ? constraints.maxWidth
                        : mq.size.width;
                    final maxH =
                        constraints.maxHeight.isFinite &&
                            constraints.maxHeight > 0
                        ? constraints.maxHeight
                        : mq.size.height;
                    final targetSize = hasDims
                        ? applyBoxFit(
                            BoxFit.contain,
                            Size(effectiveAspect, 1.0),
                            Size(maxW, maxH),
                          ).destination
                        : Size(maxW, maxH);
                    final physW = math.max(
                      1,
                      ((quarterTurns.isOdd
                                  ? targetSize.height
                                  : targetSize.width) *
                              dpr)
                          .round(),
                    );
                    final physH = math.max(
                      1,
                      ((quarterTurns.isOdd
                                  ? targetSize.width
                                  : targetSize.height) *
                              dpr)
                          .round(),
                    );

                    return Center(
                      child: SizedBox(
                        width: targetSize.width,
                        height: targetSize.height,
                        child: Hero(
                          tag: 'vault-item-${widget.boxId}-${item.id}',
                          flightShuttleBuilder:
                              (
                                flightContext,
                                animation,
                                flightDirection,
                                fromHeroContext,
                                toHeroContext,
                              ) {
                                final radiusTween =
                                    flightDirection == HeroFlightDirection.push
                                    ? Tween<double>(begin: 10.0, end: 0.0)
                                    : Tween<double>(begin: 0.0, end: 10.0);
                                final curved = CurvedAnimation(
                                  parent: animation,
                                  curve: Curves.easeOutCubic,
                                  reverseCurve: Curves.easeInCubic,
                                );
                                final hero =
                                    (flightDirection == HeroFlightDirection.push
                                            ? toHeroContext.widget
                                            : fromHeroContext.widget)
                                        as Hero;
                                return AnimatedBuilder(
                                  animation: curved,
                                  builder: (_, child) => ClipRSuperellipse(
                                    borderRadius: BorderRadius.circular(
                                      radiusTween.evaluate(curved),
                                    ),
                                    child: child,
                                  ),
                                  child: hero.child,
                                );
                              },
                          child: RotatedBox(
                            quarterTurns: quarterTurns,
                            child: _PhotoImageContent(
                              boxId: widget.boxId,
                              item: item,
                              cachedFullBytes: controller.cachedPhotoBytes(
                                item.id,
                              ),
                              hasKnownDimensions: hasDims,
                              loadBytes: controller.loadPhotoBytes,
                              loadThumbnail: controller.loadThumbnail,
                              isZoomed: isActive && _isCurrentPhotoZoomed,
                              targetPhysicalWidth: physW,
                              targetPhysicalHeight: physH,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );

    final layoutData = PhotoViewerLayoutData(
      topSafe: topSafe,
      bottomSafe: mq.padding.bottom,
      state: effectiveState,
      current: current,
      collectionNames: state.currentCollectionNames,
      displayIndex: displayIndex,
      displayTotal: displayTotal,
      hasPrevious: hasPrevious,
      hasNext: hasNext,
      pager: pager,
      showLasso: vision.hasSubject,
      showLiveText: vision.hasText,
      lassoActive: vision.isLassoActive,
      liveTextActive: vision.isLiveTextActive,
    );
    final actions = PhotoViewerActions(
      onBack: () => Navigator.of(context).maybePop(),
      onShare: () => unawaited(
        runVaultActionWithFeedback(context, controller.shareCurrent),
      ),
      onRename: _promptRename,
      onMove: _promptMoveToFolder,
      onCollections: _promptCollections,
      onRotate: controller.rotateClockwise,
      onToggleSlideshow: _toggleSlideshow,
      onDelete: _confirmDelete,
      onPrevious: () => _stepPage(-1),
      onNext: () => _stepPage(1),
      onLasso: () => _toggleVision(VisionOverlayMode.subjectLift),
      onLiveText: () => _toggleVision(VisionOverlayMode.liveText),
    );

    if (fold.isHalfOpened) {
      return FoldSplitPhotoLayout(
        fold: fold,
        data: layoutData,
        actions: actions,
      );
    }

    return FlatPhotoLayout(data: layoutData, actions: actions);
  }
}

class _PhotoImageContent extends StatefulWidget {
  const _PhotoImageContent({
    required this.boxId,
    required this.item,
    required this.cachedFullBytes,
    required this.hasKnownDimensions,
    required this.loadBytes,
    required this.loadThumbnail,
    required this.isZoomed,
    required this.targetPhysicalWidth,
    required this.targetPhysicalHeight,
  });

  final String boxId;
  final VaultItem item;
  final Uint8List? cachedFullBytes;
  final bool hasKnownDimensions;
  final Future<Uint8List> Function(VaultItem item) loadBytes;
  final Future<Uint8List?> Function(VaultItem item) loadThumbnail;
  final bool isZoomed;
  final int targetPhysicalWidth;
  final int targetPhysicalHeight;

  @override
  State<_PhotoImageContent> createState() => _PhotoImageContentState();
}

class _PhotoImageContentState extends State<_PhotoImageContent> {
  bool _hasPaintedImage = false;
  late Future<Uint8List> _bytesFuture;

  @override
  void initState() {
    super.initState();
    _bytesFuture = widget.loadBytes(widget.item);
  }

  @override
  void didUpdateWidget(covariant _PhotoImageContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId ||
        oldWidget.item.id != widget.item.id) {
      _hasPaintedImage = false;
      _bytesFuture = widget.loadBytes(widget.item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final ImageProvider? thumbProvider = item.hasThumbnail
        ? VaultThumbnailImageProvider(
            boxId: widget.boxId,
            itemId: item.id,
            cacheWidth: VaultThumbnailImageProvider.photoThumbnailMaxWidth,
            loadThumbnail: (_) => widget.loadThumbnail(item),
          )
        : null;
    final fit = widget.hasKnownDimensions ? BoxFit.cover : BoxFit.contain;

    return FutureBuilder<Uint8List>(
      initialData: widget.cachedFullBytes,
      future: _bytesFuture,
      builder: (ctx, snap) {
        final bytes = snap.data;
        final isShowingFullRes = bytes != null && bytes.isNotEmpty;
        final ImageProvider? provider;
        if (isShowingFullRes) {
          final memoryProvider = MemoryImage(bytes);
          provider = widget.isZoomed
              ? memoryProvider
              : ResizeImage(
                  memoryProvider,
                  width: widget.targetPhysicalWidth,
                  height: widget.targetPhysicalHeight,
                  policy: ResizeImagePolicy.fit,
                  allowUpscaling: false,
                );
        } else if (snap.connectionState == ConnectionState.waiting &&
            thumbProvider != null) {
          provider = thumbProvider;
        } else {
          provider = null;
        }

        if (provider != null) {
          return Image(
            key: const ValueKey<String>('photo-stage-image'),
            image: provider,
            width: double.infinity,
            height: double.infinity,
            fit: fit,
            filterQuality: isShowingFullRes && widget.isZoomed
                ? FilterQuality.medium
                : FilterQuality.low,
            isAntiAlias: true,
            gaplessPlayback: true,
            frameBuilder: (ctx, child, frame, wasSynchronouslyLoaded) {
              if (wasSynchronouslyLoaded || frame != null) {
                _hasPaintedImage = true;
                return child;
              }
              if (_hasPaintedImage) {
                return child;
              }
              if (isShowingFullRes && thumbProvider != null) {
                return Image(
                  image: thumbProvider,
                  width: double.infinity,
                  height: double.infinity,
                  fit: fit,
                  filterQuality: FilterQuality.low,
                  isAntiAlias: true,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.expand(),
                );
              }
              return child;
            },
            errorBuilder: (_, _, _) => isShowingFullRes
                ? _PhotoPreviewPlaceholder(item: item)
                : const SizedBox.expand(),
          );
        }
        if (snap.connectionState == ConnectionState.waiting) {
          return const SizedBox.expand(
            child: ColoredBox(
              color: Color(0xFF12151E),
              child: Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white54,
                ),
              ),
            ),
          );
        }
        return _PhotoPreviewPlaceholder(item: item);
      },
    );
  }
}

class _PhotoPreviewPlaceholder extends StatelessWidget {
  const _PhotoPreviewPlaceholder({required this.item});

  final VaultItem item;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: item.aspectRatio,
      child: Container(
        margin: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1F2433), Color(0xFF12151E), Color(0xFF0A0C12)],
          ),
          border: Border.all(color: const Color(0x24FFFFFF), width: 0.75),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassIcon.photoLibrary(
                size: 38,
                color: Colors.white.withValues(alpha: 0.55),
              ),
              const SizedBox(height: 10),
              Text(
                item.name,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.white70,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
