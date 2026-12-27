import 'dart:io';
import 'dart:typed_data';

import '../crypto/pq_crypto.dart';
import '../crypto/vault_manifest.dart';
import '../crypto/vault_uuid.dart';
import 'atomic_file_io.dart';

/// Strict, path-traversal-safe path resolver and atomic file writer for
/// `.tamalock` v2 directory bundles.
///
/// Every identifier (`boxId`, `itemId`, `subId`, `deviceId`) is validated via
/// [VaultUuid.requireSafeId] before constructing any filesystem path.
final class BundlePaths {
  BundlePaths({
    required this.localRootDir,
    Directory? iCloudRootDir,
    Directory? syncedRootDir,
  }) : _syncedRootDir = syncedRootDir ?? iCloudRootDir;

  final Directory localRootDir;
  Directory? _syncedRootDir;

  /// Apple iCloud container or cross-platform user-configured Synced Folder root.
  Directory? get syncedRootDir => _syncedRootDir;

  /// Backwards-compatible alias for [syncedRootDir].
  Directory? get iCloudRootDir => _syncedRootDir;

  void updateSyncedRootDir(Directory? dir) {
    _syncedRootDir = dir;
  }

  Directory rootForLocation(String storageLocation) {
    if (storageLocation == 'icloud' || storageLocation == 'synced_folder') {
      final dir = _syncedRootDir;
      if (dir == null) {
        throw VaultCryptoException(
          storageLocation == 'icloud'
              ? 'icloud_unavailable'
              : 'synced_folder_unavailable',
          storageLocation == 'icloud'
              ? 'iCloud Drive container is not available.'
              : 'Synced Folder is not configured.',
        );
      }
      return dir;
    }
    if (storageLocation != 'local') {
      throw VaultCryptoException(
        'invalid_argument',
        'Unsupported storage location: $storageLocation.',
      );
    }
    return localRootDir;
  }

  List<Directory> get searchRoots => [localRootDir, ?_syncedRootDir];

  Directory bundleDir(String boxId, {required String storageLocation}) {
    final safeBox = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return Directory('${rootForLocation(storageLocation).path}/$safeBox.tamalock');
  }

  Future<Directory?> locateBundleDir(String boxId) async {
    final safeBox = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    for (final root in searchRoots) {
      final dir = Directory('${root.path}/$safeBox.tamalock');
      if (await FileSystemEntity.isLink(dir.path)) continue;
      final mf = manifestFile(dir);
      if (await FileSystemEntity.isLink(mf.path)) continue;
      if (await mf.exists()) return dir;
    }
    return null;
  }

  File manifestFile(Directory bundleDir) => File('${bundleDir.path}/manifest.tml');
  Directory itemsDir(Directory bundleDir) => Directory('${bundleDir.path}/items');
  Directory thumbsDir(Directory bundleDir) => Directory('${bundleDir.path}/thumbs');
  Directory subsDir(Directory bundleDir) => Directory('${bundleDir.path}/subs');
  Directory metaDir(Directory bundleDir) => Directory('${bundleDir.path}/meta');

  File itemFile(Directory bundleDir, String itemId) {
    final safe = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    return File('${itemsDir(bundleDir).path}/$safe.tmi');
  }

  File thumbFile(Directory bundleDir, String itemId) {
    final safe = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    return File('${thumbsDir(bundleDir).path}/$safe.tmt');
  }

  File trickplayFile(Directory bundleDir, String itemId) {
    final safe = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    return File('${thumbsDir(bundleDir).path}/$safe.tpt');
  }

  File subFile(Directory bundleDir, String subId) {
    final safe = VaultUuid.requireSafeId(subId, fieldName: 'subId');
    return File('${subsDir(bundleDir).path}/$safe.tms');
  }

  File metaLogFile(Directory bundleDir, String deviceId) {
    final safe = VaultUuid.requireSafeId(deviceId, fieldName: 'deviceId');
    return File('${metaDir(bundleDir).path}/$safe.tmm');
  }

  Future<void> ensureBundleStructure(Directory bundleDir) async {
    await bundleDir.create(recursive: true);
    await itemsDir(bundleDir).create(recursive: true);
    await thumbsDir(bundleDir).create(recursive: true);
    await subsDir(bundleDir).create(recursive: true);
    await metaDir(bundleDir).create(recursive: true);
  }

  /// Reads `manifest.tml` bytes after rejecting symlinks, missing files, and
  /// manifests exceeding [VaultManifestV2.maxManifestBytes] to prevent OOM DoS.
  static Future<Uint8List> readManifestBytesBounded(File mf) async {
    if (await FileSystemEntity.isLink(mf.path)) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Refusing to read symlinked manifest.tml.',
      );
    }
    if (!await mf.exists()) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Missing manifest.tml.',
      );
    }
    final length = await mf.length();
    if (length > VaultManifestV2.maxManifestBytes) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Manifest exceeds maximum safe size.',
      );
    }
    final bytes = await mf.readAsBytes();
    if (bytes.length > VaultManifestV2.maxManifestBytes) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Manifest exceeds maximum safe size.',
      );
    }
    return bytes;
  }

  /// Writes [bytes] atomically without deleting the previous target prior to
  /// replacement (POSIX `rename(2)` / Win32 `MoveFileExW`).
  static Future<void> atomicWrite(File target, Uint8List bytes) async {
    await target.parent.create(recursive: true);
    final tmp = File('${target.path}.tmp.${VaultUuid.generateV4()}');
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      AtomicFileIo.setPrivatePermissions(tmp.path);
      await AtomicFileIo.replaceAtomically(tmp, target);
    } catch (_) {
      if (await tmp.exists()) await tmp.delete();
      rethrow;
    }
  }

  /// Copies an untrusted `.tamalock` bundle directory while rejecting all
  /// symlinks and permitting only the canonical v2 layout (`manifest.tml` +
  /// `items/`, `thumbs/`, `subs/`, `meta/`).
  static Future<void> copyBundleWithoutSymlinks(
    Directory src,
    Directory dst,
  ) async {
    if (await FileSystemEntity.isLink(src.path)) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Refusing to import symlinked bundle.',
      );
    }
    const allowedDirs = {'items', 'thumbs', 'subs', 'meta'};
    final staging = Directory(
      '${dst.parent.path}/.import_${VaultUuid.generateV4()}.tmp',
    );
    var committed = false;
    try {
      await staging.create(recursive: true);
      final srcManifest = File('${src.path}/manifest.tml');
      final manifestBytes = await readManifestBytesBounded(srcManifest);
      await atomicWrite(
        File('${staging.path}/manifest.tml'),
        manifestBytes,
      );

      for (final sub in allowedDirs) {
        final srcSub = Directory('${src.path}/$sub');
        final subType = await FileSystemEntity.type(
          srcSub.path,
          followLinks: false,
        );
        if (subType == FileSystemEntityType.notFound) continue;
        if (subType != FileSystemEntityType.directory) {
          throw VaultCryptoException(
            'corrupted_container',
            'Refusing to import non-directory or symlinked $sub.',
          );
        }
        final dstSub = Directory('${staging.path}/$sub');
        await dstSub.create(recursive: true);
        await for (final entity in srcSub.list(followLinks: false)) {
          if (entity is Link) {
            throw const VaultCryptoException(
              'corrupted_container',
              'Refusing to import symlink inside bundle.',
            );
          }
          if (entity is! File) continue;
          final name = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
          await entity.copy('${dstSub.path}/$name');
        }
      }

      await staging.rename(dst.path);
      committed = true;
    } finally {
      if (!committed && await staging.exists()) {
        await staging.delete(recursive: true);
      }
    }
  }

  static Future<void> copyDirectoryRecursive(Directory src, Directory dst) async {
    if (await FileSystemEntity.isLink(src.path)) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Refusing to copy symlinked directory.',
      );
    }
    await dst.create(recursive: true);
    await for (final entity in src.list(followLinks: false)) {
      if (entity is Link) {
        throw const VaultCryptoException(
          'corrupted_container',
          'Refusing to copy symlink.',
        );
      }
      final name = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (entity is Directory) {
        await copyDirectoryRecursive(entity, Directory('${dst.path}/$name'));
      } else if (entity is File) {
        await entity.copy('${dst.path}/$name');
      }
    }
  }
}
