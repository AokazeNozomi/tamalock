import 'dart:math' as math;
import 'dart:typed_data';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/vault_repository.dart';
import '../../../../data/services/apple_platform_bridge.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/vault_lockout_guard.dart';
import '../../../core/vision_overlay_controller.dart';
import '../view_models/photo_viewer_view_model.dart';

/// Encrypted Liquid Glass Photo Viewer built on `liquid_glass_widgets`:
/// - **Flat**: Edge-to-edge pinch/zoom `PageView`, Apple HIG top-left Back `[<]`,
///   top-left `GlassTitlePill` EXIF popover, top-right `[Share | Trash]`
///   `GlassButtonGroup.icons`, and detection-gated bottom-right `VisionActionControl`.
/// - **Tabletop & Book Pose**: Propped/left-pane photo + HIG top-left Back `[<]`,
///   top-right `[Share | Trash]`, and bottom-right `VisionActionControl`
///   (matching Manga Reader); lower/right pane renders `GlassGroupedSection`
///   EXIF & Collections details + centered `< N / Total >` (zero filmstrip).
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
  });

  final VaultRepository vaultRepository;
  final String boxId;
  final List<VaultItem> photos;
  final int initialIndex;
  final ApplePlatformBridge? platformBridge;
  final FoldPostureGeometry? postureOverride;
  final VisionCapabilities? previewVisionCapabilities;

  @override
  State<PhotoViewerView> createState() => _PhotoViewerViewState();
}

class _PhotoViewerViewState extends State<PhotoViewerView> {
  late PhotoViewerViewModel _vm;
  late PageController _pageController;
  late VisionOverlayController _vision;
  final GlobalKey _stageKey = GlobalKey();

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

  @override
  void didUpdateWidget(covariant PhotoViewerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId ||
        oldWidget.vaultRepository != widget.vaultRepository ||
        oldWidget.photos != widget.photos) {
      _vm.removeListener(_onVmChanged);
      _vm.dispose();
      _vm = _createViewModel();
      _vm.addListener(_onVmChanged);
      _pageController.dispose();
      _pageController = PageController(initialPage: _vm.state.currentIndex);
      _vision.clearCache();
      _probeCurrentPhoto();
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
    if (_vm.isBoxLockedOut) return;
    _probeCurrentPhoto();
  }

  @override
  void dispose() {
    _vm.removeListener(_onVmChanged);
    _vision.dispose();
    _pageController.dispose();
    _vm.dispose();
    super.dispose();
  }

  Future<void> _confirmDelete() async {
    final item = _vm.state.currentPhoto;
    if (item == null) return;
    final ok = await showGlassConfirmDialog(
      context: context,
      title: 'Delete Photo?',
      message: '"${item.name}" will be permanently removed from this box.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final empty = await _vm.deleteCurrent();
    if (empty && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  void _stepPage(int delta) {
    _vision.dismiss();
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
    final notice = await _vision.toggle(
      mode: mode,
      stageKey: _stageKey,
      loadImageBytes: () => _vm.loadPhotoBytes(current),
    );
    if (notice != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(notice)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final topSafe = AppTheme.topChromeSafeInset(context);
    final fold = widget.postureOverride ?? FoldPostureGeometry.of(context);

    return VaultLockoutGuard(
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      onLocked: _vision.clearCache,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: ListenableBuilder(
          listenable: Listenable.merge([_vm, _vision]),
          builder: (ctx, _) {
            final s = _vm.state;
            final current = s.currentPhoto;
            if (current == null) {
              return const SizedBox.shrink();
            }

            final pager = KeyedSubtree(
              key: _stageKey,
              child: PageView.builder(
                controller: _pageController,
                itemCount: s.photos.length,
                onPageChanged: (idx) {
                  _vision.dismiss();
                  _vm.setIndex(idx);
                },
                itemBuilder: (_, idx) => _PhotoZoomCanvas(
                  key: ValueKey<String>(s.photos[idx].id),
                  item: s.photos[idx],
                  loadBytes: _vm.loadPhotoBytes,
                  onTap: () {
                    if (_vision.isActive) {
                      _vision.dismiss();
                    } else {
                      _vm.toggleChrome();
                    }
                  },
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
                pager: pager,
                showLasso: _vision.hasSubject,
                showLiveText: _vision.hasText,
                lassoActive: _vision.isLassoActive,
                liveTextActive: _vision.isLiveTextActive,
                onBack: () => Navigator.of(context).maybePop(),
                onShare: _vm.shareCurrent,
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
              pager: pager,
              showLasso: _vision.hasSubject,
              showLiveText: _vision.hasText,
              lassoActive: _vision.isLassoActive,
              liveTextActive: _vision.isLiveTextActive,
              onBack: () => Navigator.of(context).maybePop(),
              onShare: _vm.shareCurrent,
              onDelete: _confirmDelete,
              onLasso: () => _toggleVision(VisionOverlayMode.subjectLift),
              onLiveText: () => _toggleVision(VisionOverlayMode.liveText),
            );
          },
        ),
      ),
    );
  }
}

class _PhotoZoomCanvas extends StatelessWidget {
  const _PhotoZoomCanvas({
    super.key,
    required this.item,
    required this.loadBytes,
    required this.onTap,
  });

  final VaultItem item;
  final Future<Uint8List> Function(VaultItem item) loadBytes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: InteractiveViewer(
        minScale: 1.0,
        maxScale: 4.5,
        child: Center(
          child: FutureBuilder<Uint8List>(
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
          ),
        ),
      ),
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
    required this.pager,
    required this.showLasso,
    required this.showLiveText,
    required this.lassoActive,
    required this.liveTextActive,
    required this.onBack,
    required this.onShare,
    required this.onDelete,
    required this.onLasso,
    required this.onLiveText,
  });

  final double topSafe;
  final double bottomSafe;
  final PhotoViewerState state;
  final VaultItem current;
  final List<String> collectionNames;
  final Widget pager;
  final bool showLasso;
  final bool showLiveText;
  final bool lassoActive;
  final bool liveTextActive;
  final VoidCallback onBack;
  final VoidCallback onShare;
  final VoidCallback onDelete;
  final VoidCallback onLasso;
  final VoidCallback onLiveText;

  @override
  Widget build(BuildContext context) {
    final hasAnyVision = showLasso || showLiveText;
    final showVision =
        hasAnyVision && (state.showChrome || lassoActive || liveTextActive);

    return Stack(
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
              onBack: onBack,
              onShare: onShare,
              onDelete: onDelete,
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
    );
  }
}

class _PhotoTopHudBar extends StatelessWidget {
  const _PhotoTopHudBar({
    required this.current,
    required this.collectionNames,
    required this.isSharing,
    required this.onBack,
    required this.onShare,
    required this.onDelete,
  });

  final VaultItem current;
  final List<String> collectionNames;
  final bool isSharing;
  final VoidCallback onBack;
  final VoidCallback onShare;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return AdaptiveLiquidGlassLayer(
      quality: GlassQuality.premium,
      blendAmount: 24.0,
      child: Row(
        children: [
          GlassIconButton(
            semanticLabel: 'Back',
            quality: GlassQuality.premium,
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
                popoverWidth: 268,
                popoverBorderRadius: 26,
                popoverBuilder: (_, _) => _PhotoInfoPopoverBody(
                  item: current,
                  collectionNames: collectionNames,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          GlassButtonGroup.icons(
            quality: GlassQuality.premium,
            borderRadius: 22,
            iconSize: 18,
            itemPadding: const EdgeInsets.symmetric(
              horizontal: 11,
              vertical: 11,
            ),
            items: [
              GlassButtonGroupItem(
                label: 'Share',
                enabled: !isSharing,
                icon: GlassIcon.share(size: 17, color: Colors.white),
                onTap: isSharing ? null : onShare,
              ),
              GlassButtonGroupItem(
                label: 'Delete',
                icon: GlassIcon.trash(size: 17, color: AppTheme.destructive),
                onTap: onDelete,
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
    required this.pager,
    required this.showLasso,
    required this.showLiveText,
    required this.lassoActive,
    required this.liveTextActive,
    required this.onBack,
    required this.onShare,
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
  final Widget pager;
  final bool showLasso;
  final bool showLiveText;
  final bool lassoActive;
  final bool liveTextActive;
  final VoidCallback onBack;
  final VoidCallback onShare;
  final VoidCallback onDelete;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onLasso;
  final VoidCallback onLiveText;

  @override
  Widget build(BuildContext context) {
    final colors = AdaptiveGlassColors.of(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final labelTertiary = colors.labelTertiary;
    final valueStyle = TextStyle(fontSize: 14.5, color: labelSecondary);
    final hasAnyVision = showLasso || showLiveText;
    final showVision =
        hasAnyVision && (state.showChrome || lassoActive || liveTextActive);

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
                onBack: onBack,
                onShare: onShare,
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
                        surfaceStyle: GlassSurfaceStyle.solid,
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
                        ],
                      ),
                      if (collectionNames.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        GlassGroupedSection(
                          surfaceStyle: GlassSurfaceStyle.solid,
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
              AdaptiveLiquidGlassLayer(
                quality: GlassQuality.premium,
                child: Row(
                  children: [
                    GlassIconButton(
                      size: 44,
                      semanticLabel: 'Previous',
                      quality: GlassQuality.premium,
                      icon: GlassIcon.chevronLeft(
                        size: 17,
                        color: state.hasPrevious ? labelPrimary : labelTertiary,
                      ),
                      onPressed: state.hasPrevious ? onPrevious : null,
                    ),
                    Expanded(
                      child: Center(
                        child: Text(
                          '${state.currentIndex + 1} / ${state.photos.length}',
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
                      quality: GlassQuality.premium,
                      icon: Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: state.hasNext ? labelPrimary : labelTertiary,
                      ),
                      onPressed: state.hasNext ? onNext : null,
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

class _PhotoInfoPopoverBody extends StatelessWidget {
  const _PhotoInfoPopoverBody({
    required this.item,
    required this.collectionNames,
  });

  final VaultItem item;
  final List<String> collectionNames;

  @override
  Widget build(BuildContext context) {
    final colors = AdaptiveGlassColors.of(context);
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
    final colors = AdaptiveGlassColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(label, style: TextStyle(fontSize: 12.5, color: colors.labelSecondary)),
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
