import '../../core/models/vault_models.dart';
import '../repositories/vault_repository.dart';

/// Validates folder-tree invariants (preventing moving a folder into itself or
/// any descendant) and executes atomic batch moves and collection updates.
class MoveAndOrganizeItemsUseCase {
  const MoveAndOrganizeItemsUseCase({required this.vaultRepository});

  final VaultRepository vaultRepository;

  /// Moves [itemIds] into [targetFolderId] (`null` = box root), throwing a
  /// [StateError] if any selected folder would create a cycle.
  Future<void> moveItems({
    required String boxId,
    required List<String> itemIds,
    required String? targetFolderId,
  }) async {
    if (itemIds.isEmpty) return;
    if (targetFolderId != null) {
      if (itemIds.contains(targetFolderId)) {
        throw StateError('Cannot move a folder into itself.');
      }
      final tree = await vaultRepository.listFolderTree(boxId);
      final ancestors = _ancestorsOf(tree, targetFolderId);
      for (final id in itemIds) {
        if (ancestors.contains(id)) {
          throw StateError('Cannot move a folder into one of its subfolders.');
        }
      }
    }
    await vaultRepository.moveItems(
      boxId: boxId,
      itemIds: itemIds,
      targetFolderId: targetFolderId,
    );
  }

  Future<void> toggleCollectionMembership({
    required String boxId,
    required Iterable<String> itemIds,
    required String collectionId,
    required bool member,
  }) {
    return vaultRepository.setItemsInCollection(
      boxId: boxId,
      itemIds: itemIds,
      collectionId: collectionId,
      member: member,
    );
  }

  Set<String> _ancestorsOf(List<VaultFolderNode> roots, String targetId) {
    final path = <String>[];
    bool dfs(List<VaultFolderNode> nodes) {
      for (final node in nodes) {
        if (node.id == targetId) return true;
        path.add(node.id);
        if (dfs(node.children)) return true;
        path.removeLast();
      }
      return false;
    }

    dfs(roots);
    return path.toSet();
  }
}
