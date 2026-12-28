import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/storage/atomic_file_io.dart';
import '../../../../data/services/tamalock_platform_bridge.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/app_dependencies.dart';
import '../../../core/desktop_shortcuts.dart';
import '../../../core/vault_audio_playback_controller.dart';
import '../../audio_player/views/audio_player_view.dart';
import '../../box_auth/views/create_box_sheet.dart';
import '../../box_auth/views/unlock_box_sheet.dart';
import '../../box_browser/views/box_browser_view.dart';
import '../../box_settings/views/box_settings_view.dart';
import '../../file_viewer/views/file_viewer_view.dart';
import '../../manga_reader/views/manga_reader_view.dart';
import '../../media_gallery/views/media_gallery_view.dart';
import '../../photo_viewer/views/photo_viewer_view.dart';
import '../../settings/views/settings_view.dart';
import '../../share_target/views/share_target_sheet.dart';
import '../../video_player/views/video_player_view.dart';
import '../view_models/workspace_view_model.dart';
import 'compact_boxes_sheet.dart';
import 'first_run_welcome_view.dart';
import 'vault_sidebar.dart';

/// Unified adaptive root workspace shell powered by [AdaptiveLayoutSpec],
/// [FoldPostureGeometry], and `liquid_glass_suite`:
/// - `width < 840pt`: Direct 3B bottom Liquid Glass dock (`[Box Switcher] [Settings]`)
/// - `width >= 840pt`: Collapsible floating `28pt` Liquid Glass sidebar (`236–264pt`)
/// - **Book Pose**: Floating sidebar strictly left of `hinge.left`; active box
///   browser strictly right of `hinge.right`.
/// - **Zero boxes**: First-Run Welcome screen (`FirstRunWelcomeView`).
class WorkspaceView extends StatefulWidget {
  const WorkspaceView({
    super.key,
    required this.dependencies,
    this.postureOverride,
  });

  final AppDependencies dependencies;
  final FoldPostureGeometry? postureOverride;

  @override
  State<WorkspaceView> createState() => _WorkspaceViewState();
}

class _WorkspaceViewState extends State<WorkspaceView> {
  late WorkspaceViewModel _vm;
  final ValueNotifier<int> _searchTrigger = ValueNotifier<int>(0);
  StreamSubscription<List<StagedImportFile>>? _shareTargetSub;
  final Queue<List<StagedImportFile>> _pendingShareBatches =
      Queue<List<StagedImportFile>>();
  bool _shareSheetOpen = false;
  bool _unlockSheetOpen = false;

  @override
  void initState() {
    super.initState();
    _vm = WorkspaceViewModel(
      vaultRepository: widget.dependencies.vaultRepository,
      lockVaultUseCase: widget.dependencies.lockVaultUseCase,
    );
    _shareTargetSub = widget.dependencies.shareTargetService.incomingFiles
        .listen(_handleIncomingSharedFiles);
    widget.dependencies.platformBridge?.setUnlockBoxRequestedHandler(
      _handleUnlockBoxRequested,
    );
  }

  @override
  void didUpdateWidget(covariant WorkspaceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dependencies.vaultRepository !=
            widget.dependencies.vaultRepository ||
        oldWidget.dependencies.lockVaultUseCase !=
            widget.dependencies.lockVaultUseCase) {
      _vm.dispose();
      _vm = WorkspaceViewModel(
        vaultRepository: widget.dependencies.vaultRepository,
        lockVaultUseCase: widget.dependencies.lockVaultUseCase,
      );
    }
    if (oldWidget.dependencies.shareTargetService !=
        widget.dependencies.shareTargetService) {
      _shareTargetSub?.cancel();
      _shareTargetSub = widget.dependencies.shareTargetService.incomingFiles
          .listen(_handleIncomingSharedFiles);
    }
    if (oldWidget.dependencies.platformBridge !=
        widget.dependencies.platformBridge) {
      oldWidget.dependencies.platformBridge?.setUnlockBoxRequestedHandler(null);
      widget.dependencies.platformBridge?.setUnlockBoxRequestedHandler(
        _handleUnlockBoxRequested,
      );
    }
  }

  Future<void> _handleUnlockBoxRequested(String boxId) async {
    if (!mounted) return;
    final targetId = boxId.toLowerCase();
    final box = widget.dependencies.vaultRepository.boxes
        .where((b) => b.id.toLowerCase() == targetId)
        .firstOrNull;
    if (box == null) return;
    _vm.selectBox(box.id);
    if (box.isUnlocked || _unlockSheetOpen) return;
    _unlockSheetOpen = true;
    try {
      final unlocked = await showUnlockBoxSheet(
        context: context,
        vaultRepository: widget.dependencies.vaultRepository,
        box: box,
      );
      if (unlocked != null && mounted) {
        _vm.selectBox(unlocked.id);
      }
    } finally {
      _unlockSheetOpen = false;
    }
  }

  Future<void> _handleIncomingSharedFiles(List<StagedImportFile> files) async {
    if (files.isEmpty) return;
    if (!mounted) {
      await _cleanupRemainingStagedFiles(files);
      return;
    }
    if (_shareSheetOpen) {
      _pendingShareBatches.add(files);
      return;
    }
    _shareSheetOpen = true;
    var currentBatch = files;
    try {
      while (mounted) {
        try {
          await showSaveToTamalockSheet(
            context: context,
            vaultRepository: widget.dependencies.vaultRepository,
            files: currentBatch,
            initialBoxId: _vm.state.selectedBox?.id,
          );
        } finally {
          // Ensure zero plaintext staging files survive if user cancels or an
          // import fails midway.
          await _cleanupRemainingStagedFiles(currentBatch);
        }
        if (!mounted || _pendingShareBatches.isEmpty) break;
        currentBatch = _pendingShareBatches.removeFirst();
      }
    } finally {
      _shareSheetOpen = false;
      if (!mounted && _pendingShareBatches.isNotEmpty) {
        final remaining = _pendingShareBatches.toList();
        _pendingShareBatches.clear();
        for (final batch in remaining) {
          unawaited(_cleanupRemainingStagedFiles(batch));
        }
      }
    }
  }

  static List<String> _pathSegments(String path) => path
      .replaceAll('\\', '/')
      .split('/')
      .where((s) => s.isNotEmpty)
      .toList();

  static bool _isStagingDirName(String name) =>
      name == 'import_staging' || name.startsWith('tamalock_share_');

  Future<bool> _isVerifiedStagingDir(
    Directory dir, {
    required String canonicalTemp,
    String? canonicalAndroidNoBackupStaging,
  }) async {
    if (await FileSystemEntity.isLink(dir.path) || !await dir.exists()) {
      return false;
    }
    final canonicalDir = await dir.resolveSymbolicLinks();
    final normDir = AtomicFileIo.normalizeForCompare(canonicalDir);

    if (canonicalAndroidNoBackupStaging != null) {
      final normAndroidRoot = AtomicFileIo.normalizeForCompare(
        canonicalAndroidNoBackupStaging,
      );
      if (AtomicFileIo.isPathInsideRoot(
            canonicalDir,
            canonicalAndroidNoBackupStaging,
          ) &&
          normDir != normAndroidRoot) {
        return true;
      }
    }

    final normTemp = AtomicFileIo.normalizeForCompare(canonicalTemp);
    if (!AtomicFileIo.isPathInsideRoot(canonicalDir, canonicalTemp) ||
        normDir == normTemp) {
      return false;
    }
    final parts = _pathSegments(canonicalDir);
    if (parts.isEmpty) return false;
    final leaf = parts.last;
    if (_isStagingDirName(leaf)) return true;
    // Allow per-batch child directory strictly inside `<temp>/import_staging/`.
    if (parts.length >= 2 && parts[parts.length - 2] == 'import_staging') {
      return true;
    }
    return false;
  }

  Future<void> _cleanupRemainingStagedFiles(
    List<StagedImportFile> files,
  ) async {
    final String canonicalTemp;
    try {
      canonicalTemp = await Directory.systemTemp.resolveSymbolicLinks();
    } catch (_) {
      return;
    }
    String? canonicalAndroidNoBackupStaging;
    if (Platform.isAndroid) {
      try {
        final noBackupStaging = Directory(
          '${Directory(canonicalTemp).parent.path}/no_backup/import_staging',
        );
        if (!await FileSystemEntity.isLink(noBackupStaging.path) &&
            await noBackupStaging.exists()) {
          canonicalAndroidNoBackupStaging = await noBackupStaging
              .resolveSymbolicLinks();
        }
      } catch (_) {}
    }

    final parentDirs = <String>{};
    for (final f in files) {
      if (!f.deleteStagingFileAfterImport) continue;
      final file = File(f.path);
      try {
        if (await FileSystemEntity.isLink(file.path) || !await file.exists()) {
          continue;
        }
        final parent = file.parent;
        if (!await _isVerifiedStagingDir(
          parent,
          canonicalTemp: canonicalTemp,
          canonicalAndroidNoBackupStaging: canonicalAndroidNoBackupStaging,
        )) {
          continue;
        }
        final canonicalFile = await file.resolveSymbolicLinks();
        final canonicalParent = await parent.resolveSymbolicLinks();
        if (!AtomicFileIo.isPathInsideRoot(canonicalFile, canonicalParent)) {
          continue;
        }
        await file.delete();
        parentDirs.add(parent.path);
      } catch (_) {}
    }
    for (final dirPath in parentDirs) {
      final dir = Directory(dirPath);
      try {
        if (await _isVerifiedStagingDir(
              dir,
              canonicalTemp: canonicalTemp,
              canonicalAndroidNoBackupStaging: canonicalAndroidNoBackupStaging,
            ) &&
            await dir.list().isEmpty) {
          await dir.delete();
        }
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    widget.dependencies.platformBridge?.setUnlockBoxRequestedHandler(null);
    _shareTargetSub?.cancel();
    if (_pendingShareBatches.isNotEmpty) {
      final remaining = _pendingShareBatches.toList();
      _pendingShareBatches.clear();
      for (final batch in remaining) {
        unawaited(_cleanupRemainingStagedFiles(batch));
      }
    }
    _searchTrigger.dispose();
    _vm.dispose();
    super.dispose();
  }

  Future<void> _openCreateBox() async {
    final created = await showCreateBoxSheet(
      context: context,
      vaultRepository: widget.dependencies.vaultRepository,
    );
    if (created != null && mounted) _vm.selectBox(created.id);
  }

  Future<void> _openExistingBox() async {
    try {
      await _vm.importExistingBox();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(VaultErrorFormatter.format(e))),
        );
      }
    }
  }

  void _openSettingsRoute() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SettingsView(
          preferencesRepository: widget.dependencies.preferencesRepository,
          vaultRepository: widget.dependencies.vaultRepository,
        ),
      ),
    );
  }

  Future<void> _handleDropItemsToBox(
    VaultDragPayload payload,
    BoxSummary targetBox,
    bool moveInsteadOfCopy,
  ) async {
    if (!targetBox.isUnlocked || payload.boxId == targetBox.id) return;
    final transfer = widget.dependencies.crossBoxTransferUseCase;
    try {
      if (moveInsteadOfCopy) {
        final confirmed = await showGlassAlertConfirmation(
          context: context,
          title: 'Move to "${targetBox.name}"?',
          message:
              'Items will be re-encrypted in "${targetBox.name}" and removed from the source box.',
          confirmLabel: 'Move',
        );
        if (confirmed != true || !mounted) return;
        await transfer.moveItems(
          sourceBoxId: payload.boxId,
          destinationBoxId: targetBox.id,
          itemIds: payload.itemIds,
        );
      } else {
        await transfer.copyItems(
          sourceBoxId: payload.boxId,
          destinationBoxId: targetBox.id,
          itemIds: payload.itemIds,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(VaultErrorFormatter.format(e))),
        );
      }
    }
  }

  void _openBoxSettings(BoxSummary box) {
    Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => BoxSettingsView(
          vaultRepository: widget.dependencies.vaultRepository,
          box: box,
        ),
      ),
    );
  }

  Future<void> _openItem(
    BoxSummary box,
    VaultItem item,
    List<VaultItem> siblings,
  ) async {
    final repo = widget.dependencies.vaultRepository;
    final prefs = widget.dependencies.preferencesRepository;
    final audioController = widget.dependencies.audioPlaybackController;
    switch (item.kind) {
      case VaultItemKind.photo:
      case VaultItemKind.video:
        final mediaSiblings = siblings
            .where((i) => i.isPhoto || i.isVideo)
            .toList(growable: false);
        final hasPhotos = mediaSiblings.any((i) => i.isPhoto);
        final hasVideos = mediaSiblings.any((i) => i.isVideo);
        if (hasPhotos && hasVideos) {
          final idx = mediaSiblings.indexWhere((i) => i.id == item.id);
          await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => MediaGalleryView(
                vaultRepository: repo,
                boxId: box.id,
                items: mediaSiblings,
                initialIndex: idx < 0 ? 0 : idx,
                platformBridge: widget.dependencies.platformBridge,
                onBeforeVideoPlayback: audioController.pauseForVideoPlayback,
              ),
            ),
          );
        } else if (item.isPhoto) {
          final photos = siblings.where((i) => i.isPhoto).toList();
          final idx = photos.indexWhere((p) => p.id == item.id);
          await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => PhotoViewerView(
                vaultRepository: repo,
                boxId: box.id,
                photos: photos,
                initialIndex: idx < 0 ? 0 : idx,
                platformBridge: widget.dependencies.platformBridge,
              ),
            ),
          );
        } else {
          final videos = siblings.where((i) => i.isVideo).toList();
          await Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => VideoPlayerView(
                vaultRepository: repo,
                boxId: box.id,
                item: item,
                siblingVideos: videos,
                onBeforeNativePlayback: audioController.pauseForVideoPlayback,
              ),
            ),
          );
        }
      case VaultItemKind.audio:
        final audioSiblings = siblings.where((i) => i.isAudio).toList();
        final queue = audioSiblings.isEmpty ? [item] : audioSiblings;
        final idx = queue.indexWhere((i) => i.id == item.id);
        unawaited(
          audioController.playQueue(
            boxId: box.id,
            items: queue,
            initialIndex: idx < 0 ? 0 : idx,
            autoPlay: true,
          ),
        );
        if (!mounted) return;
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => AudioPlayerView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              platformBridge: widget.dependencies.platformBridge,
              audioController: audioController,
              siblingAudioItems: queue,
              boxId: box.id,
              item: item,
            ),
          ),
        );
      case VaultItemKind.comic:
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => MangaReaderView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              boxId: box.id,
              item: item,
              platformBridge: widget.dependencies.platformBridge,
            ),
          ),
        );
      case VaultItemKind.file:
        await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => FileViewerView(
              vaultRepository: repo,
              boxId: box.id,
              item: item,
            ),
          ),
        );
      case VaultItemKind.folder:
        await repo.shareItems(boxId: box.id, itemIds: [item.id]);
    }
  }

  void _reopenActiveAudioPlayer() {
    final entry = widget.dependencies.audioPlaybackController.state.currentEntry;
    if (entry == null || !mounted) return;
    final queue = widget.dependencies.audioPlaybackController.state.queue
        .map((e) => e.item)
        .toList(growable: false);
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AudioPlayerView(
          vaultRepository: widget.dependencies.vaultRepository,
          preferencesRepository: widget.dependencies.preferencesRepository,
          platformBridge: widget.dependencies.platformBridge,
          audioController: widget.dependencies.audioPlaybackController,
          siblingAudioItems: queue,
          boxId: entry.boxId,
          item: entry.item,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelSecondary = isDark
        ? AppTheme.labelSecondary
        : const Color(0xFF6E6E73);
    final mq = MediaQuery.of(context);
    final fold = widget.postureOverride ?? FoldPostureGeometry.of(context);
    final windowSpec = AdaptiveLayoutSpec.fromSize(mq.size, fold: fold);

    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final s = _vm.state;
        final activeBox = s.selectedBox;
        final canLockActive = activeBox?.isUnlocked == true;

        return TamalockDesktopShell(
          canLockActiveBox: canLockActive,
          hasUnlockedBoxes: s.unlockedCount > 0,
          onNewBox: _openCreateBox,
          onOpenExisting: _openExistingBox,
          onLockActiveBox: () {
            if (activeBox != null) _vm.lockBox(activeBox.id);
          },
          onLockAllBoxes: _vm.lockAllBoxes,
          onOpenSettings: () {
            if (windowSpec.usesSidebar && s.boxes.isNotEmpty) {
              _vm.openEmbeddedSettings();
            } else {
              _openSettingsRoute();
            }
          },
          onToggleSidebar: _vm.toggleSidebar,
          onFocusSearch: canLockActive
              ? () => _searchTrigger.value = _searchTrigger.value + 1
              : null,
          child: Scaffold(
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            body: Stack(
              fit: StackFit.expand,
              children: [
                const StudioAdaptiveBackdrop(),
                if (s.isLoading && s.boxes.isEmpty)
                  Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: labelSecondary,
                    ),
                  )
                else if (s.boxes.isEmpty)
                  FirstRunWelcomeView(
                    onCreateBox: _openCreateBox,
                    onOpenExisting: _openExistingBox,
                    onOpenSettings: _openSettingsRoute,
                  )
                else
                  LayoutBuilder(
                    builder: (ctx, constraints) {
                      final spec = AdaptiveLayoutSpec.fromSize(
                        Size(constraints.maxWidth, constraints.maxHeight),
                      );
                      final box = s.selectedBox!;

                      if (fold.isBookHalfOpened) {
                        return _BookPoseWorkspaceLayout(
                          fold: fold,
                          state: s,
                          activeBox: box,
                          dependencies: widget.dependencies,
                          searchTrigger: _searchTrigger,
                          onToggleSidebar: _vm.toggleSidebar,
                          onOpenSettings: _vm.openEmbeddedSettings,
                          onCreateBox: _openCreateBox,
                          onOpenExisting: _openExistingBox,
                          onLockAll: _vm.lockAllBoxes,
                          onSelectBox: (b) => _vm.selectBox(b.id),
                          onOpenBoxSettings: _openBoxSettings,
                          onLockBox: (b) => _vm.lockBox(b.id),
                          onDropItemsToBox: _handleDropItemsToBox,
                          onOpenAudioPlayer: _reopenActiveAudioPlayer,
                          onOpenItem: (item, siblings) =>
                              _openItem(box, item, siblings),
                        );
                      }

                      if (spec.usesSidebar) {
                        return _SidebarWorkspaceLayout(
                          sidebarWidth: spec.sidebarWidth,
                          state: s,
                          activeBox: box,
                          dependencies: widget.dependencies,
                          searchTrigger: _searchTrigger,
                          onToggleSidebar: _vm.toggleSidebar,
                          onOpenSettings: _vm.openEmbeddedSettings,
                          onCreateBox: _openCreateBox,
                          onOpenExisting: _openExistingBox,
                          onLockAll: _vm.lockAllBoxes,
                          onSelectBox: (b) => _vm.selectBox(b.id),
                          onOpenBoxSettings: _openBoxSettings,
                          onLockBox: (b) => _vm.lockBox(b.id),
                          onDropItemsToBox: _handleDropItemsToBox,
                          onOpenAudioPlayer: _reopenActiveAudioPlayer,
                          onOpenItem: (item, siblings) =>
                              _openItem(box, item, siblings),
                        );
                      }

                      return _CompactDockWorkspaceLayout(
                        spec: spec,
                        bottomPadding: mq.padding.bottom,
                        state: s,
                        activeBox: box,
                        dependencies: widget.dependencies,
                        searchTrigger: _searchTrigger,
                        onSelectBox: (b) => _vm.selectBox(b.id),
                        onCreateBox: _openCreateBox,
                        onOpenExisting: _openExistingBox,
                        onLockAll: _vm.lockAllBoxes,
                        onOpenSettings: _openSettingsRoute,
                        onOpenBoxSettings: _openBoxSettings,
                        onLockBox: () => _vm.lockBox(box.id),
                        onSelectUnlocked: (b) => _vm.selectBox(b.id),
                        onOpenAudioPlayer: _reopenActiveAudioPlayer,
                        onOpenItem: (item, siblings) =>
                            _openItem(box, item, siblings),
                      );
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SidebarWorkspaceLayout extends StatelessWidget {
  const _SidebarWorkspaceLayout({
    required this.sidebarWidth,
    required this.state,
    required this.activeBox,
    required this.dependencies,
    required this.searchTrigger,
    required this.onToggleSidebar,
    required this.onOpenSettings,
    required this.onCreateBox,
    required this.onOpenExisting,
    required this.onLockAll,
    required this.onSelectBox,
    required this.onOpenBoxSettings,
    required this.onLockBox,
    required this.onDropItemsToBox,
    required this.onOpenAudioPlayer,
    required this.onOpenItem,
  });

  final double sidebarWidth;
  final WorkspaceState state;
  final BoxSummary activeBox;
  final AppDependencies dependencies;
  final ValueListenable<int> searchTrigger;
  final VoidCallback onToggleSidebar;
  final VoidCallback onOpenSettings;
  final VoidCallback onCreateBox;
  final VoidCallback onOpenExisting;
  final VoidCallback onLockAll;
  final ValueChanged<BoxSummary> onSelectBox;
  final ValueChanged<BoxSummary> onOpenBoxSettings;
  final ValueChanged<BoxSummary> onLockBox;
  final void Function(VaultDragPayload, BoxSummary, bool) onDropItemsToBox;
  final VoidCallback onOpenAudioPlayer;
  final void Function(VaultItem item, List<VaultItem> siblings) onOpenItem;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final topSafe = AppTheme.topChromeSafeInset(context);
    final isMac = !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);
    final sidebarVisible = !state.sidebarCollapsed;
    const inset = 12.0;
    final sidebarTop = isMac ? 8.0 : pad.top + 4.0;
    // Exact pinned coordinates matching VaultSidebar's top-left 40×40 slot
    // (left: 12 + 12 = 24, top: sidebarTop + (isMac ? 36 : 12) = topSafe + 16),
    // vertically centered with BrowserTopBar (topSafe + 14, height 44).
    final pinnedLeft = inset + 12.0;
    final pinnedTop = topSafe + 16.0;

    return ListenableBuilder(
      listenable: dependencies.audioPlaybackController,
      builder: (_, _) {
        final audioState = dependencies.audioPlaybackController.state;
        return Stack(
          fit: StackFit.expand,
          children: [
            AnimatedPadding(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              padding: EdgeInsets.only(
                left: sidebarVisible ? sidebarWidth + inset * 2 : 0,
              ),
              child: _DetailContentPane(
                state: state,
                activeBox: activeBox,
                dependencies: dependencies,
                searchTrigger: searchTrigger,
                showSidebarButton: false,
                leadingChromeClearance: state.sidebarCollapsed ? 58.0 : 0.0,
                bottomChromeClearance: audioState.hasActiveTrack ? 86.0 : 0.0,
                onShowSidebar: onToggleSidebar,
                onOpenBoxSettings: () => onOpenBoxSettings(activeBox),
                onLockBox: () => onLockBox(activeBox),
                onSelectUnlocked: onSelectBox,
                onOpenItem: onOpenItem,
              ),
            ),
            Positioned(
              left: (sidebarVisible ? sidebarWidth + inset * 2 : 0) + 16,
              right: 16,
              bottom: pad.bottom + 14,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: _WorkspaceAudioMiniPlayer(
                    controller: dependencies.audioPlaybackController,
                    state: audioState,
                    onOpen: onOpenAudioPlayer,
                  ),
                ),
              ),
            ),
            AnimatedPositioned(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              left: sidebarVisible ? inset : -(sidebarWidth + 24),
              top: sidebarTop,
              bottom: pad.bottom + inset,
              child: VaultSidebar(
                width: sidebarWidth,
                boxes: state.boxes,
                selectedBoxId: activeBox.id,
                settingsSelected:
                    state.destination == WorkspaceDestination.settings,
                unlockedCount: state.unlockedCount,
                pinnedLeadingToggle: true,
                onToggleSidebar: onToggleSidebar,
                onOpenSettings: onOpenSettings,
                onCreateBox: onCreateBox,
                onOpenExisting: onOpenExisting,
                onLockAll: onLockAll,
                onSelectBox: onSelectBox,
                onOpenBoxSettings: onOpenBoxSettings,
                onLockBox: onLockBox,
                onDropItemsToBox: onDropItemsToBox,
              ),
            ),
            // Single persistent sidebar toggle pinned above VaultSidebar so the
            // sidebar slides smoothly out from behind it without shifting a pixel.
            Positioned(
              left: pinnedLeft,
              top: pinnedTop,
              width: 40,
              height: 40,
              child: sidebarVisible
                  ? Semantics(
                      button: true,
                      label: 'Hide Sidebar',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onToggleSidebar,
                        child: Center(
                          child: GlassIcon.sidebarLeft(
                            size: 17,
                            color: labelPrimary,
                          ),
                        ),
                      ),
                    )
                  : GlassIconButton(
                      size: 40,
                      semanticLabel: 'Show Sidebar',
                      useOwnLayer: true,
                      icon: GlassIcon.sidebarLeft(
                        size: 17,
                        color: labelPrimary,
                      ),
                      onPressed: onToggleSidebar,
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _BookPoseWorkspaceLayout extends StatelessWidget {
  const _BookPoseWorkspaceLayout({
    required this.fold,
    required this.state,
    required this.activeBox,
    required this.dependencies,
    required this.searchTrigger,
    required this.onToggleSidebar,
    required this.onOpenSettings,
    required this.onCreateBox,
    required this.onOpenExisting,
    required this.onLockAll,
    required this.onSelectBox,
    required this.onOpenBoxSettings,
    required this.onLockBox,
    required this.onDropItemsToBox,
    required this.onOpenAudioPlayer,
    required this.onOpenItem,
  });

  final FoldPostureGeometry fold;
  final WorkspaceState state;
  final BoxSummary activeBox;
  final AppDependencies dependencies;
  final ValueListenable<int> searchTrigger;
  final VoidCallback onToggleSidebar;
  final VoidCallback onOpenSettings;
  final VoidCallback onCreateBox;
  final VoidCallback onOpenExisting;
  final VoidCallback onLockAll;
  final ValueChanged<BoxSummary> onSelectBox;
  final ValueChanged<BoxSummary> onOpenBoxSettings;
  final ValueChanged<BoxSummary> onLockBox;
  final void Function(VaultDragPayload, BoxSummary, bool) onDropItemsToBox;
  final VoidCallback onOpenAudioPlayer;
  final void Function(VaultItem item, List<VaultItem> siblings) onOpenItem;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return ListenableBuilder(
      listenable: dependencies.audioPlaybackController,
      builder: (_, _) {
        final audioState = dependencies.audioPlaybackController.state;
        return HingeSplitDeckLayout(
          postureOverride: fold,
          primaryPane: Padding(
            padding: EdgeInsets.fromLTRB(12, pad.top + 12, 12, pad.bottom + 12),
            child: LayoutBuilder(
              builder: (_, box) => VaultSidebar(
                width: box.maxWidth,
                boxes: state.boxes,
                selectedBoxId: activeBox.id,
                settingsSelected:
                    state.destination == WorkspaceDestination.settings,
                unlockedCount: state.unlockedCount,
                onToggleSidebar: onToggleSidebar,
                onOpenSettings: onOpenSettings,
                onCreateBox: onCreateBox,
                onOpenExisting: onOpenExisting,
                onLockAll: onLockAll,
                onSelectBox: onSelectBox,
                onOpenBoxSettings: onOpenBoxSettings,
                onLockBox: onLockBox,
                onDropItemsToBox: onDropItemsToBox,
              ),
            ),
          ),
          secondaryDeck: Stack(
            fit: StackFit.expand,
            children: [
              _DetailContentPane(
                state: state,
                activeBox: activeBox,
                dependencies: dependencies,
                searchTrigger: searchTrigger,
                showSidebarButton: false,
                onShowSidebar: null,
                bottomChromeClearance: audioState.hasActiveTrack ? 86.0 : 0.0,
                onOpenBoxSettings: () => onOpenBoxSettings(activeBox),
                onLockBox: () => onLockBox(activeBox),
                onSelectUnlocked: onSelectBox,
                onOpenItem: onOpenItem,
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: pad.bottom + 14,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: _WorkspaceAudioMiniPlayer(
                      controller: dependencies.audioPlaybackController,
                      state: audioState,
                      onOpen: onOpenAudioPlayer,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CompactDockWorkspaceLayout extends StatefulWidget {
  const _CompactDockWorkspaceLayout({
    required this.spec,
    required this.bottomPadding,
    required this.state,
    required this.activeBox,
    required this.dependencies,
    required this.searchTrigger,
    required this.onSelectBox,
    required this.onCreateBox,
    required this.onOpenExisting,
    required this.onLockAll,
    required this.onOpenSettings,
    required this.onOpenBoxSettings,
    required this.onLockBox,
    required this.onSelectUnlocked,
    required this.onOpenAudioPlayer,
    required this.onOpenItem,
  });

  final AdaptiveLayoutSpec spec;
  final double bottomPadding;
  final WorkspaceState state;
  final BoxSummary activeBox;
  final AppDependencies dependencies;
  final ValueListenable<int> searchTrigger;
  final ValueChanged<BoxSummary> onSelectBox;
  final VoidCallback onCreateBox;
  final VoidCallback onOpenExisting;
  final VoidCallback onLockAll;
  final VoidCallback onOpenSettings;
  final ValueChanged<BoxSummary> onOpenBoxSettings;
  final VoidCallback onLockBox;
  final ValueChanged<BoxSummary> onSelectUnlocked;
  final VoidCallback onOpenAudioPlayer;
  final void Function(VaultItem item, List<VaultItem> siblings) onOpenItem;

  @override
  State<_CompactDockWorkspaceLayout> createState() =>
      _CompactDockWorkspaceLayoutState();
}

class _CompactDockWorkspaceLayoutState
    extends State<_CompactDockWorkspaceLayout> {
  bool _boxesPopoverOpen = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelPrimary = isDark
        ? AppTheme.labelPrimary
        : const Color(0xFF1C1C1E);
    final labelSecondary = isDark
        ? AppTheme.labelSecondary
        : const Color(0xFF6E6E73);
    final dockH = widget.spec.bottomDockHeight;
    final dockMaxW = switch (widget.spec.sizeClass) {
      GlassSizeClass.compact => double.infinity,
      GlassSizeClass.medium => 360.0,
      GlassSizeClass.expanded => 380.0,
    };
    final effectiveDockW = math.min(widget.spec.size.width - 32.0, dockMaxW);
    final bottomOffset =
        widget.bottomPadding +
        (widget.spec.sizeClass == GlassSizeClass.expanded ? 16.0 : 10.0);

    return ListenableBuilder(
      listenable: widget.dependencies.audioPlaybackController,
      builder: (_, _) {
        final audioState = widget.dependencies.audioPlaybackController.state;
        final extraMiniClearance = audioState.hasActiveTrack ? 76.0 : 0.0;
        return BackdropGroup(
          child: Stack(
            fit: StackFit.expand,
            children: [
              _DetailContentPane(
                state: widget.state,
                activeBox: widget.activeBox,
                dependencies: widget.dependencies,
                searchTrigger: widget.searchTrigger,
                showSidebarButton: false,
                onShowSidebar: null,
                bottomChromeClearance: dockH + 24.0 + extraMiniClearance,
                onOpenBoxSettings: () =>
                    widget.onOpenBoxSettings(widget.activeBox),
                onLockBox: widget.onLockBox,
                onSelectUnlocked: widget.onSelectUnlocked,
                onOpenItem: widget.onOpenItem,
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: bottomOffset + dockH + 10,
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: dockMaxW),
                    child: _WorkspaceAudioMiniPlayer(
                      controller: widget.dependencies.audioPlaybackController,
                      state: audioState,
                      onOpen: widget.onOpenAudioPlayer,
                    ),
                  ),
                ),
              ),
              Positioned(
            left: 16,
            right: 16,
            bottom: bottomOffset,
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: dockMaxW),
                child: GlassLayer(
                  role: GlassSurfaceRole.chrome,
                  blendAmount: 0.0,
                  useBackdropGroup: true,
                  child: Row(
                    children: [
                      Expanded(
                        child: GlassPopover(
                          inPlaceMorph: true,
                          popoverWidth: effectiveDockW,
                          popoverBorderRadius: 30,
                          alignment: GlassMenuAlignment.topLeft,
                          semanticLabel: 'Switch Box',
                          onOpen: () {
                            if (mounted) {
                              setState(() => _boxesPopoverOpen = true);
                            }
                          },
                          onClose: () {
                            if (mounted) {
                              setState(() => _boxesPopoverOpen = false);
                            }
                          },
                          triggerBuilder: (_, toggle) => GlassButton.custom(
                            height: dockH,
                            shape: LiquidRoundedSuperellipse(
                              borderRadius: dockH / 2,
                            ),
                            onTap: toggle,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 18),
                              child: Row(
                                children: [
                                  widget.activeBox.isUnlocked
                                      ? GlassIcon.lockOpen(
                                          size: 16,
                                          color: labelPrimary,
                                        )
                                      : GlassIcon.lockClosed(
                                          size: 16,
                                          color: labelSecondary,
                                        ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      widget.activeBox.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: -0.2,
                                        color: labelPrimary,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    Icons.unfold_more_rounded,
                                    size: 17,
                                    color: labelSecondary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          contentBuilder: (popCtx, close) {
                            final kbInset = MediaQuery.viewInsetsOf(
                              popCtx,
                            ).bottom;
                            final lift = math.max(0.0, kbInset - bottomOffset);
                            return Material(
                              type: MaterialType.transparency,
                              child: InheritedGlassSurfaceStyle(
                                surfaceStyle: GlassSurfaceStyle.solid,
                                child: AnimatedPadding(
                                  duration: const Duration(milliseconds: 180),
                                  curve: Curves.easeOutCubic,
                                  padding: EdgeInsets.fromLTRB(
                                    18,
                                    16,
                                    18,
                                    18 + lift,
                                  ),
                                  child: CompactBoxesPopoverContent(
                                    boxes: widget.state.boxes,
                                    selectedBoxId: widget.activeBox.id,
                                    unlockedCount: widget.state.unlockedCount,
                                    onSelectBox: (b) {
                                      close();
                                      widget.onSelectBox(b);
                                    },
                                    onOpenBoxSettings: (b) {
                                      close();
                                      widget.onOpenBoxSettings(b);
                                    },
                                    onCreateBox: () {
                                      close();
                                      widget.onCreateBox();
                                    },
                                    onOpenExisting: () {
                                      close();
                                      widget.onOpenExisting();
                                    },
                                    onLockAll: () {
                                      close();
                                      widget.onLockAll();
                                    },
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      GlassMaterialize(
                        visible: !_boxesPopoverOpen,
                        duration: const Duration(milliseconds: 200),
                        exitDuration: const Duration(milliseconds: 180),
                        scaleFrom: 1.04,
                        child: IgnorePointer(
                          ignoring: _boxesPopoverOpen,
                          child: GlassIconButton(
                            size: dockH,
                            semanticLabel: 'Settings',
                            icon: GlassIcon.gear(size: 19, color: labelPrimary),
                            onPressed: widget.onOpenSettings,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
      },
    );
  }
}

class _WorkspaceAudioMiniPlayer extends StatelessWidget {
  const _WorkspaceAudioMiniPlayer({
    required this.controller,
    required this.state,
    required this.onOpen,
  });

  final VaultAudioPlaybackController controller;
  final VaultAudioPlaybackState state;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return GlassMaterialize(
      visible: state.hasActiveTrack,
      scaleFrom: 0.96,
      maintainState: false,
      child: ValueListenableBuilder<double>(
        valueListenable: controller.positionSecondsListenable,
        builder: (_, pos, _) {
          final progress = state.durationSeconds <= 0
              ? 0.0
              : (pos / state.durationSeconds).clamp(0.0, 1.0);
          final artwork = state.artworkBytes;
          return AudioMiniPlayerBar(
            title: state.title,
            artist: state.artist,
            artwork: artwork != null && artwork.isNotEmpty
                ? Image.memory(
                    artwork,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  )
                : null,
            isPlaying: state.isPlaying,
            progress: progress,
            onTap: onOpen,
            onTogglePlay: controller.togglePlay,
            onNext: state.hasNext ? controller.skipNext : null,
            onClose: controller.stopAll,
          );
        },
      ),
    );
  }
}

class _DetailContentPane extends StatelessWidget {
  const _DetailContentPane({
    required this.state,
    required this.activeBox,
    required this.dependencies,
    required this.searchTrigger,
    required this.showSidebarButton,
    required this.onShowSidebar,
    required this.onOpenBoxSettings,
    required this.onLockBox,
    required this.onSelectUnlocked,
    required this.onOpenItem,
    this.leadingChromeClearance = 0.0,
    this.bottomChromeClearance = 0.0,
  });

  final WorkspaceState state;
  final BoxSummary activeBox;
  final AppDependencies dependencies;
  final ValueListenable<int> searchTrigger;
  final bool showSidebarButton;
  final VoidCallback? onShowSidebar;
  final VoidCallback onOpenBoxSettings;
  final VoidCallback onLockBox;
  final ValueChanged<BoxSummary> onSelectUnlocked;
  final void Function(VaultItem item, List<VaultItem> siblings) onOpenItem;
  final double leadingChromeClearance;
  final double bottomChromeClearance;

  @override
  Widget build(BuildContext context) {
    if (state.destination == WorkspaceDestination.settings) {
      return SettingsView(
        preferencesRepository: dependencies.preferencesRepository,
        vaultRepository: dependencies.vaultRepository,
        embedded: true,
        onToggleSidebar: showSidebarButton ? onShowSidebar : null,
        leadingChromeClearance: leadingChromeClearance,
      );
    }

    if (!activeBox.isUnlocked) {
      return LockedBoxGateView(
        vaultRepository: dependencies.vaultRepository,
        box: activeBox,
        showSidebarButton: showSidebarButton,
        onShowSidebar: onShowSidebar,
        onUnlocked: onSelectUnlocked,
      );
    }

    return BoxBrowserView(
      vaultRepository: dependencies.vaultRepository,
      preferencesRepository: dependencies.preferencesRepository,
      batchImportUseCase: dependencies.batchImportUseCase,
      moveAndOrganizeUseCase: dependencies.moveAndOrganizeItemsUseCase,
      desktopDropService: dependencies.desktopDropService,
      externalDragExporter: dependencies.externalDragExporter,
      crossBoxTransferUseCase: dependencies.crossBoxTransferUseCase,
      searchTrigger: searchTrigger,
      boxId: activeBox.id,
      showSidebarButton: showSidebarButton,
      onShowSidebar: onShowSidebar,
      leadingChromeClearance: leadingChromeClearance,
      bottomChromeClearance: bottomChromeClearance,
      onOpenItem: onOpenItem,
      onOpenBoxSettings: onOpenBoxSettings,
      onLockBox: onLockBox,
    );
  }
}
