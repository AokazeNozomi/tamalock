import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../crypto/pq_crypto.dart';
import '../crypto/vault_manifest.dart';
import '../crypto/vault_uuid.dart';
import 'native_file_handles.dart';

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
    return Directory(
      p.join(rootForLocation(storageLocation).path, '$safeBox.tamalock'),
    );
  }

  Future<Directory?> locateBundleDir(String boxId) async {
    final safeBox = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    for (final root in searchRoots) {
      final dir = Directory(p.join(root.path, '$safeBox.tamalock'));
      if (await FileSystemEntity.isLink(dir.path)) continue;
      final mf = manifestFile(dir);
      if (await FileSystemEntity.isLink(mf.path)) continue;
      if (await mf.exists()) return dir;
    }
    return null;
  }

  File manifestFile(Directory bundleDir) =>
      File(p.join(bundleDir.path, 'manifest.tml'));
  Directory itemsDir(Directory bundleDir) =>
      Directory(p.join(bundleDir.path, 'items'));
  Directory thumbsDir(Directory bundleDir) =>
      Directory(p.join(bundleDir.path, 'thumbs'));
  Directory subsDir(Directory bundleDir) =>
      Directory(p.join(bundleDir.path, 'subs'));
  Directory metaDir(Directory bundleDir) =>
      Directory(p.join(bundleDir.path, 'meta'));

  File itemFile(Directory bundleDir, String itemId) {
    final safe = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    return File(p.join(itemsDir(bundleDir).path, '$safe.tmi'));
  }

  File thumbFile(Directory bundleDir, String itemId) {
    final safe = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    return File(p.join(thumbsDir(bundleDir).path, '$safe.tmt'));
  }

  File trickplayFile(Directory bundleDir, String itemId) {
    final safe = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    return File(p.join(thumbsDir(bundleDir).path, '$safe.tpt'));
  }

  File subFile(Directory bundleDir, String subId) {
    final safe = VaultUuid.requireSafeId(subId, fieldName: 'subId');
    return File(p.join(subsDir(bundleDir).path, '$safe.tms'));
  }

  File metaLogFile(Directory bundleDir, String deviceId) {
    final safe = VaultUuid.requireSafeId(deviceId, fieldName: 'deviceId');
    return File(p.join(metaDir(bundleDir).path, '$safe.tmm'));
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
    try {
      return await NativeFileHandles.readBoundedRegularFile(
        mf,
        maxBytes: VaultManifestV2.maxManifestBytes,
      );
    } on BoundedFileReadException catch (e) {
      switch (e.kind) {
        case BoundedReadErrorKind.notFound:
          throw const VaultCryptoException(
            'corrupted_container',
            'Missing manifest.tml.',
          );
        case BoundedReadErrorKind.notRegularFile:
          throw const VaultCryptoException(
            'corrupted_container',
            'Refusing to read symlinked or non-regular manifest.tml.',
          );
        case BoundedReadErrorKind.tooLarge:
          throw const VaultCryptoException(
            'corrupted_container',
            'Manifest exceeds maximum safe size.',
          );
      }
    }
  }

  /// Writes [bytes] atomically via an exclusive `0600` temp file without
  /// deleting the previous target prior to replacement (POSIX `rename(2)` /
  /// Win32 `MoveFileExW`).
  static Future<void> atomicWrite(File target, Uint8List bytes) async {
    await target.parent.create(recursive: true);
    NativeFileHandles.setPrivatePermissions(
      target.parent.path,
      isDirectory: true,
    );
    final tmp = File('${target.path}.tmp.${VaultUuid.generateV4()}');
    ExclusivePrivateFileWriter? writer;
    var committed = false;
    try {
      writer = await NativeFileHandles.openExclusivePrivateFile(tmp.path);
      await writer.writeFrom(bytes);
      await writer.flush();
      await writer.close();
      writer = null;
      await NativeFileHandles.replaceAtomically(tmp, target);
      committed = true;
    } finally {
      if (!committed) {
        try {
          await writer?.close();
        } catch (_) {}
        if (await tmp.exists()) {
          try {
            await tmp.delete();
          } catch (_) {}
        }
      }
    }
  }

  /// Copies an untrusted `.tamalock` bundle directory while rejecting all
  /// symlinks and non-regular files and permitting only the canonical v2 layout
  /// (`manifest.tml` + `items/`, `thumbs/`, `subs/`, `meta/`).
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
      p.join(dst.parent.path, '.import_${VaultUuid.generateV4()}.tmp'),
    );
    var committed = false;
    try {
      await staging.create(recursive: true);
      NativeFileHandles.setPrivatePermissions(staging.path, isDirectory: true);
      final srcManifest = File(p.join(src.path, 'manifest.tml'));
      final manifestBytes = await readManifestBytesBounded(srcManifest);
      await atomicWrite(
        File(p.join(staging.path, 'manifest.tml')),
        manifestBytes,
      );

      for (final sub in allowedDirs) {
        final srcSub = Directory(p.join(src.path, sub));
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
        final dstSub = Directory(p.join(staging.path, sub));
        await dstSub.create(recursive: true);
        NativeFileHandles.setPrivatePermissions(dstSub.path, isDirectory: true);
        await for (final entity in srcSub.list(followLinks: false)) {
          if (entity is Link) {
            throw const VaultCryptoException(
              'corrupted_container',
              'Refusing to import symlink inside bundle.',
            );
          }
          if (entity is Directory) continue;
          if (entity is! File) {
            throw const VaultCryptoException(
              'corrupted_container',
              'Refusing to import non-regular file inside bundle.',
            );
          }
          final name = p.basename(entity.path);
          try {
            await NativeFileHandles.copyRegularFilePrivate(
              entity,
              File(p.join(dstSub.path, name)),
            );
          } on BoundedFileReadException catch (e) {
            throw VaultCryptoException(
              'corrupted_container',
              'Refusing to import symlinked, missing, or non-regular file: ${e.message}',
            );
          }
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
}
