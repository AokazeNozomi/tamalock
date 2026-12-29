import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/preferences_repository.dart';
import '../../../../data/services/tamalock_platform_bridge.dart';
import '../../../../core/models/vault_models.dart';
import '../../../../domain/repositories/vault_repository.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/vault_lockout_guard.dart';
import '../../../core/vision_overlay_controller.dart';
import '../view_models/manga_reader_view_model.dart';
import 'native_page_context_menu.dart';
import 'synthetic_manga_page_card.dart';

/// Lean MVVM Encrypted Manga Reader screen mounting [AdaptiveMangaReader] from
/// `package:manga_reader_kit`, wired to:
/// - Pure-Dart random-access encrypted CBZ / native Apple PDFKit / Swift CBR/CB7
/// - Native iOS `UIContextMenuInteraction` single-page lift & macOS confirmation menu
/// - Detection-gated Native Apple VisionKit via [VisionActionControl]
/// - Global LG1 reader defaults + per-book CRDT progress, bookmarks & wide spreads
/// - Tabletop (`[Chapters | Bookmarks | Pages]` with pinch `4↔6↔8`) & Book Pose.
class MangaReaderView extends StatefulWidget {
  const MangaReaderView({
    super.key,
    required this.vaultRepository,
    required this.preferencesRepository,
    required this.boxId,
    required this.item,
    this.platformBridge,
    this.postureOverride,
    this.useNativeContextMenu = true,
    this.previewVisionCapabilities,
  });

  final VaultRepository vaultRepository;
  final PreferencesRepository preferencesRepository;
  final String boxId;
  final VaultItem item;
  final TamalockPlatformBridge? platformBridge;
  final FoldPostureGeometry? postureOverride;
  final bool useNativeContextMenu;
  final VisionCapabilities? previewVisionCapabilities;

  @override
  State<MangaReaderView> createState() => _MangaReaderViewState();
}

class _MangaReaderViewState extends State<MangaReaderView> {
  late MangaReaderViewModel _vm;
  late VisionOverlayController _vision;
  final ZoomableMediaViewportController _zoomController =
      ZoomableMediaViewportController();
  final NativePageContextMenuRegistry _contextMenuRegistry =
      NativePageContextMenuRegistry();
  final GlobalKey _readerStageKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _vm = _createViewModel();
    _vision = _createVision();
    _vm.addListener(_onVmChanged);
    _probeCurrentPage();
  }

  MangaReaderViewModel _createViewModel() => MangaReaderViewModel(
    vaultRepository: widget.vaultRepository,
    preferencesRepository: widget.preferencesRepository,
    boxId: widget.boxId,
    item: widget.item,
  );

  VisionOverlayController _createVision() => VisionOverlayController(
    platformBridge: widget.platformBridge,
    previewCapabilities: widget.previewVisionCapabilities,
  );

  @override
  void didUpdateWidget(covariant MangaReaderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId ||
        oldWidget.item.id != widget.item.id ||
        oldWidget.vaultRepository != widget.vaultRepository) {
      _vm.removeListener(_onVmChanged);
      _vm.dispose();
      _vm = _createViewModel();
      _vm.addListener(_onVmChanged);
      _vision.clearCache();
      _probeCurrentPage();
    }
  }

  void _probeCurrentPage() {
    final src = _vm.source;
    if (src == null || _vm.state.isLoading) return;
    final page = _vm.state.currentPage;
    _vision.probe(
      cacheKey: '${widget.boxId}:${widget.item.id}:$page',
      loadImageBytes: () => src.loadPageBytes(page),
    );
  }

  void _onVmChanged() {
    if (_vm.isBoxLockedOut) return;
    _probeCurrentPage();
  }

  @override
  void dispose() {
    _contextMenuRegistry.dispose();
    _vm.removeListener(_onVmChanged);
    _zoomController.dispose();
    _vision.dispose();
    _vm.dispose();
    super.dispose();
  }

  Future<void> _toggleVision(VisionOverlayMode mode) async {
    final src = _vm.source;
    if (src == null) return;
    final pageIndex = _vm.state.currentPage;
    if (_zoomController.isZoomed) {
      _zoomController.resetZoom(animate: false);
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    if (!mounted) return;
    _contextMenuRegistry.setSuspended(true, bridge: widget.platformBridge);
    final notice = await _vision.toggle(
      mode: mode,
      stageKey: _readerStageKey,
      loadImageBytes: () => src.loadPageBytes(pageIndex),
    );
    if (!_vision.isActive) {
      _contextMenuRegistry.setSuspended(false, bridge: widget.platformBridge);
    }
    if (notice != null && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(notice)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return VaultLockoutGuard(
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      onLocked: () {
        _contextMenuRegistry.setSuspended(false, bridge: widget.platformBridge);
        _vision.clearCache();
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([_vm, _vision]),
        builder: (ctx, _) {
          final s = _vm.state;
          final src = _vm.source;

          if (s.isLoading) {
            return const Scaffold(
              backgroundColor: Colors.black,
              body: Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppTheme.labelSecondary,
                ),
              ),
            );
          }

          if (s.errorMessage != null || src == null) {
            return Scaffold(
              backgroundColor: Colors.black,
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        s.errorMessage ?? 'Unable to open comic archive.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppTheme.labelPrimary,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 16),
                      GlassButton.custom(
                        height: 46,
                        shape: const LiquidRoundedSuperellipse(
                          borderRadius: 23,
                        ),
                        style: GlassButtonStyle.prominent,
                        tintColor: AppTheme.accentBlue,
                        useOwnLayer: true,
                        onTap: () => Navigator.of(context).maybePop(),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 24),
                          child: Text(
                            'Close',
                            style: TextStyle(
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
          }

          return KeyedSubtree(
            key: _readerStageKey,
            child: AdaptiveMangaReader(
              source: VaultComicPageWidgetSource(
                src,
                pageDimensionsListenable: src.pageDimensionsListenable,
              ),
              settingsController: _vm.settingsController,
              zoomController: _zoomController,
              initialPage: s.currentPage,
              bookmarks: s.bookmarks,
              wideSpreadPages: s.wideSpreadPages,
              pageGridColumns: s.pageGridColumns,
              postureOverride: widget.postureOverride,
              keepHudVisible: _vision.isActive,
              pageContextMenuBuilder: widget.useNativeContextMenu
                  ? (ctx, pageIndex, actions, child) =>
                        buildNativeMangaPageContextMenu(
                          ctx,
                          pageIndex,
                          actions,
                          child,
                          registry: _contextMenuRegistry,
                          platformBridge: widget.platformBridge,
                        )
                  : null,
              onPageInteractionActiveChanged: (suspended) =>
                  _contextMenuRegistry.setSuspended(
                    suspended,
                    bridge: widget.platformBridge,
                  ),
              bottomRightOverlayVisible: _vision.hasAnyCapability,
              bottomRightOverlayBuilder: (_, _) => VisionActionControl(
                clear: true,
                showLasso: _vision.hasSubject,
                showLiveText: _vision.hasText,
                lassoActive: _vision.isLassoActive,
                liveTextActive: _vision.isLiveTextActive,
                onToggleLasso: () =>
                    _toggleVision(VisionOverlayMode.subjectLift),
                onToggleLiveText: () =>
                    _toggleVision(VisionOverlayMode.liveText),
              ),
              onPageChanged: (page) {
                _vision.dismiss();
                _contextMenuRegistry.setSuspended(
                  false,
                  bridge: widget.platformBridge,
                );
                _vm.onPageChanged(page);
                _probeCurrentPage();
              },
              onToggleBookmark: _vm.toggleBookmark,
              onToggleWideSpread: _vm.toggleWideSpread,
              onExportPage: _vm.exportPage,
              onPageGridColumnsChanged: _vm.setPageGridColumns,
              onClose: () => Navigator.of(context).maybePop(),
            ),
          );
        },
      ),
    );
  }
}
