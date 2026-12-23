import 'dart:async';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:liquid_glass_kit/liquid_glass_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/preferences_repository.dart';
import '../../../../data/repositories/vault_repository.dart';
import '../../../../data/services/apple_platform_bridge.dart';
import '../../../../data/services/desktop_drop_service.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../domain/use_cases/batch_import_use_case.dart';
import '../../../../domain/use_cases/move_and_organize_items_use_case.dart';
import '../../../../theme/app_theme.dart';
import '../view_models/box_browser_view_model.dart';
import 'browser_item_cards.dart';
import 'browser_selection_dock.dart';
import 'browser_top_bar.dart';

/// Lean MVVM view for browsing an unlocked box's Minimalist Masonry wall,
/// nested folders, CRDT collections, batch multi-select dock, and non-blocking
/// background import pill (`GlassFloatingProgressPill`).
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
    this.bottomChromeClearance = 0.0,
    this.desktopDropService,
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
  final double bottomChromeClearance;
  final DesktopDropService? desktopDropService;
  final ValueListenable<int>? searchTrigger;

  @override
  State<BoxBrowserView> createState() => _BoxBrowserViewState();
}

class _BoxBrowserViewState extends State<BoxBrowserView> {
  late BoxBrowserViewModel _vm;
  final ScrollController _scrollController = ScrollController();
  StreamSubscription<List<StagedImportFile>>? _dropSub;

  @override
  void initState() {
    super.initState();
    _vm = _createViewModel();
    _bindDropService();
    widget.searchTrigger?.addListener(_onExternalSearchTrigger);
  }

  void _bindDropService() {
    _dropSub?.cancel();
    _dropSub = widget.desktopDropService?.droppedFiles.listen((files) {
      if (mounted && files.isNotEmpty) {
        _vm.importStagedFiles(files);
      }
    });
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
      _vm.dispose();
      _vm = _createViewModel();
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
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
    _dropSub?.cancel();
    widget.searchTrigger?.removeListener(_onExternalSearchTrigger);
    _scrollController.dispose();
    _vm.dispose();
    super.dispose();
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
            final ok = await showGlassConfirmDialog(
              context: context,
              title: 'Delete "${item.name}"?',
              message: item.isFolder
                  ? 'This folder and all nested contents will be permanently removed.'
                  : 'This item will be permanently removed from the box.',
              confirmLabel: 'Delete',
              destructive: true,
            );
            if (ok == true) await _vm.deleteItem(item.id);
          },
        ),
      ],
    );
  }

  Future<void> _promptCreateFolder() async {
    final name = await showGlassTextPromptDialog(
      context: context,
      title: 'New Folder',
      placeholder: 'Folder Name',
      confirmLabel: 'Create',
    );
    if (name != null && name.trim().isNotEmpty) {
      await _vm.createFolder(name);
    }
  }

  Future<void> _promptCreateCollection() async {
    final name = await showGlassTextPromptDialog(
      context: context,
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

  Future<void> _confirmDeleteSelected() async {
    final count = _vm.state.selectedIds.length;
    if (count == 0) return;
    final ok = await showGlassConfirmDialog(
      context: context,
      title: 'Delete $count ${count == 1 ? 'Item' : 'Items'}?',
      message:
          'Selected items and nested folder contents will be permanently removed.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (ok == true) await _vm.deleteSelected();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AdaptiveGlassColors.of(context);
    final mq = MediaQuery.of(context);
    final topSafe = AppTheme.topChromeSafeInset(context);
    final topChromeH = topSafe + 68.0;
    final bottomInset = mq.padding.bottom + widget.bottomChromeClearance;

    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final s = _vm.state;
        final items = _vm.visibleItems;

        return LayoutBuilder(
          builder: (context, constraints) {
            final paneW = constraints.maxWidth;
            final columns = paneW >= 960
                ? 5
                : (paneW >= 680 ? 4 : (paneW >= 440 ? 3 : 2));

            return Stack(
              fit: StackFit.expand,
              children: [
                if (s.isLoading && items.isEmpty)
                  FoldSafeCenter(
                    topClearance: topChromeH,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.labelSecondary,
                    ),
                  )
                else if (items.isEmpty)
                  FoldSafeCenter(
                    topClearance: topChromeH,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: GlassEmptyState(
                        emblem: GlassIcon.photoLibrary(
                          size: 32,
                          color: colors.labelPrimary,
                        ),
                        title: s.currentFolder != null
                            ? 'Empty Folder'
                            : 'Empty Box',
                        subtitle: widget
                                .vaultRepository
                                .capabilities
                                .supportsPhotoLibrary
                            ? 'Import from Photo Library or Files to encrypt directly inside.'
                            : 'Import Files or drag and drop items to encrypt directly inside.',
                        linkActionLabel: 'Import Files',
                        onLinkAction: _vm.importFiles,
                      ),
                    ),
                  )
                else
                  GlassScrollEdgeEffect(
                    style: GlassScrollEdgeStyle.blur,
                    fadeBottom: false,
                    topFadeHeight: topChromeH + 16,
                    maxSigma: 12,
                    child: BackdropGroup(
                      child: MinimalistMasonryGrid(
                        controller: _scrollController,
                        columns: columns,
                        spacing: 12,
                        padding: EdgeInsets.fromLTRB(
                          16,
                          topChromeH + 10,
                          16,
                          bottomInset + (s.isSelectionMode ? 96 : 28),
                        ),
                        itemCount: items.length,
                        itemAspectRatio: (index) =>
                            BrowserMasonryTile.aspectRatioFor(items[index]),
                        itemBuilder: (ctx, index) {
                          final item = items[index];
                          final isSelected = s.selectedIds.contains(item.id);
                          final folderCount = item.isFolder
                              ? _recursiveFolderItemCount(s.folderTree, item.id)
                              : 0;
                          final previewIds = item.isFolder
                              ? _recursiveFolderPreviewIds(
                                  s.folderTree,
                                  item.id,
                                )
                              : const <String>[];
                          return BrowserMasonryTile(
                            boxId: widget.boxId,
                            item: item,
                            selected: isSelected,
                            selectionMode: s.isSelectionMode,
                            folderItemCount: folderCount,
                            folderPreviewItemIds: previewIds,
                            loadThumbnail: _vm.loadThumbnail,
                            onTap: () {
                              if (s.isSelectionMode) {
                                _vm.toggleSelection(item.id);
                              } else if (item.isFolder) {
                                _vm.openFolder(item);
                              } else {
                                widget.onOpenItem(item, items);
                              }
                            },
                            onLongPress: () => _vm.toggleSelection(item.id),
                            onSecondaryTapDown: (d) => _showItemContextMenu(
                              item,
                              items,
                              d.globalPosition,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                Positioned(
                  top: topSafe + 10,
                  left: 16,
                  right: 16,
                  child: BrowserTopBar(
                    state: s,
                    showSidebarButton: widget.showSidebarButton,
                    supportsPhotoLibrary: widget
                        .vaultRepository
                        .capabilities
                        .supportsPhotoLibrary,
                    onShowSidebar: widget.onShowSidebar,
                    onPopFolder: _vm.popFolder,
                    onSelectCollection: _vm.selectCollection,
                    onCreateCollection: _promptCreateCollection,
                    onSortChanged: _vm.setSortMode,
                    onTypeFilterChanged: _vm.setTypeFilter,
                    onSearchExpandedChanged: _vm.setSearchExpanded,
                    onSearchChanged: _vm.setSearchQuery,
                    onOpenBoxSettings: widget.onOpenBoxSettings,
                    onLockBox: widget.onLockBox,
                    onImportPhotos: _vm.importPhotos,
                    onImportFiles: _vm.importFiles,
                    onCreateFolder: _promptCreateFolder,
                    onClearSelection: _vm.clearSelection,
                  ),
                ),
                ValueListenableBuilder<ImportBatchProgress?>(
                  valueListenable: _vm.importProgress,
                  builder: (ctx, prog, _) {
                    final show = prog != null && prog.boxId == widget.boxId;
                    return Positioned(
                      left: 16,
                      right: 16,
                      bottom: bottomInset + (s.isSelectionMode ? 76.0 : 16.0),
                      child: Center(
                        child: GlassFloatingProgressPill(
                          visible: show,
                          label: prog?.label ?? '',
                          progress: prog?.fraction ?? 0.0,
                          onCancel: _vm.cancelImport,
                        ),
                      ),
                    );
                  },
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
                        onToggleCollection: _vm.toggleCollectionForSelected,
                        onCreateCollection: _promptCreateCollection,
                        onExport: _vm.shareSelected,
                        onDelete: _confirmDeleteSelected,
                      ),
                    ),
                  ),
                if (widget.desktopDropService != null)
                  ValueListenableBuilder<bool>(
                    valueListenable: widget.desktopDropService!.isDragging,
                    builder: (ctx, dragging, _) {
                      if (!dragging) return const SizedBox.shrink();
                      final boxName = _vm.box?.name ?? 'Box';
                      return Positioned.fill(
                        child: ColoredBox(
                          color: isDark
                              ? const Color(0x99050609)
                              : const Color(0x99EEF0F5),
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
                                  title: 'Drop to Encrypt in $boxName',
                                  subtitle:
                                      'Photos, videos, comics, audio, and folders encrypt directly into this box.',
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            );
          },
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
