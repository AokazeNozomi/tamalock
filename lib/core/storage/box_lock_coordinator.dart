import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:meta/meta.dart' show visibleForTesting;

import '../crypto/chunked_cipher_v2.dart';
import '../crypto/pq_crypto.dart';
import '../crypto/vault_manifest.dart';
import '../crypto/vault_uuid.dart';
import '../vault/metadata_log.dart';
import '../vault/vault_index.dart';
import 'bundle_paths.dart';
import 'native_file_handles.dart';
import 'vault_blob_repository.dart';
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

  @visibleForTesting
  int get openRangeReaderCount => _openRangeReaders.length;

  void registerRangeReader(TamalockItemRangeReader reader) {
    if (_disposed) {
      reader.revokeOnSessionLock();
      return;
    }
    _openRangeReaders.add(reader);
  }

  void unregisterRangeReader(TamalockItemRangeReader reader) {
    _openRangeReaders.remove(reader);
  }

  /// Closes and revokes all open [TamalockItemRangeReader] handles without
  /// disposing the unlocked session (used before relocating/deleting `oldDir`).
  void revokeRangeReaders() {
    final readers = _openRangeReaders.toList(growable: false);
    _openRangeReaders.clear();
    for (final reader in readers) {
      reader.revokeOnSessionLock();
    }
  }

  void wipeAndDispose() {
    _disposed = true;
    revokeRangeReaders();
    PqCrypto.zeroize(masterKey);
    localOps.clear();
    index.wipe();
    thumbCache.wipe();
  }
}

/// Random-access encrypted byte-range reader holding an open handle for
/// streaming decrypted media in RAM without reopening/re-parsing headers per
/// chunk.
abstract interface class VaultItemRangeReader {
  int get plaintextSize;
  Future<Uint8List> readRange({required int offset, required int length});
  Future<void> close();
}

/// Persistent streaming random-access reader for a single encrypted `.tmi`
/// item blob.
///
/// Opens ONE [RegularFileReader], validates the `TML2` header ONCE, derives the
/// per-item [ItemCipherContext] ONCE, and offloads every range decryption to
/// [CryptoWorker]. Automatically closes and zeroizes its derived keys whenever
/// the parent [UnlockedBoxSession] is locked or disposed.
final class TamalockItemRangeReader implements VaultItemRangeReader {
  TamalockItemRangeReader(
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

  @override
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

  @override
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

  void revokeOnSessionLock() {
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

  @override
  Future<void> close() async {
    if (!_closed) {
      _closed = true;
      _session.unregisterRangeReader(this);
      _context.dispose();
    }
    await _closeRafQueued();
  }
}

/// Owns unlocked box sessions, FIFO per-box locks, monotonic lock epochs, and
/// transactional CRDT commit helpers shared across storage sub-stores.
final class BoxLockCoordinator {
  BoxLockCoordinator({
    required this.deviceId,
    required this.paths,
    required this.blobs,
    required this.metadataStore,
    required this.thumbCacheMaxBytes,
  });

  final String deviceId;
  final BundlePaths paths;
  final VaultBlobRepository blobs;
  final VaultMetadataStore metadataStore;
  final int thumbCacheMaxBytes;

  final Map<String, UnlockedBoxSession> _unlocked = {};
  final Map<String, Future<void>> _boxLocks = {};
  final Map<String, int> _sharedBundleDirUsers = {};
  final Map<String, int> _pendingExclusiveBundleDir = {};
  final Map<String, Completer<void>> _exclusiveGateWaiters = {};
  final Map<String, Completer<void>> _sharedDrainWaiters = {};
  final Map<String, Future<void>> _exclusiveBundleDirLocks = {};
  int _globalLockEpoch = 0;
  final Map<String, int> _boxLockEpochs = {};

  int get globalLockEpoch => _globalLockEpoch;

  int boxLockEpoch(String boxId) => _boxLockEpochs[boxId] ?? 0;

  /// Serializes per-box metadata/manifest mutations in strict FIFO order so
  /// concurrent CRDT writes and key-slot updates cannot overwrite each other.
  Future<T> withBoxLock<T>(String boxId, Future<T> Function() fn) {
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

  /// Acquires shared access to [boxId]'s active `bundleDir`, allowing multiple
  /// concurrent imports/sidecar writes while blocking new entrants whenever an
  /// exclusive relocation or deletion is pending or executing.
  ///
  /// Lock ordering: always acquire Level 1 (`withSharedBundleDir` /
  /// `withExclusiveBundleDir`) BEFORE Level 2 (`withBoxLock`).
  Future<T> withSharedBundleDir<T>(
    String boxId,
    Future<T> Function() fn,
  ) async {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    while ((_pendingExclusiveBundleDir[safeId] ?? 0) > 0) {
      final gate = _exclusiveGateWaiters[safeId];
      if (gate == null) break;
      await gate.future;
    }
    _sharedBundleDirUsers[safeId] = (_sharedBundleDirUsers[safeId] ?? 0) + 1;
    try {
      return await fn();
    } finally {
      final nextCount = (_sharedBundleDirUsers[safeId] ?? 1) - 1;
      if (nextCount <= 0) {
        _sharedBundleDirUsers.remove(safeId);
        final drain = _sharedDrainWaiters.remove(safeId);
        if (drain != null && !drain.isCompleted) {
          drain.complete();
        }
      } else {
        _sharedBundleDirUsers[safeId] = nextCount;
      }
    }
  }

  /// Acquires exclusive access to [boxId]'s `bundleDir` (FIFO among exclusive
  /// callers), blocking new shared entrants until completion and waiting for
  /// active shared operations to drain before running [fn].
  ///
  /// Lock ordering: always acquire Level 1 (`withExclusiveBundleDir`) BEFORE
  /// Level 2 (`withBoxLock`).
  Future<T> withExclusiveBundleDir<T>(String boxId, Future<T> Function() fn) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    final previous = _exclusiveBundleDirLocks[safeId] ?? Future<void>.value();
    final queueCompleter = Completer<void>();
    final current = queueCompleter.future;
    _exclusiveBundleDirLocks[safeId] = current;

    _pendingExclusiveBundleDir[safeId] =
        (_pendingExclusiveBundleDir[safeId] ?? 0) + 1;
    _exclusiveGateWaiters.putIfAbsent(safeId, Completer<void>.new);

    Future<T> run() async {
      try {
        await previous;
        while ((_sharedBundleDirUsers[safeId] ?? 0) > 0) {
          final drain = _sharedDrainWaiters.putIfAbsent(
            safeId,
            Completer<void>.new,
          );
          await drain.future;
        }
        return await fn();
      } finally {
        final nextPending = (_pendingExclusiveBundleDir[safeId] ?? 1) - 1;
        if (nextPending <= 0) {
          _pendingExclusiveBundleDir.remove(safeId);
          final gate = _exclusiveGateWaiters.remove(safeId);
          if (gate != null && !gate.isCompleted) {
            gate.complete();
          }
        } else {
          _pendingExclusiveBundleDir[safeId] = nextPending;
        }
        queueCompleter.complete();
        if (identical(_exclusiveBundleDirLocks[safeId], current)) {
          unawaited(_exclusiveBundleDirLocks.remove(safeId));
        }
      }
    }

    return run();
  }

  bool isUnlocked(String boxId) =>
      _unlocked.containsKey(VaultUuid.requireSafeId(boxId, fieldName: 'boxId'));

  bool isSessionCurrent(UnlockedBoxSession session) =>
      !session.isDisposed && identical(_unlocked[session.boxId], session);

  UnlockedBoxSession requireUnlocked(String boxId) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    final session = _unlocked[safeId];
    if (session == null) {
      throw VaultCryptoException('box_locked', 'Box $safeId is locked.');
    }
    return session;
  }

  void requireActiveSession(UnlockedBoxSession session) {
    if (!isSessionCurrent(session)) {
      throw VaultCryptoException(
        'box_locked',
        'Box ${session.boxId} is locked.',
      );
    }
  }

  void registerUnlockedSession(UnlockedBoxSession session) {
    _unlocked.remove(session.boxId)?.wipeAndDispose();
    _unlocked[session.boxId] = session;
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

  Future<void> safeDeleteItemBlobs(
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

  Future<void> safeDeleteSubtitleBlob(Directory bundleDir, String subId) async {
    try {
      await blobs.deleteSubtitleBlob(bundleDir: bundleDir, subId: subId);
    } catch (_) {}
  }

  Future<T> commitLocked<T>(
    String boxId,
    (List<VaultMetaOp>, T Function()) Function(UnlockedBoxSession session)
    build, {
    UnlockedBoxSession? expectedSession,
    Directory? expectedBundleDir,
  }) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return withBoxLock(safeId, () async {
      final session = requireUnlocked(safeId);
      requireActiveSession(session);
      if (expectedSession != null && !identical(session, expectedSession)) {
        requireActiveSession(expectedSession);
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
        await commitOpsUnlocked(session, ops);
        requireActiveSession(session);
      }
      return resolveResult();
    });
  }

  Future<void> commitOpsUnlocked(
    UnlockedBoxSession session,
    List<VaultMetaOp> ops,
  ) async {
    requireActiveSession(session);
    final updatedOps = await metadataStore.commitOps(
      bundleDir: session.bundleDir,
      boxId: session.boxId,
      masterKey: session.masterKey,
      localOps: session.localOps,
      index: session.index,
      ops: ops,
      assertActive: () => requireActiveSession(session),
    );
    requireActiveSession(session);
    session.localOps = updatedOps;
  }
}
