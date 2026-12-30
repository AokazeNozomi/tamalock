import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../crypto/chunked_cipher_v2.dart';
import '../crypto/pq_crypto.dart';
import '../crypto/vault_uuid.dart';
import '../vault/vault_index.dart';
import '../io/file_handles.dart';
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
  static const int maxTrickplayBytes = 8 * 1024 * 1024; // 8 MiB
  static const int maxSubtitleBytes = 10 * 1024 * 1024; // 10 MiB

  Future<void> _writeSealedSidecar({
    required Uint8List masterKey,
    required String id,
    required String fieldName,
    required Uint8List plaintext,
    required int maxBytes,
    required String tooLargeMessage,
    required Future<Uint8List> Function(Uint8List masterKey, String safeId)
    deriveKey,
    required String aadPrefix,
    required File Function(String safeId) fileFor,
    RamThumbnailLruCache? cache,
    String Function(String safeId)? cacheKeyFor,
    void Function()? assertActive,
  }) async {
    assertActive?.call();
    if (plaintext.length > maxBytes) {
      throw VaultCryptoException('invalid_argument', tooLargeMessage);
    }
    final safeId = VaultUuid.requireSafeId(id, fieldName: fieldName);
    final key = await deriveKey(masterKey, safeId);
    try {
      final sealed = await PqCrypto.sealBlob(
        plaintext: plaintext,
        key: key,
        aad: Uint8List.fromList(utf8.encode('$aadPrefix:$safeId')),
      );
      assertActive?.call();
      await BundlePaths.atomicWrite(fileFor(safeId), sealed);
      assertActive?.call();
      if (cache != null && cacheKeyFor != null) {
        cache.put(cacheKeyFor(safeId), plaintext);
      }
    } finally {
      PqCrypto.zeroize(key);
    }
  }

  Future<Uint8List?> _readSealedSidecar({
    required Uint8List masterKey,
    required String id,
    required String fieldName,
    required int maxBytes,
    required String tooLargeMessage,
    required Future<Uint8List> Function(Uint8List masterKey, String safeId)
    deriveKey,
    required String aadPrefix,
    required File Function(String safeId) fileFor,
    required bool returnEmptyWhenMissing,
    String? nonRegularErrorMessage,
    RamThumbnailLruCache? cache,
    String Function(String safeId)? cacheKeyFor,
    void Function()? assertActive,
  }) async {
    final safeId = VaultUuid.requireSafeId(id, fieldName: fieldName);
    final cacheKey = (cache != null && cacheKeyFor != null)
        ? cacheKeyFor(safeId)
        : null;
    if (cacheKey != null) {
      final cached = cache!.get(cacheKey);
      if (cached != null) {
        assertActive?.call();
        return Uint8List.fromList(cached);
      }
    }

    final file = fileFor(safeId);
    final Uint8List sealed;
    try {
      sealed = await NativeFileHandles.readBoundedRegularFile(
        file,
        maxBytes: maxBytes + 64,
      );
    } on BoundedFileReadException catch (e) {
      if (e.kind == BoundedReadErrorKind.notFound) {
        return returnEmptyWhenMissing ? Uint8List(0) : null;
      }
      if (e.kind == BoundedReadErrorKind.notRegularFile) {
        if (nonRegularErrorMessage != null) {
          throw VaultCryptoException(
            'corrupted_container',
            nonRegularErrorMessage,
          );
        }
        return null;
      }
      throw VaultCryptoException('corrupted_container', tooLargeMessage);
    }

    final key = await deriveKey(masterKey, safeId);
    try {
      final plain = await PqCrypto.openBlob(
        sealedBlob: sealed,
        key: key,
        aad: Uint8List.fromList(utf8.encode('$aadPrefix:$safeId')),
      );
      try {
        assertActive?.call();
      } catch (_) {
        PqCrypto.zeroize(plain);
        rethrow;
      }
      if (cacheKey != null) {
        cache!.put(cacheKey, plain);
      }
      return plain;
    } finally {
      PqCrypto.zeroize(key);
    }
  }

  Future<void> writeThumbnail({
    required Directory bundleDir,
    required Uint8List masterKey,
    required RamThumbnailLruCache cache,
    required String itemId,
    required Uint8List thumbnailBytes,
    void Function()? assertActive,
  }) => _writeSealedSidecar(
    masterKey: masterKey,
    id: itemId,
    fieldName: 'itemId',
    plaintext: thumbnailBytes,
    maxBytes: maxThumbnailBytes,
    tooLargeMessage: 'Thumbnail exceeds maximum allowed size (8 MiB).',
    deriveKey: PqCrypto.deriveThumbKey,
    aadPrefix: 'tamalock.v2.thumb',
    fileFor: (safeId) => paths.thumbFile(bundleDir, safeId),
    cache: cache,
    cacheKeyFor: (safeId) => safeId,
    assertActive: assertActive,
  );

  Future<Uint8List?> readThumbnail({
    required Directory bundleDir,
    required Uint8List masterKey,
    required RamThumbnailLruCache cache,
    required String itemId,
    void Function()? assertActive,
  }) => _readSealedSidecar(
    masterKey: masterKey,
    id: itemId,
    fieldName: 'itemId',
    maxBytes: maxThumbnailBytes,
    tooLargeMessage: 'Thumbnail exceeds maximum safe size.',
    deriveKey: PqCrypto.deriveThumbKey,
    aadPrefix: 'tamalock.v2.thumb',
    fileFor: (safeId) => paths.thumbFile(bundleDir, safeId),
    returnEmptyWhenMissing: false,
    cache: cache,
    cacheKeyFor: (safeId) => safeId,
    assertActive: assertActive,
  );

  Future<void> writeTrickplay({
    required Directory bundleDir,
    required Uint8List masterKey,
    required RamThumbnailLruCache cache,
    required String itemId,
    required Uint8List trickplayBytes,
    void Function()? assertActive,
  }) => _writeSealedSidecar(
    masterKey: masterKey,
    id: itemId,
    fieldName: 'itemId',
    plaintext: trickplayBytes,
    maxBytes: maxTrickplayBytes,
    tooLargeMessage: 'Trickplay pack exceeds maximum allowed size (8 MiB).',
    deriveKey: PqCrypto.deriveTrickplayKey,
    aadPrefix: 'tamalock.v2.trickplay',
    fileFor: (safeId) => paths.trickplayFile(bundleDir, safeId),
    cache: cache,
    cacheKeyFor: (safeId) => 'trickplay:$safeId',
    assertActive: assertActive,
  );

  Future<Uint8List?> readTrickplay({
    required Directory bundleDir,
    required Uint8List masterKey,
    required RamThumbnailLruCache cache,
    required String itemId,
    void Function()? assertActive,
  }) => _readSealedSidecar(
    masterKey: masterKey,
    id: itemId,
    fieldName: 'itemId',
    maxBytes: maxTrickplayBytes,
    tooLargeMessage: 'Trickplay blob exceeds maximum safe size.',
    deriveKey: PqCrypto.deriveTrickplayKey,
    aadPrefix: 'tamalock.v2.trickplay',
    fileFor: (safeId) => paths.trickplayFile(bundleDir, safeId),
    returnEmptyWhenMissing: false,
    cache: cache,
    cacheKeyFor: (safeId) => 'trickplay:$safeId',
    assertActive: assertActive,
  );

  Future<void> writeSubtitle({
    required Directory bundleDir,
    required Uint8List masterKey,
    required String subId,
    required Uint8List subtitleBytes,
    void Function()? assertActive,
  }) => _writeSealedSidecar(
    masterKey: masterKey,
    id: subId,
    fieldName: 'subId',
    plaintext: subtitleBytes,
    maxBytes: maxSubtitleBytes,
    tooLargeMessage: 'Subtitle track exceeds maximum allowed size (10 MiB).',
    deriveKey: PqCrypto.deriveSubtitleKey,
    aadPrefix: 'tamalock.v2.sub',
    fileFor: (safeSub) => paths.subFile(bundleDir, safeSub),
    assertActive: assertActive,
  );

  Future<Uint8List> readSubtitle({
    required Directory bundleDir,
    required Uint8List masterKey,
    required String subId,
  }) async => (await _readSealedSidecar(
    masterKey: masterKey,
    id: subId,
    fieldName: 'subId',
    maxBytes: maxSubtitleBytes,
    tooLargeMessage: 'Subtitle track exceeds maximum allowed size (10 MiB).',
    deriveKey: PqCrypto.deriveSubtitleKey,
    aadPrefix: 'tamalock.v2.sub',
    fileFor: (safeSub) => paths.subFile(bundleDir, safeSub),
    returnEmptyWhenMissing: true,
    nonRegularErrorMessage:
        'Refusing to read symlinked or non-regular subtitle blob.',
  ))!;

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
