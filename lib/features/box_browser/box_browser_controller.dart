import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../app/error_formatter.dart';
import '../../core/models/vault_models.dart';
import '../../platform/import_staging_cleaner.dart';
import '../settings/preferences_controller.dart';
import '../vault/box_catalog_controller.dart';
import '../vault/vault_items_service.dart';
import '../vault/vault_media_data_service.dart';
import '../work/work_controller.dart';
import 'box_browser_model.dart';

part 'box_browser_controller.g.dart';

/// Derived visible item list replacing all manual `_cache*` fields. Recomputes
/// automatically whenever [boxBrowserControllerProvider] state or the box's
/// CRDT metadata revision changes.
@riverpod
List<VaultItem> boxBrowserVisibleItems(Ref ref, String boxId) {
  final s = ref.watch(boxBrowserControllerProvider(boxId));
  ref.watch(
    boxCatalogControllerProvider.select((c) => c.metadataRevision(boxId)),
  );
  final itemsService = ref.read(vaultItemsServiceProvider);
  final folderId = s.currentFolderId;
  final colId = s.activeCollectionId;
  final kindFilter = s.typeFilter;
  final isSearching = s.searchQuery.trim().isNotEmpty;

  final sourceList = isSearching ? s.searchResults : s.items;
  final filtered = sourceList.where((item) {
    if (colId != null && !item.isFolder) {
      final cols = itemsService.collectionIdsForItem(boxId, item.id);
      if (!cols.contains(colId)) return false;
    }
    if (kindFilter != null && item.kind != kindFilter) return false;
    return true;
  }).toList();

  final sorted = sortVaultItems(
    filtered,
    sortMode: s.sortMode,
    manualOrder: itemsService.manualOrderForFolder(boxId, folderId),
    foldersFirst: true,
  );
  return List<VaultItem>.unmodifiable(sorted);
}

/// Riverpod controller for browsing, filtering, organizing, and batch-importing
/// items inside an unlocked `.tamalock` v2 box.
@riverpod
class BoxBrowserController extends _$BoxBrowserController {
  late String _boxId;
  late VaultItemsService _itemsService;
  late VaultMediaDataService _mediaService;

  int _lastMetadataRevision = -1;
  bool _reloadingMetadata = false;
  bool _pendingMetadataReload = false;
  Future<void>? _activeMetadataReload;

  int _loadGeneration = 0;
  int _searchGeneration = 0;
  String? _lastSelectedItemId;

  bool get _isUnlocked =>
      ref.read(boxCatalogControllerProvider).isUnlocked(_boxId);

  @override
  BoxBrowserState build(String boxId) {
    _boxId = boxId;
    _itemsService = ref.read(vaultItemsServiceProvider);
    _mediaService = ref.read(vaultMediaDataServiceProvider);
    _lastMetadataRevision = -1;
    _reloadingMetadata = false;
    _pendingMetadataReload = false;
    _activeMetadataReload = null;
    _loadGeneration = 0;
    _searchGeneration = 0;
    _lastSelectedItemId = null;

    ref.listen<bool>(
      boxCatalogControllerProvider.select((s) => s.isUnlocked(boxId)),
      (_, unlocked) {
        if (!unlocked) {
          // Wipe all decrypted names, folders, collections, and search queries on lock.
          _lastMetadataRevision = -1;
          _loadGeneration++;
          _searchGeneration++;
          _lastSelectedItemId = null;
          state = const BoxBrowserState();
        } else {
          _lastMetadataRevision = ref
              .read(boxCatalogControllerProvider)
              .metadataRevision(boxId);
          unawaited(_scheduleMetadataReload());
        }
      },
    );

    ref.listen<int>(
      boxCatalogControllerProvider.select((s) => s.metadataRevision(boxId)),
      (_, rev) {
        if (!_isUnlocked || rev == _lastMetadataRevision) return;
        _lastMetadataRevision = rev;
        unawaited(_scheduleMetadataReload());
      },
    );

    Future.microtask(() {
      if (ref.mounted && _loadGeneration == 0) {
        unawaited(load());
      }
    });
    return const BoxBrowserState();
  }

  List<String> searchFolderPathFor(String itemId) {
    if (state.searchQuery.trim().isEmpty) return const [];
    return state.searchResultFolderPaths[itemId] ?? const [];
  }

  Set<String> commonCollectionIdsForSelection() {
    if (state.selectedIds.isEmpty) return const {};
    Set<String>? shared;
    for (final id in state.selectedIds) {
      final cols = _itemsService.collectionIdsForItem(_boxId, id);
      shared = shared == null
          ? Set<String>.from(cols)
          : shared.intersection(cols);
    }
    return shared ?? const {};
  }

  Future<void> load({bool showSpinner = true}) async {
    if (!ref.mounted) return;
    final generation = ++_loadGeneration;
    final expectedFolderId = state.currentFolderId;
    if (showSpinner && (!state.isLoading || state.errorMessage != null)) {
      state = state.copyWith(isLoading: true, errorMessage: null);
    }
    if (!_isUnlocked) return;
    try {
      final revAtStart = ref
          .read(boxCatalogControllerProvider)
          .metadataRevision(_boxId);
      final items = await _itemsService.listItems(
        boxId: _boxId,
        parentFolderId: expectedFolderId,
      );
      if (!ref.mounted ||
          !_isUnlocked ||
          generation != _loadGeneration ||
          state.currentFolderId != expectedFolderId) {
        return;
      }
      final tree = await _itemsService.listFolderTree(
        _boxId,
        sortMode: state.sortMode,
      );
      if (!ref.mounted ||
          !_isUnlocked ||
          generation != _loadGeneration ||
          state.currentFolderId != expectedFolderId) {
        return;
      }
      final cols = _itemsService.collectionsForBox(_boxId);
      final validIds = items.map((i) => i.id).toSet();
      final prunedSelection = state.selectedIds.intersection(validIds);
      final keepActiveCol =
          state.activeCollectionId != null &&
          cols.any((c) => c.id == state.activeCollectionId);

      _lastMetadataRevision = revAtStart;
      state = state.copyWith(
        items: items,
        folderTree: tree,
        collections: cols,
        selectedIds: prunedSelection,
        activeCollectionId: keepActiveCol ? state.activeCollectionId : null,
        isLoading: false,
        errorMessage: null,
      );
      if (state.searchQuery.trim().isNotEmpty) {
        unawaited(_runBoxSearch(state.searchQuery));
      }
    } catch (e) {
      if (!ref.mounted || !_isUnlocked || generation != _loadGeneration) {
        return;
      }
      state = state.copyWith(
        isLoading: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
    }
  }

  void openFolder(VaultItem folder) {
    if (!_isUnlocked) return;
    state = state.copyWith(
      folderStack: [
        ...state.folderStack,
        FolderCrumb(id: folder.id, name: folder.name),
      ],
      items: const [],
      isLoading: true,
      selectedIds: const {},
      activeCollectionId: null,
      folderTransitionDirection: 1,
    );
    unawaited(load(showSpinner: false));
  }

  void popFolder() {
    if (!_isUnlocked || state.folderStack.isEmpty) return;
    state = state.copyWith(
      folderStack: state.folderStack.sublist(0, state.folderStack.length - 1),
      items: const [],
      isLoading: true,
      selectedIds: const {},
      folderTransitionDirection: -1,
    );
    unawaited(load(showSpinner: false));
  }

  /// Navigates directly to box root (`depth == 0`) or ancestor folder at
  /// `folderStack[depth - 1]`.
  void popToFolderDepth(int depth) {
    if (!_isUnlocked) return;
    final clamped = depth.clamp(0, state.folderStack.length);
    if (clamped == state.folderStack.length) return;
    state = state.copyWith(
      folderStack: state.folderStack.sublist(0, clamped),
      items: const [],
      isLoading: true,
      selectedIds: const {},
      folderTransitionDirection: -1,
    );
    unawaited(load(showSpinner: false));
  }

  void selectCollection(String? collectionId) {
    if (state.activeCollectionId == collectionId) return;
    state = state.copyWith(
      activeCollectionId: collectionId,
      selectedIds: const {},
    );
  }

  void setSortMode(BrowserSortMode mode) {
    if (state.sortMode == mode) return;
    state = state.copyWith(sortMode: mode);
    unawaited(_refreshFolderTreeForSort(mode));
  }

  Future<void> _refreshFolderTreeForSort(BrowserSortMode mode) async {
    if (!ref.mounted || !_isUnlocked) return;
    try {
      final tree = await _itemsService.listFolderTree(_boxId, sortMode: mode);
      if (!ref.mounted || !_isUnlocked || state.sortMode != mode) return;
      state = state.copyWith(folderTree: tree);
    } catch (_) {
      // Keep the previous tree if the box locked or refresh failed mid-flight.
    }
  }

  Future<void> reorderItem({
    required String draggedId,
    required String targetId,
  }) async {
    if (draggedId == targetId || !_isUnlocked) return;
    final folderId = state.currentFolderId;
    final sorted = sortVaultItems(
      state.items,
      sortMode: state.sortMode,
      manualOrder: _itemsService.manualOrderForFolder(_boxId, folderId),
      foldersFirst: true,
    );
    final draggedIndex = sorted.indexWhere((i) => i.id == draggedId);
    final targetIndex = sorted.indexWhere((i) => i.id == targetId);
    if (draggedIndex < 0 || targetIndex < 0) return;
    if (sorted[draggedIndex].isFolder != sorted[targetIndex].isFolder) return;

    final ids = sorted.map((i) => i.id).toList();
    final moved = ids.removeAt(draggedIndex);
    ids.insert(targetIndex, moved);
    await _applyManualOrder(folderId, ids);
  }

  Future<void> moveItemToFront(String itemId) async {
    if (!_isUnlocked) return;
    final folderId = state.currentFolderId;
    final sorted = sortVaultItems(
      state.items,
      sortMode: state.sortMode,
      manualOrder: _itemsService.manualOrderForFolder(_boxId, folderId),
      foldersFirst: true,
    );
    final itemIndex = sorted.indexWhere((i) => i.id == itemId);
    if (itemIndex < 0) return;
    final isFolder = sorted[itemIndex].isFolder;
    final insertIndex = sorted.indexWhere((i) => i.isFolder == isFolder);
    if (insertIndex < 0) return;

    final ids = sorted.map((i) => i.id).toList();
    final moved = ids.removeAt(itemIndex);
    ids.insert(insertIndex, moved);
    await _applyManualOrder(folderId, ids);
  }

  Future<void> _applyManualOrder(
    String? folderId,
    List<String> nextOrder,
  ) async {
    state = state.copyWith(sortMode: BrowserSortMode.manual);
    await _itemsService.setManualOrder(
      boxId: _boxId,
      parentFolderId: folderId,
      orderedIds: nextOrder,
    );
    if (!ref.mounted || !_isUnlocked) return;
    final tree = await _itemsService.listFolderTree(
      _boxId,
      sortMode: BrowserSortMode.manual,
    );
    if (!ref.mounted || !_isUnlocked) return;
    state = state.copyWith(folderTree: tree);
  }

  void setTypeFilter(VaultItemKind? kind) {
    state = state.copyWith(typeFilter: kind);
  }

  void setSearchExpanded(bool expanded) {
    if (!expanded) _searchGeneration++;
    state = state.copyWith(
      searchExpanded: expanded,
      searchQuery: expanded ? state.searchQuery : '',
      searchResults: expanded ? state.searchResults : const [],
      searchResultFolderPaths: expanded
          ? state.searchResultFolderPaths
          : const {},
    );
  }

  void setSearchQuery(String query) {
    if (state.searchQuery == query) return;
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      _searchGeneration++;
      state = state.copyWith(
        searchQuery: query,
        searchResults: const [],
        searchResultFolderPaths: const {},
      );
      return;
    }
    state = state.copyWith(searchQuery: query);
    unawaited(_runBoxSearch(query));
  }

  Future<void> _runBoxSearch(String query) async {
    final generation = ++_searchGeneration;
    try {
      final hits = await _itemsService.searchBox(boxId: _boxId, query: query);
      if (!ref.mounted || !_isUnlocked || generation != _searchGeneration) {
        return;
      }
      state = state.copyWith(
        searchResults: [for (final hit in hits) hit.item],
        searchResultFolderPaths: {
          for (final hit in hits)
            if (hit.folderPathNames.isNotEmpty)
              hit.item.id: hit.folderPathNames,
        },
      );
    } catch (_) {
      if (!ref.mounted || generation != _searchGeneration) return;
    }
  }

  void toggleSelection(String itemId) {
    final next = Set<String>.from(state.selectedIds);
    if (!next.add(itemId)) {
      next.remove(itemId);
    } else {
      _lastSelectedItemId = itemId;
    }
    state = state.copyWith(selectedIds: next);
  }

  void selectRangeTo(String itemId) {
    final items = ref.read(boxBrowserVisibleItemsProvider(_boxId));
    final anchorId = _lastSelectedItemId;
    if (anchorId == null) {
      toggleSelection(itemId);
      return;
    }
    final anchorIndex = items.indexWhere((i) => i.id == anchorId);
    final targetIndex = items.indexWhere((i) => i.id == itemId);
    if (anchorIndex < 0 || targetIndex < 0) {
      toggleSelection(itemId);
      return;
    }
    final start = anchorIndex < targetIndex ? anchorIndex : targetIndex;
    final end = anchorIndex > targetIndex ? anchorIndex : targetIndex;
    final next = Set<String>.from(state.selectedIds);
    for (var i = start; i <= end; i++) {
      next.add(items[i].id);
    }
    _lastSelectedItemId = itemId;
    state = state.copyWith(selectedIds: next);
  }

  void selectAll() {
    final ids = ref
        .read(boxBrowserVisibleItemsProvider(_boxId))
        .map((i) => i.id)
        .toSet();
    if (ids.isEmpty) return;
    state = state.copyWith(selectedIds: ids);
  }

  void clearSelection() {
    _lastSelectedItemId = null;
    if (state.selectedIds.isEmpty) return;
    state = state.copyWith(selectedIds: const {});
  }

  Future<void> renameItem(String itemId, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    await _itemsService.renameItem(
      boxId: _boxId,
      itemId: itemId,
      name: trimmed,
    );
    await _awaitReloadAfterMutation();
  }

  Future<void> renameCollection(String collectionId, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    await _itemsService.renameCollection(
      boxId: _boxId,
      collectionId: collectionId,
      name: trimmed,
    );
    await _awaitReloadAfterMutation();
  }

  Future<void> deleteCollection(String collectionId) async {
    await _itemsService.deleteCollection(
      boxId: _boxId,
      collectionId: collectionId,
    );
    if (!ref.mounted || !_isUnlocked) return;
    if (state.activeCollectionId == collectionId) {
      state = state.copyWith(activeCollectionId: null);
    }
    await _awaitReloadAfterMutation();
  }

  Future<String?> moveItemsToFolder(
    List<String> itemIds,
    String? targetFolderId,
  ) async {
    if (itemIds.isEmpty) return null;
    try {
      await _itemsService.moveItems(
        boxId: _boxId,
        itemIds: itemIds,
        targetFolderId: targetFolderId,
      );
      if (!ref.mounted || !_isUnlocked) return null;
      final remaining = Set<String>.from(state.selectedIds)..removeAll(itemIds);
      state = state.copyWith(selectedIds: remaining);
      await _awaitReloadAfterMutation();
      return null;
    } catch (e) {
      return VaultErrorFormatter.format(e);
    }
  }

  Future<void> assignItemsToCollection(
    Iterable<String> itemIds,
    String collectionId,
  ) async {
    if (itemIds.isEmpty) return;
    await _itemsService.setItemsInCollection(
      boxId: _boxId,
      itemIds: itemIds,
      collectionId: collectionId,
      member: true,
    );
    await _awaitReloadAfterMutation();
  }

  Future<void> createFolder(String name, {String? parentFolderId}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await _itemsService.createFolder(
      boxId: _boxId,
      name: trimmed,
      parentFolderId: parentFolderId ?? state.currentFolderId,
    );
    await _awaitReloadAfterMutation();
  }

  Future<void> createCollection(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await _itemsService.createCollection(boxId: _boxId, name: trimmed);
    await _awaitReloadAfterMutation();
  }

  Future<String?> moveSelectedToFolder(String? targetFolderId) async {
    if (state.selectedIds.isEmpty) return null;
    try {
      await _itemsService.moveItems(
        boxId: _boxId,
        itemIds: state.selectedIds.toList(),
        targetFolderId: targetFolderId,
      );
      if (!ref.mounted || !_isUnlocked) return null;
      state = state.copyWith(selectedIds: const {});
      await _awaitReloadAfterMutation();
      return null;
    } catch (e) {
      return VaultErrorFormatter.format(e);
    }
  }

  Future<void> toggleCollectionForSelected(String collectionId) async {
    if (state.selectedIds.isEmpty) return;
    final common = commonCollectionIdsForSelection();
    final shouldAdd = !common.contains(collectionId);
    await _itemsService.setItemsInCollection(
      boxId: _boxId,
      itemIds: state.selectedIds,
      collectionId: collectionId,
      member: shouldAdd,
    );
    await _awaitReloadAfterMutation();
  }

  Future<void> deleteSelected() async {
    if (state.selectedIds.isEmpty) return;
    final ids = state.selectedIds.toList();
    await _itemsService.deleteItems(boxId: _boxId, itemIds: ids);
    if (!ref.mounted || !_isUnlocked) return;
    final remaining = Set<String>.from(state.selectedIds)..removeAll(ids);
    state = state.copyWith(selectedIds: remaining);
    await _awaitReloadAfterMutation();
  }

  Future<bool> shareSelected() async {
    if (state.selectedIds.isEmpty) return false;
    final ids = state.selectedIds.toList();
    final ok = await _itemsService.shareItems(boxId: _boxId, itemIds: ids);
    if (ok && ref.mounted) clearSelection();
    return ok;
  }

  Future<ImportResult?> _importOrCleanupStaged(
    List<StagedImportFile> staged, {
    bool deletePhotoOriginals = false,
  }) async {
    if (staged.isEmpty) return null;
    if (!ref.mounted ||
        !ref.read(boxCatalogControllerProvider).isUnlocked(_boxId)) {
      await ImportStagingCleaner.cleanupRemainingStagedFiles(staged);
      return null;
    }
    return importStagedFilesToFolder(
      staged,
      parentFolderId: state.currentFolderId,
      deletePhotoOriginals: deletePhotoOriginals,
    );
  }

  Future<ImportResult?> importPhotos() async {
    final deleteOriginals = ref
        .read(preferencesControllerProvider)
        .deleteOriginalsByDefault;
    final staged = await _itemsService.pickPhotosForImport(
      deleteOriginals: deleteOriginals,
    );
    return _importOrCleanupStaged(
      staged,
      deletePhotoOriginals: deleteOriginals,
    );
  }

  Future<ImportResult?> importFiles() async {
    final staged = await _itemsService.pickFilesForImport();
    return _importOrCleanupStaged(staged);
  }

  Future<ImportResult?> pasteFromClipboard() async {
    final staged = await _itemsService.readClipboardForImport();
    return _importOrCleanupStaged(staged);
  }

  Future<ImportResult?> importFromCamera() async {
    final staged = await _itemsService.captureFromCameraForImport();
    return _importOrCleanupStaged(staged);
  }

  Future<ImportResult?> importStagedFiles(List<StagedImportFile> staged) =>
      importStagedFilesToFolder(staged, parentFolderId: state.currentFolderId);

  Future<ImportResult?> importStagedFilesToFolder(
    List<StagedImportFile> staged, {
    required String? parentFolderId,
    bool deletePhotoOriginals = false,
  }) async {
    if (staged.isEmpty) return null;
    if (!ref.mounted ||
        !ref.read(boxCatalogControllerProvider).isUnlocked(_boxId)) {
      await ImportStagingCleaner.cleanupRemainingStagedFiles(staged);
      return null;
    }
    final res = await ref
        .read(workControllerProvider.notifier)
        .importFiles(
          boxId: _boxId,
          files: staged,
          parentFolderId: parentFolderId,
          deletePhotoOriginals: deletePhotoOriginals,
        );
    await _awaitReloadAfterMutation();
    return res;
  }

  Future<bool> exportItem(String itemId) =>
      _itemsService.shareItems(boxId: _boxId, itemIds: [itemId]);

  Future<void> deleteItem(String itemId) async {
    await _itemsService.deleteItems(boxId: _boxId, itemIds: [itemId]);
    await _awaitReloadAfterMutation();
  }

  Future<Uint8List?> loadThumbnail(String itemId) =>
      _mediaService.loadThumbnail(_boxId, itemId);

  void cancelImport() =>
      ref.read(workControllerProvider.notifier).cancelForBox(_boxId);

  Future<void> _scheduleMetadataReload() {
    if (_reloadingMetadata) {
      _pendingMetadataReload = true;
      return _activeMetadataReload ?? Future<void>.value();
    }
    _reloadingMetadata = true;
    final future = () async {
      try {
        do {
          _pendingMetadataReload = false;
          await load(showSpinner: false);
        } while (_pendingMetadataReload && ref.mounted && _isUnlocked);
      } finally {
        _reloadingMetadata = false;
        _activeMetadataReload = null;
      }
    }();
    _activeMetadataReload = future;
    return future;
  }

  Future<void> _awaitReloadAfterMutation() async {
    if (!ref.mounted || !_isUnlocked) return;
    final active = _activeMetadataReload;
    if (active != null) {
      await active;
      return;
    }
    final currentRev = ref
        .read(boxCatalogControllerProvider)
        .metadataRevision(_boxId);
    if (currentRev != _lastMetadataRevision) {
      await load(showSpinner: false);
    }
  }
}
