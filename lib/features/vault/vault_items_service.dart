import 'dart:io';
import 'dart:typed_data';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../app/i18n/strings.g.dart';
import '../../core/crypto/pq_crypto.dart';
import '../../core/models/vault_models.dart';
import '../../core/storage/export_filename_sanitizer.dart';
import '../../core/io/file_handles.dart';
import '../../platform/tamalock_platform_bridge.dart';
import '../../platform/vault_external_drag_exporter.dart'
    show ExternalDragVaultSource;
import '../../platform/import_staging_cleaner.dart';
import 'box_catalog_controller.dart';
import 'staged_media_metadata_enricher.dart';
import 'vault_providers.dart';
import 'vault_record_mapper.dart';

part 'vault_items_service.g.dart';

/// Narrow vault service for items, folders, cycle-checked moves, collections,
/// RAM search, imports, clipboard reads, shares, and external drag-out export.
class VaultItemsService implements ExternalDragVaultSource {
  const VaultItemsService({required this._catalog, required this._bridge});

  final BoxCatalogController _catalog;
  final TamalockPlatformBridge _bridge;

  @override
  bool isBoxUnlocked(String boxId) =>
      _catalog.storeOrNull?.isUnlocked(boxId) == true;

  @override
  Stream<String?> get onBoxLocked => _catalog.onBoxLocking;

  @override
  VaultItem? findItem(String boxId, String itemId) {
    final store = _catalog.storeOrNull;
    if (store == null || !store.isUnlocked(boxId)) return null;
    final session = store.requireUnlocked(boxId);
    final folder = session.index.folderById(itemId);
    if (folder != null) {
      return VaultRecordMapper.folderToVaultItem(folder);
    }
    final rec = session.index.itemById(itemId);
    if (rec == null) return null;
    return VaultRecordMapper.itemFromRecord(rec, session.index);
  }

  @override
  Future<List<VaultItem>> listItems({
    required String boxId,
    String? parentFolderId,
  }) async {
    final session = _catalog.requireStore.requireUnlocked(boxId);
    final folders = session.index.childFolders(parentFolderId);
    final items = session.index.childItems(parentFolderId);
    return [
      for (final f in folders) VaultRecordMapper.folderToVaultItem(f),
      for (final item in items)
        VaultRecordMapper.itemFromRecord(item, session.index),
    ];
  }

  Future<List<VaultFolderNode>> listFolderTree(
    String boxId, {
    BrowserSortMode sortMode = BrowserSortMode.newest,
  }) async {
    final session = _catalog.requireStore.requireUnlocked(boxId);
    return VaultRecordMapper.buildFolderTree(session.index, sortMode: sortMode);
  }

  List<String> manualOrderForFolder(String boxId, String? parentFolderId) {
    final store = _catalog.storeOrNull;
    if (store == null || !store.isUnlocked(boxId)) return const [];
    return store
        .requireUnlocked(boxId)
        .index
        .manualOrderForFolder(parentFolderId);
  }

  Future<void> setManualOrder({
    required String boxId,
    required String? parentFolderId,
    required List<String> orderedIds,
  }) async {
    await _catalog.requireStore.setManualOrder(
      boxId: boxId,
      parentFolderId: parentFolderId,
      orderedIds: orderedIds,
    );
    _catalog.bumpMetadataRevision(boxId);
  }

  Future<VaultItem> createFolder({
    required String boxId,
    required String name,
    String? parentFolderId,
    bool deferRefresh = false,
  }) async {
    final record = await _catalog.requireStore.createFolder(
      boxId: boxId,
      name: name,
      parentFolderId: parentFolderId,
    );
    _catalog.bumpMetadataRevision(boxId);
    if (!deferRefresh) {
      await _catalog.refreshBoxes();
    }
    return VaultRecordMapper.folderToVaultItem(record);
  }

  Future<VaultItem> renameItem({
    required String boxId,
    required String itemId,
    required String name,
  }) async {
    final store = _catalog.requireStore;
    final session = store.requireUnlocked(boxId);
    if (session.index.folderById(itemId) != null) {
      final f = await store.renameOrMoveFolder(
        boxId: boxId,
        folderId: itemId,
        newName: name,
      );
      _catalog.bumpMetadataRevision(boxId);
      return VaultRecordMapper.folderToVaultItem(f);
    }
    final rec = await store.renameOrMoveItem(
      boxId: boxId,
      itemId: itemId,
      newName: name,
    );
    _catalog.bumpMetadataRevision(boxId);
    return VaultRecordMapper.itemFromRecord(rec, session.index);
  }

  /// Moves [itemIds] into [targetFolderId] (`null` = box root), throwing a
  /// [StateError] if moving any selected folder would create a cycle.
  Future<void> moveItems({
    required String boxId,
    required List<String> itemIds,
    required String? targetFolderId,
  }) async {
    if (itemIds.isEmpty) return;
    if (targetFolderId != null) {
      if (itemIds.contains(targetFolderId)) {
        throw StateError(t.vault.errors.moveFolderIntoSelf);
      }
      final tree = await listFolderTree(boxId);
      final ancestors = _ancestorsOf(tree, targetFolderId);
      for (final id in itemIds) {
        if (ancestors.contains(id)) {
          throw StateError(t.vault.errors.moveFolderIntoSubfolder);
        }
      }
    }
    final store = _catalog.requireStore;
    store.requireUnlocked(boxId);
    await store.moveItems(
      boxId: boxId,
      itemIds: itemIds,
      newParentFolderId: targetFolderId,
    );
    _catalog.bumpMetadataRevision(boxId);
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

  Future<void> deleteItem({required String boxId, required String itemId}) =>
      deleteItems(boxId: boxId, itemIds: [itemId]);

  Future<void> deleteItems({
    required String boxId,
    required List<String> itemIds,
  }) async {
    final store = _catalog.requireStore;
    store.requireUnlocked(boxId);
    await store.deleteItems(boxId: boxId, itemIds: itemIds);
    _catalog.bumpMetadataRevision(boxId);
    await _catalog.refreshBoxes();
  }

  @override
  Future<void> decryptItemToFile({
    required String boxId,
    required String itemId,
    required File destFile,
    bool Function()? isCancelled,
  }) => _catalog.requireStore.decryptItemToFile(
    boxId: boxId,
    itemId: itemId,
    destFile: destFile,
    isCancelled: isCancelled,
  );

  Future<List<VaultSearchHit>> searchBox({
    required String boxId,
    required String query,
  }) async {
    final store = _catalog.storeOrNull;
    if (store == null || !store.isUnlocked(boxId)) return const [];
    return VaultRecordMapper.searchIndex(
      store.requireUnlocked(boxId).index,
      query,
    );
  }

  List<VaultCollection> collectionsForBox(String boxId) {
    final store = _catalog.storeOrNull;
    if (store == null || !store.isUnlocked(boxId)) return const [];
    return VaultRecordMapper.collectionsFromIndex(
      store.requireUnlocked(boxId).index,
    );
  }

  Set<String> collectionIdsForItem(String boxId, String itemId) {
    final store = _catalog.storeOrNull;
    if (store == null || !store.isUnlocked(boxId)) return const {};
    return store.requireUnlocked(boxId).index.collectionIdsForItem(itemId);
  }

  Future<VaultCollection> createCollection({
    required String boxId,
    required String name,
  }) async {
    final rec = await _catalog.requireStore.upsertCollection(
      boxId: boxId,
      name: name.trim(),
    );
    _catalog.bumpMetadataRevision(boxId);
    return VaultCollection(id: rec.id, name: rec.name);
  }

  Future<VaultCollection> renameCollection({
    required String boxId,
    required String collectionId,
    required String name,
  }) async {
    final store = _catalog.requireStore;
    final rec = await store.upsertCollection(
      boxId: boxId,
      collectionId: collectionId,
      name: name.trim(),
    );
    _catalog.bumpMetadataRevision(boxId);
    final counts = store.requireUnlocked(boxId).index.collectionItemCounts();
    return VaultCollection(
      id: rec.id,
      name: rec.name,
      itemCount: counts[rec.id] ?? 0,
    );
  }

  Future<void> deleteCollection({
    required String boxId,
    required String collectionId,
  }) async {
    await _catalog.requireStore.deleteCollection(
      boxId: boxId,
      collectionId: collectionId,
    );
    _catalog.bumpMetadataRevision(boxId);
  }

  Future<void> setItemsInCollection({
    required String boxId,
    required Iterable<String> itemIds,
    required String collectionId,
    required bool member,
  }) async {
    final store = _catalog.requireStore;
    final session = store.requireUnlocked(boxId);
    final updates = <String, Set<String>>{};
    for (final itemId in itemIds) {
      final current = Set<String>.from(
        session.index.collectionIdsForItem(itemId),
      );
      if (member) {
        current.add(collectionId);
      } else {
        current.remove(collectionId);
      }
      updates[itemId] = current;
    }
    await store.setItemsCollections(boxId: boxId, itemCollectionIds: updates);
    _catalog.bumpMetadataRevision(boxId);
  }

  Future<List<StagedImportFile>> pickPhotosForImport({
    required bool deleteOriginals,
  }) => _bridge.pickPhotos(deleteOriginals: deleteOriginals);

  Future<List<StagedImportFile>> captureFromCameraForImport() =>
      _bridge.captureFromCamera();

  Future<List<StagedImportFile>> pickFilesForImport() => _bridge.pickFiles();

  Future<List<StagedImportFile>> readClipboardForImport() =>
      _bridge.readClipboardForImport();

  Future<({VaultItem item, bool isDuplicate})> importStagedFileDetailed({
    required String boxId,
    required StagedImportFile file,
    String? parentFolderId,
    bool deferRefresh = false,
  }) async {
    final store = _catalog.requireStore;
    final source = File(file.path);
    EnrichedStagedMedia? enriched;
    try {
      enriched = await StagedMediaMetadataEnricher.enrich(
        file: file,
        source: source,
      );
      final result = await store.importFileChecked(
        boxId: boxId,
        sourceFile: source,
        name: file.name,
        kind: file.kind,
        mimeType: file.mimeType,
        parentFolderId: parentFolderId,
        width: enriched.width,
        height: enriched.height,
        durationSeconds: file.durationSeconds,
        thumbnailBytes: enriched.thumbnailBytes,
        exif: enriched.exif,
      );
      final session = store.requireUnlocked(boxId);
      if (!result.isDuplicate) {
        _catalog.bumpMetadataRevision(boxId);
        if (!deferRefresh) {
          await _catalog.refreshBoxes();
        }
      }
      return (
        item: VaultRecordMapper.itemFromRecord(result.record, session.index),
        isDuplicate: result.isDuplicate,
      );
    } finally {
      enriched?.dispose();
      if (file.deleteStagingFileAfterImport) {
        await ImportStagingCleaner.cleanupRemainingStagedFiles([file]);
      }
    }
  }

  Future<VaultItem> importStagedFile({
    required String boxId,
    required StagedImportFile file,
    String? parentFolderId,
    bool deferRefresh = false,
  }) async => (await importStagedFileDetailed(
    boxId: boxId,
    file: file,
    parentFolderId: parentFolderId,
    deferRefresh: deferRefresh,
  )).item;

  /// Streams and imports an item directly from [readRange] without creating
  /// plaintext temp files, preserving metadata and deduplicating by SHA-256.
  Future<({VaultItem item, bool isDuplicate})> importItemFromReaderDetailed({
    required String boxId,
    required int plaintextSize,
    required Future<Uint8List> Function(int offset, int length) readRange,
    required String name,
    required VaultItemKind kind,
    required String mimeType,
    String? parentFolderId,
    int? width,
    int? height,
    double? durationSeconds,
    Uint8List? thumbnailBytes,
    Map<String, dynamic> exif = const {},
    String? knownContentSha256,
    bool deferRefresh = false,
    void Function()? assertActive,
  }) async {
    final store = _catalog.requireStore;
    final result = await store.importFromReaderChecked(
      boxId: boxId,
      plaintextSize: plaintextSize,
      readRange: readRange,
      name: name,
      kind: kind,
      mimeType: mimeType,
      parentFolderId: parentFolderId,
      width: width,
      height: height,
      durationSeconds: durationSeconds,
      thumbnailBytes: thumbnailBytes,
      exif: exif,
      knownContentSha256: knownContentSha256,
      assertActive: assertActive,
    );
    final session = store.requireUnlocked(boxId);
    if (!result.isDuplicate) {
      _catalog.bumpMetadataRevision(boxId);
      if (!deferRefresh) {
        await _catalog.refreshBoxes();
      }
    }
    return (
      item: VaultRecordMapper.itemFromRecord(result.record, session.index),
      isDuplicate: result.isDuplicate,
    );
  }

  Future<bool> deletePhotoAssets(List<String> assetIds) =>
      _bridge.deletePhotoAssets(assetIds);

  Future<bool> shareItems({
    required String boxId,
    required List<String> itemIds,
  }) async {
    final store = _catalog.requireStore;
    final session = store.requireUnlocked(boxId);
    final shareDir = await Directory.systemTemp.createTemp('tamalock_share_');
    NativeFileHandles.setPrivatePermissions(shareDir.path, isDirectory: true);
    final paths = <String>[];
    final usedNames = <String>{};
    final nextSuffixByStem = <String, int>{};
    try {
      for (var idx = 0; idx < itemIds.length; idx++) {
        if (session.isDisposed || !store.isUnlocked(boxId)) {
          throw VaultCryptoException(
            'box_locked',
            'Box $boxId locked during export.',
          );
        }
        final id = itemIds[idx];
        final rec = session.index.itemById(id);
        if (rec == null) continue;
        final unique = ExportFilenameSanitizer.uniqueSanitizedExportFilename(
          rec.name,
          usedNames,
          fallback: 'item_${idx + 1}',
          maxUtf8Bytes: 180,
          nextSuffixByStem: nextSuffixByStem,
        );
        final dest = File('${shareDir.path}/$unique');
        await store.decryptItemToFile(boxId: boxId, itemId: id, destFile: dest);
        if (session.isDisposed || !store.isUnlocked(boxId)) {
          throw VaultCryptoException(
            'box_locked',
            'Box $boxId locked during export.',
          );
        }
        paths.add(dest.path);
      }
      if (paths.isEmpty) {
        await shareDir.delete(recursive: true);
        return false;
      }
      if (session.isDisposed || !store.isUnlocked(boxId)) {
        throw VaultCryptoException(
          'box_locked',
          'Box $boxId locked before share sheet.',
        );
      }
      return await _bridge.shareStagedFiles(
        paths: paths,
        cleanupDirPath: shareDir.path,
      );
    } catch (_) {
      if (await shareDir.exists()) {
        try {
          await shareDir.delete(recursive: true);
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<bool> exportDecryptedBytes({
    required String name,
    required Uint8List bytes,
  }) => _bridge.shareDecryptedFiles([(name: name, bytes: bytes)]);
}

@Riverpod(keepAlive: true)
VaultItemsService vaultItemsService(Ref ref) => VaultItemsService(
  catalog: ref.watch(boxCatalogControllerProvider.notifier),
  bridge: ref.watch(platformBridgeProvider),
);
