import 'dart:async';
import 'dart:collection';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/error_formatter.dart';
import '../../i18n/strings.g.dart';
import '../../core/models/vault_models.dart';
import '../../platform/desktop_drop_service.dart';
import '../../platform/import_staging_cleaner.dart';
import '../../platform/share_target_service.dart';
import '../../platform/tamalock_platform_bridge.dart';
import '../box_auth/create_box_sheet.dart';
import '../box_auth/unlock_box_sheet.dart';
import '../settings/settings_view.dart';
import '../share_target/share_target_sheet.dart';
import '../vault/box_catalog_controller.dart';
import '../vault/box_modal_lockout.dart';
import '../vault/vault_providers.dart';
import '../work/work_controller.dart';
import 'desktop_shortcuts.dart';
import 'first_run_welcome_view.dart';
import 'workspace_controller.dart';
import 'workspace_item_router.dart';
import 'workspace_layouts.dart';
import 'workspace_model.dart';

/// Unified adaptive root workspace shell powered by [AdaptiveLayoutSpec],
/// [FoldPostureGeometry], Riverpod 3, and `liquid_glass_suite`:
/// - `width < 840pt`: Bottom Liquid Glass dock (`[Box Switcher] [Settings]`)
/// - `width >= 840pt`: Collapsible floating `28pt` Liquid Glass sidebar (`236–264pt`)
/// - **Book Pose**: Floating sidebar strictly left of `hinge.left`; active box
///   browser strictly right of `hinge.right`.
/// - **Zero boxes**: First-Run Welcome screen (`FirstRunWelcomeView`).
@RoutePage()
class WorkspaceView extends ConsumerStatefulWidget {
  const WorkspaceView({super.key, this.postureOverride});

  final FoldPostureGeometry? postureOverride;

  @override
  ConsumerState<WorkspaceView> createState() => _WorkspaceViewState();
}

class _WorkspaceViewState extends ConsumerState<WorkspaceView> {
  final ValueNotifier<int> _searchTrigger = ValueNotifier<int>(0);
  StreamSubscription<List<StagedImportFile>>? _shareTargetSub;
  StreamSubscription<DesktopFileDropEvent>? _dropSub;
  TamalockPlatformBridge? _platformBridge;
  final Queue<List<StagedImportFile>> _pendingShareBatches =
      Queue<List<StagedImportFile>>();
  bool _shareSheetOpen = false;
  bool _unlockSheetOpen = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual<ShareTargetService>(
      shareTargetServiceProvider,
      (_, next) => _bindShareTarget(next),
      fireImmediately: true,
    );
    ref.listenManual<DesktopDropService>(
      desktopDropServiceProvider,
      (_, next) => _bindDropService(next),
      fireImmediately: true,
    );
    ref.listenManual<TamalockPlatformBridge>(platformBridgeProvider, (
      prev,
      next,
    ) {
      prev?.setUnlockBoxRequestedHandler(null);
      _bindBridge(next);
    }, fireImmediately: true);
  }

  void _bindShareTarget(ShareTargetService service) {
    _shareTargetSub?.cancel();
    _shareTargetSub = service.incomingFiles.listen(_handleIncomingSharedFiles);
  }

  void _bindDropService(DesktopDropService dropService) {
    _dropSub?.cancel();
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      unawaited(dropService.enableIosDropTarget());
    }
    _dropSub = dropService.droppedEvents.listen(_handleIncomingDroppedFiles);
  }

  void _bindBridge(TamalockPlatformBridge bridge) {
    _platformBridge = bridge;
    bridge.setUnlockBoxRequestedHandler(_handleUnlockBoxRequested);
  }

  Future<void> _handleUnlockBoxRequested(String boxId) async {
    if (!mounted) return;
    final targetId = boxId.toLowerCase();
    final box = ref
        .read(vaultBoxesProvider)
        .where((b) => b.id.toLowerCase() == targetId)
        .firstOrNull;
    if (box == null) return;
    ref.read(workspaceControllerProvider.notifier).selectBox(box.id);
    if (box.isUnlocked || _unlockSheetOpen) return;
    _unlockSheetOpen = true;
    try {
      final unlocked = await tryUnlockBoxInteractively(
        context: context,
        ref: ref,
        box: box,
      );
      if (unlocked != null && mounted) {
        ref.read(workspaceControllerProvider.notifier).selectBox(unlocked.id);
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
        final boxes = ref.read(vaultBoxesProvider);
        final selectedBox = resolveSelectedWorkspaceBox(
          boxes,
          ref.read(workspaceControllerProvider).selectedBoxId,
        );
        var saveEnqueued = false;
        try {
          await showSaveToTamalockSheet(
            context: context,
            files: currentBatch,
            initialBoxId: selectedBox?.id,
            onSaveEnqueued: () => saveEnqueued = true,
          );
        } finally {
          // Once enqueued, WorkController owns staging cleanup so dismissing
          // the sheet mid-save never deletes files under a running import.
          if (!saveEnqueued) {
            await ImportStagingCleaner.cleanupRemainingStagedFiles(
              currentBatch,
            );
          }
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
    if (ref.read(desktopDropServiceProvider).hasActiveBrowserDropTarget) {
      return;
    }
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
      await ImportStagingCleaner.cleanupRemainingStagedFiles(event.files);
      return;
    }
    if (ref.read(vaultBoxesProvider).isEmpty) {
      await ImportStagingCleaner.cleanupRemainingStagedFiles(event.files);
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(context.t.workspace.createBoxFirstToImport)),
          );
      }
      return;
    }
    await _handleIncomingSharedFiles(event.files);
  }

  @override
  void dispose() {
    _platformBridge?.setUnlockBoxRequestedHandler(null);
    _platformBridge = null;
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
    super.dispose();
  }

  Future<void> _openCreateBox() async {
    final created = await showCreateBoxSheet(context: context);
    if (created != null && mounted) {
      ref.read(workspaceControllerProvider.notifier).selectBox(created.id);
    }
  }

  Future<void> _openExistingBox() async {
    try {
      await ref.read(workspaceControllerProvider.notifier).importExistingBox();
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
    final work = ref.read(workControllerProvider.notifier);
    try {
      if (moveInsteadOfCopy) {
        final tr = context.t;
        final confirmed = await showBoxScopedDialog<bool>(
          context: context,
          boxIds: {payload.boxId, targetBox.id},
          show: () => showGlassAlertConfirmation(
            context: context,
            title: tr.workspace.moveToBox.title(boxName: targetBox.name),
            message: tr.workspace.moveToBox.message(boxName: targetBox.name),
            confirmLabel: tr.app.common.move,
            cancelLabel: tr.app.common.cancel,
          ),
        );
        if (confirmed != true || !mounted) return;
        await work.moveItems(
          sourceBoxId: payload.boxId,
          destinationBoxId: targetBox.id,
          itemIds: payload.itemIds,
        );
      } else {
        await work.copyItems(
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

    final boxes = ref.watch(vaultBoxesProvider);
    final isLoading = ref.watch(
      boxCatalogControllerProvider.select((s) => !s.isInitialized),
    );
    final errorMessage = ref.watch(
      boxCatalogControllerProvider.select((s) => s.errorMessage),
    );
    final s = ref.watch(workspaceControllerProvider);
    final workspaceController = ref.read(workspaceControllerProvider.notifier);
    final activeBox = s.selectedBoxFrom(boxes);
    final unlockedCount = boxes.where((b) => b.isUnlocked).length;
    final canLockActive = activeBox?.isUnlocked == true;

    return TamalockDesktopShell(
      canLockActiveBox: canLockActive,
      hasUnlockedBoxes: unlockedCount > 0,
      onNewBox: _openCreateBox,
      onOpenExisting: _openExistingBox,
      onLockActiveBox: () {
        if (activeBox != null) {
          unawaited(workspaceController.lockBox(activeBox.id));
        }
      },
      onLockAllBoxes: () => unawaited(workspaceController.lockAllBoxes()),
      onOpenSettings: () {
        if ((windowSpec.usesSidebar || fold.isBookHalfOpened) &&
            boxes.isNotEmpty) {
          workspaceController.openEmbeddedSettings();
          removeWorkspaceSettingsRouteIfPresent(context);
        } else if (s.destination == WorkspaceDestination.settings &&
            boxes.isNotEmpty) {
          return;
        } else {
          openWorkspaceSettingsRoute(context);
        }
      },
      onToggleSidebar: workspaceController.toggleSidebar,
      onFocusSearch: canLockActive
          ? () => _searchTrigger.value = _searchTrigger.value + 1
          : null,
      child: Semantics(
        explicitChildNodes: true,
        child: Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: Stack(
            fit: StackFit.expand,
            children: [
              const StudioAdaptiveBackdrop(),
              if (isLoading && boxes.isEmpty)
                Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: labelSecondary,
                  ),
                )
              else if (errorMessage != null && boxes.isEmpty)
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
                        title: context.t.workspace.loadVaultError,
                        subtitle: errorMessage,
                        action: GlassButton(
                          label: context.t.app.common.retry,
                          style: GlassButtonStyle.prominent,
                          height: 44,
                          shape: const LiquidRoundedSuperellipse(
                            borderRadius: 22,
                          ),
                          onTap: () => unawaited(
                            ref
                                .read(boxCatalogControllerProvider.notifier)
                                .initialize(),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else if (boxes.isEmpty)
                FirstRunWelcomeView(
                  onCreateBox: _openCreateBox,
                  onOpenExisting: _openExistingBox,
                  onOpenSettings: () => openWorkspaceSettingsRoute(context),
                  postureOverride: widget.postureOverride,
                )
              else
                LayoutBuilder(
                  builder: (ctx, constraints) {
                    final spec = AdaptiveLayoutSpec.fromSize(
                      Size(constraints.maxWidth, constraints.maxHeight),
                      fold: fold,
                    );
                    final box = activeBox!;
                    final useEmbeddedSettings =
                        fold.isBookHalfOpened || spec.usesSidebar;
                    final actions = WorkspaceLayoutActions(
                      onToggleSidebar: workspaceController.toggleSidebar,
                      onOpenSettings: useEmbeddedSettings
                          ? workspaceController.openEmbeddedSettings
                          : () => openWorkspaceSettingsRoute(context),
                      onCreateBox: _openCreateBox,
                      onOpenExisting: _openExistingBox,
                      onLockAll: () =>
                          unawaited(workspaceController.lockAllBoxes()),
                      onSelectBox: (b) => workspaceController.selectBox(b.id),
                      onOpenBoxSettings: (b) =>
                          openWorkspaceBoxSettingsRoute(context, b),
                      onLockBox: (b) =>
                          unawaited(workspaceController.lockBox(b.id)),
                      onDropItemsToBox: _handleDropItemsToBox,
                      onOpenAudioPlayer: () =>
                          reopenWorkspaceAudioPlayer(context, ref),
                      onOpenItem: (item, siblings) => openWorkspaceVaultItem(
                        context: context,
                        ref: ref,
                        box: box,
                        item: item,
                        siblings: siblings,
                      ),
                    );

                    if (fold.isBookHalfOpened) {
                      return BookPoseWorkspaceLayout(
                        fold: fold,
                        boxes: boxes,
                        unlockedCount: unlockedCount,
                        state: s,
                        activeBox: box,
                        searchTrigger: _searchTrigger,
                        actions: actions,
                      );
                    }

                    if (spec.usesSidebar) {
                      return SidebarWorkspaceLayout(
                        sidebarWidth: spec.sidebarWidth,
                        boxes: boxes,
                        unlockedCount: unlockedCount,
                        state: s,
                        activeBox: box,
                        searchTrigger: _searchTrigger,
                        actions: actions,
                      );
                    }

                    if (!fold.isBookHalfOpened &&
                        !spec.usesSidebar &&
                        s.destination == WorkspaceDestination.settings) {
                      return PopScope(
                        canPop: false,
                        onPopInvokedWithResult: (didPop, _) {
                          if (!didPop) {
                            workspaceController.closeEmbeddedSettings();
                          }
                        },
                        child: SettingsView(
                          embedded: false,
                          onBack: workspaceController.closeEmbeddedSettings,
                          postureOverride: widget.postureOverride,
                        ),
                      );
                    }

                    return CompactDockWorkspaceLayout(
                      spec: spec,
                      bottomPadding: mq.padding.bottom,
                      boxes: boxes,
                      unlockedCount: unlockedCount,
                      state: s,
                      activeBox: box,
                      searchTrigger: _searchTrigger,
                      actions: actions,
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
