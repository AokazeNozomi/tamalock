import 'dart:io';
import 'dart:typed_data';

import '../crypto/chunked_cipher_v2.dart';
import '../crypto/pq_crypto.dart';
import '../crypto/vault_uuid.dart';
import '../models/vault_models.dart';
import '../vault/metadata_log.dart';
import '../vault/vault_index.dart';
import 'box_lock_coordinator.dart';
import 'bundle_paths.dart';
import '../io/file_handles.dart';
import 'vault_blob_repository.dart';

/// Handles encrypted folder and item CRUD, streaming imports with SHA-256
/// deduplication, random-access range reading, and atomic streaming export.
final class BoxItemStore {
  BoxItemStore({required this.coordinator});

  final BoxLockCoordinator coordinator;

  BundlePaths get _paths => coordinator.paths;
  VaultBlobRepository get _blobs => coordinator.blobs;

  Future<void> Function(File sourceFile)? debugBeforeEncrypt;

  Future<VaultFolderRecord> createFolder({
    required String boxId,
    required String name,
    String? parentFolderId,
  }) {
    return coordinator.commitLocked(boxId, (session) {
      final folderId = VaultUuid.generateV4();
      final ts = session.clock.tick();
      return (
        [
          UpsertFolderOp(
            opId: VaultUuid.generateV4(),
            timestamp: ts,
            targetId: folderId,
            name: name,
            parentFolderId: parentFolderId,
            createdAtMs: ts.wallMs,
          ),
        ],
        () => session.index.folderById(folderId)!,
      );
    });
  }

  Future<VaultFolderRecord> renameOrMoveFolder({
    required String boxId,
    required String folderId,
    String? newName,
    String? newParentFolderId,
    bool updateParent = false,
  }) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return coordinator.withBoxLock(safeId, () async {
      final session = coordinator.requireUnlocked(safeId);
      final existing = session.index.folderById(folderId);
      if (existing == null) {
        throw VaultCryptoException(
          'folder_not_found',
          'Folder $folderId not found.',
        );
      }
      if (updateParent && newParentFolderId != null) {
        if (newParentFolderId == folderId ||
            session.index
                .collectDescendants(folderId)
                .folderIds
                .contains(newParentFolderId)) {
          throw const VaultCryptoException(
            'invalid_move',
            'Cannot move a folder into itself or a descendant.',
          );
        }
      }
      await coordinator.commitOpsUnlocked(session, [
        UpsertFolderOp(
          opId: VaultUuid.generateV4(),
          timestamp: session.clock.tick(),
          targetId: folderId,
          name: newName ?? existing.name,
          parentFolderId: updateParent
              ? newParentFolderId
              : existing.parentFolderId,
          createdAtMs: existing.createdAtMs,
        ),
      ]);
      return session.index.folderById(folderId)!;
    });
  }

  /// Recursively tombstones [folderId] and all descendant folders, items, and
  /// subtitles, deleting their encrypted blobs from disk inside the box lock.
  Future<void> deleteFolder({
    required String boxId,
    required String folderId,
  }) => deleteItems(boxId: boxId, itemIds: [folderId]);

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
  }) async {
    final result = await importBytesChecked(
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
    return result.record;
  }

  /// Imports [bytes] while skipping exact-content duplicates across the entire
  /// unlocked box (unless [attachedToItemId] marks this item as a sidecar).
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
  }) => coordinator.withSharedBundleDir(boxId, () async {
    final session = coordinator.requireUnlocked(boxId);
    coordinator.requireActiveSession(session);
    final contentSha256 = await ChunkedCipherV2.computeBytesSha256(bytes);
    if (attachedToItemId == null) {
      final existing = await _findOrBackfillDuplicate(
        session: session,
        sha256: contentSha256,
        sizeBytes: bytes.length,
      );
      if (existing != null) {
        return (record: existing, isDuplicate: true);
      }
    }
    coordinator.requireActiveSession(session);
    final bundleDir = session.bundleDir;
    final itemId = VaultUuid.generateV4();
    final keyCopy = Uint8List.fromList(session.masterKey);
    try {
      await _blobs.writeItemBytes(
        bundleDir: bundleDir,
        masterKey: keyCopy,
        itemId: itemId,
        plaintext: bytes,
        chunkSize: chunkSize,
        assertActive: () => coordinator.requireActiveSession(session),
      );
    } catch (_) {
      await coordinator.safeDeleteItemBlobs(
        bundleDir,
        session.thumbCache,
        itemId,
      );
      rethrow;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
    if (!coordinator.isSessionCurrent(session)) {
      await coordinator.safeDeleteItemBlobs(
        bundleDir,
        session.thumbCache,
        itemId,
      );
      throw VaultCryptoException(
        'box_locked',
        'Box ${session.boxId} is locked.',
      );
    }
    return _finalizeImportedItemChecked(
      session: session,
      bundleDir: bundleDir,
      itemId: itemId,
      sizeBytes: bytes.length,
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
      contentSha256: contentSha256,
    );
  });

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
  }) async {
    final result = await importFileChecked(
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
    return result.record;
  }

  /// Streams and imports [sourceFile] while skipping exact-content duplicates
  /// across the entire unlocked box (unless [attachedToItemId] marks this item
  /// as a sidecar). Uses a single-pass encrypt+hash commit to prevent TOCTOU
  /// drift between pre-check and encryption.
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
  }) => coordinator.withSharedBundleDir(boxId, () async {
    final session = coordinator.requireUnlocked(boxId);
    coordinator.requireActiveSession(session);
    final precheck = await ChunkedCipherV2.computeFileSha256(
      sourceFile,
      assertActive: () => coordinator.requireActiveSession(session),
    );
    if (attachedToItemId == null) {
      final existing = await _findOrBackfillDuplicate(
        session: session,
        sha256: precheck.sha256,
        sizeBytes: precheck.sizeBytes,
      );
      if (existing != null) {
        return (record: existing, isDuplicate: true);
      }
    }
    coordinator.requireActiveSession(session);
    final bundleDir = session.bundleDir;
    final itemId = VaultUuid.generateV4();
    if (debugBeforeEncrypt != null) {
      await debugBeforeEncrypt!(sourceFile);
    }
    final keyCopy = Uint8List.fromList(session.masterKey);
    final ({ChunkedHeaderV2 header, String contentSha256}) encrypted;
    try {
      encrypted = await _blobs.writeItemFileWithHash(
        bundleDir: bundleDir,
        masterKey: keyCopy,
        itemId: itemId,
        sourceFile: sourceFile,
        chunkSize: chunkSize,
        assertActive: () => coordinator.requireActiveSession(session),
      );
    } catch (_) {
      await coordinator.safeDeleteItemBlobs(
        bundleDir,
        session.thumbCache,
        itemId,
      );
      rethrow;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
    if (!coordinator.isSessionCurrent(session)) {
      await coordinator.safeDeleteItemBlobs(
        bundleDir,
        session.thumbCache,
        itemId,
      );
      throw VaultCryptoException(
        'box_locked',
        'Box ${session.boxId} is locked.',
      );
    }
    final actualSha256 = encrypted.contentSha256;
    final actualSize = encrypted.header.plaintextSize;
    if (attachedToItemId == null &&
        (actualSha256 != precheck.sha256 || actualSize != precheck.sizeBytes)) {
      final VaultItemRecord? existing;
      try {
        existing = await _findOrBackfillDuplicate(
          session: session,
          sha256: actualSha256,
          sizeBytes: actualSize,
        );
      } catch (_) {
        await coordinator.safeDeleteItemBlobs(
          bundleDir,
          session.thumbCache,
          itemId,
        );
        rethrow;
      }
      if (existing != null) {
        await coordinator.safeDeleteItemBlobs(
          bundleDir,
          session.thumbCache,
          itemId,
        );
        return (record: existing, isDuplicate: true);
      }
    }
    return _finalizeImportedItemChecked(
      session: session,
      bundleDir: bundleDir,
      itemId: itemId,
      sizeBytes: actualSize,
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
      contentSha256: actualSha256,
    );
  });

  /// Streams and imports an item directly from [readRange] without creating
  /// plaintext temp files, deduplicating across the unlocked box (unless
  /// [attachedToItemId] marks a sidecar).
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
  }) => coordinator.withSharedBundleDir(boxId, () async {
    final session = coordinator.requireUnlocked(boxId);
    void checkActive() {
      coordinator.requireActiveSession(session);
      assertActive?.call();
    }

    checkActive();
    final normalizedKnownSha = knownContentSha256?.trim().toLowerCase();
    if (attachedToItemId == null &&
        normalizedKnownSha != null &&
        normalizedKnownSha.isNotEmpty) {
      final existing = await _findOrBackfillDuplicate(
        session: session,
        sha256: normalizedKnownSha,
        sizeBytes: plaintextSize,
      );
      if (existing != null) {
        checkActive();
        return (record: existing, isDuplicate: true);
      }
    }
    checkActive();
    final bundleDir = session.bundleDir;
    final itemId = VaultUuid.generateV4();
    final keyCopy = Uint8List.fromList(session.masterKey);
    final ({ChunkedHeaderV2 header, String contentSha256}) encrypted;
    try {
      encrypted = await _blobs.writeItemFromReaderWithHash(
        bundleDir: bundleDir,
        masterKey: keyCopy,
        itemId: itemId,
        plaintextSize: plaintextSize,
        readRange: readRange,
        chunkSize: chunkSize,
        assertActive: checkActive,
      );
    } catch (_) {
      await coordinator.safeDeleteItemBlobs(
        bundleDir,
        session.thumbCache,
        itemId,
      );
      rethrow;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
    if (!coordinator.isSessionCurrent(session)) {
      await coordinator.safeDeleteItemBlobs(
        bundleDir,
        session.thumbCache,
        itemId,
      );
      throw VaultCryptoException(
        'box_locked',
        'Box ${session.boxId} is locked.',
      );
    }
    try {
      checkActive();
    } catch (_) {
      await coordinator.safeDeleteItemBlobs(
        bundleDir,
        session.thumbCache,
        itemId,
      );
      rethrow;
    }
    final actualSha256 = encrypted.contentSha256;
    final actualSize = encrypted.header.plaintextSize;
    final matchesPrecheck =
        normalizedKnownSha != null &&
        normalizedKnownSha.isNotEmpty &&
        actualSha256 == normalizedKnownSha &&
        actualSize == plaintextSize;
    if (attachedToItemId == null && !matchesPrecheck) {
      final VaultItemRecord? existing;
      try {
        existing = await _findOrBackfillDuplicate(
          session: session,
          sha256: actualSha256,
          sizeBytes: actualSize,
        );
      } catch (_) {
        await coordinator.safeDeleteItemBlobs(
          bundleDir,
          session.thumbCache,
          itemId,
        );
        rethrow;
      }
      if (existing != null) {
        await coordinator.safeDeleteItemBlobs(
          bundleDir,
          session.thumbCache,
          itemId,
        );
        checkActive();
        return (record: existing, isDuplicate: true);
      }
    }
    return _finalizeImportedItemChecked(
      session: session,
      bundleDir: bundleDir,
      itemId: itemId,
      sizeBytes: actualSize,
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
      contentSha256: actualSha256,
      assertActive: assertActive,
    );
  });

  Future<VaultItemRecord> renameOrMoveItem({
    required String boxId,
    required String itemId,
    String? newName,
    String? newParentFolderId,
    bool updateParent = false,
  }) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return coordinator.withBoxLock(safeId, () async {
      final session = coordinator.requireUnlocked(safeId);
      final existing = session.index.itemById(itemId);
      if (existing == null) {
        throw VaultCryptoException('item_not_found', 'Item $itemId not found.');
      }
      await coordinator.commitOpsUnlocked(session, [
        existing.toUpsertOp(
          opId: VaultUuid.generateV4(),
          timestamp: session.clock.tick(),
          name: newName,
          parentFolderId: newParentFolderId,
          updateParent: updateParent,
        ),
      ]);
      return session.index.itemById(itemId)!;
    });
  }

  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) => coordinator.withSharedBundleDir(boxId, () async {
    final session = coordinator.requireUnlocked(boxId);
    final file = _paths.itemFile(session.bundleDir, itemId);
    final header = await ChunkedCipherV2.readHeaderFromFile(
      file,
      expectedItemUuid: itemId,
    );
    return header.plaintextSize;
  });

  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) => coordinator.withSharedBundleDir(boxId, () async {
    final session = coordinator.requireUnlocked(boxId);
    coordinator.requireActiveSession(session);
    final keyCopy = Uint8List.fromList(session.masterKey);
    try {
      final bytes = await _blobs.readItemBytes(
        bundleDir: session.bundleDir,
        masterKey: keyCopy,
        itemId: itemId,
        maxPlaintextBytes: maxPlaintextBytes,
      );
      if (!coordinator.isSessionCurrent(session)) {
        PqCrypto.zeroize(bytes);
        coordinator.requireActiveSession(session);
      }
      return bytes;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
  });

  Future<Uint8List> readItemRange({
    required String boxId,
    required String itemId,
    required int offset,
    required int length,
  }) => coordinator.withSharedBundleDir(boxId, () async {
    final session = coordinator.requireUnlocked(boxId);
    coordinator.requireActiveSession(session);
    final keyCopy = Uint8List.fromList(session.masterKey);
    try {
      final bytes = await _blobs.readItemRange(
        bundleDir: session.bundleDir,
        masterKey: keyCopy,
        itemId: itemId,
        offset: offset,
        length: length,
      );
      if (!coordinator.isSessionCurrent(session)) {
        PqCrypto.zeroize(bytes);
        coordinator.requireActiveSession(session);
      }
      return bytes;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
  });

  /// Opens a persistent streaming [TamalockItemRangeReader] for [itemId].
  Future<TamalockItemRangeReader> openItemRangeReader({
    required String boxId,
    required String itemId,
  }) => coordinator.withSharedBundleDir(boxId, () async {
    final safeItemId = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    final session = coordinator.requireUnlocked(boxId);
    coordinator.requireActiveSession(session);
    final file = _paths.itemFile(session.bundleDir, safeItemId);
    final keyCopy = Uint8List.fromList(session.masterKey);
    RegularFileReader? fileReader;
    ItemCipherContext? ctx;
    try {
      coordinator.requireActiveSession(session);
      try {
        fileReader = await NativeFileHandles.openRegularFileReadOnly(file);
      } on BoundedFileReadException catch (e) {
        throw VaultCryptoException(
          'corrupted_container',
          'Refusing to read symlinked, missing, or non-regular item blob: ${e.message}',
        );
      }
      final fileLength = await fileReader.length();
      await fileReader.setPosition(0);
      final header = ChunkedHeaderV2.deserialize(
        await fileReader.read(ChunkedHeaderV2.headerSize),
      );
      if (header.itemUuid.toLowerCase() != safeItemId.toLowerCase()) {
        throw const VaultCryptoException(
          'authentication_failed',
          'Encrypted blob UUID does not match requested item.',
        );
      }
      if (fileLength != header.expectedEncryptedSize) {
        throw const VaultCryptoException(
          'corrupted_container',
          'Encrypted file length mismatch.',
        );
      }
      ctx = await ItemCipherContext.derive(
        masterKey: keyCopy,
        itemUuid: header.itemUuid,
      );
      coordinator.requireActiveSession(session);
      final reader = TamalockItemRangeReader(
        session,
        () => coordinator.requireActiveSession(session),
        fileReader,
        fileLength,
        header,
        ctx,
      );
      session.registerRangeReader(reader);
      fileReader = null;
      ctx = null;
      return reader;
    } finally {
      PqCrypto.zeroize(keyCopy);
      ctx?.dispose();
      try {
        await fileReader?.close();
      } catch (_) {}
    }
  });

  /// Moves multiple items (and any folder IDs included in [itemIds]) to
  /// [newParentFolderId] in a single atomic `.tmm` write.
  Future<void> moveItems({
    required String boxId,
    required Iterable<String> itemIds,
    required String? newParentFolderId,
  }) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return coordinator.withBoxLock(safeId, () async {
      final session = coordinator.requireUnlocked(safeId);
      final ops = <VaultMetaOp>[];
      final seen = <String>{};
      for (final id in itemIds) {
        if (!seen.add(id)) continue;
        final folder = session.index.folderById(id);
        if (folder != null) {
          if (folder.parentFolderId == newParentFolderId ||
              folder.id == newParentFolderId) {
            continue;
          }
          if (newParentFolderId != null &&
              session.index
                  .collectDescendants(folder.id)
                  .folderIds
                  .contains(newParentFolderId)) {
            continue;
          }
          ops.add(
            UpsertFolderOp(
              opId: VaultUuid.generateV4(),
              timestamp: session.clock.tick(),
              targetId: folder.id,
              name: folder.name,
              parentFolderId: newParentFolderId,
              createdAtMs: folder.createdAtMs,
            ),
          );
          continue;
        }
        final existing = session.index.itemById(id);
        if (existing == null || existing.parentFolderId == newParentFolderId) {
          continue;
        }
        ops.add(
          existing.toUpsertOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            parentFolderId: newParentFolderId,
            updateParent: true,
          ),
        );
      }
      if (ops.isEmpty) return;
      await coordinator.commitOpsUnlocked(session, ops);
    });
  }

  /// Moves multiple folders to [newParentFolderId] in a single atomic `.tmm`
  /// write, skipping self/descendant cycles.
  Future<void> moveFolders({
    required String boxId,
    required Iterable<String> folderIds,
    required String? newParentFolderId,
  }) => moveItems(
    boxId: boxId,
    itemIds: folderIds,
    newParentFolderId: newParentFolderId,
  );

  /// Deletes multiple items (and any folder IDs with their recursive
  /// descendants) and attached subtitles in a single atomic `.tmm` write.
  Future<void> deleteItems({
    required String boxId,
    required Iterable<String> itemIds,
  }) async {
    final ids = itemIds.toList(growable: false);
    if (ids.isEmpty) return;
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    await coordinator.withBoxLock(safeId, () async {
      final session = coordinator.requireUnlocked(safeId);
      final folderIdsToDelete = <String>{};
      final itemIdsToDelete = <String>{};
      for (final id in ids) {
        if (session.index.folderById(id) != null) {
          final desc = session.index.collectDescendants(id);
          folderIdsToDelete.addAll(desc.folderIds);
          itemIdsToDelete.addAll(desc.itemIds);
        } else {
          itemIdsToDelete.add(id);
        }
      }
      itemIdsToDelete.addAll(
        session.index.collectAttachedItems(itemIdsToDelete),
      );
      final subsById = <String, SubtitleTrackRecord>{};
      for (final itemId in itemIdsToDelete) {
        for (final s in session.index.subtitlesForItem(itemId)) {
          subsById[s.subId] = s;
        }
      }
      final ops = <VaultMetaOp>[
        for (final fId in folderIdsToDelete)
          DeleteFolderOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: fId,
          ),
        for (final itemId in itemIdsToDelete)
          DeleteItemOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: itemId,
          ),
        for (final s in subsById.values)
          AttachSubtitleTrackOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: s.subId,
            itemId: s.itemId,
            label: s.label,
            languageCode: s.languageCode,
            format: s.format,
            source: s.source,
            deleted: true,
          ),
      ];
      if (ops.isNotEmpty) {
        await coordinator.commitOpsUnlocked(session, ops);
      }
      for (final itemId in itemIdsToDelete) {
        await _blobs.deleteItemBlobs(
          bundleDir: session.bundleDir,
          cache: session.thumbCache,
          itemId: itemId,
        );
      }
      for (final subId in subsById.keys) {
        await _blobs.deleteSubtitleBlob(
          bundleDir: session.bundleDir,
          subId: subId,
        );
      }
    });
  }

  /// Recursively tombstones multiple folders and all descendant folders, items,
  /// and subtitles in a single atomic `.tmm` write.
  Future<void> deleteFolders({
    required String boxId,
    required Iterable<String> folderIds,
  }) => deleteItems(boxId: boxId, itemIds: folderIds);

  /// Streams decryption of an item to [destFile] in bounded 256 KiB slices
  /// from a single open file handle using a single derived [ItemCipherContext]
  /// and an atomic temporary file.
  Future<void> decryptItemToFile({
    required String boxId,
    required String itemId,
    required File destFile,
    bool Function()? isCancelled,
  }) => coordinator.withSharedBundleDir(boxId, () async {
    void checkCancelled() {
      if (isCancelled?.call() == true) {
        throw const VaultCryptoException(
          'operation_cancelled',
          'Decryption cancelled.',
        );
      }
    }

    final session = coordinator.requireUnlocked(boxId);
    coordinator.requireActiveSession(session);
    checkCancelled();
    final encryptedFile = _paths.itemFile(session.bundleDir, itemId);
    if (await FileSystemEntity.isLink(destFile.path)) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Refusing to overwrite symlinked destination path.',
      );
    }
    checkCancelled();
    await destFile.parent.create(recursive: true);
    coordinator.requireActiveSession(session);
    checkCancelled();
    final keyCopy = Uint8List.fromList(session.masterKey);
    final tmpFile = File('${destFile.path}.tmp.${VaultUuid.generateV4()}');
    RegularFileReader? reader;
    ExclusivePrivateFileWriter? writer;
    ItemCipherContext? ctx;
    var committed = false;
    try {
      coordinator.requireActiveSession(session);
      checkCancelled();
      try {
        reader = await NativeFileHandles.openRegularFileReadOnly(encryptedFile);
      } on BoundedFileReadException catch (e) {
        throw VaultCryptoException(
          'corrupted_container',
          'Refusing to decrypt symlinked, missing, or non-regular item blob: ${e.message}',
        );
      }
      writer = await NativeFileHandles.openExclusivePrivateFile(tmpFile.path);
      final fileLen = await reader.length();
      await reader.setPosition(0);
      final header = ChunkedHeaderV2.deserialize(
        await reader.read(ChunkedHeaderV2.headerSize),
      );
      if (header.itemUuid.toLowerCase() != itemId.toLowerCase()) {
        throw const VaultCryptoException(
          'authentication_failed',
          'Encrypted blob UUID does not match requested item.',
        );
      }
      ctx = await ItemCipherContext.derive(
        masterKey: keyCopy,
        itemUuid: header.itemUuid,
      );
      if (header.plaintextSize == 0) {
        coordinator.requireActiveSession(session);
        checkCancelled();
        await ChunkedCipherV2.readRangeFromRegularFile(
          reader: reader,
          fileLength: fileLen,
          cachedContext: ctx,
          offset: 0,
          length: 0,
          cachedHeader: header,
          expectedItemUuid: itemId,
        );
      } else {
        var offset = 0;
        const chunkBytes = 256 * 1024;
        while (offset < header.plaintextSize) {
          coordinator.requireActiveSession(session);
          checkCancelled();
          final len = (header.plaintextSize - offset) < chunkBytes
              ? (header.plaintextSize - offset)
              : chunkBytes;
          final slice = await ChunkedCipherV2.readRangeFromRegularFile(
            reader: reader,
            fileLength: fileLen,
            cachedContext: ctx,
            offset: offset,
            length: len,
            cachedHeader: header,
            expectedItemUuid: itemId,
          );
          if (slice.isEmpty) {
            throw const VaultCryptoException(
              'corrupted_container',
              'Unexpected empty decrypted slice before EOF.',
            );
          }
          try {
            coordinator.requireActiveSession(session);
            checkCancelled();
            await writer.writeFrom(slice);
          } finally {
            PqCrypto.zeroize(slice);
          }
          offset += slice.length;
        }
      }
      await writer.flush();
      await writer.close();
      writer = null;
      coordinator.requireActiveSession(session);
      checkCancelled();
      if (await FileSystemEntity.isLink(destFile.path)) {
        throw const VaultCryptoException(
          'corrupted_container',
          'Refusing to overwrite symlinked destination path.',
        );
      }
      NativeFileHandles.setPrivatePermissions(tmpFile.path);
      await NativeFileHandles.replaceAtomically(tmpFile, destFile);
      committed = true;
    } finally {
      ctx?.dispose();
      PqCrypto.zeroize(keyCopy);
      try {
        await reader?.close();
      } catch (_) {}
      if (!committed) {
        try {
          await writer?.close();
        } catch (_) {}
        if (await tmpFile.exists()) {
          try {
            await tmpFile.delete();
          } catch (_) {}
        }
      }
    }
  });

  Future<VaultItemRecord?> _findOrBackfillDuplicate({
    required UnlockedBoxSession session,
    required String sha256,
    required int sizeBytes,
  }) async {
    coordinator.requireActiveSession(session);
    final normalized = sha256.trim().toLowerCase();
    final existing = session.index.findActiveByContentSha256(normalized);
    if (existing != null) return existing;

    final candidates = session.index.activeLegacyItemsBySize(sizeBytes);
    for (final candidate in candidates) {
      coordinator.requireActiveSession(session);
      final keyCopy = Uint8List.fromList(session.masterKey);
      final String computed;
      try {
        computed = await _blobs.computeItemSha256(
          bundleDir: session.bundleDir,
          masterKey: keyCopy,
          itemId: candidate.id,
          assertActive: () => coordinator.requireActiveSession(session),
        );
      } finally {
        PqCrypto.zeroize(keyCopy);
      }
      final backfilled = await coordinator.withBoxLock(session.boxId, () async {
        coordinator.requireActiveSession(session);
        final current = session.index.itemById(candidate.id);
        if (current == null || current.attachedToItemId != null) {
          return null;
        }
        if (current.contentSha256 == null &&
            current.sizeBytes == candidate.sizeBytes) {
          await coordinator.commitOpsUnlocked(session, [
            current.toUpsertOp(
              opId: VaultUuid.generateV4(),
              timestamp: session.clock.tick(),
              contentSha256: computed,
            ),
          ]);
        }
        return session.index.itemById(candidate.id);
      });
      if (backfilled != null &&
          backfilled.attachedToItemId == null &&
          computed == normalized) {
        return backfilled;
      }
    }
    return null;
  }

  Future<ImportedItemResult> _finalizeImportedItemChecked({
    required UnlockedBoxSession session,
    required Directory bundleDir,
    required String itemId,
    required int sizeBytes,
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
    required String contentSha256,
    void Function()? assertActive,
  }) async {
    void checkActive() {
      coordinator.requireActiveSession(session);
      assertActive?.call();
    }

    var committed = false;
    try {
      checkActive();
      final hasThumb = thumbnailBytes != null && thumbnailBytes.isNotEmpty;
      if (hasThumb) {
        final keyCopy = Uint8List.fromList(session.masterKey);
        try {
          await _blobs.writeThumbnail(
            bundleDir: bundleDir,
            masterKey: keyCopy,
            cache: session.thumbCache,
            itemId: itemId,
            thumbnailBytes: thumbnailBytes,
            assertActive: checkActive,
          );
        } finally {
          PqCrypto.zeroize(keyCopy);
        }
        checkActive();
      }
      final result = await coordinator.commitLocked<ImportedItemResult>(
        session.boxId,
        (active) {
          assertActive?.call();
          if (attachedToItemId == null) {
            final winner = active.index.findActiveByContentSha256(
              contentSha256,
            );
            if (winner != null) {
              return (
                const <VaultMetaOp>[],
                () => (record: winner, isDuplicate: true),
              );
            }
          }
          final ts = active.clock.tick();
          return (
            [
              UpsertItemOp(
                opId: VaultUuid.generateV4(),
                timestamp: ts,
                targetId: itemId,
                itemKind: kind.wireValue,
                name: name,
                mimeType: mimeType,
                sizeBytes: sizeBytes,
                createdAtMs: ts.wallMs,
                parentFolderId: parentFolderId,
                width: width,
                height: height,
                durationSeconds: durationSeconds,
                hasThumbnail: hasThumb,
                attachedToItemId: attachedToItemId,
                exif: exif,
                contentSha256: contentSha256.toLowerCase(),
              ),
            ],
            () => (record: active.index.itemById(itemId)!, isDuplicate: false),
          );
        },
        expectedSession: session,
        expectedBundleDir: bundleDir,
      );
      committed = true;
      if (result.isDuplicate) {
        await coordinator.safeDeleteItemBlobs(
          bundleDir,
          session.thumbCache,
          itemId,
        );
      }
      return result;
    } catch (_) {
      if (!committed) {
        await coordinator.safeDeleteItemBlobs(
          bundleDir,
          session.thumbCache,
          itemId,
        );
      }
      rethrow;
    }
  }
}
