import 'dart:async';
import 'dart:math' as math;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/vault_repository.dart';
import '../../../../data/services/apple_platform_bridge.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/vault_lockout_guard.dart';
import '../../../core/vision_overlay_controller.dart';
import '../../box_browser/views/browser_nested_folder_picker.dart';
import '../view_models/photo_viewer_view_model.dart';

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
  final ApplePlatformBridge? platformBridge;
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
      final hasNext = widget.galleryIndexOverride != null &&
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
    final ok = await showBoxAlertConfirmation(
      context: context,
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      title: 'Delete Photo?',
      message: '"${item.name}" will be permanently removed from this box.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (ok != true || !mounted) return;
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
    final next = await showBoxTextPromptDialog(
      context: context,
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      title: 'Rename Photo',
      placeholder: item.name,
      initialValue: item.name,
      confirmLabel: 'Rename',
    );
    if (next != null && next.trim().isNotEmpty) {
      await _vm.renameCurrent(next);
    }
  }

  Future<void> _promptMoveToFolder() async {
    var currentTree = await widget.vaultRepository.listFolderTree(widget.boxId);
    if (!mounted) return;
    await GlassDialog.show<void>(
      context: context,
      title: 'Move Photo',
      content: BoxDialogLockoutGuard(
        vaultRepository: widget.vaultRepository,
        boxId: widget.boxId,
        child: StatefulBuilder(
          builder: (ctx, setDialogState) => BrowserNestedFolderPicker(
            headerTitle: 'Destination',
            folderTree: currentTree,
            onSelectFolder: (folderId) {
              Navigator.of(ctx).pop();
              _vm.moveCurrentToFolder(folderId);
            },
            onCreateFolder: () async {
              final name = await showBoxTextPromptDialog(
                context: ctx,
                vaultRepository: widget.vaultRepository,
                boxId: widget.boxId,
                title: 'New Folder',
                placeholder: 'Folder Name',
                confirmLabel: 'Create',
              );
              if (name == null ||
                  name.trim().isEmpty ||
                  !ctx.mounted ||
                  widget.vaultRepository.findBox(widget.boxId)?.isUnlocked !=
                      true) {
                return;
              }
              await widget.vaultRepository.createFolder(
                boxId: widget.boxId,
                name: name.trim(),
              );
              final refreshed = await widget.vaultRepository.listFolderTree(
                widget.boxId,
              );
              if (!ctx.mounted ||
                  widget.vaultRepository.findBox(widget.boxId)?.isUnlocked !=
                      true) {
                return;
              }
              setDialogState(() => currentTree = refreshed);
            },
          ),
        ),
      ),
      actions: [
        GlassDialogAction(
          label: 'Cancel',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Future<void> _promptCollections() async {
    final item = _vm.state.currentPhoto;
    if (item == null) return;
    await GlassDialog.show<void>(
      context: context,
      title: 'Collections',
      content: BoxDialogLockoutGuard(
        vaultRepository: widget.vaultRepository,
        boxId: widget.boxId,
        child: StatefulBuilder(
          builder: (ctx, setDialogState) {
            final collections = widget.vaultRepository.collectionsForBox(
              widget.boxId,
            );
            final selectedIds = widget.vaultRepository.collectionIdsForItem(
              widget.boxId,
              item.id,
            );
            return BrowserCollectionsMultiSelectPopover(
              collections: collections,
              selectedIds: selectedIds,
              onToggle: (collectionId) async {
                await _vm.toggleCollectionForCurrent(collectionId);
                if (ctx.mounted) setDialogState(() {});
              },
              onCreateCollection: () async {
                final name = await showBoxTextPromptDialog(
                  context: ctx,
                  vaultRepository: widget.vaultRepository,
                  boxId: widget.boxId,
                  title: 'New Collection',
                  placeholder: 'Collection Name',
                  confirmLabel: 'Create',
                );
                if (name == null ||
                    name.trim().isEmpty ||
                    !ctx.mounted ||
                    widget.vaultRepository.findBox(widget.boxId)?.isUnlocked !=
                        true) {
                  return;
                }
                final created = await widget.vaultRepository.createCollection(
                  boxId: widget.boxId,
                  name: name.trim(),
                );
                if (!ctx.mounted ||
                    widget.vaultRepository.findBox(widget.boxId)?.isUnlocked !=
                        true) {
                  return;
                }
                await _vm.toggleCollectionForCurrent(created.id);
                if (ctx.mounted) setDialogState(() {});
              },
            );
          },
        ),
      ),
      actions: [
        GlassDialogAction(
          label: 'Done',
          isPrimary: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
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
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(notice)));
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
          ): () => _zoomController.resetZoom(),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: Colors.black.withValues(alpha: bgAlpha),
            body: ListenableBuilder(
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
                        physics: _isCurrentPhotoZoomed || _vision.isActive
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
                              child: Center(
                                child: Hero(
                                  tag: 'vault-item-${widget.boxId}-${item.id}',
                                  child: RotatedBox(
                                    quarterTurns: isActive
                                        ? s.rotationQuarterTurns
                                        : 0,
                                    child: _PhotoImageContent(
                                      item: item,
                                      loadBytes: _vm.loadPhotoBytes,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                );

                if (fold.isHalfOpened) {
                  return _FoldSplitPhotoLayout(
                    fold: fold,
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
                }

                return _FlatPhotoLayout(
                  topSafe: topSafe,
                  bottomSafe: mq.padding.bottom,
                  state: s,
                  current: current,
                  collectionNames: s.currentCollectionNames,
                  displayIndex: displayIndex,
                  displayTotal: displayTotal,
                  pager: pager,
                  showLasso: _vision.hasSubject,
                  showLiveText: _vision.hasText,
                  lassoActive: _vision.isLassoActive,
                  liveTextActive: _vision.isLiveTextActive,
                  onBack: () => Navigator.of(context).maybePop(),
                  onShare: _vm.shareCurrent,
                  onRename: _promptRename,
                  onMove: _promptMoveToFolder,
                  onCollections: _promptCollections,
                  onRotate: _vm.rotateClockwise,
                  onToggleSlideshow: _toggleSlideshow,
                  onDelete: _confirmDelete,
                  onLasso: () => _toggleVision(VisionOverlayMode.subjectLift),
                  onLiveText: () => _toggleVision(VisionOverlayMode.liveText),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _PhotoImageContent extends StatelessWidget {
  const _PhotoImageContent({
    required this.item,
    required this.loadBytes,
  });

  final VaultItem item;
  final Future<Uint8List> Function(VaultItem item) loadBytes;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: loadBytes(item),
      builder: (ctx, snap) {
        final bytes = snap.data;
        if (bytes != null && bytes.isNotEmpty) {
          return Image.memory(
            bytes,
            fit: BoxFit.contain,
            gaplessPlayback: true,
          );
        }
        if (snap.connectionState == ConnectionState.waiting) {
          return const CircularProgressIndicator(
            strokeWidth: 2,
            color: Colors.white54,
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

class _FlatPhotoLayout extends StatelessWidget {
  const _FlatPhotoLayout({
    required this.topSafe,
    required this.bottomSafe,
    required this.state,
    required this.current,
    required this.collectionNames,
    required this.displayIndex,
    required this.displayTotal,
    required this.pager,
    required this.showLasso,
    required this.showLiveText,
    required this.lassoActive,
    required this.liveTextActive,
    required this.onBack,
    required this.onShare,
    required this.onRename,
    required this.onMove,
    required this.onCollections,
    required this.onRotate,
    required this.onToggleSlideshow,
    required this.onDelete,
    required this.onLasso,
    required this.onLiveText,
  });

  final double topSafe;
  final double bottomSafe;
  final PhotoViewerState state;
  final VaultItem current;
  final List<String> collectionNames;
  final int displayIndex;
  final int displayTotal;
  final Widget pager;
  final bool showLasso;
  final bool showLiveText;
  final bool lassoActive;
  final bool liveTextActive;
  final VoidCallback onBack;
  final VoidCallback onShare;
  final VoidCallback onRename;
  final VoidCallback onMove;
  final VoidCallback onCollections;
  final VoidCallback onRotate;
  final VoidCallback onToggleSlideshow;
  final VoidCallback onDelete;
  final VoidCallback onLasso;
  final VoidCallback onLiveText;

  @override
  Widget build(BuildContext context) {
    final hasAnyVision = showLasso || showLiveText;
    final showVision =
        hasAnyVision && (state.showChrome || lassoActive || liveTextActive);

    return BackdropGroup(
      child: Stack(
        fit: StackFit.expand,
        children: [
          pager,
          Positioned(
            top: topSafe + 10,
            left: 16,
            right: 16,
            child: GlassMaterialize(
              visible: state.showChrome,
              scaleFrom: 1.04,
              maintainState: false,
              child: _PhotoTopHudBar(
                current: current,
                collectionNames: collectionNames,
                isSharing: state.isSharing,
                isSlideshowPlaying: state.isSlideshowPlaying,
                onBack: onBack,
                onShare: onShare,
                onRename: onRename,
                onMove: onMove,
                onCollections: onCollections,
                onRotate: onRotate,
                onToggleSlideshow: onToggleSlideshow,
                onDelete: onDelete,
              ),
            ),
          ),
          // Quiet borderless index counter (strictly zero filmstrip).
          if (state.showChrome && displayTotal > 1)
            Positioned(
              left: 0,
              right: 0,
              bottom: bottomSafe + 22,
              child: IgnorePointer(
                child: Center(
                  child: Text(
                    '${displayIndex + 1} / $displayTotal',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xD8FFFFFF),
                      fontFeatures: [FontFeature.tabularFigures()],
                      shadows: [Shadow(color: Color(0xAA000000), blurRadius: 8)],
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            right: 16,
            bottom: bottomSafe + 18,
            child: GlassMaterialize(
              visible: showVision,
              scaleFrom: 1.04,
              maintainState: false,
              child: VisionActionControl(
                clear: true,
                showLasso: showLasso,
                showLiveText: showLiveText,
                lassoActive: lassoActive,
                liveTextActive: liveTextActive,
                onToggleLasso: onLasso,
                onToggleLiveText: onLiveText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoTopHudBar extends StatelessWidget {
  const _PhotoTopHudBar({
    required this.current,
    required this.collectionNames,
    required this.isSharing,
    required this.isSlideshowPlaying,
    required this.onBack,
    required this.onShare,
    required this.onRename,
    required this.onMove,
    required this.onCollections,
    required this.onRotate,
    required this.onToggleSlideshow,
    required this.onDelete,
  });

  final VaultItem current;
  final List<String> collectionNames;
  final bool isSharing;
  final bool isSlideshowPlaying;
  final VoidCallback onBack;
  final VoidCallback onShare;
  final VoidCallback onRename;
  final VoidCallback onMove;
  final VoidCallback onCollections;
  final VoidCallback onRotate;
  final VoidCallback onToggleSlideshow;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final labelPrimary = GlassTheme.colorsOf(context).labelPrimary;

    return GlassLayer(
      role: GlassSurfaceRole.chrome,
      blendAmount: 24.0,
      useBackdropGroup: true,
      child: Row(
        children: [
          GlassIconButton(
            semanticLabel: 'Back',
            icon: GlassIcon.chevronLeft(size: 18, color: Colors.white),
            onPressed: onBack,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: GlassTitlePill(
                title: current.name,
                semanticLabel: '${current.name} details',
                clear: true,
                popoverWidth: 276,
                popoverBorderRadius: 26,
                popoverBuilder: (_, _) => _PhotoInfoPopoverBody(
                  item: current,
                  collectionNames: collectionNames,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          GlassButtonGroup(
            borderRadius: 22,
            iconSize: 18,
            itemPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 11,
            ),
            items: [
              GlassButtonGroupItem(
                label: 'Share',
                enabled: !isSharing,
                icon: GlassIcon.share(size: 17, color: Colors.white),
                onPressed: isSharing ? null : onShare,
              ),
              GlassButtonGroupItem(
                label: 'Delete',
                icon: GlassIcon.trash(size: 17, color: AppTheme.destructive),
                onPressed: onDelete,
              ),
            ],
          ),
          const SizedBox(width: 6),
          GlassMenu(
            menuWidth: 214,
            menuBorderRadius: 30,
            menuAlignment: GlassMenuAlignment.bottomRight,
            useRootOverlay: true,
            triggerBuilder: (_, toggle) => GlassIconButton(
              semanticLabel: 'Photo Actions',
              icon: GlassIcon.ellipsis(size: 17, color: Colors.white),
              onPressed: toggle,
            ),
            items: [
              GlassMenuItem(
                title: 'Rotate 90°',
                icon: Icon(
                  Icons.rotate_right_rounded,
                  size: 16,
                  color: labelPrimary,
                ),
                onTap: onRotate,
              ),
              GlassMenuItem(
                title: isSlideshowPlaying ? 'Stop Slideshow' : 'Slideshow',
                icon: Icon(
                  isSlideshowPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 16,
                  color: labelPrimary,
                ),
                onTap: onToggleSlideshow,
              ),
              GlassMenuItem(
                title: 'Rename…',
                icon: Icon(
                  Icons.drive_file_rename_outline_rounded,
                  size: 16,
                  color: labelPrimary,
                ),
                onTap: onRename,
              ),
              GlassMenuItem(
                title: 'Move to Folder…',
                icon: GlassIcon.folder(size: 15, color: labelPrimary),
                onTap: onMove,
              ),
              GlassMenuItem(
                title: 'Collections…',
                icon: GlassIcon.library(size: 15, color: labelPrimary),
                onTap: onCollections,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FoldSplitPhotoLayout extends StatelessWidget {
  const _FoldSplitPhotoLayout({
    required this.fold,
    required this.topSafe,
    required this.bottomSafe,
    required this.state,
    required this.current,
    required this.collectionNames,
    required this.displayIndex,
    required this.displayTotal,
    required this.hasPrevious,
    required this.hasNext,
    required this.pager,
    required this.showLasso,
    required this.showLiveText,
    required this.lassoActive,
    required this.liveTextActive,
    required this.onBack,
    required this.onShare,
    required this.onRename,
    required this.onMove,
    required this.onCollections,
    required this.onRotate,
    required this.onToggleSlideshow,
    required this.onDelete,
    required this.onPrevious,
    required this.onNext,
    required this.onLasso,
    required this.onLiveText,
  });

  final FoldPostureGeometry fold;
  final double topSafe;
  final double bottomSafe;
  final PhotoViewerState state;
  final VaultItem current;
  final List<String> collectionNames;
  final int displayIndex;
  final int displayTotal;
  final bool hasPrevious;
  final bool hasNext;
  final Widget pager;
  final bool showLasso;
  final bool showLiveText;
  final bool lassoActive;
  final bool liveTextActive;
  final VoidCallback onBack;
  final VoidCallback onShare;
  final VoidCallback onRename;
  final VoidCallback onMove;
  final VoidCallback onCollections;
  final VoidCallback onRotate;
  final VoidCallback onToggleSlideshow;
  final VoidCallback onDelete;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onLasso;
  final VoidCallback onLiveText;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final labelTertiary = colors.labelTertiary;
    final valueStyle = TextStyle(fontSize: 14.5, color: labelSecondary);
    final hasAnyVision = showLasso || showLiveText;
    final showVision =
        hasAnyVision && (state.showChrome || lassoActive || liveTextActive);
    final exifRows = _extractExifRows(current.exif);

    return HingeSplitDeckLayout(
      postureOverride: fold,
      primaryPane: Stack(
        fit: StackFit.expand,
        children: [
          pager,
          Positioned(
            top: topSafe + 8,
            left: 14,
            right: 14,
            child: GlassMaterialize(
              visible: state.showChrome,
              scaleFrom: 1.04,
              maintainState: false,
              child: _PhotoTopHudBar(
                current: current,
                collectionNames: collectionNames,
                isSharing: state.isSharing,
                isSlideshowPlaying: state.isSlideshowPlaying,
                onBack: onBack,
                onShare: onShare,
                onRename: onRename,
                onMove: onMove,
                onCollections: onCollections,
                onRotate: onRotate,
                onToggleSlideshow: onToggleSlideshow,
                onDelete: onDelete,
              ),
            ),
          ),
          Positioned(
            right: 14,
            bottom: fold.isTabletop ? 12 : bottomSafe + 16,
            child: GlassMaterialize(
              visible: showVision,
              scaleFrom: 1.04,
              maintainState: false,
              child: VisionActionControl(
                clear: true,
                showLasso: showLasso,
                showLiveText: showLiveText,
                lassoActive: lassoActive,
                liveTextActive: liveTextActive,
                onToggleLasso: onLasso,
                onToggleLiveText: onLiveText,
              ),
            ),
          ),
        ],
      ),
      secondaryDeck: ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            fold.isBookHalfOpened ? topSafe + 14 : 12,
            16,
            bottomSafe + 12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      GlassGroupedSection(
                        margin: EdgeInsets.zero,
                        header: const Text('DETAILS'),
                        children: [
                          GlassListTile(
                            title: const Text('Name'),
                            trailing: Text(current.name, style: valueStyle),
                          ),
                          if (current.width != null && current.height != null)
                            GlassListTile(
                              title: const Text('Dimensions'),
                              trailing: Text(
                                '${current.width} × ${current.height}',
                                style: valueStyle,
                              ),
                            ),
                          GlassListTile(
                            title: const Text('Size'),
                            trailing: Text(
                              current.formattedSize,
                              style: valueStyle,
                            ),
                          ),
                          GlassListTile(
                            title: const Text('Format'),
                            trailing: Text(
                              current.extension.isEmpty
                                  ? 'PHOTO'
                                  : current.extension,
                              style: valueStyle,
                            ),
                          ),
                          for (final (label, value) in exifRows)
                            GlassListTile(
                              title: Text(label),
                              trailing: Text(value, style: valueStyle),
                            ),
                        ],
                      ),
                      if (collectionNames.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        GlassGroupedSection(
                          margin: EdgeInsets.zero,
                          header: const Text('COLLECTIONS'),
                          children: [
                            for (final name in collectionNames)
                              GlassListTile(title: Text(name)),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              GlassLayer(
                role: GlassSurfaceRole.chrome,
                child: Row(
                  children: [
                    GlassIconButton(
                      size: 44,
                      semanticLabel: 'Previous',
                      icon: GlassIcon.chevronLeft(
                        size: 17,
                        color: hasPrevious ? labelPrimary : labelTertiary,
                      ),
                      onPressed: hasPrevious ? onPrevious : null,
                    ),
                    Expanded(
                      child: Center(
                        child: Text(
                          '${displayIndex + 1} / $displayTotal',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: labelSecondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                    GlassIconButton(
                      size: 44,
                      semanticLabel: 'Next',
                      icon: Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: hasNext ? labelPrimary : labelTertiary,
                      ),
                      onPressed: hasNext ? onNext : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

List<(String, String)> _extractExifRows(Map<String, dynamic> exif) {
  final rows = <(String, String)>[];
  void addIfPresent(String key, String label) {
    final value = exif[key];
    if (value != null && value.toString().trim().isNotEmpty) {
      rows.add((label, value.toString().trim()));
    }
  }

  addIfPresent('dateTaken', 'Date');
  addIfPresent('camera', 'Camera');
  addIfPresent('lens', 'Lens');
  addIfPresent('aperture', 'Aperture');
  addIfPresent('shutterSpeed', 'Shutter');
  addIfPresent('iso', 'ISO');
  return rows;
}

class _PhotoInfoPopoverBody extends StatelessWidget {
  const _PhotoInfoPopoverBody({
    required this.item,
    required this.collectionNames,
  });

  final VaultItem item;
  final List<String> collectionNames;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final exifRows = _extractExifRows(item.exif);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: colors.labelPrimary,
            ),
          ),
          const SizedBox(height: 8),
          if (item.width != null && item.height != null)
            _PopoverMetaRow(
              label: 'Dimensions',
              value: '${item.width} × ${item.height}',
            ),
          _PopoverMetaRow(label: 'Size', value: item.formattedSize),
          _PopoverMetaRow(
            label: 'Format',
            value: item.extension.isEmpty ? 'PHOTO' : item.extension,
          ),
          for (final (label, value) in exifRows)
            _PopoverMetaRow(label: label, value: value),
          if (collectionNames.isNotEmpty)
            _PopoverMetaRow(
              label: 'Collections',
              value: collectionNames.join(', '),
            ),
        ],
      ),
    );
  }
}

class _PopoverMetaRow extends StatelessWidget {
  const _PopoverMetaRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 12.5, color: colors.labelSecondary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: colors.labelPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
