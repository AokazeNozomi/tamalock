import 'dart:async';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../../platform/desktop_drop_service.dart';
import '../../i18n/strings.g.dart';
import '../../shared/localized_labels.dart';
import '../../shared/theme.dart';
import '../vault/box_catalog_controller.dart';
import '../vault/vault_item_action_dialogs.dart';
import '../vault/vault_providers.dart';
import '../work/work_controller.dart';
import 'box_browser_controller.dart';
import 'box_browser_model.dart';
import 'browser_drag_targets.dart';
import 'browser_grid_content.dart';
import 'browser_item_actions.dart';
import 'browser_selection_dock.dart';
import 'browser_top_bar.dart';

/// Lean Riverpod view for browsing an unlocked box's Minimalist Masonry wall,
/// nested folders, CRDT collections, batch multi-select dock, drag-and-drop
/// organization/export, and non-blocking background progress pill.
class BoxBrowserView extends ConsumerStatefulWidget {
  const BoxBrowserView({
    super.key,
    required this.boxId,
    required this.onOpenItem,
    required this.onOpenBoxSettings,
    required this.onLockBox,
    this.showSidebarButton = false,
    this.onShowSidebar,
    this.leadingChromeClearance = 0.0,
    this.bottomChromeClearance = 0.0,
    this.searchTrigger,
  });

  final String boxId;
  final void Function(VaultItem item, List<VaultItem> siblingItems) onOpenItem;
  final VoidCallback onOpenBoxSettings;
  final VoidCallback onLockBox;
  final bool showSidebarButton;
  final VoidCallback? onShowSidebar;
  final double leadingChromeClearance;
  final double bottomChromeClearance;
  final ValueListenable<int>? searchTrigger;

  @override
  ConsumerState<BoxBrowserView> createState() => _BoxBrowserViewState();
}

class _BoxBrowserViewState extends ConsumerState<BoxBrowserView> {
  final FolderDropRegionRegistry _folderDropRegions =
      FolderDropRegionRegistry();
  DesktopDropService? _registeredDropService;
  StreamSubscription<DesktopFileDropEvent>? _dropSub;
  bool _isDropTargetRegistered = false;
  bool _isRouteCurrent = true;
  int? _columnOverride;
  String? _hoveredExternalFolderId;
  String? _lastRenderedFolderId;
  int _folderTransitionSeq = 0;

  bool _isActiveBox(String targetBoxId) =>
      mounted && widget.boxId == targetBoxId;

  @override
  void initState() {
    super.initState();
    ref.listenManual<DesktopDropService>(
      desktopDropServiceProvider,
      (_, next) => _bindDropService(next),
      fireImmediately: true,
    );
    widget.searchTrigger?.addListener(_onExternalSearchTrigger);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _isRouteCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    _syncBrowserDropTargetRegistration();
  }

  void _syncBrowserDropTargetRegistration() {
    final service = _registeredDropService;
    final shouldRegister = mounted && service != null && _isRouteCurrent;
    if (shouldRegister && !_isDropTargetRegistered) {
      service.registerBrowserDropTarget();
      _isDropTargetRegistered = true;
    } else if (!shouldRegister && _isDropTargetRegistered) {
      service?.unregisterBrowserDropTarget();
      _isDropTargetRegistered = false;
      _hoveredExternalFolderId = null;
    }
  }

  void _bindDropService(DesktopDropService service) {
    unawaited(_dropSub?.cancel());
    if (_registeredDropService != service) {
      if (_isDropTargetRegistered) {
        _registeredDropService?.unregisterBrowserDropTarget();
        _isDropTargetRegistered = false;
      }
      _registeredDropService?.dragPosition.removeListener(
        _onExternalDragPositionChanged,
      );
      _registeredDropService = service;
    }
    _syncBrowserDropTargetRegistration();
    service.dragPosition.removeListener(_onExternalDragPositionChanged);
    service.dragPosition.addListener(_onExternalDragPositionChanged);
    _dropSub = service.droppedEvents.listen((event) {
      if (!mounted || !_isDropTargetRegistered || event.files.isEmpty) return;
      final targetBoxId = widget.boxId;
      final controller = ref.read(
        boxBrowserControllerProvider(targetBoxId).notifier,
      );
      final targetFolderId = event.position != null
          ? _folderDropRegions.hitTest(event.position!)
          : null;
      final importFuture = targetFolderId != null
          ? controller.importStagedFilesToFolder(
              event.files,
              parentFolderId: targetFolderId,
            )
          : controller.importStagedFiles(event.files);
      unawaited(
        importFuture.then((res) {
          if (!mounted) return;
          BrowserItemActions.showImportFeedback(
            context,
            ref,
            res,
            targetBoxId: targetBoxId,
            isActiveBox: () => _isActiveBox(targetBoxId),
          );
        }),
      );
      if (_hoveredExternalFolderId != null) {
        setState(() => _hoveredExternalFolderId = null);
      }
    });
  }

  void _onExternalDragPositionChanged() {
    if (!mounted || !_isRouteCurrent) return;
    final pos = _registeredDropService?.dragPosition.value;
    final next = pos != null ? _folderDropRegions.hitTest(pos) : null;
    if (next != _hoveredExternalFolderId) {
      setState(() => _hoveredExternalFolderId = next);
    }
  }

  void _onExternalSearchTrigger() {
    if (!mounted) return;
    ref
        .read(boxBrowserControllerProvider(widget.boxId).notifier)
        .setSearchExpanded(true);
  }

  @override
  void didUpdateWidget(covariant BoxBrowserView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId) {
      _folderDropRegions.clear();
      _hoveredExternalFolderId = null;
      _lastRenderedFolderId = null;
      _folderTransitionSeq = 0;
    }
    if (oldWidget.searchTrigger != widget.searchTrigger) {
      oldWidget.searchTrigger?.removeListener(_onExternalSearchTrigger);
      widget.searchTrigger?.addListener(_onExternalSearchTrigger);
    }
  }

  @override
  void dispose() {
    _registeredDropService?.dragPosition.removeListener(
      _onExternalDragPositionChanged,
    );
    if (_isDropTargetRegistered) {
      _registeredDropService?.unregisterBrowserDropTarget();
      _isDropTargetRegistered = false;
    }
    _registeredDropService = null;
    unawaited(_dropSub?.cancel());
    widget.searchTrigger?.removeListener(_onExternalSearchTrigger);
    _folderDropRegions.clear();
    super.dispose();
  }

  void _adjustColumnsBy(int delta, int currentColumns) {
    final next = (currentColumns + delta).clamp(2, 8);
    if (next != currentColumns) {
      setState(() => _columnOverride = next);
    }
  }

  void _handleEscapeKey(BoxBrowserState s, BoxBrowserController controller) {
    if (s.isSelectionMode) {
      controller.clearSelection();
    } else if (s.searchExpanded) {
      controller.setSearchExpanded(false);
    } else if (s.currentFolder != null) {
      controller.popFolder();
    }
  }

  void _handleOpenFocusedOrFirst(
    BoxBrowserState s,
    BoxBrowserController controller,
    List<VaultItem> items,
    List<VaultItem> media,
  ) {
    if (s.selectedIds.length != 1) return;
    final targetId = s.selectedIds.first;
    final item = items.where((i) => i.id == targetId).firstOrNull;
    if (item == null) return;
    if (item.isFolder) {
      controller.openFolder(item);
    } else {
      widget.onOpenItem(item, media);
    }
  }

  @override
  Widget build(BuildContext context) {
    final boxId = widget.boxId;
    ref.listen<String?>(
      boxBrowserControllerProvider(boxId).select((s) => s.currentFolderId),
      (prev, next) {
        if (next != _lastRenderedFolderId) {
          _lastRenderedFolderId = next;
          _folderTransitionSeq++;
          _folderDropRegions.clear();
          _hoveredExternalFolderId = null;
        }
      },
    );
    ref.listen<List<VaultItem>>(boxBrowserVisibleItemsProvider(boxId), (
      _,
      nextItems,
    ) {
      _folderDropRegions.prune({
        for (final item in nextItems)
          if (item.isFolder) item.id,
      });
    });

    final s = ref.watch(boxBrowserControllerProvider(boxId));
    final items = ref.watch(boxBrowserVisibleItemsProvider(boxId));
    final caps = ref.watch(vaultCapabilitiesProvider);
    final controller = ref.read(boxBrowserControllerProvider(boxId).notifier);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mq = MediaQuery.of(context);
    final topSafe = AppTheme.topChromeSafeInset(context);
    final topChromeH = topSafe + 68.0;
    final bottomInset = mq.padding.bottom + widget.bottomChromeClearance;
    final isApple =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.iOS);

    final activeFolderIds = {
      for (final item in items)
        if (item.isFolder) item.id,
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        final paneW = constraints.maxWidth;
        final defaultColumns = paneW >= 960
            ? 5
            : (paneW >= 680 ? 4 : (paneW >= 440 ? 3 : 2));
        final effectiveColumns = (_columnOverride ?? defaultColumns).clamp(
          2,
          8,
        );
        final spacing = effectiveColumns <= 3
            ? 8.0
            : (effectiveColumns <= 5 ? 4.0 : 2.5);
        final cornerRadius = effectiveColumns <= 3
            ? 14.0
            : (effectiveColumns <= 5 ? 10.0 : 6.0);
        final mediaItems = items
            .where((i) => !i.isFolder)
            .toList(growable: false);
        final enableManualReorder =
            s.sortMode == BrowserSortMode.manual && !s.isSelectionMode;
        final folderIds = enableManualReorder
            ? activeFolderIds
            : const <String>{};
        final mediaIds = enableManualReorder
            ? {for (final i in mediaItems) i.id}
            : const <String>{};

        bool isEditingText() =>
            s.searchExpanded ||
            FocusManager.instance.primaryFocus?.context?.widget is EditableText;

        final keyboardBindings = <ShortcutActivator, VoidCallback>{
          SingleActivator(
            LogicalKeyboardKey.keyA,
            meta: isApple,
            control: !isApple,
          ): () {
            if (!isEditingText()) controller.selectAll();
          },
          SingleActivator(
            LogicalKeyboardKey.keyV,
            meta: isApple,
            control: !isApple,
          ): () {
            if (!isEditingText() &&
                (ModalRoute.of(context)?.isCurrent ?? true)) {
              BrowserItemActions.pasteFromClipboard(
                context,
                ref,
                boxId,
                isActiveBox: () => _isActiveBox(boxId),
              );
            }
          },
          SingleActivator(
            LogicalKeyboardKey.equal,
            meta: isApple,
            control: !isApple,
          ): () =>
              _adjustColumnsBy(-1, effectiveColumns),
          SingleActivator(
            LogicalKeyboardKey.minus,
            meta: isApple,
            control: !isApple,
          ): () =>
              _adjustColumnsBy(1, effectiveColumns),
          SingleActivator(
            LogicalKeyboardKey.digit0,
            meta: isApple,
            control: !isApple,
          ): () =>
              setState(() => _columnOverride = null),
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              _handleEscapeKey(s, controller),
          const SingleActivator(LogicalKeyboardKey.enter): () {
            if (!isEditingText()) {
              _handleOpenFocusedOrFirst(s, controller, items, mediaItems);
            }
          },
          const SingleActivator(LogicalKeyboardKey.space): () {
            if (!isEditingText()) {
              _handleOpenFocusedOrFirst(s, controller, items, mediaItems);
            }
          },
          const SingleActivator(LogicalKeyboardKey.delete): () {
            if (!isEditingText()) {
              unawaited(
                BrowserItemActions.confirmDeleteSelected(context, ref, boxId),
              );
            }
          },
          const SingleActivator(LogicalKeyboardKey.backspace): () {
            if (!isEditingText()) {
              unawaited(
                BrowserItemActions.confirmDeleteSelected(context, ref, boxId),
              );
            }
          },
        };

        return CallbackShortcuts(
          bindings: keyboardBindings,
          child: Focus(
            autofocus: true,
            child: Listener(
              onPointerSignal: (event) {
                if (event is PointerScrollEvent) {
                  final modPressed = isApple
                      ? HardwareKeyboard.instance.isMetaPressed
                      : HardwareKeyboard.instance.isControlPressed;
                  if (modPressed && event.scrollDelta.dy.abs() > 4) {
                    _adjustColumnsBy(
                      event.scrollDelta.dy > 0 ? 1 : -1,
                      effectiveColumns,
                    );
                  }
                }
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  BrowserGridContent(
                    boxId: boxId,
                    state: s,
                    items: items,
                    mediaItems: mediaItems,
                    supportsPhotoLibrary: caps.supportsPhotoLibrary,
                    supportsCamera: caps.supportsCamera,
                    isApple: isApple,
                    metrics: BrowserGridLayoutMetrics(
                      folderTransitionSeq: _folderTransitionSeq,
                      topSafe: topSafe,
                      topChromeH: topChromeH,
                      bottomInset: bottomInset,
                      bottomChromeClearance: widget.bottomChromeClearance,
                      effectiveColumns: effectiveColumns,
                      spacing: spacing,
                      cornerRadius: cornerRadius,
                    ),
                    dragConfig: BrowserGridDragConfig(
                      hoveredExternalFolderId: _hoveredExternalFolderId,
                      folderDropRegions: _folderDropRegions,
                      activeFolderIds: activeFolderIds,
                      folderIds: folderIds,
                      mediaIds: mediaIds,
                      enableManualReorder: enableManualReorder,
                    ),
                    callbacks: BrowserGridCallbacks(
                      onColumnsChanged: (next) =>
                          setState(() => _columnOverride = next),
                      onOpenItem: widget.onOpenItem,
                      onShowContextMenu: (item, pos) => unawaited(
                        BrowserItemActions.showItemContextMenu(
                          context,
                          ref,
                          boxId: boxId,
                          item: item,
                          siblings: mediaItems,
                          globalPosition: pos,
                          onOpenItem: widget.onOpenItem,
                        ),
                      ),
                      onDropPayloadToFolder: (payload, targetFolderId) =>
                          unawaited(
                            BrowserItemActions.dropPayloadToFolder(
                              context,
                              ref,
                              boxId,
                              payload,
                              targetFolderId,
                            ),
                          ),
                      onExternalDragStarted: (payload, origin) => unawaited(
                        BrowserItemActions.startExternalDrag(
                          context,
                          ref,
                          payload: payload,
                          origin: origin,
                        ),
                      ),
                      onImportPhotos: () => BrowserItemActions.importPhotos(
                        context,
                        ref,
                        boxId,
                        isActiveBox: () => _isActiveBox(boxId),
                      ),
                      onImportFromCamera: () =>
                          BrowserItemActions.importFromCamera(
                            context,
                            ref,
                            boxId,
                            isActiveBox: () => _isActiveBox(boxId),
                          ),
                      onImportFiles: () => BrowserItemActions.importFiles(
                        context,
                        ref,
                        boxId,
                        isActiveBox: () => _isActiveBox(boxId),
                      ),
                      onCreateFolder: () => unawaited(
                        BrowserItemActions.promptCreateFolder(
                          context,
                          ref,
                          boxId,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: topSafe + 14,
                    left: 14,
                    right: 14,
                    child: BrowserTopBar(
                      state: s,
                      boxId: boxId,
                      showSidebarButton: widget.showSidebarButton,
                      leadingClearance: widget.leadingChromeClearance,
                      supportsPhotoLibrary: caps.supportsPhotoLibrary,
                      supportsCamera: caps.supportsCamera,
                      actions: BrowserTopBarActions(
                        onShowSidebar: widget.onShowSidebar,
                        onPopFolder: controller.popFolder,
                        onPopToFolderDepth: controller.popToFolderDepth,
                        onDropItemsToFolder: (payload, targetFolderId) =>
                            unawaited(
                              BrowserItemActions.dropPayloadToFolder(
                                context,
                                ref,
                                boxId,
                                payload,
                                targetFolderId,
                              ),
                            ),
                        onDropItemsToCollection: (payload, collectionId) {
                          if (payload.boxId == boxId) {
                            unawaited(
                              controller.assignItemsToCollection(
                                payload.itemIds,
                                collectionId,
                              ),
                            );
                          }
                        },
                        onSelectCollection: controller.selectCollection,
                        onCreateCollection: () => unawaited(
                          BrowserItemActions.promptCreateCollection(
                            context,
                            ref,
                            boxId,
                          ),
                        ),
                        onRenameCollection: (c) => unawaited(
                          BrowserItemActions.promptRenameCollection(
                            context,
                            ref,
                            boxId,
                            c,
                          ),
                        ),
                        onDeleteCollection: (c) => unawaited(
                          BrowserItemActions.confirmDeleteCollection(
                            context,
                            ref,
                            boxId,
                            c,
                          ),
                        ),
                        onSortChanged: controller.setSortMode,
                        onTypeFilterChanged: controller.setTypeFilter,
                        onSearchExpandedChanged: controller.setSearchExpanded,
                        onSearchChanged: controller.setSearchQuery,
                        onOpenBoxSettings: widget.onOpenBoxSettings,
                        onLockBox: widget.onLockBox,
                        onImportPhotos: () => BrowserItemActions.importPhotos(
                          context,
                          ref,
                          boxId,
                          isActiveBox: () => _isActiveBox(boxId),
                        ),
                        onImportFromCamera: () =>
                            BrowserItemActions.importFromCamera(
                              context,
                              ref,
                              boxId,
                              isActiveBox: () => _isActiveBox(boxId),
                            ),
                        onImportFiles: () => BrowserItemActions.importFiles(
                          context,
                          ref,
                          boxId,
                          isActiveBox: () => _isActiveBox(boxId),
                        ),
                        onPasteFromClipboard: () =>
                            BrowserItemActions.pasteFromClipboard(
                              context,
                              ref,
                              boxId,
                              isActiveBox: () => _isActiveBox(boxId),
                            ),
                        onCreateFolder: () => unawaited(
                          BrowserItemActions.promptCreateFolder(
                            context,
                            ref,
                            boxId,
                          ),
                        ),
                        onClearSelection: controller.clearSelection,
                      ),
                    ),
                  ),
                  _BrowserProgressOverlay(
                    boxId: boxId,
                    bottomOffset:
                        bottomInset + (s.isSelectionMode ? 76.0 : 16.0),
                  ),
                  if (s.isSelectionMode)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: bottomInset + 12,
                      child: Center(
                        child: BrowserSelectionDock(
                          selectedCount: s.selectedIds.length,
                          folderTree: s.folderTree,
                          collections: s.collections,
                          selectedCollectionIds: controller
                              .commonCollectionIdsForSelection(),
                          onMoveToFolder: (targetFolderId) => unawaited(
                            BrowserItemActions.moveSelectedToFolder(
                              context,
                              ref,
                              boxId,
                              targetFolderId,
                            ),
                          ),
                          onCreateFolder: () => unawaited(
                            BrowserItemActions.promptCreateFolder(
                              context,
                              ref,
                              boxId,
                            ),
                          ),
                          onToggleCollection:
                              controller.toggleCollectionForSelected,
                          onCreateCollection: () => unawaited(
                            BrowserItemActions.promptCreateCollection(
                              context,
                              ref,
                              boxId,
                            ),
                          ),
                          onExport: () => unawaited(
                            runVaultActionWithFeedback(
                              context,
                              controller.shareSelected,
                            ),
                          ),
                          onDelete: () => unawaited(
                            BrowserItemActions.confirmDeleteSelected(
                              context,
                              ref,
                              boxId,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_registeredDropService != null)
                    _ExternalDropOverlay(
                      boxId: boxId,
                      dropService: _registeredDropService!,
                      isDark: isDark,
                      isRouteCurrent: _isRouteCurrent,
                      hoveredExternalFolderId: _hoveredExternalFolderId,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BrowserProgressOverlay extends ConsumerWidget {
  const _BrowserProgressOverlay({
    required this.boxId,
    required this.bottomOffset,
  });

  final String boxId;
  final double bottomOffset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(workProgressForBoxProvider(boxId));
    return Positioned(
      left: 16,
      right: 16,
      bottom: bottomOffset,
      child: Center(
        child: GlassFloatingProgressPill(
          visible: active != null,
          label: active?.localizedLabel(context.t) ?? '',
          progress: active?.fraction ?? 0.0,
          onCancel: active != null
              ? () => ref
                    .read(workControllerProvider.notifier)
                    .cancelForBox(boxId)
              : null,
        ),
      ),
    );
  }
}

class _ExternalDropOverlay extends ConsumerWidget {
  const _ExternalDropOverlay({
    required this.boxId,
    required this.dropService,
    required this.isDark,
    required this.isRouteCurrent,
    required this.hoveredExternalFolderId,
  });

  final String boxId;
  final DesktopDropService dropService;
  final bool isDark;
  final bool isRouteCurrent;
  final String? hoveredExternalFolderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final boxName =
        ref.watch(boxSummaryProvider(boxId))?.name ??
        context.t.app.common.boxFallback;
    return ValueListenableBuilder<bool>(
      valueListenable: dropService.isDragging,
      builder: (ctx, dragging, _) {
        if (!dragging || !isRouteCurrent || hoveredExternalFolderId != null) {
          return const SizedBox.shrink();
        }
        return Positioned.fill(
          child: IgnorePointer(
            child: ColoredBox(
              color: isDark ? const Color(0x80050609) : const Color(0x80EEF0F5),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: GlassDropZone(
                      isDragHovering: true,
                      icon: GlassIcon.photoLibrary(
                        size: 26,
                        color: AppTheme.accentBlue,
                      ),
                      title: context.t.boxBrowser.dropZone.title(
                        boxName: boxName,
                      ),
                      subtitle: context.t.boxBrowser.dropZone.subtitle,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
