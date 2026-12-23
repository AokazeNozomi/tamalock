import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../data/repositories/preferences_repository.dart';
import '../../../../data/repositories/vault_repository.dart';
import '../../../../data/services/apple_platform_bridge.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../domain/use_cases/batch_import_use_case.dart';
import '../../../../domain/use_cases/move_and_organize_items_use_case.dart';

export '../../../../domain/models/vault_models.dart' show BrowserSortMode;

@immutable
class FolderCrumb {
  const FolderCrumb({required this.id, required this.name});

  final String id;
  final String name;
}

@immutable
class BoxBrowserState {
  const BoxBrowserState({
    this.items = const [],
    this.folderStack = const [],
    this.folderTree = const [],
    this.collections = const [],
    this.selectedIds = const {},
    this.activeCollectionId,
    this.typeFilter,
    this.sortMode = BrowserSortMode.newest,
    this.searchQuery = '',
    this.searchExpanded = false,
    this.isLoading = true,
    this.errorMessage,
  });

  final List<VaultItem> items;
  final List<FolderCrumb> folderStack;
  final List<VaultFolderNode> folderTree;
  final List<VaultCollection> collections;
  final Set<String> selectedIds;
  final String? activeCollectionId;
  final VaultItemKind? typeFilter;
  final BrowserSortMode sortMode;
  final String searchQuery;
  final bool searchExpanded;
  final bool isLoading;
  final String? errorMessage;

  String? get currentFolderId =>
      folderStack.isEmpty ? null : folderStack.last.id;
  FolderCrumb? get currentFolder =>
      folderStack.isEmpty ? null : folderStack.last;
  FolderCrumb? get parentFolder =>
      folderStack.length >= 2 ? folderStack[folderStack.length - 2] : null;
  bool get isSelectionMode => selectedIds.isNotEmpty;

  BoxBrowserState copyWith({
    List<VaultItem>? items,
    List<FolderCrumb>? folderStack,
    List<VaultFolderNode>? folderTree,
    List<VaultCollection>? collections,
    Set<String>? selectedIds,
    String? activeCollectionId,
    bool clearActiveCollection = false,
    VaultItemKind? typeFilter,
    bool clearTypeFilter = false,
    BrowserSortMode? sortMode,
    String? searchQuery,
    bool? searchExpanded,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return BoxBrowserState(
      items: items ?? this.items,
      folderStack: folderStack ?? this.folderStack,
      folderTree: folderTree ?? this.folderTree,
      collections: collections ?? this.collections,
      selectedIds: selectedIds ?? this.selectedIds,
      activeCollectionId: clearActiveCollection
          ? null
          : (activeCollectionId ?? this.activeCollectionId),
      typeFilter: clearTypeFilter ? null : (typeFilter ?? this.typeFilter),
      sortMode: sortMode ?? this.sortMode,
      searchQuery: searchQuery ?? this.searchQuery,
      searchExpanded: searchExpanded ?? this.searchExpanded,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// ViewModel for browsing, filtering, organizing, and batch-importing items
/// inside an unlocked `.tamalock` v2 box.
class BoxBrowserViewModel extends ChangeNotifier {
  BoxBrowserViewModel({
    required this.vaultRepository,
    required this.preferencesRepository,
    required this.batchImportUseCase,
    required this.moveAndOrganizeUseCase,
    required this.boxId,
  }) {
    vaultRepository.addListener(_onRepositoryChanged);
    load();
  }

  final VaultRepository vaultRepository;
  final PreferencesRepository preferencesRepository;
  final BatchImportUseCase batchImportUseCase;
  final MoveAndOrganizeItemsUseCase moveAndOrganizeUseCase;
  final String boxId;

  BoxBrowserState _state = const BoxBrowserState();
  bool _disposed = false;
  int _lastMetadataRevision = -1;
  bool _reloadingMetadata = false;
  bool _pendingMetadataReload = false;

  List<VaultItem>? _cachedVisibleItems;
  List<VaultItem>? _cacheSourceItems;
  String? _cacheSearchQuery;
  String? _cacheActiveCollectionId;
  String? _cacheFolderId;
  VaultItemKind? _cacheTypeFilter;
  BrowserSortMode? _cacheSortMode;
  int _cacheMetadataRevision = -1;

  BoxBrowserState get state => _state;
  BoxSummary? get box => vaultRepository.findBox(boxId);
  ValueListenable<ImportBatchProgress?> get importProgress =>
      batchImportUseCase.progress;

  void _invalidateVisibleCache() {
    _cachedVisibleItems = null;
  }

  List<VaultItem> get visibleItems {
    final rev = vaultRepository.metadataRevision(boxId);
    final folderId = _state.currentFolderId;
    if (_cachedVisibleItems != null &&
        identical(_cacheSourceItems, _state.items) &&
        _cacheSearchQuery == _state.searchQuery &&
        _cacheActiveCollectionId == _state.activeCollectionId &&
        _cacheFolderId == folderId &&
        _cacheTypeFilter == _state.typeFilter &&
        _cacheSortMode == _state.sortMode &&
        _cacheMetadataRevision == rev) {
      return _cachedVisibleItems!;
    }

    final q = _state.searchQuery.trim().toLowerCase();
    final colId = _state.activeCollectionId;
    final kindFilter = _state.typeFilter;

    final filtered = _state.items.where((item) {
      if (colId != null && !item.isFolder) {
        final cols = vaultRepository.collectionIdsForItem(boxId, item.id);
        if (!cols.contains(colId)) return false;
      }
      if (kindFilter != null && item.kind != kindFilter) return false;
      if (q.isNotEmpty && !item.name.toLowerCase().contains(q)) return false;
      return true;
    }).toList();

    final sorted = sortVaultItems(
      filtered,
      sortMode: _state.sortMode,
      manualOrder: vaultRepository.manualOrderForFolder(boxId, folderId),
      foldersFirst: true,
    );

    final result = List<VaultItem>.unmodifiable(sorted);
    _cachedVisibleItems = result;
    _cacheSourceItems = _state.items;
    _cacheSearchQuery = _state.searchQuery;
    _cacheActiveCollectionId = _state.activeCollectionId;
    _cacheFolderId = folderId;
    _cacheTypeFilter = _state.typeFilter;
    _cacheSortMode = _state.sortMode;
    _cacheMetadataRevision = rev;
    return result;
  }

  Set<String> commonCollectionIdsForSelection() {
    if (_state.selectedIds.isEmpty) return const {};
    Set<String>? shared;
    for (final id in _state.selectedIds) {
      final cols = vaultRepository.collectionIdsForItem(boxId, id);
      shared = shared == null ? Set<String>.from(cols) : shared.intersection(cols);
    }
    return shared ?? const {};
  }

  Future<void> load({bool showSpinner = true}) async {
    if (_disposed) return;
    if (showSpinner) {
      _state = _state.copyWith(isLoading: true, clearError: true);
      _safeNotify();
    }
    try {
      final revAtStart = vaultRepository.metadataRevision(boxId);
      final items = await vaultRepository.listItems(
        boxId: boxId,
        parentFolderId: _state.currentFolderId,
      );
      if (_disposed || box?.isUnlocked != true) return;
      final tree = await vaultRepository.listFolderTree(
        boxId,
        sortMode: _state.sortMode,
      );
      if (_disposed || box?.isUnlocked != true) return;
      final cols = vaultRepository.collectionsForBox(boxId);
      final validIds = items.map((i) => i.id).toSet();
      final prunedSelection = _state.selectedIds.intersection(validIds);
      final keepActiveCol =
          _state.activeCollectionId != null &&
          cols.any((c) => c.id == _state.activeCollectionId);

      _lastMetadataRevision = revAtStart;
      _invalidateVisibleCache();
      _state = _state.copyWith(
        items: items,
        folderTree: tree,
        collections: cols,
        selectedIds: prunedSelection,
        clearActiveCollection: !keepActiveCol,
        isLoading: false,
      );
    } catch (e) {
      _state = _state.copyWith(
        isLoading: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
    }
    _safeNotify();
  }

  void openFolder(VaultItem folder) {
    _state = _state.copyWith(
      folderStack: [
        ..._state.folderStack,
        FolderCrumb(id: folder.id, name: folder.name),
      ],
      selectedIds: const {},
      clearActiveCollection: true,
    );
    _safeNotify();
    load();
  }

  void popFolder() {
    if (_state.folderStack.isEmpty) return;
    _state = _state.copyWith(
      folderStack: _state.folderStack.sublist(0, _state.folderStack.length - 1),
      selectedIds: const {},
    );
    _safeNotify();
    load();
  }

  void selectCollection(String? collectionId) {
    if (_state.activeCollectionId == collectionId) return;
    _state = _state.copyWith(
      activeCollectionId: collectionId,
      clearActiveCollection: collectionId == null,
      selectedIds: const {},
    );
    _safeNotify();
  }

  void setSortMode(BrowserSortMode mode) {
    if (_state.sortMode == mode) return;
    _state = _state.copyWith(sortMode: mode);
    _invalidateVisibleCache();
    _safeNotify();
    unawaited(_refreshFolderTreeForSort(mode));
  }

  Future<void> _refreshFolderTreeForSort(BrowserSortMode mode) async {
    if (_disposed || box?.isUnlocked != true) return;
    try {
      final tree = await vaultRepository.listFolderTree(boxId, sortMode: mode);
      if (_disposed || box?.isUnlocked != true || _state.sortMode != mode) {
        return;
      }
      _state = _state.copyWith(folderTree: tree);
      _safeNotify();
    } catch (_) {
      // Keep the previous tree if the box locked or refresh failed mid-flight.
    }
  }

  Future<void> reorderItem({
    required String draggedId,
    required String targetId,
  }) async {
    if (draggedId == targetId) return;
    final folderId = _state.currentFolderId;
    final sorted = sortVaultItems(
      _state.items,
      sortMode: _state.sortMode,
      manualOrder: vaultRepository.manualOrderForFolder(boxId, folderId),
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
    final folderId = _state.currentFolderId;
    final sorted = sortVaultItems(
      _state.items,
      sortMode: _state.sortMode,
      manualOrder: vaultRepository.manualOrderForFolder(boxId, folderId),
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
    _state = _state.copyWith(sortMode: BrowserSortMode.manual);
    _invalidateVisibleCache();
    await vaultRepository.setManualOrder(
      boxId: boxId,
      parentFolderId: folderId,
      orderedIds: nextOrder,
    );
    if (_disposed || box?.isUnlocked != true) return;
    final tree = await vaultRepository.listFolderTree(
      boxId,
      sortMode: BrowserSortMode.manual,
    );
    if (_disposed || box?.isUnlocked != true) return;
    _invalidateVisibleCache();
    _state = _state.copyWith(folderTree: tree);
    _safeNotify();
  }

  void setTypeFilter(VaultItemKind? kind) {
    _state = _state.copyWith(
      typeFilter: kind,
      clearTypeFilter: kind == null,
    );
    _safeNotify();
  }

  void setSearchExpanded(bool expanded) {
    _state = _state.copyWith(
      searchExpanded: expanded,
      searchQuery: expanded ? _state.searchQuery : '',
    );
    _safeNotify();
  }

  void setSearchQuery(String query) {
    if (_state.searchQuery == query) return;
    _state = _state.copyWith(searchQuery: query);
    _safeNotify();
  }

  void toggleSelection(String itemId) {
    final next = Set<String>.from(_state.selectedIds);
    if (!next.add(itemId)) next.remove(itemId);
    _state = _state.copyWith(selectedIds: next);
    _safeNotify();
  }

  void clearSelection() {
    if (_state.selectedIds.isEmpty) return;
    _state = _state.copyWith(selectedIds: const {});
    _safeNotify();
  }

  Future<void> createFolder(String name, {String? parentFolderId}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await vaultRepository.createFolder(
      boxId: boxId,
      name: trimmed,
      parentFolderId: parentFolderId ?? _state.currentFolderId,
    );
    await load();
  }

  Future<void> createCollection(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await vaultRepository.createCollection(boxId: boxId, name: trimmed);
    await load();
  }

  Future<String?> moveSelectedToFolder(String? targetFolderId) async {
    if (_state.selectedIds.isEmpty) return null;
    try {
      await moveAndOrganizeUseCase.moveItems(
        boxId: boxId,
        itemIds: _state.selectedIds.toList(),
        targetFolderId: targetFolderId,
      );
      _state = _state.copyWith(selectedIds: const {});
      await load();
      return null;
    } catch (e) {
      return VaultErrorFormatter.format(e);
    }
  }

  Future<void> toggleCollectionForSelected(String collectionId) async {
    if (_state.selectedIds.isEmpty) return;
    final common = commonCollectionIdsForSelection();
    final shouldAdd = !common.contains(collectionId);
    await moveAndOrganizeUseCase.toggleCollectionMembership(
      boxId: boxId,
      itemIds: _state.selectedIds,
      collectionId: collectionId,
      member: shouldAdd,
    );
    await load();
  }

  Future<void> deleteSelected() async {
    if (_state.selectedIds.isEmpty) return;
    final ids = _state.selectedIds.toList();
    _state = _state.copyWith(selectedIds: const {});
    _safeNotify();
    await vaultRepository.deleteItems(boxId: boxId, itemIds: ids);
    await load();
  }

  Future<bool> shareSelected() async {
    if (_state.selectedIds.isEmpty) return false;
    final ids = _state.selectedIds.toList();
    final ok = await vaultRepository.shareItems(boxId: boxId, itemIds: ids);
    if (ok) clearSelection();
    return ok;
  }

  Future<ImportResult?> importPhotos() async {
    final deleteOriginals =
        preferencesRepository.preferences.deleteOriginalsByDefault;
    final staged = await vaultRepository.pickPhotosForImport(
      deleteOriginals: deleteOriginals,
    );
    if (staged.isEmpty) return null;
    final res = await batchImportUseCase.importFiles(
      boxId: boxId,
      files: staged,
      parentFolderId: _state.currentFolderId,
      deletePhotoOriginals: deleteOriginals,
    );
    await load();
    return res;
  }

  Future<ImportResult?> importFiles() async {
    final staged = await vaultRepository.pickFilesForImport();
    return importStagedFiles(staged);
  }

  Future<ImportResult?> importFromCamera() async {
    final staged = await vaultRepository.captureFromCameraForImport();
    return importStagedFiles(staged);
  }

  Future<ImportResult?> importStagedFiles(List<StagedImportFile> staged) async {
    if (staged.isEmpty) return null;
    final res = await batchImportUseCase.importFiles(
      boxId: boxId,
      files: staged,
      parentFolderId: _state.currentFolderId,
    );
    await load();
    return res;
  }

  Future<bool> exportItem(String itemId) =>
      vaultRepository.shareItems(boxId: boxId, itemIds: [itemId]);

  Future<void> deleteItem(String itemId) async {
    await vaultRepository.deleteItems(boxId: boxId, itemIds: [itemId]);
    await load();
  }

  Future<Uint8List?> loadThumbnail(String itemId) =>
      vaultRepository.loadThumbnail(boxId, itemId);

  void cancelImport() => batchImportUseCase.cancel();

  void _onRepositoryChanged() {
    if (_disposed) return;
    if (box?.isUnlocked == true) {
      final rev = vaultRepository.metadataRevision(boxId);
      if (rev == _lastMetadataRevision) {
        // Unrelated box changed; skip redundant reload and rebuild.
        return;
      }
      _lastMetadataRevision = rev;
      _scheduleMetadataReload();
    } else {
      // Wipe all decrypted names, folders, collections, and search queries on lock.
      _invalidateVisibleCache();
      _lastMetadataRevision = -1;
      _state = const BoxBrowserState();
      _safeNotify();
    }
  }

  Future<void> _scheduleMetadataReload() async {
    if (_reloadingMetadata) {
      _pendingMetadataReload = true;
      return;
    }
    _reloadingMetadata = true;
    try {
      do {
        _pendingMetadataReload = false;
        await load(showSpinner: false);
      } while (_pendingMetadataReload && !_disposed && box?.isUnlocked == true);
    } finally {
      _reloadingMetadata = false;
    }
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    vaultRepository.removeListener(_onRepositoryChanged);
    super.dispose();
  }
}
