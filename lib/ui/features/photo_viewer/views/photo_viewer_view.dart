import 'dart:async';
import 'dart:math' as math;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/repositories/vault_repository.dart';
import '../../../../data/services/tamalock_platform_bridge.dart';
import '../../../../core/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/vault_item_action_dialogs.dart';
import '../../../core/vault_lockout_guard.dart';
import '../../../core/vault_thumbnail_image_provider.dart';
import '../../../core/vision_overlay_controller.dart';
import '../view_models/photo_viewer_view_model.dart';
import 'photo_viewer_layouts.dart';

/// Encrypted Liquid Glass Photo Viewer built on `liquid_glass_suite` (zero
/// filmstrip — quiet borderless `N / Total` counter only in flat HUD):
/// - **Flat**: Edge-to-edge `ZoomableMediaViewport` inside `PageView` (locks
///   page physics while zoomed so panning never triggers accidental swipes),
///   swipe-down-to-dismiss at `1.0×`, Hero transitions, Apple HIG Back `[<]`,
///   top-left `GlassTitlePill` EXIF/action popover, top-right
///   `[Share | Delete]` + actions menu, and detection-gated `VisionActionControl`.
/// - **Tabletop & Book Pose**: Propped/left-pane photo + lower/right pane
///   `GlassGroupedSection` EXIF & Collections details + `< N / Total >`.
class PhotoViewerView extends StatefulWidget {
  const PhotoViewerView({
    super.key,
    required this.vaultRepository,
    required this.boxId,
    required this.photos,
    required this.initialIndex,
    this.platformBridge,
    this.postureOverride,
    this.previewVisionCapabilities,
    this.onZoomChanged,
    this.galleryIndexOverride,
    this.galleryTotalOverride,
    this.onNavigatePrevious,
    this.onNavigateNext,
    this.onItemDeleted,
    this.enableLockoutGuard = true,
  });

  final VaultRepository vaultRepository;
  final String boxId;
  final List<VaultItem> photos;
  final int initialIndex;
  final TamalockPlatformBridge? platformBridge;
  final FoldPostureGeometry? postureOverride;
  final VisionCapabilities? previewVisionCapabilities;
  final ValueChanged<bool>? onZoomChanged;
  final int? galleryIndexOverride;
  final int? galleryTotalOverride;
  final VoidCallback? onNavigatePrevious;
  final VoidCallback? onNavigateNext;
  final VoidCallback? onItemDeleted;
  final bool enableLockoutGuard;

  @override
  State<PhotoViewerView> createState() => _PhotoViewerViewState();
}

class _PhotoViewerViewState extends State<PhotoViewerView> {
  late PhotoViewerViewModel _vm;
  late PageController _pageController;
  late VisionOverlayController _vision;
  final ZoomableMediaViewportController _zoomController =
      ZoomableMediaViewportController();
  final GlobalKey _stageKey = GlobalKey();
  bool _isCurrentPhotoZoomed = false;
  double _dismissDragOffset = 0.0;
  Timer? _slideshowTimer;

  @override
  void initState() {
    super.initState();
    _vm = _createViewModel();
    _vision = _createVision();
    _pageController = PageController(initialPage: _vm.state.currentIndex);
    _vm.addListener(_onVmChanged);
    _probeCurrentPhoto();
  }

  PhotoViewerViewModel _createViewModel() => PhotoViewerViewModel(
    vaultRepository: widget.vaultRepository,
    boxId: widget.boxId,
    photos: widget.photos,
    initialIndex: widget.initialIndex,
  );

  VisionOverlayController _createVision() => VisionOverlayController(
    platformBridge: widget.platformBridge,
    previewCapabilities: widget.previewVisionCapabilities,
  );

  static bool _samePhotoIds(List<VaultItem> a, List<VaultItem> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  @override
  void didUpdateWidget(covariant PhotoViewerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId ||
        oldWidget.vaultRepository != widget.vaultRepository ||
        !_samePhotoIds(oldWidget.photos, widget.photos)) {
      _stopSlideshow();
      _vm.removeListener(_onVmChanged);
      _vm.dispose();
      _vm = _createViewModel();
      _vm.addListener(_onVmChanged);
      _pageController.dispose();
      _pageController = PageController(initialPage: _vm.state.currentIndex);
      _isCurrentPhotoZoomed = false;
      _vision.clearCache();
      _probeCurrentPhoto();
    } else if (!identical(oldWidget.photos, widget.photos)) {
      _vm.syncPhotoMetadata(widget.photos);
    }
  }

  void _probeCurrentPhoto() {
    final current = _vm.state.currentPhoto;
    if (current == null) return;
    _vision.probe(
      cacheKey: '${widget.boxId}:${current.id}',
      loadImageBytes: () => _vm.loadPhotoBytes(current),
    );
  }

  void _onVmChanged() {
    if (_vm.isBoxLockedOut) {
      _stopSlideshow();
      return;
    }
    _probeCurrentPhoto();
  }

  @override
  void dispose() {
    _stopSlideshow();
    _vm.removeListener(_onVmChanged);
    _zoomController.dispose();
    _vision.dispose();
    _pageController.dispose();
    _vm.dispose();
    super.dispose();
  }

  void _toggleSlideshow() {
    if (_vm.state.isSlideshowPlaying) {
      _stopSlideshow();
      return;
    }
    _vm.setSlideshowPlaying(true);
    _slideshowTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || !_vm.state.isSlideshowPlaying) return;
      final hasNext =
          widget.galleryIndexOverride != null &&
              widget.galleryTotalOverride != null
          ? widget.galleryIndexOverride! < widget.galleryTotalOverride! - 1
          : _vm.state.hasNext;
      if (hasNext) {
        _stepPage(1);
      } else {
        _stopSlideshow();
      }
    });
  }

  void _stopSlideshow() {
    _slideshowTimer?.cancel();
    _slideshowTimer = null;
    if (!_vm.isBoxLockedOut && _vm.state.isSlideshowPlaying) {
      _vm.setSlideshowPlaying(false);
    }
  }

  Future<void> _confirmDelete() async {
    final item = _vm.state.currentPhoto;
    if (item == null) return;
    _stopSlideshow();
    final ok = await showVaultDeleteDialog(
      context: context,
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      title: 'Delete Photo?',
      message: '"${item.name}" will be permanently removed from this box.',
    );
    if (!ok || !mounted) return;
    final empty = await _vm.deleteCurrent();
    if (!mounted) return;
    if (widget.onItemDeleted != null) {
      widget.onItemDeleted!();
    } else if (empty) {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _promptRename() async {
    final item = _vm.state.currentPhoto;
    if (item == null) return;
    final next = await showVaultRenameDialog(
      context: context,
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      title: 'Rename Photo',
      currentName: item.name,
    );
    if (next != null && next.trim().isNotEmpty) {
      await _vm.renameCurrent(next);
    }
  }

  Future<void> _promptMoveToFolder() => showVaultMoveToFolderDialog(
    context: context,
    vaultRepository: widget.vaultRepository,
    boxId: widget.boxId,
    title: 'Move Photo',
    onSelectFolder: _vm.moveCurrentToFolder,
  );

  Future<void> _promptCollections() async {
    final item = _vm.state.currentPhoto;
    if (item == null) return;
    await showVaultCollectionsDialog(
      context: context,
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      itemId: item.id,
      onToggleCollection: _vm.toggleCollectionForCurrent,
    );
  }

  void _stepPage(int delta) {
    _vision.dismiss();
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
    final target = (_vm.state.currentIndex + delta)
        .clamp(0, math.max(0, _vm.state.photos.length - 1))
        .toInt();
    _vm.setIndex(target);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _toggleVision(VisionOverlayMode mode) async {
    final current = _vm.state.currentPhoto;
    if (current == null) return;
    // Reset zoom to 1.0× before presenting VisionKit so hit-targets align.
    if (_zoomController.isZoomed || _isCurrentPhotoZoomed) {
      _zoomController.resetZoom(animate: false);
      setState(() => _isCurrentPhotoZoomed = false);
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    if (!mounted) return;
    final notice = await _vision.toggle(
      mode: mode,
      stageKey: _stageKey,
      loadImageBytes: () => _vm.loadPhotoBytes(current),
    );
    if (notice != null && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(notice)));
    }
  }

  void _handleDismissDragUpdate(DragUpdateDetails details) {
    setState(
      () => _dismissDragOffset = (_dismissDragOffset + details.delta.dy).clamp(
        0.0,
        420.0,
      ),
    );
  }

  void _handleDismissDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0.0;
    if (_dismissDragOffset > 120 || velocity > 600) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() => _dismissDragOffset = 0.0);
  }

  void _handleDismissDragCancel() {
    setState(() => _dismissDragOffset = 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final topSafe = AppTheme.topChromeSafeInset(context);
    final fold = widget.postureOverride ?? FoldPostureGeometry.of(context);
    final isApple =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.iOS);
    final dismissFraction = (_dismissDragOffset / 280.0).clamp(0.0, 1.0);
    final bgAlpha = (1.0 - dismissFraction * 0.65).clamp(0.25, 1.0);

    return VaultLockoutGuard(
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      enabled: widget.enableLockoutGuard,
      onLocked: () {
        _stopSlideshow();
        _vision.clearCache();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              _stepPage(-1),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              _stepPage(1),
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.of(context).maybePop(),
          const SingleActivator(LogicalKeyboardKey.space): _vm.toggleChrome,
          const SingleActivator(LogicalKeyboardKey.keyR): _vm.rotateClockwise,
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
        child: Focus(
          autofocus: true,
          child: AnimatedBuilder(
            animation:
                ModalRoute.of(context)?.animation ??
                const AlwaysStoppedAnimation<double>(1.0),
            builder: (routeCtx, body) {
              final routeAnimation = ModalRoute.of(routeCtx)?.animation;
              final routeT = routeAnimation != null
                  ? Curves.easeOutCubic.transform(
                      routeAnimation.value.clamp(0.0, 1.0),
                    )
                  : 1.0;
              return Scaffold(
                backgroundColor: Colors.black.withValues(
                  alpha: bgAlpha * routeT,
                ),
                body: body,
              );
            },
            child: ListenableBuilder(
              listenable: Listenable.merge([_vm, _vision]),
              builder: (ctx, _) {
                final s = _vm.state;
                final current = s.currentPhoto;
                if (current == null) {
                  return const SizedBox.shrink();
                }

                final displayIndex =
                    widget.galleryIndexOverride ?? s.currentIndex;
                final displayTotal =
                    widget.galleryTotalOverride ?? s.photos.length;
                final hasPrevious = widget.onNavigatePrevious != null
                    ? displayIndex > 0
                    : s.hasPrevious;
                final hasNext = widget.onNavigateNext != null
                    ? displayIndex < displayTotal - 1
                    : s.hasNext;

                final pager = Transform.translate(
                  offset: Offset(0, _dismissDragOffset),
                  child: Transform.scale(
                    scale: 1.0 - dismissFraction * 0.14,
                    child: KeyedSubtree(
                      key: _stageKey,
                      child: PageView.builder(
                        controller: _pageController,
                        physics:
                            s.photos.length <= 1 ||
                                _isCurrentPhotoZoomed ||
                                _vision.isActive
                            ? const NeverScrollableScrollPhysics()
                            : const BouncingScrollPhysics(),
                        itemCount: s.photos.length,
                        onPageChanged: (idx) {
                          _vision.dismiss();
                          _zoomController.resetZoom(animate: false);
                          if (_isCurrentPhotoZoomed) {
                            setState(() => _isCurrentPhotoZoomed = false);
                          }
                          _vm.setIndex(idx);
                        },
                        itemBuilder: (_, idx) {
                          final item = s.photos[idx];
                          final isActive = idx == s.currentIndex;
                          final quarterTurns = isActive
                              ? s.rotationQuarterTurns
                              : 0;
                          final hasDims =
                              item.width != null &&
                              item.height != null &&
                              item.width! > 0 &&
                              item.height! > 0;
                          final rawAspect = hasDims
                              ? (item.width! / item.height!)
                              : 1.0;
                          final effectiveAspect = quarterTurns.isOdd
                              ? (1.0 / rawAspect)
                              : rawAspect;
                          final dpr = MediaQuery.devicePixelRatioOf(ctx);

                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              if (_vision.isActive) {
                                _vision.dismiss();
                              } else {
                                _vm.toggleChrome();
                              }
                            },
                            child: ZoomableMediaViewport(
                              key: ValueKey<String>(item.id),
                              controller: isActive ? _zoomController : null,
                              enableVerticalDismiss:
                                  !fold.isHalfOpened && !_vision.isActive,
                              onZoomChanged: isActive
                                  ? (zoomed) {
                                      if (mounted &&
                                          zoomed != _isCurrentPhotoZoomed) {
                                        setState(
                                          () => _isCurrentPhotoZoomed = zoomed,
                                        );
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
                                        tag:
                                            'vault-item-${widget.boxId}-${item.id}',
                                        flightShuttleBuilder:
                                            (
                                              flightContext,
                                              animation,
                                              flightDirection,
                                              fromHeroContext,
                                              toHeroContext,
                                            ) {
                                              final radiusTween =
                                                  flightDirection ==
                                                      HeroFlightDirection.push
                                                  ? Tween<double>(
                                                      begin: 10.0,
                                                      end: 0.0,
                                                    )
                                                  : Tween<double>(
                                                      begin: 0.0,
                                                      end: 10.0,
                                                    );
                                              final curved = CurvedAnimation(
                                                parent: animation,
                                                curve: Curves.easeOutCubic,
                                                reverseCurve:
                                                    Curves.easeInCubic,
                                              );
                                              final hero =
                                                  (flightDirection ==
                                                              HeroFlightDirection
                                                                  .push
                                                          ? toHeroContext.widget
                                                          : fromHeroContext
                                                                .widget)
                                                      as Hero;
                                              return AnimatedBuilder(
                                                animation: curved,
                                                builder: (_, child) =>
                                                    ClipRSuperellipse(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            radiusTween
                                                                .evaluate(
                                                                  curved,
                                                                ),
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
                                            cachedFullBytes: _vm
                                                .cachedPhotoBytes(item.id),
                                            hasKnownDimensions: hasDims,
                                            loadBytes: _vm.loadPhotoBytes,
                                            loadThumbnail: _vm.loadThumbnail,
                                            isZoomed:
                                                isActive &&
                                                _isCurrentPhotoZoomed,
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
                  ),
                );

                final layoutData = PhotoViewerLayoutData(
                  topSafe: topSafe,
                  bottomSafe: mq.padding.bottom,
                  state: s,
                  current: current,
                  collectionNames: s.currentCollectionNames,
                  displayIndex: displayIndex,
                  displayTotal: displayTotal,
                  hasPrevious: hasPrevious,
                  hasNext: hasNext,
                  pager: pager,
                  showLasso: _vision.hasSubject,
                  showLiveText: _vision.hasText,
                  lassoActive: _vision.isLassoActive,
                  liveTextActive: _vision.isLiveTextActive,
                );
                final actions = PhotoViewerActions(
                  onBack: () => Navigator.of(context).maybePop(),
                  onShare: _vm.shareCurrent,
                  onRename: _promptRename,
                  onMove: _promptMoveToFolder,
                  onCollections: _promptCollections,
                  onRotate: _vm.rotateClockwise,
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
              },
            ),
          ),
        ),
      ),
    );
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
