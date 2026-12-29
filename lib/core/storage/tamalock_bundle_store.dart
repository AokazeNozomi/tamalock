import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../crypto/chunked_cipher_v2.dart';
import '../crypto/pq_crypto.dart';
import '../crypto/vault_manifest.dart';
import '../crypto/vault_uuid.dart';
import '../vault/metadata_log.dart';
import '../vault/vault_index.dart';
import 'atomic_file_io.dart';
import 'biometric_seed_store.dart';
import 'bundle_paths.dart';
import 'vault_blob_repository.dart';
import 'vault_key_slot_manager.dart';
import 'vault_metadata_store.dart';

/// Outcome of a deduplication-checked import into a `.tamalock` v2 box.
typedef ImportedItemResult = ({VaultItemRecord record, bool isDuplicate});

/// Unlocked in-memory session for a single `.tamalock` v2 box.
final class UnlockedBoxSession {
  UnlockedBoxSession({
    required this.boxId,
    required this.bundleDir,
    required this.masterKey,
    required this.manifest,
    required this.header,
    required this.localOps,
    required this.clock,
    required this.index,
    required this.thumbCache,
  });

  final String boxId;
  Directory bundleDir;
  final Uint8List masterKey;
  VaultManifestV2 manifest;
  DecryptedBoxHeader header;
  List<VaultMetaOp> localOps;
  final HlcClock clock;
  final VaultIndexInMemory index;
  final RamThumbnailLruCache thumbCache;
  final Set<TamalockItemRangeReader> _openRangeReaders = {};
  bool _disposed = false;

  bool get isDisposed => _disposed;

  void _registerRangeReader(TamalockItemRangeReader reader) {
    if (_disposed) {
      reader._revokeOnSessionLock();
      return;
    }
    _openRangeReaders.add(reader);
  }

  void _unregisterRangeReader(TamalockItemRangeReader reader) {
    _openRangeReaders.remove(reader);
  }

  void wipeAndDispose() {
    _disposed = true;
    final readers = _openRangeReaders.toList(growable: false);
    _openRangeReaders.clear();
    for (final reader in readers) {
      reader._revokeOnSessionLock();
    }
    PqCrypto.zeroize(masterKey);
    localOps.clear();
    index.wipe();
    thumbCache.wipe();
  }
}

/// Persistent streaming random-access reader for a single encrypted `.tmi`
/// item blob.
///
/// Opens ONE [RandomAccessFile], validates the `TML2` header ONCE, derives the
/// per-item [ItemCipherContext] ONCE, and offloads every range decryption to
/// [CryptoWorker]. Automatically closes and zeroizes its derived keys whenever
/// the parent [UnlockedBoxSession] is locked or disposed.
final class TamalockItemRangeReader {
  TamalockItemRangeReader._(
    this._session,
    this._assertSessionActive,
    this._reader,
    this._fileLength,
    this._header,
    this._context,
  );

  final UnlockedBoxSession _session;
  final void Function() _assertSessionActive;
  final RegularFileReader _reader;
  final int _fileLength;
  final ChunkedHeaderV2 _header;
  final ItemCipherContext _context;

  bool _closed = false;
  bool _revokedByLock = false;
  bool _rafClosed = false;
  Future<void> _rafQueue = Future<void>.value();

  int get plaintextSize => _header.plaintextSize;

  bool get isClosed => _closed;

  Future<T> _serializeRaf<T>(Future<T> Function() fn) {
    final previous = _rafQueue;
    final completer = Completer<void>();
    _rafQueue = completer.future;

    Future<T> run() async {
      try {
        await previous;
        return await fn();
      } finally {
        completer.complete();
      }
    }

    return run();
  }

  void _ensureOpenAndActive() {
    _assertSessionActive();
    if (_revokedByLock) {
      throw VaultCryptoException(
        'box_locked',
        'Box ${_session.boxId} is locked.',
      );
    }
    if (_closed || _context.isDisposed) {
      throw const VaultCryptoException(
        'reader_closed',
        'TamalockItemRangeReader has been closed.',
      );
    }
  }

  Future<Uint8List> readRange({
    required int offset,
    required int length,
  }) async {
    _ensureOpenAndActive();
    final Uint8List bytes;
    try {
      bytes = await ChunkedCipherV2.readRangeFromRegularFile(
        reader: _reader,
        fileLength: _fileLength,
        cachedContext: _context,
        offset: offset,
        length: length,
        cachedHeader: _header,
        expectedItemUuid: _header.itemUuid,
        serializeRead: (doRead) => _serializeRaf(() {
          _ensureOpenAndActive();
          return doRead();
        }),
      );
    } on VaultCryptoException catch (e) {
      if (e.code == 'context_disposed') {
        _ensureOpenAndActive();
      }
      rethrow;
    }
    try {
      _ensureOpenAndActive();
    } catch (_) {
      PqCrypto.zeroize(bytes);
      rethrow;
    }
    return bytes;
  }

  void _revokeOnSessionLock() {
    _revokedByLock = true;
    _closed = true;
    _context.dispose();
    unawaited(_closeRafQueued());
  }

  Future<void> _closeRafQueued() {
    return _serializeRaf(() async {
      if (_rafClosed) return;
      _rafClosed = true;
      try {
        await _reader.close();
      } catch (_) {}
    });
  }

  Future<void> close() async {
    if (!_closed) {
      _closed = true;
      _session._unregisterRangeReader(this);
      _context.dispose();
    }
    await _closeRafQueued();
  }
}

/// Primary cross-platform Dart `.tamalock` v2 coordinator composing
/// [BundlePaths], [VaultBlobRepository], [BiometricPqSeedStore], and
/// [VaultIndexInMemory] with zero plaintext on disk.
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
    keySlots = VaultKeySlotManager(paths: paths, biometricStore: this.biometricStore);
    metadataStore = VaultMetadataStore(paths: paths, deviceId: this.deviceId);
  }

  void updateSyncedRootDir(Directory? dir) {
    paths.updateSyncedRootDir(dir);
  }

  final String deviceId;
  final BundlePaths paths;
  late final VaultBlobRepository blobs;
  late final VaultKeySlotManager keySlots;
  late final VaultMetadataStore metadataStore;
  final BiometricPqSeedStore biometricStore;
  final Argon2idParams defaultArgon2Params;
  final int thumbCacheMaxBytes;

  @visibleForTesting
  Future<void> Function(File sourceFile)? debugBeforeEncrypt;

  final Map<String, UnlockedBoxSession> _unlocked = {};
  final Map<String, Future<void>> _boxLocks = {};
  int _globalLockEpoch = 0;
  final Map<String, int> _boxLockEpochs = {};

  /// Serializes per-box metadata/manifest mutations in strict FIFO order so
  /// concurrent CRDT writes and key-slot updates cannot overwrite each other.
  Future<T> _withBoxLock<T>(String boxId, Future<T> Function() fn) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    final previous = _boxLocks[safeId] ?? Future<void>.value();
    final completer = Completer<void>();
    final current = completer.future;
    _boxLocks[safeId] = current;

    Future<T> run() async {
      try {
        await previous;
        return await fn();
      } finally {
        completer.complete();
        if (identical(_boxLocks[safeId], current)) {
          unawaited(_boxLocks.remove(safeId));
        }
      }
    }

    return run();
  }

  void _requireActiveSession(UnlockedBoxSession session) {
    if (session.isDisposed || !identical(_unlocked[session.boxId], session)) {
      throw VaultCryptoException('box_locked', 'Box ${session.boxId} is locked.');
    }
  }

  Future<void> _safeDeleteItemBlobs(
    Directory bundleDir,
    RamThumbnailLruCache cache,
    String itemId,
  ) async {
    try {
      await blobs.deleteItemBlobs(
        bundleDir: bundleDir,
        cache: cache,
        itemId: itemId,
      );
    } catch (_) {}
  }

  Future<void> _safeDeleteSubtitleBlob(
    Directory bundleDir,
    String subId,
  ) async {
    try {
      await blobs.deleteSubtitleBlob(bundleDir: bundleDir, subId: subId);
    } catch (_) {}
  }

  /// Discovers all valid `.tamalock` v2 manifests across local and iCloud roots.
  Future<List<VaultManifestV2>> listManifests() async {
    final seen = <String>{};
    final out = <VaultManifestV2>[];
    for (final root in paths.searchRoots) {
      if (!await root.exists()) continue;
      await for (final entity in root.list(followLinks: false)) {
        if (entity is! Directory || !entity.path.endsWith('.tamalock')) continue;
        final dirName = entity.uri.pathSegments
            .where((s) => s.isNotEmpty)
            .last
            .replaceFirst(RegExp(r'\.tamalock$'), '')
            .toLowerCase();
        final mf = paths.manifestFile(entity);
        try {
          final manifest = VaultManifestV2.decodeBytes(
            await BundlePaths.readManifestBytesBounded(mf),
          );
          if (manifest.boxId.toLowerCase() != dirName) continue;
          if (seen.add(manifest.boxId)) out.add(manifest);
        } on FormatException {
          // Skip corrupt or partially-synced manifest files.
        } on VaultCryptoException {
          // Skip incompatible, missing, symlinked, or oversized manifest files.
        } on TypeError {
          // Skip structurally malformed manifest files.
        }
      }
    }
    return out;
  }

  bool isUnlocked(String boxId) =>
      _unlocked.containsKey(VaultUuid.requireSafeId(boxId, fieldName: 'boxId'));

  UnlockedBoxSession requireUnlocked(String boxId) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    final session = _unlocked[safeId];
    if (session == null) {
      throw VaultCryptoException('box_locked', 'Box $safeId is locked.');
    }
    return session;
  }

  // -------------------------------------------------------------------------
  // Box Lifecycle: Create, Unlock, Lock, Rotate Password, Biometrics, Export
  // -------------------------------------------------------------------------

  Future<UnlockedBoxSession> createBox({
    required String name,
    String? password,
    bool enableBiometricPq = false,
    String storageLocation = 'local',
    Argon2idParams? argon2Params,
  }) async {
    if (name.trim().isEmpty) {
      throw const VaultCryptoException(
        'invalid_argument',
        'Box name cannot be empty.',
      );
    }
    final hasPassword = password != null && password.isNotEmpty;
    if (!hasPassword && !enableBiometricPq) {
      throw const VaultCryptoException(
        'invalid_argument',
        'Box must have a password or biometric unlock enabled.',
      );
    }
    final boxId = VaultUuid.generateV4();
    final startGlobalEpoch = _globalLockEpoch;
    final masterKey = PqCrypto.generateMasterKey();
    final now = DateTime.now().toUtc();
    final header = DecryptedBoxHeader(
      name: name.trim(),
      storageLocation: storageLocation,
      createdAt: now,
      updatedAt: now,
    );

    final slots = <VaultKeySlot>[];
    try {
      if (hasPassword) {
        slots.add(
          await keySlots.buildPasswordSlot(
            boxId: boxId,
            masterKey: masterKey,
            password: password,
            params: argon2Params ?? defaultArgon2Params,
          ),
        );
      }
      if (enableBiometricPq) {
        slots.add(
          await keySlots.buildBiometricPqSlot(
            boxId: boxId,
            masterKey: masterKey,
          ),
        );
      }

      final sealedHeader = await VaultManifestV2.sealHeader(
        header: header,
        masterKey: masterKey,
        boxId: boxId,
      );
      final manifest = VaultManifestV2(
        boxId: boxId,
        slots: slots,
        encryptedHeader: sealedHeader,
      );

      final dir = paths.bundleDir(boxId, storageLocation: storageLocation);
      if (_globalLockEpoch != startGlobalEpoch ||
          (_boxLockEpochs[boxId] ?? 0) != 0) {
        throw VaultCryptoException('box_locked', 'Box $boxId locked during creation.');
      }
      var dirCreated = false;
      try {
        await paths.ensureBundleStructure(dir);
        dirCreated = true;
        await BundlePaths.atomicWrite(
          paths.manifestFile(dir),
          manifest.encodeBytes(),
        );
        await metadataStore.writeInitialLog(
          bundleDir: dir,
          boxId: boxId,
          masterKey: masterKey,
        );

        final session = UnlockedBoxSession(
          boxId: boxId,
          bundleDir: dir,
          masterKey: masterKey,
          manifest: manifest,
          header: header,
          localOps: <VaultMetaOp>[],
          clock: HlcClock(deviceId: deviceId),
          index: VaultIndexInMemory(),
          thumbCache: RamThumbnailLruCache(maxBytes: thumbCacheMaxBytes),
        );
        if (_globalLockEpoch != startGlobalEpoch ||
            (_boxLockEpochs[boxId] ?? 0) != 0) {
          session.wipeAndDispose();
          throw VaultCryptoException('box_locked', 'Box $boxId locked during creation.');
        }
        _unlocked[boxId] = session;
        return session;
      } catch (_) {
        if (dirCreated && await dir.exists()) {
          try {
            await dir.delete(recursive: true);
          } catch (_) {}
        }
        rethrow;
      }
    } catch (_) {
      PqCrypto.zeroize(masterKey);
      if (slots.isNotEmpty) {
        await keySlots.deleteBiometricSeeds(boxId, slots);
      }
      rethrow;
    }
  }

  Future<UnlockedBoxSession> unlockWithPassword({
    required String boxId,
    required String password,
  }) async {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    final startGlobal = _globalLockEpoch;
    final startBox = _boxLockEpochs[safeId] ?? 0;
    final (dir, manifest) = await keySlots.loadManifestOrThrow(safeId);
    final mk = await manifest.unlockWithPassword(password);
    return _openUnlockedSession(
      dir: dir,
      manifest: manifest,
      masterKey: mk,
      expectedGlobalEpoch: startGlobal,
      expectedBoxEpoch: startBox,
    );
  }

  Future<UnlockedBoxSession> unlockWithBiometric({
    required String boxId,
    String reason = 'Unlock Tamalock',
  }) async {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    final startGlobal = _globalLockEpoch;
    final startBox = _boxLockEpochs[safeId] ?? 0;
    final (dir, manifest) = await keySlots.loadManifestOrThrow(safeId);
    final mk = await keySlots.unwrapBiometricPqSlot(
      manifest: manifest,
      reason: reason,
    );
    return _openUnlockedSession(
      dir: dir,
      manifest: manifest,
      masterKey: mk,
      expectedGlobalEpoch: startGlobal,
      expectedBoxEpoch: startBox,
    );
  }

  Future<void> syncMetadataLogs(String boxId) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return _withBoxLock(safeId, () async {
      final session = requireUnlocked(safeId);
      _requireActiveSession(session);
      final keyCopy = Uint8List.fromList(session.masterKey);
      try {
        final syncedOps = await metadataStore.syncIntoIndex(
          bundleDir: session.bundleDir,
          boxId: session.boxId,
          masterKey: keyCopy,
          clock: session.clock,
          index: session.index,
        );
        _requireActiveSession(session);
        session.localOps = syncedOps;
      } finally {
        PqCrypto.zeroize(keyCopy);
      }
    });
  }

  void lockBox(String boxId) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    _boxLockEpochs[safeId] = (_boxLockEpochs[safeId] ?? 0) + 1;
    _unlocked.remove(safeId)?.wipeAndDispose();
  }

  void lockAllBoxes() {
    _globalLockEpoch++;
    for (final id in _unlocked.keys.toList()) {
      lockBox(id);
    }
  }

  /// Instant password rotation: re-wraps the existing Master Key in a fresh
  /// Argon2id slot without touching `.tmi` media blobs.
  Future<void> changePassword({
    required String boxId,
    required String currentPassword,
    required String newPassword,
    Argon2idParams? argon2Params,
  }) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return _withBoxLock(safeId, () async {
      final session = requireUnlocked(safeId);
      final verifiedMk = await session.manifest.unlockWithPassword(
        currentPassword,
      );
      PqCrypto.zeroize(verifiedMk);
      _requireActiveSession(session);

      final keyCopy = Uint8List.fromList(session.masterKey);
      final VaultKeySlot newSlot;
      try {
        newSlot = await keySlots.buildPasswordSlot(
          boxId: session.boxId,
          masterKey: keyCopy,
          password: newPassword,
          params: argon2Params ?? defaultArgon2Params,
        );
      } finally {
        PqCrypto.zeroize(keyCopy);
      }
      _requireActiveSession(session);
      final updatedSlots = [
        newSlot,
        ...session.manifest.slots.where(
          (s) => s.kind != VaultKeySlotKind.password,
        ),
      ];
      await _persistManifestUpdateUnlocked(
        session,
        slots: updatedSlots,
        header: session.header.copyWith(updatedAt: DateTime.now().toUtc()),
      );
    });
  }

  Future<void> setBiometricEnabled({
    required String boxId,
    required bool enabled,
  }) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return _withBoxLock(safeId, () async {
      final session = requireUnlocked(safeId);
      final updatedSlots = List<VaultKeySlot>.from(session.manifest.slots);
      if (enabled) {
        if (!session.manifest.hasBiometricPqSlot) {
          _requireActiveSession(session);
          final keyCopy = Uint8List.fromList(session.masterKey);
          final VaultKeySlot newSlot;
          try {
            newSlot = await keySlots.buildBiometricPqSlot(
              boxId: session.boxId,
              masterKey: keyCopy,
            );
          } finally {
            PqCrypto.zeroize(keyCopy);
          }
          if (session.isDisposed ||
              !identical(_unlocked[session.boxId], session)) {
            await keySlots.deleteBiometricSeeds(session.boxId, [newSlot]);
            throw VaultCryptoException(
              'box_locked',
              'Box ${session.boxId} is locked.',
            );
          }
          updatedSlots.add(newSlot);
        }
      } else {
        if (!session.manifest.hasPasswordSlot) {
          throw const VaultCryptoException(
            'invalid_argument',
            'Cannot disable biometric unlock on a box with no password slot.',
          );
        }
        await keySlots.deleteBiometricSeeds(session.boxId, updatedSlots);
        _requireActiveSession(session);
        updatedSlots.removeWhere(
          (s) => s.kind == VaultKeySlotKind.hybridPqBiometric,
        );
      }
      await _persistManifestUpdateUnlocked(session, slots: updatedSlots);
    });
  }

  Future<DecryptedBoxHeader> renameBox({
    required String boxId,
    required String newName,
  }) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return _withBoxLock(safeId, () async {
      final session = requireUnlocked(safeId);
      final updated = session.header.copyWith(
        name: newName.trim(),
        updatedAt: DateTime.now().toUtc(),
      );
      await _persistManifestUpdateUnlocked(session, header: updated);
      return updated;
    });
  }

  Future<DecryptedBoxHeader> setBoxStorageLocation({
    required String boxId,
    required String storageLocation,
  }) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return _withBoxLock(safeId, () async {
      final session = requireUnlocked(safeId);
      final destDir = paths.bundleDir(
        session.boxId,
        storageLocation: storageLocation,
      );
      if (session.bundleDir.path != destDir.path) {
        if (await destDir.exists() ||
            await FileSystemEntity.isLink(destDir.path)) {
          throw const VaultCryptoException(
            'box_already_exists',
            'Destination box directory already exists.',
          );
        }
        await BundlePaths.copyBundleWithoutSymlinks(session.bundleDir, destDir);
        if (session.isDisposed ||
            !identical(_unlocked[session.boxId], session)) {
          if (await destDir.exists()) await destDir.delete(recursive: true);
          throw VaultCryptoException(
            'box_locked',
            'Box ${session.boxId} is locked.',
          );
        }
        final oldDir = session.bundleDir;
        session.bundleDir = destDir;
        if (await oldDir.exists()) {
          await oldDir.delete(recursive: true);
        }
      }
      _requireActiveSession(session);
      final updated = session.header.copyWith(
        storageLocation: storageLocation,
        updatedAt: DateTime.now().toUtc(),
      );
      await _persistManifestUpdateUnlocked(session, header: updated);
      return updated;
    });
  }

  /// Computes total on-disk encrypted size of a `.tamalock` bundle in bytes.
  Future<int> bundleSizeBytes(String boxId) async {
    final dir = await paths.locateBundleDir(boxId);
    if (dir == null || !await dir.exists()) return 0;
    var total = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }

  Future<VaultManifestV2> openExistingBox({
    required Directory sourceBundleDir,
    String storageLocation = 'local',
  }) async {
    if (await FileSystemEntity.isLink(sourceBundleDir.path)) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Refusing to import symlinked bundle.',
      );
    }
    final mf = paths.manifestFile(sourceBundleDir);
    final manifest = VaultManifestV2.decodeBytes(
      await BundlePaths.readManifestBytesBounded(mf),
    );
    final destDir = paths.bundleDir(
      manifest.boxId,
      storageLocation: storageLocation,
    );
    if (await destDir.exists() ||
        await paths.locateBundleDir(manifest.boxId) != null) {
      throw VaultCryptoException(
        'box_already_exists',
        'A box with ID ${manifest.boxId} already exists.',
      );
    }
    await BundlePaths.copyBundleWithoutSymlinks(sourceBundleDir, destDir);
    return manifest;
  }

  Future<void> deleteBox(String boxId) async {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    lockBox(safeId);
    await _withBoxLock(safeId, () async {
      final dir = await paths.locateBundleDir(safeId);
      if (dir == null) return;
      final mf = paths.manifestFile(dir);
      try {
        final manifest = VaultManifestV2.decodeBytes(
          await BundlePaths.readManifestBytesBounded(mf),
        );
        await keySlots.deleteBiometricSeeds(safeId, manifest.slots);
      } on FormatException {
        // Proceed with deleting corrupt directory.
      } on VaultCryptoException {
        // Proceed with deleting incompatible/missing/oversized directory.
      }
      await dir.delete(recursive: true);
    });
  }

  // -------------------------------------------------------------------------
  // Folders, Items, Thumbnails, Subtitles, Collections & Bookmarks
  // -------------------------------------------------------------------------

  Future<VaultFolderRecord> createFolder({
    required String boxId,
    required String name,
    String? parentFolderId,
  }) {
    return _commitLocked(boxId, (session) {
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
    return _withBoxLock(safeId, () async {
      final session = requireUnlocked(safeId);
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
      await _commitOpsUnlocked(session, [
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
  /// subtitles, deleting their encrypted blobs from disk in a single log write.
  Future<void> deleteFolder({
    required String boxId,
    required String folderId,
  }) async {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    final (bundleDir, thumbCache, desc) = await _withBoxLock(safeId, () async {
      final session = requireUnlocked(safeId);
      final desc = session.index.collectDescendants(folderId);
      final subs = <SubtitleTrackRecord>[
        for (final iId in desc.itemIds) ...session.index.subtitlesForItem(iId),
      ];
      final ops = <VaultMetaOp>[
        for (final fId in desc.folderIds)
          DeleteFolderOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: fId,
          ),
        for (final iId in desc.itemIds)
          DeleteItemOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: iId,
          ),
        for (final s in subs)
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
      await _commitOpsUnlocked(session, ops);
      return (session.bundleDir, session.thumbCache, desc);
    });
    for (final iId in desc.itemIds) {
      await blobs.deleteItemBlobs(
        bundleDir: bundleDir,
        cache: thumbCache,
        itemId: iId,
      );
    }
    for (final sId in desc.subIds) {
      await blobs.deleteSubtitleBlob(bundleDir: bundleDir, subId: sId);
    }
  }

  Future<VaultItemRecord> importBytes({
    required String boxId,
    required Uint8List bytes,
    required String name,
    required String kind,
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
    required String kind,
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
    final session = requireUnlocked(boxId);
    _requireActiveSession(session);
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
    _requireActiveSession(session);
    final bundleDir = session.bundleDir;
    final itemId = VaultUuid.generateV4();
    final keyCopy = Uint8List.fromList(session.masterKey);
    try {
      await blobs.writeItemBytes(
        bundleDir: bundleDir,
        masterKey: keyCopy,
        itemId: itemId,
        plaintext: bytes,
        chunkSize: chunkSize,
        assertActive: () => _requireActiveSession(session),
      );
    } catch (_) {
      await _safeDeleteItemBlobs(bundleDir, session.thumbCache, itemId);
      rethrow;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
    if (session.isDisposed || !identical(_unlocked[session.boxId], session)) {
      await _safeDeleteItemBlobs(bundleDir, session.thumbCache, itemId);
      throw VaultCryptoException('box_locked', 'Box ${session.boxId} is locked.');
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
  }

  Future<VaultItemRecord> importFile({
    required String boxId,
    required File sourceFile,
    required String name,
    required String kind,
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
    required String kind,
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
    final session = requireUnlocked(boxId);
    _requireActiveSession(session);
    final precheck = await ChunkedCipherV2.computeFileSha256(
      sourceFile,
      assertActive: () => _requireActiveSession(session),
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
    _requireActiveSession(session);
    final bundleDir = session.bundleDir;
    final itemId = VaultUuid.generateV4();
    if (debugBeforeEncrypt != null) {
      await debugBeforeEncrypt!(sourceFile);
    }
    final keyCopy = Uint8List.fromList(session.masterKey);
    final ({ChunkedHeaderV2 header, String contentSha256}) encrypted;
    try {
      encrypted = await blobs.writeItemFileWithHash(
        bundleDir: bundleDir,
        masterKey: keyCopy,
        itemId: itemId,
        sourceFile: sourceFile,
        chunkSize: chunkSize,
        assertActive: () => _requireActiveSession(session),
      );
    } catch (_) {
      await _safeDeleteItemBlobs(bundleDir, session.thumbCache, itemId);
      rethrow;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
    if (session.isDisposed || !identical(_unlocked[session.boxId], session)) {
      await _safeDeleteItemBlobs(bundleDir, session.thumbCache, itemId);
      throw VaultCryptoException('box_locked', 'Box ${session.boxId} is locked.');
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
        await _safeDeleteItemBlobs(bundleDir, session.thumbCache, itemId);
        rethrow;
      }
      if (existing != null) {
        await _safeDeleteItemBlobs(bundleDir, session.thumbCache, itemId);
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
  }

  Future<VaultItemRecord> renameOrMoveItem({
    required String boxId,
    required String itemId,
    String? newName,
    String? newParentFolderId,
    bool updateParent = false,
  }) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return _withBoxLock(safeId, () async {
      final session = requireUnlocked(safeId);
      final existing = session.index.itemById(itemId);
      if (existing == null) {
        throw VaultCryptoException('item_not_found', 'Item $itemId not found.');
      }
      await _commitOpsUnlocked(session, [
        UpsertItemOp(
          opId: VaultUuid.generateV4(),
          timestamp: session.clock.tick(),
          targetId: existing.id,
          itemKind: existing.kind,
          name: newName ?? existing.name,
          mimeType: existing.mimeType,
          sizeBytes: existing.sizeBytes,
          createdAtMs: existing.createdAtMs,
          parentFolderId: updateParent
              ? newParentFolderId
              : existing.parentFolderId,
          width: existing.width,
          height: existing.height,
          durationSeconds: existing.durationSeconds,
          hasThumbnail: existing.hasThumbnail,
          hasTrickplay: existing.hasTrickplay,
          attachedToItemId: existing.attachedToItemId,
          exif: existing.exif,
          contentSha256: existing.contentSha256,
        ),
      ]);
      return session.index.itemById(itemId)!;
    });
  }

  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) async {
    final session = requireUnlocked(boxId);
    final file = paths.itemFile(session.bundleDir, itemId);
    if (await FileSystemEntity.isLink(file.path)) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Refusing to read symlinked item blob.',
      );
    }
    final header = await ChunkedCipherV2.readHeaderFromFile(
      file,
      expectedItemUuid: itemId,
    );
    return header.plaintextSize;
  }

  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) async {
    final session = requireUnlocked(boxId);
    _requireActiveSession(session);
    final keyCopy = Uint8List.fromList(session.masterKey);
    try {
      final bytes = await blobs.readItemBytes(
        bundleDir: session.bundleDir,
        masterKey: keyCopy,
        itemId: itemId,
        maxPlaintextBytes: maxPlaintextBytes,
      );
      if (session.isDisposed || !identical(_unlocked[session.boxId], session)) {
        PqCrypto.zeroize(bytes);
        _requireActiveSession(session);
      }
      return bytes;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
  }

  Future<Uint8List> readItemRange({
    required String boxId,
    required String itemId,
    required int offset,
    required int length,
  }) async {
    final session = requireUnlocked(boxId);
    _requireActiveSession(session);
    final keyCopy = Uint8List.fromList(session.masterKey);
    try {
      final bytes = await blobs.readItemRange(
        bundleDir: session.bundleDir,
        masterKey: keyCopy,
        itemId: itemId,
        offset: offset,
        length: length,
      );
      if (session.isDisposed || !identical(_unlocked[session.boxId], session)) {
        PqCrypto.zeroize(bytes);
        _requireActiveSession(session);
      }
      return bytes;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
  }

  /// Opens a persistent streaming [TamalockItemRangeReader] for [itemId].
  ///
  /// Rejects symlinks, opens ONE [RandomAccessFile], validates the `TML2`
  /// header ONCE, derives [ItemCipherContext] ONCE, and registers the reader
  /// with the active [UnlockedBoxSession] so locking the box immediately
  /// revokes and zeroizes the reader.
  Future<TamalockItemRangeReader> openItemRangeReader({
    required String boxId,
    required String itemId,
  }) async {
    final safeItemId = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    final session = requireUnlocked(boxId);
    _requireActiveSession(session);
    final file = paths.itemFile(session.bundleDir, safeItemId);
    final keyCopy = Uint8List.fromList(session.masterKey);
    RegularFileReader? fileReader;
    ItemCipherContext? ctx;
    try {
      _requireActiveSession(session);
      try {
        fileReader = await AtomicFileIo.openRegularFileReadOnly(file);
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
      _requireActiveSession(session);
      final reader = TamalockItemRangeReader._(
        session,
        () => _requireActiveSession(session),
        fileReader,
        fileLength,
        header,
        ctx,
      );
      session._registerRangeReader(reader);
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
  }

  /// Moves multiple items (and any folder IDs included in [itemIds]) to
  /// [newParentFolderId] in a single atomic `.tmm` write.
  Future<void> moveItems({
    required String boxId,
    required Iterable<String> itemIds,
    required String? newParentFolderId,
  }) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return _withBoxLock(safeId, () async {
      final session = requireUnlocked(safeId);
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
          UpsertItemOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: existing.id,
            itemKind: existing.kind,
            name: existing.name,
            mimeType: existing.mimeType,
            sizeBytes: existing.sizeBytes,
            createdAtMs: existing.createdAtMs,
            parentFolderId: newParentFolderId,
            width: existing.width,
            height: existing.height,
            durationSeconds: existing.durationSeconds,
            hasThumbnail: existing.hasThumbnail,
            hasTrickplay: existing.hasTrickplay,
            attachedToItemId: existing.attachedToItemId,
            exif: existing.exif,
            contentSha256: existing.contentSha256,
          ),
        );
      }
      if (ops.isEmpty) return;
      await _commitOpsUnlocked(session, ops);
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

  /// Sets collection membership for multiple items in a single atomic `.tmm` write.
  Future<void> setItemsCollections({
    required String boxId,
    required Map<String, Set<String>> itemCollectionIds,
  }) {
    if (itemCollectionIds.isEmpty) return Future<void>.value();
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return _withBoxLock(safeId, () async {
      final session = requireUnlocked(safeId);
      final ops = <VaultMetaOp>[
        for (final entry in itemCollectionIds.entries)
          SetItemCollectionsOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: entry.key,
            collectionIds: entry.value,
          ),
      ];
      await _commitOpsUnlocked(session, ops);
    });
  }

  /// Deletes multiple items (and any folder IDs with their recursive
  /// descendants) and attached subtitles in a single atomic `.tmm` write.
  Future<void> deleteItems({
    required String boxId,
    required Iterable<String> itemIds,
  }) async {
    final ids = itemIds.toList(growable: false);
    if (ids.isEmpty) return;
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    final (bundleDir, thumbCache, allItemIds, allSubIds) = await _withBoxLock(
      safeId,
      () async {
        final session = requireUnlocked(safeId);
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
          await _commitOpsUnlocked(session, ops);
        }
        return (
          session.bundleDir,
          session.thumbCache,
          itemIdsToDelete,
          subsById.keys.toSet(),
        );
      },
    );
    for (final itemId in allItemIds) {
      await blobs.deleteItemBlobs(
        bundleDir: bundleDir,
        cache: thumbCache,
        itemId: itemId,
      );
    }
    for (final subId in allSubIds) {
      await blobs.deleteSubtitleBlob(
        bundleDir: bundleDir,
        subId: subId,
      );
    }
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
  }) async {
    void checkCancelled() {
      if (isCancelled?.call() == true) {
        throw const VaultCryptoException(
          'operation_cancelled',
          'Decryption cancelled.',
        );
      }
    }

    final session = requireUnlocked(boxId);
    _requireActiveSession(session);
    checkCancelled();
    final encryptedFile = paths.itemFile(session.bundleDir, itemId);
    if (await FileSystemEntity.isLink(destFile.path)) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Refusing to overwrite symlinked destination path.',
      );
    }
    checkCancelled();
    await destFile.parent.create(recursive: true);
    _requireActiveSession(session);
    checkCancelled();
    final keyCopy = Uint8List.fromList(session.masterKey);
    final tmpFile = File('${destFile.path}.tmp.${VaultUuid.generateV4()}');
    RegularFileReader? reader;
    ExclusivePrivateFileWriter? writer;
    ItemCipherContext? ctx;
    var committed = false;
    try {
      _requireActiveSession(session);
      checkCancelled();
      try {
        reader = await AtomicFileIo.openRegularFileReadOnly(encryptedFile);
      } on BoundedFileReadException catch (e) {
        throw VaultCryptoException(
          'corrupted_container',
          'Refusing to decrypt symlinked, missing, or non-regular item blob: ${e.message}',
        );
      }
      writer = await AtomicFileIo.openExclusivePrivateFile(tmpFile.path);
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
        _requireActiveSession(session);
        checkCancelled();
        // Authenticate the 0-byte final GCM tag before writing empty output.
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
          _requireActiveSession(session);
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
            _requireActiveSession(session);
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
      _requireActiveSession(session);
      checkCancelled();
      if (await FileSystemEntity.isLink(destFile.path)) {
        throw const VaultCryptoException(
          'corrupted_container',
          'Refusing to overwrite symlinked destination path.',
        );
      }
      AtomicFileIo.setPrivatePermissions(tmpFile.path);
      await AtomicFileIo.replaceAtomically(tmpFile, destFile);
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
  }

  Future<Uint8List?> readThumbnail({
    required String boxId,
    required String itemId,
  }) async {
    final session = requireUnlocked(boxId);
    _requireActiveSession(session);
    final keyCopy = Uint8List.fromList(session.masterKey);
    try {
      final thumb = await blobs.readThumbnail(
        bundleDir: session.bundleDir,
        masterKey: keyCopy,
        cache: session.thumbCache,
        itemId: itemId,
        assertActive: () => _requireActiveSession(session),
      );
      if (thumb != null &&
          (session.isDisposed || !identical(_unlocked[session.boxId], session))) {
        PqCrypto.zeroize(thumb);
        _requireActiveSession(session);
      }
      return thumb;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
  }

  Future<void> writeTrickplay({
    required String boxId,
    required String itemId,
    required Uint8List trickplayBytes,
  }) async {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    final session = requireUnlocked(safeId);
    _requireActiveSession(session);
    final keyCopy = Uint8List.fromList(session.masterKey);
    try {
      await blobs.writeTrickplay(
        bundleDir: session.bundleDir,
        masterKey: keyCopy,
        cache: session.thumbCache,
        itemId: itemId,
        trickplayBytes: trickplayBytes,
        assertActive: () => _requireActiveSession(session),
      );
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
    await _withBoxLock(safeId, () async {
      final active = requireUnlocked(safeId);
      final existing = active.index.itemById(itemId);
      if (existing == null || existing.hasTrickplay) return;
      await _commitOpsUnlocked(active, [
        UpsertItemOp(
          opId: VaultUuid.generateV4(),
          timestamp: active.clock.tick(),
          targetId: existing.id,
          itemKind: existing.kind,
          name: existing.name,
          mimeType: existing.mimeType,
          sizeBytes: existing.sizeBytes,
          createdAtMs: existing.createdAtMs,
          parentFolderId: existing.parentFolderId,
          width: existing.width,
          height: existing.height,
          durationSeconds: existing.durationSeconds,
          hasThumbnail: existing.hasThumbnail,
          hasTrickplay: true,
          attachedToItemId: existing.attachedToItemId,
          exif: existing.exif,
          contentSha256: existing.contentSha256,
        ),
      ]);
    });
  }

  Future<Uint8List?> readTrickplay({
    required String boxId,
    required String itemId,
  }) async {
    final session = requireUnlocked(boxId);
    _requireActiveSession(session);
    final keyCopy = Uint8List.fromList(session.masterKey);
    try {
      final pack = await blobs.readTrickplay(
        bundleDir: session.bundleDir,
        masterKey: keyCopy,
        cache: session.thumbCache,
        itemId: itemId,
        assertActive: () => _requireActiveSession(session),
      );
      if (pack != null &&
          (session.isDisposed || !identical(_unlocked[session.boxId], session))) {
        PqCrypto.zeroize(pack);
        _requireActiveSession(session);
      }
      return pack;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
  }

  Future<SubtitleTrackRecord> attachSubtitle({
    required String boxId,
    required String itemId,
    required Uint8List subtitleBytes,
    required String label,
    required String languageCode,
    required String format,
    String source = 'imported',
  }) async {
    final session = requireUnlocked(boxId);
    _requireActiveSession(session);
    final capturedBundleDir = session.bundleDir;
    final subId = VaultUuid.generateV4();
    final keyCopy = Uint8List.fromList(session.masterKey);
    var committed = false;
    try {
      try {
        await blobs.writeSubtitle(
          bundleDir: capturedBundleDir,
          masterKey: keyCopy,
          subId: subId,
          subtitleBytes: subtitleBytes,
          assertActive: () => _requireActiveSession(session),
        );
      } finally {
        PqCrypto.zeroize(keyCopy);
      }
      _requireActiveSession(session);
      final record = await _commitLocked(
        session.boxId,
        (active) => (
          [
            AttachSubtitleTrackOp(
              opId: VaultUuid.generateV4(),
              timestamp: active.clock.tick(),
              targetId: subId,
              itemId: itemId,
              label: label,
              languageCode: languageCode,
              format: format,
              source: source,
            ),
          ],
          () => active.index
              .subtitlesForItem(itemId)
              .firstWhere((s) => s.subId == subId),
        ),
        expectedSession: session,
        expectedBundleDir: capturedBundleDir,
      );
      committed = true;
      return record;
    } catch (_) {
      if (!committed) {
        await _safeDeleteSubtitleBlob(capturedBundleDir, subId);
      }
      rethrow;
    }
  }

  Future<Uint8List> readSubtitleBytes({
    required String boxId,
    required String subId,
  }) async {
    final session = requireUnlocked(boxId);
    _requireActiveSession(session);
    final keyCopy = Uint8List.fromList(session.masterKey);
    try {
      final bytes = await blobs.readSubtitle(
        bundleDir: session.bundleDir,
        masterKey: keyCopy,
        subId: subId,
      );
      if (session.isDisposed || !identical(_unlocked[session.boxId], session)) {
        PqCrypto.zeroize(bytes);
        _requireActiveSession(session);
      }
      return bytes;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
  }

  Future<VaultCollectionRecord> upsertCollection({
    required String boxId,
    String? collectionId,
    required String name,
  }) {
    return _commitLocked(boxId, (session) {
      final id = collectionId ?? VaultUuid.generateV4();
      return (
        [
          UpsertCollectionOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: id,
            name: name,
          ),
        ],
        () => session.index.allCollections.firstWhere((c) => c.id == id),
      );
    });
  }

  Future<void> deleteCollection({
    required String boxId,
    required String collectionId,
  }) {
    return _commitLocked(boxId, (session) => (
      [
        DeleteCollectionOp(
          opId: VaultUuid.generateV4(),
          timestamp: session.clock.tick(),
          targetId: collectionId,
        ),
      ],
      () {},
    ));
  }

  Future<void> setItemCollections({
    required String boxId,
    required String itemId,
    required Set<String> collectionIds,
  }) {
    return _commitLocked(boxId, (session) => (
      [
        SetItemCollectionsOp(
          opId: VaultUuid.generateV4(),
          timestamp: session.clock.tick(),
          targetId: itemId,
          collectionIds: collectionIds,
        ),
      ],
      () {},
    ));
  }

  Future<void> upsertReadingProgress({
    required String boxId,
    required String itemId,
    required int pageIndex,
    required int totalPages,
    String readingDirection = 'rtl',
    String layoutMode = 'auto',
    bool offsetFirstPage = true,
  }) {
    return _commitLocked(boxId, (session) => (
      [
        UpsertReadingProgressOp(
          opId: VaultUuid.generateV4(),
          timestamp: session.clock.tick(),
          targetId: itemId,
          pageIndex: pageIndex,
          totalPages: totalPages,
          readingDirection: readingDirection,
          layoutMode: layoutMode,
          offsetFirstPage: offsetFirstPage,
        ),
      ],
      () {},
    ));
  }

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
  }) {
    return _commitLocked(boxId, (session) {
      final ts = session.clock.tick();
      return (
        [
          UpsertMediaProgressOp(
            opId: VaultUuid.generateV4(),
            timestamp: ts,
            targetId: itemId,
            positionMilliseconds: positionMilliseconds,
            durationMilliseconds: durationMilliseconds,
            playbackRate: playbackRate,
            audioTrackId: audioTrackId,
            primarySubtitleId: primarySubtitleId,
            secondarySubtitleId: secondarySubtitleId,
            lastOpenedAtMilliseconds: lastOpenedAtMilliseconds ?? ts.wallMs,
          ),
        ],
        () {},
      );
    });
  }

  Future<PageBookmarkRecord> upsertPageBookmark({
    required String boxId,
    String? bookmarkId,
    required String itemId,
    required int pageIndex,
    String? chapterLabel,
    String? note,
  }) {
    return _commitLocked(boxId, (session) {
      final id = bookmarkId ?? VaultUuid.generateV4();
      return (
        [
          UpsertPageBookmarkOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: id,
            itemId: itemId,
            pageIndex: pageIndex,
            chapterLabel: chapterLabel,
            note: note,
          ),
        ],
        () => session.index
            .pageBookmarksForItem(itemId)
            .firstWhere((b) => b.id == id),
      );
    });
  }

  Future<void> deletePageBookmark({
    required String boxId,
    required String bookmarkId,
    required String itemId,
    required int pageIndex,
  }) {
    return _commitLocked(boxId, (session) => (
      [
        UpsertPageBookmarkOp(
          opId: VaultUuid.generateV4(),
          timestamp: session.clock.tick(),
          targetId: bookmarkId,
          itemId: itemId,
          pageIndex: pageIndex,
          deleted: true,
        ),
      ],
      () {},
    ));
  }

  Future<void> setWideSpreadOverride({
    required String boxId,
    required String itemId,
    required int pageIndex,
    required bool isWideSpread,
  }) {
    return _commitLocked(boxId, (session) => (
      [
        SetWideSpreadOverrideOp(
          opId: VaultUuid.generateV4(),
          timestamp: session.clock.tick(),
          targetId: itemId,
          pageIndex: pageIndex,
          isWideSpread: isWideSpread,
        ),
      ],
      () {},
    ));
  }

  Future<void> setManualOrder({
    required String boxId,
    required String? parentFolderId,
    required List<String> orderedIds,
  }) {
    final targetId = parentFolderId?.toLowerCase() ?? '__root__';
    final seen = <String>{};
    final deduped = <String>[
      for (final id in orderedIds)
        if (seen.add(id)) id,
    ];
    return _commitLocked(boxId, (session) => (
      [
        SetManualOrderOp(
          opId: VaultUuid.generateV4(),
          timestamp: session.clock.tick(),
          targetId: targetId,
          orderedIds: deduped,
        ),
      ],
      () {},
    ));
  }

  Future<ClipBookmarkRecord> upsertClipBookmark({
    required String boxId,
    String? clipId,
    required String itemId,
    required int startMs,
    int? endMs,
    required String label,
    bool isLooping = false,
  }) {
    return _commitLocked(boxId, (session) {
      final id = clipId ?? VaultUuid.generateV4();
      return (
        [
          UpsertClipBookmarkOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: id,
            itemId: itemId,
            startMs: startMs,
            endMs: endMs,
            label: label,
            isLooping: isLooping,
          ),
        ],
        () => session.index
            .clipBookmarksForItem(itemId)
            .firstWhere((c) => c.id == id),
      );
    });
  }

  Future<void> deleteClipBookmark({
    required String boxId,
    required String clipId,
    required String itemId,
  }) {
    return _commitLocked(boxId, (session) => (
      [
        UpsertClipBookmarkOp(
          opId: VaultUuid.generateV4(),
          timestamp: session.clock.tick(),
          targetId: clipId,
          itemId: itemId,
          startMs: 0,
          label: '',
          deleted: true,
        ),
      ],
      () {},
    ));
  }

  // -------------------------------------------------------------------------
  // Session Coordination Helpers
  // -------------------------------------------------------------------------

  Future<void> _persistManifestUpdateUnlocked(
    UnlockedBoxSession session, {
    List<VaultKeySlot>? slots,
    DecryptedBoxHeader? header,
  }) async {
    _requireActiveSession(session);
    final updated = await keySlots.persistManifest(
      bundleDir: session.bundleDir,
      currentManifest: session.manifest,
      masterKey: session.masterKey,
      slots: slots,
      resealedHeader: header,
      assertActive: () => _requireActiveSession(session),
    );
    _requireActiveSession(session);
    session.manifest = updated;
    if (header != null) session.header = header;
  }

  Future<UnlockedBoxSession> _openUnlockedSession({
    required Directory dir,
    required VaultManifestV2 manifest,
    required Uint8List masterKey,
    int? expectedGlobalEpoch,
    int? expectedBoxEpoch,
  }) async {
    if ((expectedGlobalEpoch != null &&
            _globalLockEpoch != expectedGlobalEpoch) ||
        (expectedBoxEpoch != null &&
            (_boxLockEpochs[manifest.boxId] ?? 0) != expectedBoxEpoch)) {
      PqCrypto.zeroize(masterKey);
      throw VaultCryptoException(
        'box_locked',
        'Box ${manifest.boxId} was locked while unlocking.',
      );
    }

    try {
      final header = await manifest.decryptHeader(masterKey);
      final clock = HlcClock(deviceId: deviceId);
      final index = VaultIndexInMemory();
      final localOps = await metadataStore.syncIntoIndex(
        bundleDir: dir,
        boxId: manifest.boxId,
        masterKey: masterKey,
        clock: clock,
        index: index,
      );
      if ((expectedGlobalEpoch != null &&
              _globalLockEpoch != expectedGlobalEpoch) ||
          (expectedBoxEpoch != null &&
              (_boxLockEpochs[manifest.boxId] ?? 0) != expectedBoxEpoch)) {
        index.wipe();
        PqCrypto.zeroize(masterKey);
        throw VaultCryptoException(
          'box_locked',
          'Box ${manifest.boxId} was locked while unlocking.',
        );
      }

      _unlocked.remove(manifest.boxId)?.wipeAndDispose();
      final session = UnlockedBoxSession(
        boxId: manifest.boxId,
        bundleDir: dir,
        masterKey: masterKey,
        manifest: manifest,
        header: header,
        localOps: localOps,
        clock: clock,
        index: index,
        thumbCache: RamThumbnailLruCache(maxBytes: thumbCacheMaxBytes),
      );
      _unlocked[manifest.boxId] = session;
      return session;
    } catch (_) {
      PqCrypto.zeroize(masterKey);
      rethrow;
    }
  }

  Future<VaultItemRecord?> _findOrBackfillDuplicate({
    required UnlockedBoxSession session,
    required String sha256,
    required int sizeBytes,
  }) async {
    _requireActiveSession(session);
    final normalized = sha256.trim().toLowerCase();
    final existing = session.index.findActiveByContentSha256(normalized);
    if (existing != null) return existing;

    final candidates = session.index.activeLegacyItemsBySize(sizeBytes);
    for (final candidate in candidates) {
      _requireActiveSession(session);
      final keyCopy = Uint8List.fromList(session.masterKey);
      final String computed;
      try {
        computed = await blobs.computeItemSha256(
          bundleDir: session.bundleDir,
          masterKey: keyCopy,
          itemId: candidate.id,
          assertActive: () => _requireActiveSession(session),
        );
      } finally {
        PqCrypto.zeroize(keyCopy);
      }
      final backfilled = await _withBoxLock(session.boxId, () async {
        _requireActiveSession(session);
        final current = session.index.itemById(candidate.id);
        if (current == null || current.attachedToItemId != null) {
          return null;
        }
        if (current.contentSha256 == null &&
            current.sizeBytes == candidate.sizeBytes) {
          await _commitOpsUnlocked(session, [
            UpsertItemOp(
              opId: VaultUuid.generateV4(),
              timestamp: session.clock.tick(),
              targetId: current.id,
              itemKind: current.kind,
              name: current.name,
              mimeType: current.mimeType,
              sizeBytes: current.sizeBytes,
              createdAtMs: current.createdAtMs,
              parentFolderId: current.parentFolderId,
              width: current.width,
              height: current.height,
              durationSeconds: current.durationSeconds,
              hasThumbnail: current.hasThumbnail,
              hasTrickplay: current.hasTrickplay,
              attachedToItemId: current.attachedToItemId,
              exif: current.exif,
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
    required String kind,
    required String mimeType,
    String? parentFolderId,
    int? width,
    int? height,
    double? durationSeconds,
    Uint8List? thumbnailBytes,
    String? attachedToItemId,
    Map<String, dynamic> exif = const {},
    required String contentSha256,
  }) async {
    var committed = false;
    try {
      _requireActiveSession(session);
      final hasThumb = thumbnailBytes != null && thumbnailBytes.isNotEmpty;
      if (hasThumb) {
        final keyCopy = Uint8List.fromList(session.masterKey);
        try {
          await blobs.writeThumbnail(
            bundleDir: bundleDir,
            masterKey: keyCopy,
            cache: session.thumbCache,
            itemId: itemId,
            thumbnailBytes: thumbnailBytes,
            assertActive: () => _requireActiveSession(session),
          );
        } finally {
          PqCrypto.zeroize(keyCopy);
        }
        _requireActiveSession(session);
      }
      final result = await _commitLocked<ImportedItemResult>(
        session.boxId,
        (active) {
          if (attachedToItemId == null) {
            final winner = active.index.findActiveByContentSha256(contentSha256);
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
                itemKind: kind,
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
        await _safeDeleteItemBlobs(bundleDir, session.thumbCache, itemId);
      }
      return result;
    } catch (_) {
      if (!committed) {
        await _safeDeleteItemBlobs(bundleDir, session.thumbCache, itemId);
      }
      rethrow;
    }
  }

  Future<T> _commitLocked<T>(
    String boxId,
    (List<VaultMetaOp>, T Function()) Function(UnlockedBoxSession session)
    build, {
    UnlockedBoxSession? expectedSession,
    Directory? expectedBundleDir,
  }) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return _withBoxLock(safeId, () async {
      final session = requireUnlocked(safeId);
      _requireActiveSession(session);
      if (expectedSession != null && !identical(session, expectedSession)) {
        _requireActiveSession(expectedSession);
      }
      if (expectedBundleDir != null &&
          session.bundleDir.path != expectedBundleDir.path) {
        throw VaultCryptoException(
          'storage_location_changed',
          'Box ${session.boxId} storage location changed during operation.',
        );
      }
      final (ops, resolveResult) = build(session);
      if (ops.isNotEmpty) {
        await _commitOpsUnlocked(session, ops);
        _requireActiveSession(session);
      }
      return resolveResult();
    });
  }

  Future<void> _commitOpsUnlocked(
    UnlockedBoxSession session,
    List<VaultMetaOp> ops,
  ) async {
    _requireActiveSession(session);
    final updatedOps = await metadataStore.commitOps(
      bundleDir: session.bundleDir,
      boxId: session.boxId,
      masterKey: session.masterKey,
      localOps: session.localOps,
      index: session.index,
      ops: ops,
      assertActive: () => _requireActiveSession(session),
    );
    _requireActiveSession(session);
    session.localOps = updatedOps;
  }
}
