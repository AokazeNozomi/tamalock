import '../../../../app/error_formatter.dart';

import 'dart:async';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/crypto/pq_crypto.dart';
import '../../../../data/repositories/preferences_repository.dart';
import '../../../../domain/repositories/vault_repository.dart';
import '../../../../data/services/desktop_drop_service.dart';
import '../../../../data/services/vault_external_drag_exporter.dart';
import '../../../../core/models/vault_models.dart';
import '../../../../domain/use_cases/batch_import_use_case.dart';
import '../../../../domain/use_cases/cross_box_transfer_use_case.dart';
import '../../../../domain/use_cases/move_and_organize_items_use_case.dart';
import '../../../../theme/app_theme.dart';
import '../../../core/vault_item_action_dialogs.dart';
import '../../../core/vault_lockout_guard.dart';
import '../view_models/box_browser_view_model.dart';
import 'browser_drag_targets.dart';
import 'browser_item_cards.dart';
import 'browser_selection_dock.dart';
import 'browser_top_bar.dart';

/// Lean MVVM view for browsing an unlocked box's Minimalist Masonry wall,
/// nested folders, CRDT collections, batch multi-select dock, drag-and-drop
/// organization/export, and non-blocking background progress pill.
class BoxBrowserView extends StatefulWidget {
  const BoxBrowserView({
    super.key,
    required this.vaultRepository,
    required this.preferencesRepository,
    required this.batchImportUseCase,
    required this.moveAndOrganizeUseCase,
    required this.boxId,
    required this.onOpenItem,
    required this.onOpenBoxSettings,
    required this.onLockBox,
    this.showSidebarButton = false,
    this.onShowSidebar,
    this.leadingChromeClearance = 0.0,
    this.bottomChromeClearance = 0.0,
    this.desktopDropService,
    this.externalDragExporter,
    this.crossBoxTransferUseCase,
    this.searchTrigger,
  });

  final VaultRepository vaultRepository;
  final PreferencesRepository preferencesRepository;
  final BatchImportUseCase batchImportUseCase;
  final MoveAndOrganizeItemsUseCase moveAndOrganizeUseCase;
  final String boxId;
  final void Function(VaultItem item, List<VaultItem> siblingItems) onOpenItem;
  final VoidCallback onOpenBoxSettings;
  final VoidCallback onLockBox;
  final bool showSidebarButton;
  final VoidCallback? onShowSidebar;
  final double leadingChromeClearance;
  final double bottomChromeClearance;
  final DesktopDropService? desktopDropService;
  final VaultExternalDragExporter? externalDragExporter;
  final CrossBoxTransferUseCase? crossBoxTransferUseCase;
  final ValueListenable<int>? searchTrigger;

  @override
  State<BoxBrowserView> createState() => _BoxBrowserViewState();
}

class _BoxBrowserViewState extends State<BoxBrowserView> {
  late BoxBrowserViewModel _vm;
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

  @override
  void initState() {
    super.initState();
    _vm = _createViewModel();
    _bindDropService();
    widget.searchTrigger?.addListener(_onExternalSearchTrigger);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _isRouteCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    _syncBrowserDropTargetRegistration();
  }

  void _syncBrowserDropTargetRegistration() {
    final shouldRegister =
        mounted && widget.desktopDropService != null && _isRouteCurrent;
    if (_registeredDropService != widget.desktopDropService) {
      if (_isDropTargetRegistered) {
        _registeredDropService?.unregisterBrowserDropTarget();
        _isDropTargetRegistered = false;
      }
      _registeredDropService?.dragPosition.removeListener(
        _onExternalDragPositionChanged,
      );
      _registeredDropService = widget.desktopDropService;
    }
    if (shouldRegister && !_isDropTargetRegistered) {
      _registeredDropService?.registerBrowserDropTarget();
      _isDropTargetRegistered = true;
    } else if (!shouldRegister && _isDropTargetRegistered) {
      _registeredDropService?.unregisterBrowserDropTarget();
      _isDropTargetRegistered = false;
      _hoveredExternalFolderId = null;
    }
  }

  void _bindDropService() {
    _dropSub?.cancel();
    _syncBrowserDropTargetRegistration();
    widget.desktopDropService?.dragPosition.removeListener(
      _onExternalDragPositionChanged,
    );
    widget.desktopDropService?.dragPosition.addListener(
      _onExternalDragPositionChanged,
    );
    _dropSub = widget.desktopDropService?.droppedEvents.listen((event) {
      if (!mounted || !_isDropTargetRegistered || event.files.isEmpty) return;
      final targetBoxId = widget.boxId;
      final targetFolderId = event.position != null
          ? _folderDropRegions.hitTest(event.position!)
          : null;
      if (targetFolderId != null) {
        unawaited(
          _vm
              .importStagedFilesToFolder(
                event.files,
                parentFolderId: targetFolderId,
              )
              .then(
                (res) => _showImportFeedback(res, targetBoxId: targetBoxId),
              ),
        );
      } else {
        unawaited(
          _vm
              .importStagedFiles(event.files)
              .then(
                (res) => _showImportFeedback(res, targetBoxId: targetBoxId),
              ),
        );
      }
      if (_hoveredExternalFolderId != null) {
        setState(() => _hoveredExternalFolderId = null);
      }
    });
  }

  void _onExternalDragPositionChanged() {
    if (!mounted || !_isRouteCurrent) return;
    final pos = widget.desktopDropService?.dragPosition.value;
    final next = pos != null ? _folderDropRegions.hitTest(pos) : null;
    if (next != _hoveredExternalFolderId) {
      setState(() => _hoveredExternalFolderId = next);
    }
  }

  void _onExternalSearchTrigger() {
    if (mounted) _vm.setSearchExpanded(true);
  }

  BoxBrowserViewModel _createViewModel() => BoxBrowserViewModel(
    vaultRepository: widget.vaultRepository,
    preferencesRepository: widget.preferencesRepository,
    batchImportUseCase: widget.batchImportUseCase,
    moveAndOrganizeUseCase: widget.moveAndOrganizeUseCase,
    boxId: widget.boxId,
  );

  @override
  void didUpdateWidget(covariant BoxBrowserView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boxId != widget.boxId) {
      _folderDropRegions.clear();
      _hoveredExternalFolderId = null;
      _lastRenderedFolderId = null;
      _folderTransitionSeq = 0;
      _vm.dispose();
      _vm = _createViewModel();
    }
    if (oldWidget.desktopDropService != widget.desktopDropService) {
      _bindDropService();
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
    _dropSub?.cancel();
    widget.searchTrigger?.removeListener(_onExternalSearchTrigger);
    _folderDropRegions.clear();
    _vm.dispose();
    super.dispose();
  }

  void _showImportFeedback(ImportResult? res, {required String targetBoxId}) {
    if (!mounted ||
        res == null ||
        res.duplicateCount <= 0 ||
        widget.boxId != targetBoxId ||
        widget.vaultRepository.findBox(targetBoxId)?.isUnlocked != true) {
      return;
    }
    final message = res.importedItems.isEmpty
        ? (res.duplicateCount == 1
              ? 'Already in this box.'
              : '${res.duplicateCount} duplicates skipped.')
        : 'Imported ${res.importedItems.length} · ${res.duplicateCount} ${res.duplicateCount == 1 ? 'duplicate' : 'duplicates'} skipped.';
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _handleImportPhotos() {
    final targetBoxId = widget.boxId;
    unawaited(
      _vm.importPhotos().then(
        (res) => _showImportFeedback(res, targetBoxId: targetBoxId),
      ),
    );
  }

  void _handleImportFromCamera() {
    final targetBoxId = widget.boxId;
    unawaited(
      _vm.importFromCamera().then(
        (res) => _showImportFeedback(res, targetBoxId: targetBoxId),
      ),
    );
  }

  void _handleImportFiles() {
    final targetBoxId = widget.boxId;
    unawaited(
      _vm.importFiles().then(
        (res) => _showImportFeedback(res, targetBoxId: targetBoxId),
      ),
    );
  }

  void _handlePasteFromClipboard() {
    final targetBoxId = widget.boxId;
    unawaited(
      _vm.pasteFromClipboard().then((res) {
        if (!mounted ||
            widget.boxId != targetBoxId ||
            widget.vaultRepository.findBox(targetBoxId)?.isUnlocked != true) {
          return;
        }
        if (res == null) {
          ScaffoldMessenger.maybeOf(context)
            ?..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(content: Text('No image or file on clipboard.')),
            );
          return;
        }
        _showImportFeedback(res, targetBoxId: targetBoxId);
      }),
    );
  }

  Future<void> _showItemInfoPopover(VaultItem item) => showVaultItemInfoDialog(
    context: context,
    vaultRepository: widget.vaultRepository,
    boxId: widget.boxId,
    item: item,
  );

  Future<void> _promptRenameItem(VaultItem item) async {
    final nextName = await showVaultRenameDialog(
      context: context,
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      title: 'Rename',
      currentName: item.name,
    );
    if (nextName != null && nextName.trim().isNotEmpty) {
      await _vm.renameItem(item.id, nextName);
    }
  }

  Future<void> _promptRenameCollection(VaultCollection collection) async {
    final nextName = await showVaultRenameDialog(
      context: context,
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      title: 'Rename Collection',
      currentName: collection.name,
    );
    if (nextName != null && nextName.trim().isNotEmpty) {
      await _vm.renameCollection(collection.id, nextName);
    }
  }

  Future<void> _confirmDeleteCollection(VaultCollection collection) async {
    final ok = await showVaultDeleteDialog(
      context: context,
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      title: 'Delete "${collection.name}"?',
      message: 'Items remain in the box.',
    );
    if (ok) {
      await _vm.deleteCollection(collection.id);
    }
  }

  Future<void> _showItemContextMenu(
    VaultItem item,
    List<VaultItem> siblings,
    Offset globalPosition,
  ) async {
    final isSelected = _vm.state.selectedIds.contains(item.id);
    await showGlassConfirmationDialog(
      context: context,
      morphFromRect: Rect.fromCenter(
        center: globalPosition,
        width: 4,
        height: 4,
      ),
      actions: [
        GlassConfirmationDialogAction(
          label: 'Open',
          icon: item.isFolder
              ? GlassIcon.folder(size: 16)
              : GlassIcon.photoLibrary(size: 16),
          onPressed: () {
            if (item.isFolder) {
              _vm.openFolder(item);
            } else {
              widget.onOpenItem(item, siblings);
            }
          },
        ),
        GlassConfirmationDialogAction(
          label: isSelected ? 'Deselect' : 'Select',
          icon: GlassIcon.checkmark(size: 15),
          onPressed: () => _vm.toggleSelection(item.id),
        ),
        GlassConfirmationDialogAction(
          label: 'Rename…',
          icon: const Icon(kVaultRenameIcon, size: 15),
          onPressed: () => _promptRenameItem(item),
        ),
        GlassConfirmationDialogAction(
          label: 'Info',
          icon: GlassIcon.document(size: 15),
          onPressed: () => _showItemInfoPopover(item),
        ),
        if (_vm.state.sortMode == BrowserSortMode.manual)
          GlassConfirmationDialogAction(
            label: 'Move to Front',
            icon: GlassIcon.filterSort(size: 15),
            onPressed: () => _vm.moveItemToFront(item.id),
          ),
        if (!item.isFolder)
          GlassConfirmationDialogAction(
            label: 'Export…',
            icon: GlassIcon.share(size: 16),
            onPressed: () => _vm.exportItem(item.id),
          ),
        GlassConfirmationDialogAction(
          label: 'Delete',
          icon: GlassIcon.trash(size: 16, color: AppTheme.destructive),
          isDestructive: true,
          onPressed: () async {
            final ok = await showVaultDeleteDialog(
              context: context,
              vaultRepository: widget.vaultRepository,
              boxId: widget.boxId,
              title: 'Delete "${item.name}"?',
              message: item.isFolder
                  ? 'This folder and all nested contents will be permanently removed.'
                  : 'This item will be permanently removed from the box.',
            );
            if (ok) await _vm.deleteItem(item.id);
          },
        ),
      ],
    );
  }

  Future<void> _promptCreateFolder() async {
    final name = await showBoxTextPromptDialog(
      context: context,
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      title: 'New Folder',
      placeholder: 'Folder Name',
      confirmLabel: 'Create',
    );
    if (name != null && name.trim().isNotEmpty) {
      await _vm.createFolder(name);
    }
  }

  Future<void> _promptCreateCollection() async {
    final name = await showBoxTextPromptDialog(
      context: context,
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      title: 'New Collection',
      placeholder: 'Collection Name',
      confirmLabel: 'Create',
    );
    if (name != null && name.trim().isNotEmpty) {
      await _vm.createCollection(name);
    }
  }

  Future<void> _handleMoveToFolder(String? targetFolderId) async {
    final err = await _vm.moveSelectedToFolder(targetFolderId);
    if (err != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  Future<void> _handleDropPayloadToFolder(
    VaultDragPayload payload,
    String? targetFolderId,
  ) async {
    if (payload.boxId == widget.boxId) {
      final err = await _vm.moveItemsToFolder(payload.itemIds, targetFolderId);
      if (err != null && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(err)));
      }
      return;
    }
    final transfer = widget.crossBoxTransferUseCase;
    if (transfer == null) return;
    try {
      await transfer.copyItems(
        sourceBoxId: payload.boxId,
        destinationBoxId: widget.boxId,
        itemIds: payload.itemIds,
        destinationFolderId: targetFolderId,
      );
      if (mounted) await _vm.load(showSpinner: false);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(VaultErrorFormatter.format(e))));
      }
    }
  }

  Future<void> _handleExternalDragStart(
    VaultDragPayload payload,
    Offset origin,
  ) async {
    final exporter = widget.externalDragExporter;
    final dropService = widget.desktopDropService;
    if (exporter == null || dropService == null) return;
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.macOS &&
            defaultTargetPlatform != TargetPlatform.windows &&
            defaultTargetPlatform != TargetPlatform.linux &&
            defaultTargetPlatform != TargetPlatform.android)) {
      return;
    }

    final dragId = exporter.registerSession(
      boxId: payload.boxId,
      itemIds: payload.itemIds,
    );
    final itemsMeta = <Map<String, dynamic>>[];
    final allVisible = _vm.visibleItems;
    for (final id in payload.itemIds) {
      final item = allVisible.where((i) => i.id == id).firstOrNull;
      if (item == null) continue;
      if (defaultTargetPlatform == TargetPlatform.android && item.isFolder) {
        continue;
      }
      itemsMeta.add({
        'id': item.id,
        'name': item.name,
        'kind': item.kind.wireValue,
        'sizeBytes': item.sizeBytes,
        'mimeType': item.mimeType,
      });
    }
    if (itemsMeta.isEmpty) {
      exporter.cancelSession(dragId);
      return;
    }
    Uint8List? previewPng;
    try {
      previewPng = await _vm.loadThumbnail(payload.itemIds.first);
      if (!mounted ||
          widget.vaultRepository.findBox(payload.boxId)?.isUnlocked != true) {
        exporter.cancelSession(dragId);
        return;
      }
      final started = await dropService.startExternalDrag(
        dragId: dragId,
        boxId: payload.boxId,
        items: itemsMeta,
        origin: origin,
        previewPng: previewPng,
      );
      if (!started) {
        exporter.cancelSession(dragId);
      }
    } catch (_) {
      exporter.cancelSession(dragId);
    } finally {
      if (previewPng != null) {
        PqCrypto.zeroize(previewPng);
      }
    }
  }

  Future<void> _confirmDeleteSelected() async {
    final count = _vm.state.selectedIds.length;
    if (count == 0) return;
    final ok = await showVaultDeleteDialog(
      context: context,
      vaultRepository: widget.vaultRepository,
      boxId: widget.boxId,
      title: 'Delete $count ${count == 1 ? 'Item' : 'Items'}?',
      message: 'Selected items and nested folder contents will be permanently removed.',
    );
    if (ok) await _vm.deleteSelected();
  }

  void _adjustColumnsBy(int delta, int currentColumns) {
    final next = (currentColumns + delta).clamp(2, 8);
    if (next != currentColumns) {
      setState(() => _columnOverride = next);
    }
  }

  void _handleEscapeKey() {
    final s = _vm.state;
    if (s.isSelectionMode) {
      _vm.clearSelection();
    } else if (s.searchExpanded) {
      _vm.setSearchExpanded(false);
    } else if (s.currentFolder != null) {
      _vm.popFolder();
    }
  }

  void _handleOpenFocusedOrFirst(List<VaultItem> items, List<VaultItem> media) {
    final s = _vm.state;
    if (s.selectedIds.length != 1) return;
    final targetId = s.selectedIds.first;
    final item = items.where((i) => i.id == targetId).firstOrNull;
    if (item == null) return;
    if (item.isFolder) {
      _vm.openFolder(item);
    } else {
      widget.onOpenItem(item, media);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = GlassTheme.colorsOf(context);
    final mq = MediaQuery.of(context);
    final topSafe = AppTheme.topChromeSafeInset(context);
    final topChromeH = topSafe + 68.0;
    final bottomInset = mq.padding.bottom + widget.bottomChromeClearance;
    final isApple =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.iOS);

    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final s = _vm.state;
        if (s.currentFolderId != _lastRenderedFolderId) {
          _lastRenderedFolderId = s.currentFolderId;
          _folderTransitionSeq++;
          _folderDropRegions.clear();
          _hoveredExternalFolderId = null;
        }
        final items = _vm.visibleItems;
        final activeFolderIds = {
          for (final item in items)
            if (item.isFolder) item.id,
        };
        _folderDropRegions.prune(activeFolderIds);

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
                FocusManager.instance.primaryFocus?.context?.widget
                    is EditableText;

            final keyboardBindings = <ShortcutActivator, VoidCallback>{
              SingleActivator(
                LogicalKeyboardKey.keyA,
                meta: isApple,
                control: !isApple,
              ): () {
                if (!isEditingText()) _vm.selectAll();
              },
              SingleActivator(
                LogicalKeyboardKey.keyV,
                meta: isApple,
                control: !isApple,
              ): () {
                if (!isEditingText() &&
                    (ModalRoute.of(context)?.isCurrent ?? true)) {
                  _handlePasteFromClipboard();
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
              const SingleActivator(LogicalKeyboardKey.escape):
                  _handleEscapeKey,
              const SingleActivator(LogicalKeyboardKey.enter): () {
                if (!isEditingText()) {
                  _handleOpenFocusedOrFirst(items, mediaItems);
                }
              },
              const SingleActivator(LogicalKeyboardKey.space): () {
                if (!isEditingText()) {
                  _handleOpenFocusedOrFirst(items, mediaItems);
                }
              },
              const SingleActivator(LogicalKeyboardKey.delete): () {
                if (!isEditingText()) _confirmDeleteSelected();
              },
              const SingleActivator(LogicalKeyboardKey.backspace): () {
                if (!isEditingText()) _confirmDeleteSelected();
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
                      Builder(
                        builder: (ctx) {
                          final folderKey = ValueKey<String>(
                            '${widget.boxId}:${s.currentFolderId ?? '__root__'}:$_folderTransitionSeq',
                          );
                          final reduceMotion = GlassTheme.reduceMotionOf(ctx);
                          final Widget folderContent;
                          if (s.isLoading && items.isEmpty) {
                            folderContent = FoldSafeCenter(
                              topClearance: topChromeH,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colors.labelSecondary,
                              ),
                            );
                          } else if (s.errorMessage != null && items.isEmpty) {
                            folderContent = FoldSafeCenter(
                              topClearance: topChromeH,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 28,
                                ),
                                child: GlassEmptyState(
                                  emblem: GlassIcon.folder(
                                    size: 32,
                                    color: colors.labelSecondary,
                                  ),
                                  title: 'Unable to Load Items',
                                  subtitle: s.errorMessage!,
                                  action: GlassButton(
                                    label: 'Retry',
                                    style: GlassButtonStyle.prominent,
                                    height: 44,
                                    shape: const LiquidRoundedSuperellipse(
                                      borderRadius: 22,
                                    ),
                                    onTap: () => unawaited(_vm.load()),
                                  ),
                                ),
                              ),
                            );
                          } else if (items.isEmpty) {
                            folderContent = FoldSafeCenter(
                              topClearance: topChromeH,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 28,
                                ),
                                child: _EmptyBoxContent(
                                  isFolder: s.currentFolder != null,
                                  supportsPhotoLibrary: widget
                                      .vaultRepository
                                      .capabilities
                                      .supportsPhotoLibrary,
                                  supportsCamera: widget
                                      .vaultRepository
                                      .capabilities
                                      .supportsCamera,
                                  onImportPhotos: _handleImportPhotos,
                                  onImportFromCamera: _handleImportFromCamera,
                                  onImportFiles: _handleImportFiles,
                                  onCreateFolder: _promptCreateFolder,
                                ),
                              ),
                            );
                          } else {
                            folderContent = BackdropGroup(
                              child: GlassScrollEdgeEffect(
                                fadeTop: true,
                                fadeBottom: widget.bottomChromeClearance > 0,
                                topFadeHeight: topSafe + 72,
                                child: MinimalistMasonryGrid(
                                  key: PageStorageKey<String>(
                                    'vault-grid-${widget.boxId}-${s.currentFolderId ?? '__root__'}',
                                  ),
                                  columns: effectiveColumns,
                                  onColumnsChanged: (next) =>
                                      setState(() => _columnOverride = next),
                                  spacing: spacing,
                                  padding: EdgeInsets.fromLTRB(
                                    14,
                                    topChromeH,
                                    14,
                                    bottomInset +
                                        (s.isSelectionMode ? 96 : 120),
                                  ),
                                  itemCount: items.length,
                                  itemAspectRatio: (index) =>
                                      BrowserMasonryTile.aspectRatioFor(
                                        items[index],
                                      ),
                                  itemBuilder: (ctx, index) {
                                    final item = items[index];
                                    final isSelected = s.selectedIds.contains(
                                      item.id,
                                    );
                                    final folderCount = item.isFolder
                                        ? _recursiveFolderItemCount(
                                            s.folderTree,
                                            item.id,
                                          )
                                        : 0;
                                    final previewIds = item.isFolder
                                        ? _recursiveFolderPreviewIds(
                                            s.folderTree,
                                            item.id,
                                          )
                                        : const <String>[];
                                    final pathParts = _vm.searchFolderPathFor(
                                      item.id,
                                    );
                                    final dragIds =
                                        isSelected && s.selectedIds.isNotEmpty
                                        ? s.selectedIds.toList(growable: false)
                                        : <String>[item.id];
                                    final includesFolders = dragIds.any(
                                      activeFolderIds.contains,
                                    );
                                    final payload = VaultDragPayload(
                                      boxId: widget.boxId,
                                      itemIds: dragIds,
                                      includesFolders: includesFolders,
                                    );

                                    final isDesktopPlatform =
                                        !kIsWeb &&
                                        (defaultTargetPlatform ==
                                                TargetPlatform.macOS ||
                                            defaultTargetPlatform ==
                                                TargetPlatform.windows ||
                                            defaultTargetPlatform ==
                                                TargetPlatform.linux);
                                    final tile = BrowserMasonryTile(
                                      boxId: widget.boxId,
                                      item: item,
                                      selected: isSelected,
                                      selectionMode: s.isSelectionMode,
                                      cornerRadius: cornerRadius,
                                      folderItemCount: folderCount,
                                      folderPreviewItemIds: previewIds,
                                      searchFolderPath: pathParts.isNotEmpty
                                          ? pathParts.join(' › ')
                                          : null,
                                      loadThumbnail: _vm.loadThumbnail,
                                      onToggleSelect: () =>
                                          _vm.toggleSelection(item.id),
                                      onTap: () {
                                        final cmdOrCtrl = isApple
                                            ? HardwareKeyboard
                                                  .instance
                                                  .isMetaPressed
                                            : HardwareKeyboard
                                                  .instance
                                                  .isControlPressed;
                                        final shift = HardwareKeyboard
                                            .instance
                                            .isShiftPressed;
                                        if (shift) {
                                          _vm.selectRangeTo(item.id);
                                        } else if (cmdOrCtrl ||
                                            s.isSelectionMode) {
                                          _vm.toggleSelection(item.id);
                                        } else if (item.isFolder) {
                                          _vm.openFolder(item);
                                        } else {
                                          widget.onOpenItem(item, mediaItems);
                                        }
                                      },
                                      onLongPress: isDesktopPlatform
                                          ? () => _vm.toggleSelection(item.id)
                                          : null,
                                      onSecondaryTapDown: (d) =>
                                          _showItemContextMenu(
                                            item,
                                            mediaItems,
                                            d.globalPosition,
                                          ),
                                    );

                                    return BrowserDraggableTile(
                                      boxId: widget.boxId,
                                      item: item,
                                      payload: payload,
                                      borderRadius: cornerRadius,
                                      enableManualReorder: enableManualReorder,
                                      sameKindIds: item.isFolder
                                          ? folderIds
                                          : mediaIds,
                                      externalHovered:
                                          _hoveredExternalFolderId == item.id,
                                      folderRegionKey: item.isFolder
                                          ? _folderDropRegions.keyFor(item.id)
                                          : null,
                                      onMoveIntoFolder:
                                          _handleDropPayloadToFolder,
                                      onSpringLoadFolder: _vm.openFolder,
                                      onReorderItem: (draggedId, targetId) =>
                                          _vm.reorderItem(
                                            draggedId: draggedId,
                                            targetId: targetId,
                                          ),
                                      onExternalDragStarted:
                                          _handleExternalDragStart,
                                      onStationaryLongPress: !isDesktopPlatform
                                          ? () => _vm.toggleSelection(item.id)
                                          : null,
                                      child: tile,
                                    );
                                  },
                                ),
                              ),
                            );
                          }

                          return ClipRect(
                            child: AnimatedSwitcher(
                              duration: reduceMotion
                                  ? Duration.zero
                                  : const Duration(milliseconds: 280),
                              layoutBuilder: (currentChild, previousChildren) =>
                                  Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      ...previousChildren,
                                      ?currentChild,
                                    ],
                                  ),
                              transitionBuilder: (child, animation) {
                                final dir = s.folderTransitionDirection;
                                if (dir == 0 || reduceMotion) return child;
                                final isIncoming = child.key == folderKey;
                                final beginOffset = isIncoming
                                    ? Offset(dir.toDouble(), 0.0)
                                    : Offset(-dir.toDouble(), 0.0);
                                return SlideTransition(
                                  position:
                                      Tween<Offset>(
                                        begin: beginOffset,
                                        end: Offset.zero,
                                      ).animate(
                                        CurvedAnimation(
                                          parent: animation,
                                          curve: Curves.easeOutCubic,
                                          reverseCurve: Curves.easeInCubic,
                                        ),
                                      ),
                                  child: child,
                                );
                              },
                              child: KeyedSubtree(
                                key: folderKey,
                                child: folderContent,
                              ),
                            ),
                          );
                        },
                      ),
                      Positioned(
                        top: topSafe + 14,
                        left: 14,
                        right: 14,
                        child: BrowserTopBar(
                          state: s,
                          boxId: widget.boxId,
                          showSidebarButton: widget.showSidebarButton,
                          leadingClearance: widget.leadingChromeClearance,
                          supportsPhotoLibrary: widget
                              .vaultRepository
                              .capabilities
                              .supportsPhotoLibrary,
                          supportsCamera: widget
                              .vaultRepository
                              .capabilities
                              .supportsCamera,
                          onShowSidebar: widget.onShowSidebar,
                          onPopFolder: _vm.popFolder,
                          onPopToFolderDepth: _vm.popToFolderDepth,
                          onDropItemsToFolder: _handleDropPayloadToFolder,
                          onDropItemsToCollection: (payload, collectionId) {
                            if (payload.boxId == widget.boxId) {
                              _vm.assignItemsToCollection(
                                payload.itemIds,
                                collectionId,
                              );
                            }
                          },
                          onSelectCollection: _vm.selectCollection,
                          onCreateCollection: _promptCreateCollection,
                          onRenameCollection: _promptRenameCollection,
                          onDeleteCollection: _confirmDeleteCollection,
                          onSortChanged: _vm.setSortMode,
                          onTypeFilterChanged: _vm.setTypeFilter,
                          onSearchExpandedChanged: _vm.setSearchExpanded,
                          onSearchChanged: _vm.setSearchQuery,
                          onOpenBoxSettings: widget.onOpenBoxSettings,
                          onLockBox: widget.onLockBox,
                          onImportPhotos: _handleImportPhotos,
                          onImportFromCamera: _handleImportFromCamera,
                          onImportFiles: _handleImportFiles,
                          onPasteFromClipboard: _handlePasteFromClipboard,
                          onCreateFolder: _promptCreateFolder,
                          onClearSelection: _vm.clearSelection,
                        ),
                      ),
                      _BrowserProgressOverlay(
                        importProgress: _vm.importProgress,
                        transferProgress:
                            widget.crossBoxTransferUseCase?.progress,
                        boxId: widget.boxId,
                        bottomOffset:
                            bottomInset + (s.isSelectionMode ? 76.0 : 16.0),
                        onCancelImport: _vm.cancelImport,
                        onCancelTransfer: () =>
                            widget.crossBoxTransferUseCase?.cancel(),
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
                              selectedCollectionIds: _vm
                                  .commonCollectionIdsForSelection(),
                              onMoveToFolder: _handleMoveToFolder,
                              onCreateFolder: _promptCreateFolder,
                              onToggleCollection:
                                  _vm.toggleCollectionForSelected,
                              onCreateCollection: _promptCreateCollection,
                              onExport: _vm.shareSelected,
                              onDelete: _confirmDeleteSelected,
                            ),
                          ),
                        ),
                      if (widget.desktopDropService != null)
                        ValueListenableBuilder<bool>(
                          valueListenable:
                              widget.desktopDropService!.isDragging,
                          builder: (ctx, dragging, _) {
                            if (!dragging ||
                                !_isRouteCurrent ||
                                _hoveredExternalFolderId != null) {
                              return const SizedBox.shrink();
                            }
                            final boxName = _vm.box?.name ?? 'Box';
                            return Positioned.fill(
                              child: IgnorePointer(
                                child: ColoredBox(
                                  color: isDark
                                      ? const Color(0x80050609)
                                      : const Color(0x80EEF0F5),
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 420,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(24),
                                        child: GlassDropZone(
                                          isDragHovering: true,
                                          icon: GlassIcon.photoLibrary(
                                            size: 26,
                                            color: AppTheme.accentBlue,
                                          ),
                                          title: 'Drop to Encrypt in $boxName',
                                          subtitle: 'Drop onto a folder tile to file directly, or here for the current view.',
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _BrowserProgressOverlay extends StatelessWidget {
  const _BrowserProgressOverlay({
    required this.importProgress,
    required this.transferProgress,
    required this.boxId,
    required this.bottomOffset,
    required this.onCancelImport,
    required this.onCancelTransfer,
  });

  final ValueListenable<ImportBatchProgress?> importProgress;
  final ValueListenable<ImportBatchProgress?>? transferProgress;
  final String boxId;
  final double bottomOffset;
  final VoidCallback onCancelImport;
  final VoidCallback onCancelTransfer;

  @override
  Widget build(BuildContext context) {
    Widget buildPill(ImportBatchProgress? transfer, ImportBatchProgress? imp) {
      final active = (transfer != null && transfer.boxId == boxId)
          ? (progress: transfer, cancel: onCancelTransfer)
          : (imp != null && imp.boxId == boxId)
          ? (progress: imp, cancel: onCancelImport)
          : null;
      return Positioned(
        left: 16,
        right: 16,
        bottom: bottomOffset,
        child: Center(
          child: GlassFloatingProgressPill(
            visible: active != null,
            label: active?.progress.label ?? '',
            progress: active?.progress.fraction ?? 0.0,
            onCancel: active?.cancel,
          ),
        ),
      );
    }

    return ValueListenableBuilder<ImportBatchProgress?>(
      valueListenable: importProgress,
      builder: (_, imp, _) {
        final transferListenable = transferProgress;
        if (transferListenable == null) {
          return buildPill(null, imp);
        }
        return ValueListenableBuilder<ImportBatchProgress?>(
          valueListenable: transferListenable,
          builder: (_, transfer, _) => buildPill(transfer, imp),
        );
      },
    );
  }
}

int _recursiveFolderItemCount(List<VaultFolderNode> nodes, String targetId) {
  final node = _findFolderNode(nodes, targetId);
  return node == null ? 0 : _sumNodeItems(node);
}

List<String> _recursiveFolderPreviewIds(
  List<VaultFolderNode> tree,
  String folderId,
) {
  final node = _findFolderNode(tree, folderId);
  if (node == null || node.previewItemIds.isEmpty) return const [];
  return node.previewItemIds.length <= 4
      ? node.previewItemIds
      : node.previewItemIds.sublist(0, 4);
}

VaultFolderNode? _findFolderNode(List<VaultFolderNode> nodes, String targetId) {
  for (final n in nodes) {
    if (n.id == targetId) return n;
    final nested = _findFolderNode(n.children, targetId);
    if (nested != null) return nested;
  }
  return null;
}

int _sumNodeItems(VaultFolderNode node) {
  var total = node.itemCount;
  for (final c in node.children) {
    total += _sumNodeItems(c);
  }
  return total;
}

class _EmptyBoxContent extends StatelessWidget {
  const _EmptyBoxContent({
    required this.isFolder,
    required this.supportsPhotoLibrary,
    required this.supportsCamera,
    required this.onImportPhotos,
    required this.onImportFromCamera,
    required this.onImportFiles,
    required this.onCreateFolder,
  });

  final bool isFolder;
  final bool supportsPhotoLibrary;
  final bool supportsCamera;
  final VoidCallback onImportPhotos;
  final VoidCallback onImportFromCamera;
  final VoidCallback onImportFiles;
  final VoidCallback onCreateFolder;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final isDesktop = !supportsPhotoLibrary && !supportsCamera;

    return GlassEmptyState(
      emblem: isFolder
          ? GlassIcon.folder(size: 32, color: colors.labelPrimary)
          : GlassIcon.photoLibrary(size: 32, color: colors.labelPrimary),
      title: isFolder ? 'Empty Folder' : 'Empty Box',
      subtitle: isDesktop ? 'Drop or paste files here' : null,
      action: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: GlassLayer(
          role: GlassSurfaceRole.chrome,
          useBackdropGroup: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (supportsPhotoLibrary) ...[
                GlassButton(
                  label: 'Photo Library',
                  icon: GlassIcon.photoLibrary(size: 18, color: Colors.white),
                  style: GlassButtonStyle.prominent,
                  height: 48,
                  width: double.infinity,
                  shape: const LiquidRoundedSuperellipse(borderRadius: 24),
                  onTap: onImportPhotos,
                ),
                const SizedBox(height: 10),
                Row(
                  children: supportsCamera
                      ? [
                          Expanded(
                            child: GlassButton(
                              label: 'Camera',
                              icon: GlassIcon.camera(
                                size: 17,
                                color: colors.labelPrimary,
                              ),
                              height: 44,
                              shape: const LiquidRoundedSuperellipse(
                                borderRadius: 22,
                              ),
                              onTap: onImportFromCamera,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: GlassButton(
                              label: 'Files',
                              icon: GlassIcon.document(
                                size: 17,
                                color: colors.labelPrimary,
                              ),
                              height: 44,
                              shape: const LiquidRoundedSuperellipse(
                                borderRadius: 22,
                              ),
                              onTap: onImportFiles,
                            ),
                          ),
                        ]
                      : [
                          Expanded(
                            child: GlassButton(
                              label: 'Files',
                              icon: GlassIcon.document(
                                size: 17,
                                color: colors.labelPrimary,
                              ),
                              height: 44,
                              shape: const LiquidRoundedSuperellipse(
                                borderRadius: 22,
                              ),
                              onTap: onImportFiles,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: GlassButton(
                              label: 'New Folder',
                              icon: GlassIcon.folder(
                                size: 17,
                                color: colors.labelPrimary,
                              ),
                              height: 44,
                              shape: const LiquidRoundedSuperellipse(
                                borderRadius: 22,
                              ),
                              onTap: onCreateFolder,
                            ),
                          ),
                        ],
                ),
              ] else ...[
                GlassButton(
                  label: 'Files',
                  icon: GlassIcon.document(size: 18, color: Colors.white),
                  style: GlassButtonStyle.prominent,
                  height: 48,
                  width: double.infinity,
                  shape: const LiquidRoundedSuperellipse(borderRadius: 24),
                  onTap: onImportFiles,
                ),
                const SizedBox(height: 10),
                GlassButton(
                  label: 'New Folder',
                  icon: GlassIcon.folder(size: 17, color: colors.labelPrimary),
                  height: 44,
                  width: double.infinity,
                  shape: const LiquidRoundedSuperellipse(borderRadius: 22),
                  onTap: onCreateFolder,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
