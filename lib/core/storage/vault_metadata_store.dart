import 'dart:io';
import 'dart:typed_data';

import '../crypto/pq_crypto.dart';
import '../crypto/vault_uuid.dart';
import '../vault/metadata_log.dart';
import '../vault/vault_index.dart';
import 'native_file_handles.dart';
import 'bundle_paths.dart';

/// Persists, loads, and compacts per-device encrypted `.tmm` CRDT metadata logs
/// under `<box>.tamalock/meta/<device-uuid>.tmm`.
final class VaultMetadataStore {
  const VaultMetadataStore({required this.paths, required this.deviceId});

  static const int maxMetadataLogBytes = 16 * 1024 * 1024; // 16 MiB
  static const int maxMetadataLogFiles = 64;

  final BundlePaths paths;
  final String deviceId;

  Future<void> writeInitialLog({
    required Directory bundleDir,
    required String boxId,
    required Uint8List masterKey,
  }) async {
    final initialLog = EncryptedMetadataLog(deviceId: deviceId, ops: const []);
    final sealedLog = await initialLog.seal(masterKey: masterKey, boxId: boxId);
    await BundlePaths.atomicWrite(
      paths.metaLogFile(bundleDir, deviceId),
      sealedLog,
    );
  }

  Future<List<EncryptedMetadataLog>> loadAllLogs({
    required Directory bundleDir,
    required String boxId,
    required Uint8List masterKey,
  }) async {
    final mDir = paths.metaDir(bundleDir);
    if (await FileSystemEntity.isLink(mDir.path)) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Refusing symlinked meta directory.',
      );
    }
    if (!await mDir.exists()) {
      return const [];
    }
    final files = <File>[];
    final localFileName = '${deviceId.toLowerCase()}.tmm';
    Object? firstError;
    await for (final entity in mDir.list(followLinks: false)) {
      if (!entity.path.endsWith('.tmm')) continue;
      if (entity is! File) {
        final segments = entity.uri.pathSegments.where((s) => s.isNotEmpty);
        final name = segments.isNotEmpty ? segments.last.toLowerCase() : '';
        if (name == localFileName) {
          throw const VaultCryptoException(
            'corrupted_container',
            'Refusing non-regular or symlinked local metadata log.',
          );
        }
        firstError ??= const VaultCryptoException(
          'corrupted_container',
          'Skipping symlinked or non-regular peer metadata log.',
        );
        continue;
      }
      files.add(entity);
    }
    if (files.length > maxMetadataLogFiles) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Too many metadata log files in bundle.',
      );
    }
    final logs = <EncryptedMetadataLog>[];
    for (final entity in files) {
      final fileName = entity.uri.pathSegments.last;
      final rawDevId = fileName.substring(0, fileName.length - 4);
      final String devId;
      try {
        devId = VaultUuid.requireSafeId(rawDevId, fieldName: 'deviceId');
      } on VaultCryptoException {
        continue;
      }
      final Uint8List sealedBytes;
      try {
        sealedBytes = await NativeFileHandles.readBoundedRegularFile(
          entity,
          maxBytes: maxMetadataLogBytes,
        );
      } on BoundedFileReadException catch (e) {
        if (e.kind == BoundedReadErrorKind.notFound) {
          continue;
        }
        final err = VaultCryptoException(
          'corrupted_container',
          'Invalid or oversized metadata log for device $devId: ${e.message}',
        );
        if (devId == deviceId.toLowerCase()) {
          throw err;
        }
        firstError ??= err;
        continue;
      }
      if (sealedBytes.isEmpty) {
        final err = VaultCryptoException(
          'corrupted_container',
          'Truncated empty metadata log for device $devId.',
        );
        if (devId == deviceId.toLowerCase()) {
          throw err;
        }
        firstError ??= err;
        continue;
      }
      try {
        logs.add(
          await EncryptedMetadataLog.open(
            sealedBytes: sealedBytes,
            masterKey: masterKey,
            boxId: boxId,
            deviceId: devId,
          ),
        );
      } catch (e) {
        if (devId == deviceId.toLowerCase()) rethrow;
        firstError ??= e;
      }
    }
    if (logs.isEmpty && firstError != null) {
      throw firstError;
    }
    return logs;
  }

  /// Loads all device `.tmm` logs, advances [clock], rebuilds [index], and
  /// returns this device's local operation list.
  Future<List<VaultMetaOp>> syncIntoIndex({
    required Directory bundleDir,
    required String boxId,
    required Uint8List masterKey,
    required HlcClock clock,
    required VaultIndexInMemory index,
  }) async {
    final allLogs = await loadAllLogs(
      bundleDir: bundleDir,
      boxId: boxId,
      masterKey: masterKey,
    );
    final localOps = <VaultMetaOp>[];
    for (final log in allLogs) {
      if (log.deviceId == deviceId) localOps.addAll(log.ops);
      for (final op in log.ops) {
        clock.observe(op.timestamp);
      }
    }
    index.rebuildFromLogs(allLogs);
    return localOps;
  }

  /// Appends [ops] into a snapshot of [localOps], compacts when over threshold,
  /// seals this device's `.tmm` log using a defensive copy of [masterKey],
  /// verifies [assertActive] BEFORE writing to disk, and only then applies
  /// mutations to [index].
  Future<List<VaultMetaOp>> commitOps({
    required Directory bundleDir,
    required String boxId,
    required Uint8List masterKey,
    required List<VaultMetaOp> localOps,
    required VaultIndexInMemory index,
    required List<VaultMetaOp> ops,
    void Function()? assertActive,
  }) async {
    if (ops.isEmpty) return localOps;
    assertActive?.call();
    // Snapshot both localOps and masterKey BEFORE any await so concurrent
    // wipeAndDispose() cannot clear the log list or zero the key mid-seal.
    final opsSnapshot = List<VaultMetaOp>.of(localOps)..addAll(ops);
    final keyCopy = Uint8List.fromList(masterKey);
    try {
      var log = EncryptedMetadataLog(deviceId: deviceId, ops: opsSnapshot);
      var resultOps = opsSnapshot;
      if (log.ops.length > EncryptedMetadataLog.compactionThreshold) {
        log = log.compact();
        resultOps = List<VaultMetaOp>.from(log.ops);
      }
      final sealed = await log.seal(masterKey: keyCopy, boxId: boxId);
      assertActive?.call();
      await BundlePaths.atomicWrite(
        paths.metaLogFile(bundleDir, deviceId),
        sealed,
      );
      assertActive?.call();
      for (final op in ops) {
        index.applyOp(op);
      }
      return resultOps;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
  }
}
