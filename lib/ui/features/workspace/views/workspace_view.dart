import '../../../../app/error_formatter.dart';

import 'dart:async';
import 'dart:collection';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/services/desktop_drop_service.dart';
import '../../../../data/services/import_staging_cleaner.dart';
import '../../../../core/models/vault_models.dart';
import '../../../core/app_dependencies.dart';
import '../../box_auth/views/create_box_sheet.dart';
import '../../box_auth/views/unlock_box_sheet.dart';
import '../../share_target/views/share_target_sheet.dart';
import '../view_models/workspace_view_model.dart';
import 'desktop_shortcuts.dart';
import 'first_run_welcome_view.dart';
import 'workspace_item_router.dart';
import 'workspace_layouts.dart';

/// Unified adaptive root workspace shell powered by [AdaptiveLayoutSpec],
/// [FoldPostureGeometry], and `liquid_glass_suite`:
/// - `width < 840pt`: Bottom Liquid Glass dock (`[Box Switcher] [Settings]`)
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
  StreamSubscription<DesktopFileDropEvent>? _dropSub;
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
    _bindDropService();
    widget.dependencies.platformBridge?.setUnlockBoxRequestedHandler(
      _handleUnlockBoxRequested,
    );
  }

  void _bindDropService() {
    _dropSub?.cancel();
    final dropService = widget.dependencies.desktopDropService;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      unawaited(dropService.enableIosDropTarget());
    }
    _dropSub = dropService.droppedEvents.listen(_handleIncomingDroppedFiles);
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
    if (oldWidget.dependencies.desktopDropService !=
        widget.dependencies.desktopDropService) {
      _bindDropService();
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
      final canAutoBiometric =
          box.unlockPolicy.usesBiometric &&
          widget
              .dependencies
              .vaultRepository
              .capabilities
              .biometryKind
              .isAvailable;
      if (canAutoBiometric) {
        try {
          final unlocked = await widget.dependencies.vaultRepository.unlockBox(
            boxId: box.id,
            useBiometric: true,
          );
          if (mounted) _vm.selectBox(unlocked.id);
          return;
        } catch (_) {
          // Fall through to password/biometric unlock sheet on cancel or error.
        }
      }
      if (!mounted) return;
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
      await ImportStagingCleaner.cleanupRemainingStagedFiles(files);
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
          await ImportStagingCleaner.cleanupRemainingStagedFiles(currentBatch);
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
          unawaited(ImportStagingCleaner.cleanupRemainingStagedFiles(batch));
        }
      }
    }
  }

  Future<void> _handleIncomingDroppedFiles(DesktopFileDropEvent event) async {
    if (event.files.isEmpty) return;
    if (!mounted) {
      await ImportStagingCleaner.cleanupRemainingStagedFiles(event.files);
      return;
    }
    if (widget.dependencies.desktopDropService.hasActiveBrowserDropTarget) {
      return;
    }
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
      await ImportStagingCleaner.cleanupRemainingStagedFiles(event.files);
      return;
    }
    if (widget.dependencies.vaultRepository.boxes.isEmpty) {
      await ImportStagingCleaner.cleanupRemainingStagedFiles(event.files);
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Create a box first to import files.'),
            ),
          );
      }
      return;
    }
    await _handleIncomingSharedFiles(event.files);
  }

  @override
  void dispose() {
    widget.dependencies.platformBridge?.setUnlockBoxRequestedHandler(null);
    _dropSub?.cancel();
    _shareTargetSub?.cancel();
    if (_pendingShareBatches.isNotEmpty) {
      final remaining = _pendingShareBatches.toList();
      _pendingShareBatches.clear();
      for (final batch in remaining) {
        unawaited(ImportStagingCleaner.cleanupRemainingStagedFiles(batch));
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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(VaultErrorFormatter.format(e))));
      }
    }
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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(VaultErrorFormatter.format(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final labelSecondary = GlassTheme.colorsOf(context).labelSecondary;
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
              openWorkspaceSettingsRoute(context, widget.dependencies);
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
                else if (s.errorMessage != null && s.boxes.isEmpty)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 380),
                        child: GlassEmptyState(
                          emblem: GlassIcon.solidLock(
                            size: 34,
                            color: labelSecondary,
                          ),
                          title: 'Unable to Load Vault',
                          subtitle: s.errorMessage!,
                          action: GlassButton(
                            label: 'Retry',
                            style: GlassButtonStyle.prominent,
                            height: 44,
                            shape: const LiquidRoundedSuperellipse(
                              borderRadius: 22,
                            ),
                            onTap: () => unawaited(
                              widget.dependencies.vaultRepository.initialize(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                else if (s.boxes.isEmpty)
                  FirstRunWelcomeView(
                    onCreateBox: _openCreateBox,
                    onOpenExisting: _openExistingBox,
                    onOpenSettings: () => openWorkspaceSettingsRoute(
                      context,
                      widget.dependencies,
                    ),
                  )
                else
                  LayoutBuilder(
                    builder: (ctx, constraints) {
                      final spec = AdaptiveLayoutSpec.fromSize(
                        Size(constraints.maxWidth, constraints.maxHeight),
                        fold: fold,
                      );
                      final box = s.selectedBox!;
                      final useEmbeddedSettings =
                          fold.isBookHalfOpened || spec.usesSidebar;
                      final actions = WorkspaceLayoutActions(
                        onToggleSidebar: _vm.toggleSidebar,
                        onOpenSettings: useEmbeddedSettings
                            ? _vm.openEmbeddedSettings
                            : () => openWorkspaceSettingsRoute(
                                context,
                                widget.dependencies,
                              ),
                        onCreateBox: _openCreateBox,
                        onOpenExisting: _openExistingBox,
                        onLockAll: _vm.lockAllBoxes,
                        onSelectBox: (b) => _vm.selectBox(b.id),
                        onOpenBoxSettings: (b) => openWorkspaceBoxSettingsRoute(
                          context,
                          widget.dependencies,
                          b,
                        ),
                        onLockBox: (b) => _vm.lockBox(b.id),
                        onDropItemsToBox: _handleDropItemsToBox,
                        onOpenAudioPlayer: () => reopenWorkspaceAudioPlayer(
                          context,
                          widget.dependencies,
                        ),
                        onOpenItem: (item, siblings) => openWorkspaceVaultItem(
                          context: context,
                          dependencies: widget.dependencies,
                          box: box,
                          item: item,
                          siblings: siblings,
                        ),
                      );

                      if (fold.isBookHalfOpened) {
                        return BookPoseWorkspaceLayout(
                          fold: fold,
                          state: s,
                          activeBox: box,
                          dependencies: widget.dependencies,
                          searchTrigger: _searchTrigger,
                          actions: actions,
                        );
                      }

                      if (spec.usesSidebar) {
                        return SidebarWorkspaceLayout(
                          sidebarWidth: spec.sidebarWidth,
                          state: s,
                          activeBox: box,
                          dependencies: widget.dependencies,
                          searchTrigger: _searchTrigger,
                          actions: actions,
                        );
                      }

                      return CompactDockWorkspaceLayout(
                        spec: spec,
                        bottomPadding: mq.padding.bottom,
                        state: s,
                        activeBox: box,
                        dependencies: widget.dependencies,
                        searchTrigger: _searchTrigger,
                        actions: actions,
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
