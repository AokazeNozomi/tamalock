import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../crypto/chunked_cipher_v2.dart';
import '../crypto/pq_crypto.dart';
import '../crypto/vault_uuid.dart';
import '../vault/vault_index.dart';
import 'native_file_handles.dart';
import 'bundle_paths.dart';

/// Dedicated encrypted blob I/O repository handling `.tmi` chunked media blobs,
/// `.tmt` encrypted thumbnails (with bounded zeroizing RAM LRU cache), and
/// `.tms` encrypted subtitle tracks.
final class VaultBlobRepository {
  const VaultBlobRepository(this.paths);

  final BundlePaths paths;

  Future<void> writeItemBytes({
    required Directory bundleDir,
    required Uint8List masterKey,
    required String itemId,
    required Uint8List plaintext,
    int chunkSize = ChunkedHeaderV2.defaultChunkSize,
    void Function()? assertActive,
  }) async {
    assertActive?.call();
    final safeId = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    final encrypted = await ChunkedCipherV2.encryptBytes(
      plaintext: plaintext,
      masterKey: masterKey,
      itemUuid: safeId,
      chunkSize: chunkSize,
    );
    assertActive?.call();
    await BundlePaths.atomicWrite(paths.itemFile(bundleDir, safeId), encrypted);
  }

  Future<({ChunkedHeaderV2 header, String contentSha256})>
  writeItemFromReaderWithHash({
    required Directory bundleDir,
    required Uint8List masterKey,
    required String itemId,
    required int plaintextSize,
    required Future<Uint8List> Function(int offset, int length) readRange,
    int chunkSize = ChunkedHeaderV2.defaultChunkSize,
    void Function()? assertActive,
  }) async {
    final safeId = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    return ChunkedCipherV2.encryptFromReaderWithHash(
      plaintextSize: plaintextSize,
      readRange: readRange,
      destFile: paths.itemFile(bundleDir, safeId),
      masterKey: masterKey,
      itemUuid: safeId,
      chunkSize: chunkSize,
      assertActive: assertActive,
    );
  }

  Future<({ChunkedHeaderV2 header, String contentSha256})>
  writeItemFileWithHash({
    required Directory bundleDir,
    required Uint8List masterKey,
    required String itemId,
    required File sourceFile,
    int chunkSize = ChunkedHeaderV2.defaultChunkSize,
    void Function()? assertActive,
  }) async {
    final safeId = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    return ChunkedCipherV2.encryptFileWithHash(
      sourceFile: sourceFile,
      destFile: paths.itemFile(bundleDir, safeId),
      masterKey: masterKey,
      itemUuid: safeId,
      chunkSize: chunkSize,
      assertActive: assertActive,
    );
  }

  Future<String> computeItemSha256({
    required Directory bundleDir,
    required Uint8List masterKey,
    required String itemId,
    void Function()? assertActive,
  }) async {
    final safeId = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    return ChunkedCipherV2.computeEncryptedFileSha256(
      encryptedFile: paths.itemFile(bundleDir, safeId),
      masterKey: masterKey,
      expectedItemUuid: safeId,
      assertActive: assertActive,
    );
  }

  Future<Uint8List> readItemBytes({
    required Directory bundleDir,
    required Uint8List masterKey,
    required String itemId,
    int? maxPlaintextBytes,
  }) async {
    final safeId = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    final file = paths.itemFile(bundleDir, safeId);
    return ChunkedCipherV2.decryptFile(
      encryptedFile: file,
      masterKey: masterKey,
      expectedItemUuid: safeId,
      maxPlaintextBytes: maxPlaintextBytes,
    );
  }

  Future<Uint8List> readItemRange({
    required Directory bundleDir,
    required Uint8List masterKey,
    required String itemId,
    required int offset,
    required int length,
  }) async {
    final safeId = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    final file = paths.itemFile(bundleDir, safeId);
    return ChunkedCipherV2.readRangeFromFile(
      encryptedFile: file,
      masterKey: masterKey,
      offset: offset,
      length: length,
      expectedItemUuid: safeId,
    );
  }

  static const int maxThumbnailBytes = 8 * 1024 * 1024; // 8 MiB

  Future<void> writeThumbnail({
    required Directory bundleDir,
    required Uint8List masterKey,
    required RamThumbnailLruCache cache,
    required String itemId,
    required Uint8List thumbnailBytes,
    void Function()? assertActive,
  }) async {
    assertActive?.call();
    if (thumbnailBytes.length > maxThumbnailBytes) {
      throw const VaultCryptoException(
        'invalid_argument',
        'Thumbnail exceeds maximum allowed size (8 MiB).',
      );
    }
    final safeId = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    final key = await PqCrypto.deriveThumbKey(masterKey, safeId);
    try {
      final sealed = await PqCrypto.sealBlob(
        plaintext: thumbnailBytes,
        key: key,
        aad: Uint8List.fromList(utf8.encode('tamalock.v2.thumb:$safeId')),
      );
      assertActive?.call();
      await BundlePaths.atomicWrite(paths.thumbFile(bundleDir, safeId), sealed);
      assertActive?.call();
      cache.put(safeId, thumbnailBytes);
    } finally {
      PqCrypto.zeroize(key);
    }
  }

  Future<Uint8List?> readThumbnail({
    required Directory bundleDir,
    required Uint8List masterKey,
    required RamThumbnailLruCache cache,
    required String itemId,
    void Function()? assertActive,
  }) async {
    final safeId = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    final cached = cache.get(safeId);
    if (cached != null) return Uint8List.fromList(cached);

    final file = paths.thumbFile(bundleDir, safeId);
    const maxThumbSealedBytes = 8 * 1024 * 1024 + 64;
    final Uint8List sealed;
    try {
      sealed = await NativeFileHandles.readBoundedRegularFile(
        file,
        maxBytes: maxThumbSealedBytes,
      );
    } on BoundedFileReadException catch (e) {
      if (e.kind == BoundedReadErrorKind.notFound ||
          e.kind == BoundedReadErrorKind.notRegularFile) {
        return null;
      }
      throw const VaultCryptoException(
        'corrupted_container',
        'Thumbnail exceeds maximum safe size.',
      );
    }

    final key = await PqCrypto.deriveThumbKey(masterKey, safeId);
    try {
      final plain = await PqCrypto.openBlob(
        sealedBlob: sealed,
        key: key,
        aad: Uint8List.fromList(utf8.encode('tamalock.v2.thumb:$safeId')),
      );
      try {
        assertActive?.call();
      } catch (_) {
        PqCrypto.zeroize(plain);
        rethrow;
      }
      cache.put(safeId, plain);
      return plain;
    } finally {
      PqCrypto.zeroize(key);
    }
  }

  static const int maxTrickplayBytes = 8 * 1024 * 1024; // 8 MiB

  Future<void> writeTrickplay({
    required Directory bundleDir,
    required Uint8List masterKey,
    required RamThumbnailLruCache cache,
    required String itemId,
    required Uint8List trickplayBytes,
    void Function()? assertActive,
  }) async {
    assertActive?.call();
    if (trickplayBytes.length > maxTrickplayBytes) {
      throw const VaultCryptoException(
        'invalid_argument',
        'Trickplay pack exceeds maximum allowed size (8 MiB).',
      );
    }
    final safeId = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    final key = await PqCrypto.deriveTrickplayKey(masterKey, safeId);
    try {
      final sealed = await PqCrypto.sealBlob(
        plaintext: trickplayBytes,
        key: key,
        aad: Uint8List.fromList(utf8.encode('tamalock.v2.trickplay:$safeId')),
      );
      assertActive?.call();
      await BundlePaths.atomicWrite(
        paths.trickplayFile(bundleDir, safeId),
        sealed,
      );
      assertActive?.call();
      cache.put('trickplay:$safeId', trickplayBytes);
    } finally {
      PqCrypto.zeroize(key);
    }
  }

  Future<Uint8List?> readTrickplay({
    required Directory bundleDir,
    required Uint8List masterKey,
    required RamThumbnailLruCache cache,
    required String itemId,
    void Function()? assertActive,
  }) async {
    final safeId = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    final cacheKey = 'trickplay:$safeId';
    final cached = cache.get(cacheKey);
    if (cached != null) return Uint8List.fromList(cached);

    final file = paths.trickplayFile(bundleDir, safeId);
    const maxSealedBytes = maxTrickplayBytes + 64;
    final Uint8List sealed;
    try {
      sealed = await NativeFileHandles.readBoundedRegularFile(
        file,
        maxBytes: maxSealedBytes,
      );
    } on BoundedFileReadException catch (e) {
      if (e.kind == BoundedReadErrorKind.notFound ||
          e.kind == BoundedReadErrorKind.notRegularFile) {
        return null;
      }
      throw const VaultCryptoException(
        'corrupted_container',
        'Trickplay blob exceeds maximum safe size.',
      );
    }

    final key = await PqCrypto.deriveTrickplayKey(masterKey, safeId);
    try {
      final plain = await PqCrypto.openBlob(
        sealedBlob: sealed,
        key: key,
        aad: Uint8List.fromList(utf8.encode('tamalock.v2.trickplay:$safeId')),
      );
      try {
        assertActive?.call();
      } catch (_) {
        PqCrypto.zeroize(plain);
        rethrow;
      }
      cache.put(cacheKey, plain);
      return plain;
    } finally {
      PqCrypto.zeroize(key);
    }
  }

  static const int maxSubtitleBytes = 10 * 1024 * 1024; // 10 MiB

  Future<void> writeSubtitle({
    required Directory bundleDir,
    required Uint8List masterKey,
    required String subId,
    required Uint8List subtitleBytes,
    void Function()? assertActive,
  }) async {
    assertActive?.call();
    if (subtitleBytes.length > maxSubtitleBytes) {
      throw const VaultCryptoException(
        'invalid_argument',
        'Subtitle track exceeds maximum allowed size (10 MiB).',
      );
    }
    final safeSub = VaultUuid.requireSafeId(subId, fieldName: 'subId');
    final key = await PqCrypto.deriveSubtitleKey(masterKey, safeSub);
    try {
      final sealed = await PqCrypto.sealBlob(
        plaintext: subtitleBytes,
        key: key,
        aad: Uint8List.fromList(utf8.encode('tamalock.v2.sub:$safeSub')),
      );
      assertActive?.call();
      await BundlePaths.atomicWrite(paths.subFile(bundleDir, safeSub), sealed);
    } finally {
      PqCrypto.zeroize(key);
    }
  }

  Future<Uint8List> readSubtitle({
    required Directory bundleDir,
    required Uint8List masterKey,
    required String subId,
  }) async {
    final safeSub = VaultUuid.requireSafeId(subId, fieldName: 'subId');
    final file = paths.subFile(bundleDir, safeSub);
    const maxSubSealedBytes = maxSubtitleBytes + 64;
    final Uint8List sealed;
    try {
      sealed = await NativeFileHandles.readBoundedRegularFile(
        file,
        maxBytes: maxSubSealedBytes,
      );
    } on BoundedFileReadException catch (e) {
      if (e.kind == BoundedReadErrorKind.notFound) {
        return Uint8List(0);
      }
      if (e.kind == BoundedReadErrorKind.notRegularFile) {
        throw const VaultCryptoException(
          'corrupted_container',
          'Refusing to read symlinked or non-regular subtitle blob.',
        );
      }
      throw const VaultCryptoException(
        'corrupted_container',
        'Subtitle track exceeds maximum allowed size (10 MiB).',
      );
    }
    final key = await PqCrypto.deriveSubtitleKey(masterKey, safeSub);
    try {
      return await PqCrypto.openBlob(
        sealedBlob: sealed,
        key: key,
        aad: Uint8List.fromList(utf8.encode('tamalock.v2.sub:$safeSub')),
      );
    } finally {
      PqCrypto.zeroize(key);
    }
  }

  Future<void> deleteItemBlobs({
    required Directory bundleDir,
    required RamThumbnailLruCache cache,
    required String itemId,
  }) async {
    final safeId = VaultUuid.requireSafeId(itemId, fieldName: 'itemId');
    cache.remove(safeId);
    cache.remove('trickplay:$safeId');
    final blob = paths.itemFile(bundleDir, safeId);
    if (await blob.exists()) await blob.delete();
    final thumb = paths.thumbFile(bundleDir, safeId);
    if (await thumb.exists()) await thumb.delete();
    final trickplay = paths.trickplayFile(bundleDir, safeId);
    if (await trickplay.exists()) await trickplay.delete();
  }

  Future<void> deleteSubtitleBlob({
    required Directory bundleDir,
    required String subId,
  }) async {
    final sub = paths.subFile(bundleDir, subId);
    if (await sub.exists()) await sub.delete();
  }
}
