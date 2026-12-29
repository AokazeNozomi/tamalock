import 'dart:async';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../../app/i18n/strings.g.dart';
import '../../app/theme.dart';
import '../../platform/tamalock_platform_bridge.dart';
import '../photo_viewer/vision_overlay_controller.dart';
import '../photo_viewer/vision_overlay_model.dart';
import '../vault/vault_providers.dart';
import 'comic_page_error_card.dart';
import 'manga_reader_controller.dart';
import 'manga_reader_model.dart';
import 'native_page_context_menu.dart';

/// Encrypted Manga Reader screen mounting [AdaptiveMangaReader] from
/// `package:manga_reader_kit`, backed by Riverpod [MangaReaderController] and
/// [VisionOverlayController].
@RoutePage()
class MangaReaderView extends ConsumerStatefulWidget {
  const MangaReaderView({
    super.key,
    required this.boxId,
    required this.item,
    this.postureOverride,
  });

  final String boxId;
  final VaultItem item;
  final FoldPostureGeometry? postureOverride;

  @override
  ConsumerState<MangaReaderView> createState() => _MangaReaderViewState();
}

class _MangaReaderViewState extends ConsumerState<MangaReaderView> {
  late MangaReaderArgs _args;
  late VisionOverlayArgs _visionArgs;
  final ZoomableMediaViewportController _zoomController =
      ZoomableMediaViewportController();
  final NativePageContextMenuRegistry _contextMenuRegistry =
      NativePageContextMenuRegistry();
  final GlobalKey _readerStageKey = GlobalKey();
  ComicPageSource? _cachedDelegate;
  VaultComicPageWidgetSource? _cachedWidgetSource;
  bool _visionSuspended = false;
  bool _interactionSuspended = false;

  void _syncContextMenuSuspension(TamalockPlatformBridge bridge) {
    _contextMenuRegistry.setSuspended(
      _visionSuspended || _interactionSuspended,
      bridge: bridge,
    );
  }

  VaultComicPageWidgetSource _widgetSourceFor(ComicPageSource src) {
    if (!identical(_cachedDelegate, src) || _cachedWidgetSource == null) {
      _cachedDelegate = src;
      _cachedWidgetSource = VaultComicPageWidgetSource(
        src,
        pageDimensionsListenable: src.pageDimensionsListenable,
      );
    }
    return _cachedWidgetSource!;
  }

  @override
  void initState() {
    super.initState();
    _args = MangaReaderArgs(boxId: widget.boxId, item: widget.item);
    _visionArgs = VisionOverlayArgs(
      boxId: widget.boxId,
      itemId: widget.item.id,
    );
    Future.microtask(_probeCurrentPage);
  }

  @override
  void didUpdateWidget(covariant MangaReaderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId ||
        oldWidget.item.id != widget.item.id) {
      _args = MangaReaderArgs(boxId: widget.boxId, item: widget.item);
      _visionArgs = VisionOverlayArgs(
        boxId: widget.boxId,
        itemId: widget.item.id,
      );
      _cachedDelegate = null;
      _cachedWidgetSource = null;
      _visionSuspended = false;
      _interactionSuspended = false;
      Future.microtask(_probeCurrentPage);
    }
  }

  MangaReaderController get _controller =>
      ref.read(mangaReaderControllerProvider(_args).notifier);

  VisionOverlayController get _visionController =>
      ref.read(visionOverlayControllerProvider(_visionArgs).notifier);

  void _probeCurrentPage() {
    if (!mounted) return;
    final s = ref.read(mangaReaderControllerProvider(_args));
    final src = _controller.source;
    if (src == null || s.isLoading) return;
    final page = s.currentPage;
    unawaited(
      _visionController.probe(
        cacheKey: '${widget.boxId}:${widget.item.id}:$page',
        loadImageBytes: () => src.loadPageBytes(page),
      ),
    );
  }

  @override
  void dispose() {
    _contextMenuRegistry.dispose();
    _zoomController.dispose();
    super.dispose();
  }

  Future<void> _toggleVision(VisionOverlayMode mode) async {
    final src = _controller.source;
    if (src == null) return;
    final pageIndex = ref
        .read(mangaReaderControllerProvider(_args))
        .currentPage;
    if (_zoomController.isZoomed) {
      _zoomController.resetZoom(animate: false);
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    if (!mounted) return;
    final bridge = ref.read(platformBridgeProvider);
    _visionSuspended = true;
    _syncContextMenuSuspension(bridge);
    try {
      final notice = await _visionController.toggle(
        mode: mode,
        stageKey: _readerStageKey,
        loadImageBytes: () => src.loadPageBytes(pageIndex),
      );
      if (!mounted) return;
      if (notice != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(notice)));
      }
    } finally {
      if (mounted) {
        _visionSuspended = ref
            .read(visionOverlayControllerProvider(_visionArgs))
            .isActive;
        _syncContextMenuSuspension(bridge);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bridge = ref.read(platformBridgeProvider);

    ref.listen<bool>(
      mangaReaderControllerProvider(_args).select((s) => s.isLoading),
      (prev, next) {
        if ((prev ?? true) && !next) {
          _probeCurrentPage();
        }
      },
    );
    ref.listen<bool>(
      visionOverlayControllerProvider(_visionArgs).select((v) => v.isActive),
      (_, isActive) {
        _visionSuspended = isActive;
        _syncContextMenuSuspension(bridge);
      },
    );

    final s = ref.watch(mangaReaderControllerProvider(_args));
    final vision = ref.watch(visionOverlayControllerProvider(_visionArgs));
    final controller = _controller;
    final src = controller.source;

    Widget content;
    if (s.isLoading) {
      content = const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppTheme.labelSecondary,
          ),
        ),
      );
    } else if (s.errorMessage != null || src == null) {
      content = Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  s.errorMessage ?? context.t.mangaReader.openArchiveFailed,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppTheme.labelPrimary,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 16),
                GlassButton.custom(
                  height: 46,
                  shape: const LiquidRoundedSuperellipse(borderRadius: 23),
                  style: GlassButtonStyle.prominent,
                  tintColor: AppTheme.accentBlue,
                  useOwnLayer: true,
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      context.t.app.common.close,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } else {
      content = KeyedSubtree(
        key: _readerStageKey,
        child: AdaptiveMangaReader(
          source: _widgetSourceFor(src),
          settingsController: controller.settingsController,
          zoomController: _zoomController,
          initialPage: s.currentPage,
          bookmarks: s.bookmarks,
          wideSpreadPages: s.wideSpreadPages,
          pageGridColumns: s.pageGridColumns,
          postureOverride: widget.postureOverride,
          keepHudVisible: vision.isActive,
          pageContextMenuBuilder: (ctx, pageIndex, actions, child) =>
              buildNativeMangaPageContextMenu(
                ctx,
                pageIndex,
                actions,
                child,
                boxId: widget.boxId,
                registry: _contextMenuRegistry,
                platformBridge: bridge,
              ),
          onPageInteractionActiveChanged: (suspended) {
            _interactionSuspended = suspended;
            _syncContextMenuSuspension(bridge);
          },
          bottomRightOverlayVisible: vision.hasAnyCapability,
          bottomRightOverlayBuilder: (_, _) => VisionActionControl(
            clear: true,
            showLasso: vision.hasSubject,
            showLiveText: vision.hasText,
            lassoActive: vision.isLassoActive,
            liveTextActive: vision.isLiveTextActive,
            onToggleLasso: () => _toggleVision(VisionOverlayMode.subjectLift),
            onToggleLiveText: () => _toggleVision(VisionOverlayMode.liveText),
          ),
          onPageChanged: (page) {
            unawaited(_visionController.dismiss());
            _visionSuspended = false;
            _syncContextMenuSuspension(bridge);
            controller.onPageChanged(page);
            _probeCurrentPage();
          },
          onToggleBookmark: controller.toggleBookmark,
          onToggleWideSpread: controller.toggleWideSpread,
          onExportPage: controller.exportPage,
          onPageGridColumnsChanged: controller.setPageGridColumns,
          onClose: () => Navigator.of(context).maybePop(),
        ),
      );
    }

    return content;
  }
}
