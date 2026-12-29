import 'package:dart_mappable/dart_mappable.dart';

import '../../core/models/vault_models.dart';

export '../../core/models/vault_models.dart' show BrowserSortMode;

part 'box_browser_model.mapper.dart';

@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class FolderCrumb with FolderCrumbMappable {
  const FolderCrumb({required this.id, required this.name});

  final String id;
  final String name;
}

@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class BoxBrowserState with BoxBrowserStateMappable {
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
    this.searchResults = const [],
    this.searchResultFolderPaths = const {},
    this.isLoading = true,
    this.errorMessage,
    this.folderTransitionDirection = 0,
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
  final List<VaultItem> searchResults;
  final Map<String, List<String>> searchResultFolderPaths;
  final bool isLoading;
  final String? errorMessage;
  final int folderTransitionDirection;

  String? get currentFolderId =>
      folderStack.isEmpty ? null : folderStack.last.id;
  FolderCrumb? get currentFolder =>
      folderStack.isEmpty ? null : folderStack.last;
  FolderCrumb? get parentFolder =>
      folderStack.length >= 2 ? folderStack[folderStack.length - 2] : null;
  bool get isSelectionMode => selectedIds.isNotEmpty;
}
