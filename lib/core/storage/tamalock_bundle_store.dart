import 'dart:io';
import 'dart:typed_data';

import 'package:meta/meta.dart' show visibleForTesting;

import '../crypto/chunked_cipher_v2.dart';
import '../crypto/pq_crypto.dart';
import '../crypto/vault_manifest.dart';
import '../crypto/vault_uuid.dart';
import '../models/vault_models.dart';
import '../vault/vault_index.dart';
import 'biometric_seed_store.dart';
import 'box_item_store.dart';
import 'box_lifecycle_store.dart';
import 'box_lock_coordinator.dart';
import 'box_metadata_mutator.dart';
import 'box_sidecar_store.dart';
import 'bundle_paths.dart';
import 'vault_blob_repository.dart';
import 'vault_key_slot_manager.dart';
import 'vault_metadata_store.dart';

export 'box_lock_coordinator.dart'
    show
        ImportedItemResult,
        TamalockItemRangeReader,
        UnlockedBoxSession,
        VaultItemRangeReader;

/// Primary cross-platform Dart `.tamalock` v2 facade composing
/// [BoxLockCoordinator], [BoxLifecycleStore], [BoxItemStore],
/// [BoxMetadataMutator], and [BoxSidecarStore] with zero plaintext on disk.
final class TamalockBundleStore {
  TamalockBundleStore({
    required Directory localRootDir,
    Directory? iCloudRootDir,
    Directory? syncedRootDir,
    required String deviceId,
    BiometricPqSeedStore? biometricStore,
    this.defaultArgon2Params = const Argon2idParams(),
    this.thumbCacheMaxBytes = 64 * 1024 * 1024,
  }) : deviceId = VaultUuid.requireSafeId(deviceId, fieldName: 'deviceId'),
       paths = BundlePaths(
         localRootDir: localRootDir,
         iCloudRootDir: iCloudRootDir,
         syncedRootDir: syncedRootDir,
       ),
       biometricStore = biometricStore ?? InMemoryBiometricPqSeedStore() {
    blobs = VaultBlobRepository(paths);
    keySlots = VaultKeySlotManager(
      paths: paths,
      biometricStore: this.biometricStore,
    );
    metadataStore = VaultMetadataStore(paths: paths, deviceId: this.deviceId);
    lockCoordinator = BoxLockCoordinator(
      deviceId: this.deviceId,
      paths: paths,
      blobs: blobs,
      metadataStore: metadataStore,
      thumbCacheMaxBytes: thumbCacheMaxBytes,
    );
    lifecycle = BoxLifecycleStore(
      coordinator: lockCoordinator,
      keySlots: keySlots,
      defaultArgon2Params: defaultArgon2Params,
    );
    items = BoxItemStore(coordinator: lockCoordinator);
    metadata = BoxMetadataMutator(coordinator: lockCoordinator);
    sidecars = BoxSidecarStore(coordinator: lockCoordinator);
  }

  final String deviceId;
  final BundlePaths paths;
  late final VaultBlobRepository blobs;
  late final VaultKeySlotManager keySlots;
  late final VaultMetadataStore metadataStore;
  final BiometricPqSeedStore biometricStore;
  final Argon2idParams defaultArgon2Params;
  final int thumbCacheMaxBytes;

  late final BoxLockCoordinator lockCoordinator;
  late final BoxLifecycleStore lifecycle;
  late final BoxItemStore items;
  late final BoxMetadataMutator metadata;
  late final BoxSidecarStore sidecars;

  @visibleForTesting
  Future<void> Function(File sourceFile)? get debugBeforeEncrypt =>
      items.debugBeforeEncrypt;

  @visibleForTesting
  set debugBeforeEncrypt(Future<void> Function(File sourceFile)? fn) =>
      items.debugBeforeEncrypt = fn;

  @visibleForTesting
  Future<void> Function()? get debugBeforeWriteTrickplayCommit =>
      sidecars.debugBeforeWriteTrickplayCommit;

  @visibleForTesting
  set debugBeforeWriteTrickplayCommit(Future<void> Function()? fn) =>
      sidecars.debugBeforeWriteTrickplayCommit = fn;

  void updateSyncedRootDir(Directory? dir) => paths.updateSyncedRootDir(dir);

  Future<List<VaultManifestV2>> listManifests() => lifecycle.listManifests();

  bool isUnlocked(String boxId) => lockCoordinator.isUnlocked(boxId);

  UnlockedBoxSession requireUnlocked(String boxId) =>
      lockCoordinator.requireUnlocked(boxId);

  Future<UnlockedBoxSession> createBox({
    required String name,
    String? password,
    bool enableBiometricPq = false,
    StorageMode storageLocation = StorageMode.local,
    Argon2idParams? argon2Params,
  }) => lifecycle.createBox(
    name: name,
    password: password,
    enableBiometricPq: enableBiometricPq,
    storageLocation: storageLocation,
    argon2Params: argon2Params,
  );

  Future<UnlockedBoxSession> unlockWithPassword({
    required String boxId,
    required String password,
  }) => lifecycle.unlockWithPassword(boxId: boxId, password: password);

  Future<UnlockedBoxSession> unlockWithBiometric({
    required String boxId,
    String reason = 'Unlock Tamalock',
  }) => lifecycle.unlockWithBiometric(boxId: boxId, reason: reason);

  Future<void> syncMetadataLogs(String boxId) =>
      lifecycle.syncMetadataLogs(boxId);

  void lockBox(String boxId) => lockCoordinator.lockBox(boxId);

  void lockAllBoxes() => lockCoordinator.lockAllBoxes();

  Future<void> changePassword({
    required String boxId,
    required String currentPassword,
    required String newPassword,
    Argon2idParams? argon2Params,
  }) => lifecycle.changePassword(
    boxId: boxId,
    currentPassword: currentPassword,
    newPassword: newPassword,
    argon2Params: argon2Params,
  );

  Future<void> setBiometricEnabled({
    required String boxId,
    required bool enabled,
  }) => lifecycle.setBiometricEnabled(boxId: boxId, enabled: enabled);

  Future<DecryptedBoxHeader> renameBox({
    required String boxId,
    required String newName,
  }) => lifecycle.renameBox(boxId: boxId, newName: newName);

  Future<DecryptedBoxHeader> setBoxStorageLocation({
    required String boxId,
    required StorageMode storageLocation,
  }) => lifecycle.setBoxStorageLocation(
    boxId: boxId,
    storageLocation: storageLocation,
  );

  Future<int> bundleSizeBytes(String boxId) => lifecycle.bundleSizeBytes(boxId);

  Future<VaultManifestV2> openExistingBox({
    required Directory sourceBundleDir,
    StorageMode storageLocation = StorageMode.local,
  }) => lifecycle.openExistingBox(
    sourceBundleDir: sourceBundleDir,
    storageLocation: storageLocation,
  );

  Future<void> deleteBox(String boxId) => lifecycle.deleteBox(boxId);

  Future<VaultFolderRecord> createFolder({
    required String boxId,
    required String name,
    String? parentFolderId,
  }) => items.createFolder(
    boxId: boxId,
    name: name,
    parentFolderId: parentFolderId,
  );

  Future<VaultFolderRecord> renameOrMoveFolder({
    required String boxId,
    required String folderId,
    String? newName,
    String? newParentFolderId,
    bool updateParent = false,
  }) => items.renameOrMoveFolder(
    boxId: boxId,
    folderId: folderId,
    newName: newName,
    newParentFolderId: newParentFolderId,
    updateParent: updateParent,
  );

  Future<void> deleteFolder({
    required String boxId,
    required String folderId,
  }) => items.deleteFolder(boxId: boxId, folderId: folderId);

  Future<VaultItemRecord> importBytes({
    required String boxId,
    required Uint8List bytes,
    required String name,
    required VaultItemKind kind,
    required String mimeType,
    String? parentFolderId,
    int? width,
    int? height,
    double? durationSeconds,
    Uint8List? thumbnailBytes,
    String? attachedToItemId,
    Map<String, dynamic> exif = const {},
    int chunkSize = ChunkedHeaderV2.defaultChunkSize,
  }) => items.importBytes(
    boxId: boxId,
    bytes: bytes,
    name: name,
    kind: kind,
    mimeType: mimeType,
    parentFolderId: parentFolderId,
    width: width,
    height: height,
    durationSeconds: durationSeconds,
    thumbnailBytes: thumbnailBytes,
    attachedToItemId: attachedToItemId,
    exif: exif,
    chunkSize: chunkSize,
  );

  Future<ImportedItemResult> importBytesChecked({
    required String boxId,
    required Uint8List bytes,
    required String name,
    required VaultItemKind kind,
    required String mimeType,
    String? parentFolderId,
    int? width,
    int? height,
    double? durationSeconds,
    Uint8List? thumbnailBytes,
    String? attachedToItemId,
    Map<String, dynamic> exif = const {},
    int chunkSize = ChunkedHeaderV2.defaultChunkSize,
  }) => items.importBytesChecked(
    boxId: boxId,
    bytes: bytes,
    name: name,
    kind: kind,
    mimeType: mimeType,
    parentFolderId: parentFolderId,
    width: width,
    height: height,
    durationSeconds: durationSeconds,
    thumbnailBytes: thumbnailBytes,
    attachedToItemId: attachedToItemId,
    exif: exif,
    chunkSize: chunkSize,
  );

  Future<VaultItemRecord> importFile({
    required String boxId,
    required File sourceFile,
    required String name,
    required VaultItemKind kind,
    required String mimeType,
    String? parentFolderId,
    int? width,
    int? height,
    double? durationSeconds,
    Uint8List? thumbnailBytes,
    String? attachedToItemId,
    Map<String, dynamic> exif = const {},
    int chunkSize = ChunkedHeaderV2.defaultChunkSize,
  }) => items.importFile(
    boxId: boxId,
    sourceFile: sourceFile,
    name: name,
    kind: kind,
    mimeType: mimeType,
    parentFolderId: parentFolderId,
    width: width,
    height: height,
    durationSeconds: durationSeconds,
    thumbnailBytes: thumbnailBytes,
    attachedToItemId: attachedToItemId,
    exif: exif,
    chunkSize: chunkSize,
  );

  Future<ImportedItemResult> importFileChecked({
    required String boxId,
    required File sourceFile,
    required String name,
    required VaultItemKind kind,
    required String mimeType,
    String? parentFolderId,
    int? width,
    int? height,
    double? durationSeconds,
    Uint8List? thumbnailBytes,
    String? attachedToItemId,
    Map<String, dynamic> exif = const {},
    int chunkSize = ChunkedHeaderV2.defaultChunkSize,
  }) => items.importFileChecked(
    boxId: boxId,
    sourceFile: sourceFile,
    name: name,
    kind: kind,
    mimeType: mimeType,
    parentFolderId: parentFolderId,
    width: width,
    height: height,
    durationSeconds: durationSeconds,
    thumbnailBytes: thumbnailBytes,
    attachedToItemId: attachedToItemId,
    exif: exif,
    chunkSize: chunkSize,
  );

  Future<ImportedItemResult> importFromReaderChecked({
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
    String? attachedToItemId,
    Map<String, dynamic> exif = const {},
    String? knownContentSha256,
    int chunkSize = ChunkedHeaderV2.defaultChunkSize,
    void Function()? assertActive,
  }) => items.importFromReaderChecked(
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
    attachedToItemId: attachedToItemId,
    exif: exif,
    knownContentSha256: knownContentSha256,
    chunkSize: chunkSize,
    assertActive: assertActive,
  );

  Future<VaultItemRecord> renameOrMoveItem({
    required String boxId,
    required String itemId,
    String? newName,
    String? newParentFolderId,
    bool updateParent = false,
  }) => items.renameOrMoveItem(
    boxId: boxId,
    itemId: itemId,
    newName: newName,
    newParentFolderId: newParentFolderId,
    updateParent: updateParent,
  );

  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) => items.readItemPlaintextSize(boxId: boxId, itemId: itemId);

  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) => items.readItemBytes(
    boxId: boxId,
    itemId: itemId,
    maxPlaintextBytes: maxPlaintextBytes,
  );

  Future<Uint8List> readItemRange({
    required String boxId,
    required String itemId,
    required int offset,
    required int length,
  }) => items.readItemRange(
    boxId: boxId,
    itemId: itemId,
    offset: offset,
    length: length,
  );

  Future<TamalockItemRangeReader> openItemRangeReader({
    required String boxId,
    required String itemId,
  }) => items.openItemRangeReader(boxId: boxId, itemId: itemId);

  Future<void> moveItems({
    required String boxId,
    required Iterable<String> itemIds,
    required String? newParentFolderId,
  }) => items.moveItems(
    boxId: boxId,
    itemIds: itemIds,
    newParentFolderId: newParentFolderId,
  );

  Future<void> moveFolders({
    required String boxId,
    required Iterable<String> folderIds,
    required String? newParentFolderId,
  }) => items.moveFolders(
    boxId: boxId,
    folderIds: folderIds,
    newParentFolderId: newParentFolderId,
  );

  Future<void> setItemsCollections({
    required String boxId,
    required Map<String, Set<String>> itemCollectionIds,
  }) => metadata.setItemsCollections(
    boxId: boxId,
    itemCollectionIds: itemCollectionIds,
  );

  Future<void> deleteItems({
    required String boxId,
    required Iterable<String> itemIds,
  }) => items.deleteItems(boxId: boxId, itemIds: itemIds);

  Future<void> deleteFolders({
    required String boxId,
    required Iterable<String> folderIds,
  }) => items.deleteFolders(boxId: boxId, folderIds: folderIds);

  Future<void> decryptItemToFile({
    required String boxId,
    required String itemId,
    required File destFile,
    bool Function()? isCancelled,
  }) => items.decryptItemToFile(
    boxId: boxId,
    itemId: itemId,
    destFile: destFile,
    isCancelled: isCancelled,
  );

  Future<Uint8List?> readThumbnail({
    required String boxId,
    required String itemId,
  }) => sidecars.readThumbnail(boxId: boxId, itemId: itemId);

  Future<void> writeTrickplay({
    required String boxId,
    required String itemId,
    required Uint8List trickplayBytes,
  }) => sidecars.writeTrickplay(
    boxId: boxId,
    itemId: itemId,
    trickplayBytes: trickplayBytes,
  );

  Future<Uint8List?> readTrickplay({
    required String boxId,
    required String itemId,
  }) => sidecars.readTrickplay(boxId: boxId, itemId: itemId);

  Future<SubtitleTrackRecord> attachSubtitle({
    required String boxId,
    required String itemId,
    required Uint8List subtitleBytes,
    required String label,
    required String languageCode,
    required String format,
    String source = 'imported',
  }) => sidecars.attachSubtitle(
    boxId: boxId,
    itemId: itemId,
    subtitleBytes: subtitleBytes,
    label: label,
    languageCode: languageCode,
    format: format,
    source: source,
  );

  Future<Uint8List> readSubtitleBytes({
    required String boxId,
    required String subId,
  }) => sidecars.readSubtitleBytes(boxId: boxId, subId: subId);

  Future<VaultCollectionRecord> upsertCollection({
    required String boxId,
    String? collectionId,
    required String name,
  }) => metadata.upsertCollection(
    boxId: boxId,
    collectionId: collectionId,
    name: name,
  );

  Future<void> deleteCollection({
    required String boxId,
    required String collectionId,
  }) => metadata.deleteCollection(boxId: boxId, collectionId: collectionId);

  Future<void> setItemCollections({
    required String boxId,
    required String itemId,
    required Set<String> collectionIds,
  }) => metadata.setItemCollections(
    boxId: boxId,
    itemId: itemId,
    collectionIds: collectionIds,
  );

  Future<void> upsertReadingProgress({
    required String boxId,
    required String itemId,
    required int pageIndex,
    required int totalPages,
    String readingDirection = 'rtl',
    String layoutMode = 'auto',
    bool offsetFirstPage = true,
  }) => metadata.upsertReadingProgress(
    boxId: boxId,
    itemId: itemId,
    pageIndex: pageIndex,
    totalPages: totalPages,
    readingDirection: readingDirection,
    layoutMode: layoutMode,
    offsetFirstPage: offsetFirstPage,
  );

  Future<void> upsertMediaProgress({
    required String boxId,
    required String itemId,
    required int positionMilliseconds,
    required int durationMilliseconds,
    double playbackRate = 1.0,
    String? audioTrackId,
    String? primarySubtitleId,
    String? secondarySubtitleId,
    int? lastOpenedAtMilliseconds,
  }) => metadata.upsertMediaProgress(
    boxId: boxId,
    itemId: itemId,
    positionMilliseconds: positionMilliseconds,
    durationMilliseconds: durationMilliseconds,
    playbackRate: playbackRate,
    audioTrackId: audioTrackId,
    primarySubtitleId: primarySubtitleId,
    secondarySubtitleId: secondarySubtitleId,
    lastOpenedAtMilliseconds: lastOpenedAtMilliseconds,
  );

  Future<PageBookmarkRecord> upsertPageBookmark({
    required String boxId,
    String? bookmarkId,
    required String itemId,
    required int pageIndex,
    String? chapterLabel,
    String? note,
  }) => metadata.upsertPageBookmark(
    boxId: boxId,
    bookmarkId: bookmarkId,
    itemId: itemId,
    pageIndex: pageIndex,
    chapterLabel: chapterLabel,
    note: note,
  );

  Future<void> deletePageBookmark({
    required String boxId,
    required String bookmarkId,
    required String itemId,
    required int pageIndex,
  }) => metadata.deletePageBookmark(
    boxId: boxId,
    bookmarkId: bookmarkId,
    itemId: itemId,
    pageIndex: pageIndex,
  );

  Future<void> setWideSpreadOverride({
    required String boxId,
    required String itemId,
    required int pageIndex,
    required bool isWideSpread,
  }) => metadata.setWideSpreadOverride(
    boxId: boxId,
    itemId: itemId,
    pageIndex: pageIndex,
    isWideSpread: isWideSpread,
  );

  Future<void> setManualOrder({
    required String boxId,
    required String? parentFolderId,
    required List<String> orderedIds,
  }) => metadata.setManualOrder(
    boxId: boxId,
    parentFolderId: parentFolderId,
    orderedIds: orderedIds,
  );

  Future<ClipBookmarkRecord> upsertClipBookmark({
    required String boxId,
    String? clipId,
    required String itemId,
    required int startMs,
    int? endMs,
    required String label,
    bool isLooping = false,
  }) => metadata.upsertClipBookmark(
    boxId: boxId,
    clipId: clipId,
    itemId: itemId,
    startMs: startMs,
    endMs: endMs,
    label: label,
    isLooping: isLooping,
  );

  Future<void> deleteClipBookmark({
    required String boxId,
    required String clipId,
    required String itemId,
  }) =>
      metadata.deleteClipBookmark(boxId: boxId, clipId: clipId, itemId: itemId);
}
