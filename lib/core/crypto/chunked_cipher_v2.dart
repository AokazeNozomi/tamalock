import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'crypto_worker.dart';
import 'pq_crypto.dart';
import 'vault_uuid.dart';
import '../io/file_handles.dart';

/// 48-byte big-endian binary header for `.tmi` v2 chunked encrypted blobs.
final class ChunkedHeaderV2 {
  const ChunkedHeaderV2({
    required this.itemUuid,
    required this.plaintextSize,
    this.chunkSize = defaultChunkSize,
    this.version = currentVersion,
  });

  static const List<int> magic = [0x54, 0x4D, 0x4C, 0x32]; // "TML2"
  static const int currentVersion = 2;
  static const int headerSize = 48;
  static const int tagSize = 16;
  static const int defaultChunkSize = 65536; // 64 KiB
  static const int minChunkSize = 64;
  static const int maxChunkSize = 4 * 1024 * 1024; // 4 MiB
  static const int maxSupportedPlaintextSize = 1 << 40; // 1 TiB

  final int version;
  final int chunkSize;
  final int plaintextSize;
  final String itemUuid;

  /// Number of authenticated GCM chunks. Empty files (`plaintextSize == 0`)
  /// still carry 1 authenticated 0-byte final chunk (16-byte GCM tag) so
  /// 0-byte truncation/forgery cannot bypass authentication.
  int get chunkCount =>
      plaintextSize == 0 ? 1 : ((plaintextSize - 1) ~/ chunkSize) + 1;

  int get expectedEncryptedSize =>
      headerSize + plaintextSize + chunkCount * tagSize;

  Uint8List serialize() {
    final out = Uint8List(headerSize);
    final bd = ByteData.sublistView(out);
    for (var i = 0; i < 4; i++) {
      out[i] = magic[i];
    }
    out[4] = version;
    bd.setUint32(8, chunkSize, Endian.big);
    bd.setUint64(12, plaintextSize, Endian.big);
    out.setRange(20, 36, VaultUuid.toBytes(itemUuid));
    return out;
  }

  static ChunkedHeaderV2 deserialize(Uint8List data) {
    if (data.length < headerSize) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Chunked header truncated.',
      );
    }
    for (var i = 0; i < 4; i++) {
      if (data[i] != magic[i]) {
        throw const VaultCryptoException(
          'corrupted_container',
          'Invalid TML2 magic bytes.',
        );
      }
    }
    final version = data[4];
    if (version != currentVersion) {
      throw VaultCryptoException(
        'unsupported_version',
        'Unsupported chunked container version: $version.',
      );
    }
    if (data[5] != 0 || data[6] != 0 || data[7] != 0) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Non-zero reserved header bytes.',
      );
    }
    for (var i = 36; i < headerSize; i++) {
      if (data[i] != 0) {
        throw const VaultCryptoException(
          'corrupted_container',
          'Non-zero reserved trailing header bytes.',
        );
      }
    }
    final bd = ByteData.sublistView(data, 0, headerSize);
    final chunkSize = bd.getUint32(8, Endian.big);
    if (chunkSize < minChunkSize || chunkSize > maxChunkSize) {
      throw VaultCryptoException(
        'corrupted_container',
        'Out-of-bounds chunk size: $chunkSize.',
      );
    }
    final plaintextSize = bd.getUint64(12, Endian.big);
    if (plaintextSize < 0 || plaintextSize > maxSupportedPlaintextSize) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Out-of-bounds plaintext size.',
      );
    }
    final uuid = VaultUuid.fromBytes(Uint8List.sublistView(data, 20, 36));
    return ChunkedHeaderV2(
      version: version,
      chunkSize: chunkSize,
      plaintextSize: plaintextSize,
      itemUuid: uuid,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChunkedHeaderV2 &&
      other.version == version &&
      other.chunkSize == chunkSize &&
      other.plaintextSize == plaintextSize &&
      other.itemUuid.toLowerCase() == itemUuid.toLowerCase();

  @override
  int get hashCode =>
      Object.hash(version, chunkSize, plaintextSize, itemUuid.toLowerCase());
}

/// Reusable per-item AES-256-GCM chunk cipher context holding derived subkeys
/// (`fileKey`, `noncePrefix`, `uuidBytes`) and zeroizing them cleanly on
/// [dispose].
final class ItemCipherContext {
  ItemCipherContext._(this._fileKey, this._noncePrefix, this._uuidBytes);

  final Uint8List _fileKey;
  final Uint8List _noncePrefix;
  final Uint8List _uuidBytes;
  bool _disposed = false;

  bool get isDisposed => _disposed;

  Uint8List get fileKey {
    _ensureActive();
    return _fileKey;
  }

  Uint8List get noncePrefix {
    _ensureActive();
    return _noncePrefix;
  }

  Uint8List get uuidBytes {
    _ensureActive();
    return _uuidBytes;
  }

  void _ensureActive() {
    if (_disposed) {
      throw const VaultCryptoException(
        'context_disposed',
        'ItemCipherContext has been disposed.',
      );
    }
  }

  static Future<ItemCipherContext> derive({
    required Uint8List masterKey,
    required String itemUuid,
  }) async {
    final canonical = itemUuid.toLowerCase();
    final fileKey = await PqCrypto.deriveItemKey(masterKey, canonical);
    final noncePrefix = await PqCrypto.deriveItemNoncePrefix(
      masterKey,
      canonical,
    );
    return ItemCipherContext._(
      fileKey,
      noncePrefix,
      VaultUuid.toBytes(canonical),
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    PqCrypto.zeroize(_fileKey);
    PqCrypto.zeroize(_noncePrefix);
  }
}

/// Chunked **AES-256-GCM** random-access file cipher (`v2`, 64 KiB default chunks).
abstract final class ChunkedCipherV2 {
  static const int _fileEncryptBatchTargetBytes = 256 * 1024; // 256 KiB
  static const int _fileDecryptBatchTargetBytes = 1024 * 1024; // 1 MiB
  static const int _hashStreamChunkBytes =
      ChunkedHeaderV2.defaultChunkSize; // 64 KiB

  static String _bytesToHex(List<int> bytes) {
    final out = StringBuffer();
    for (final b in bytes) {
      out.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return out.toString();
  }

  /// Streams [sourceFile] in 64 KiB chunks into a streaming O(1)-RAM SHA-256
  /// sink via `NativeFileHandles.openRegularFileReadOnly`, zeroizing every chunk.
  static Future<({String sha256, int sizeBytes})> computeFileSha256(
    File sourceFile, {
    void Function()? assertActive,
  }) async {
    assertActive?.call();
    final RegularFileReader reader;
    try {
      reader = await NativeFileHandles.openRegularFileReadOnly(sourceFile);
    } on BoundedFileReadException catch (e) {
      throw VaultCryptoException(
        'corrupted_container',
        'Refusing to hash symlinked, missing, or non-regular file: ${e.message}',
      );
    }
    try {
      // Uses toSync().newHashSink() so SHA-256 streams in O(1) RAM (64-byte
      // block buffer) instead of buffering the entire file in BytesBuilder.
      final sink = Sha256().toSync().newHashSink();
      var totalBytes = 0;
      while (true) {
        assertActive?.call();
        final chunk = await reader.read(_hashStreamChunkBytes);
        if (chunk.isEmpty) break;
        try {
          sink.add(chunk);
          totalBytes += chunk.length;
        } finally {
          PqCrypto.zeroize(chunk);
        }
      }
      sink.close();
      final digest = await sink.hash();
      return (sha256: _bytesToHex(digest.bytes), sizeBytes: totalBytes);
    } finally {
      await reader.close();
    }
  }

  /// Computes lowercase hex SHA-256 for an in-memory [plaintext] buffer.
  static Future<String> computeBytesSha256(Uint8List plaintext) async {
    final digest = await Sha256().hash(plaintext);
    return _bytesToHex(digest.bytes);
  }

  /// Opens, header-validates, size-checks, and derives the [ItemCipherContext]
  /// for an encrypted `.tmi` blob via a single `O_NOFOLLOW | O_NONBLOCK`
  /// regular-file handle. Disposes context and closes reader on any error.
  static Future<
    ({
      RegularFileReader reader,
      int fileLength,
      ChunkedHeaderV2 header,
      ItemCipherContext context,
    })
  >
  openVerifiedBlob({
    required File encryptedFile,
    required Uint8List masterKey,
    String? expectedItemUuid,
    int? maxPlaintextBytes,
  }) async {
    final RegularFileReader reader;
    try {
      reader = await NativeFileHandles.openRegularFileReadOnly(encryptedFile);
    } on BoundedFileReadException catch (e) {
      throw VaultCryptoException(
        'corrupted_container',
        'Refusing to read symlinked, missing, or non-regular item blob: ${e.message}',
      );
    }
    ItemCipherContext? ctx;
    try {
      final fileLength = await reader.length();
      await reader.setPosition(0);
      final header = ChunkedHeaderV2.deserialize(
        await reader.read(ChunkedHeaderV2.headerSize),
      );
      if (expectedItemUuid != null &&
          header.itemUuid.toLowerCase() != expectedItemUuid.toLowerCase()) {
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
      if (maxPlaintextBytes != null &&
          header.plaintextSize > maxPlaintextBytes) {
        throw VaultCryptoException(
          'size_limit_exceeded',
          'Encrypted item plaintext (${header.plaintextSize} bytes) exceeds limit ($maxPlaintextBytes bytes).',
        );
      }
      ctx = await ItemCipherContext.derive(
        masterKey: masterKey,
        itemUuid: header.itemUuid,
      );
      return (
        reader: reader,
        fileLength: fileLength,
        header: header,
        context: ctx,
      );
    } catch (_) {
      ctx?.dispose();
      try {
        await reader.close();
      } catch (_) {}
      rethrow;
    }
  }

  /// Streams decryption of [encryptedFile] in bounded [batchBytes] slices,
  /// authenticating 0-byte containers, invoking [onSlice] for each plaintext
  /// slice, and zeroizing every slice immediately afterward.
  static Future<void> streamDecrypt({
    required File encryptedFile,
    required Uint8List masterKey,
    required String expectedItemUuid,
    required Future<void> Function(Uint8List slice) onSlice,
    int batchBytes = _fileEncryptBatchTargetBytes,
    void Function()? assertActive,
  }) async {
    if (batchBytes <= 0) {
      throw const VaultCryptoException(
        'invalid_argument',
        'batchBytes must be positive.',
      );
    }
    assertActive?.call();
    final blob = await openVerifiedBlob(
      encryptedFile: encryptedFile,
      masterKey: masterKey,
      expectedItemUuid: expectedItemUuid,
    );
    try {
      if (blob.header.plaintextSize == 0) {
        assertActive?.call();
        await readRangeFromRegularFile(
          reader: blob.reader,
          fileLength: blob.fileLength,
          cachedContext: blob.context,
          offset: 0,
          length: 0,
          cachedHeader: blob.header,
          expectedItemUuid: expectedItemUuid,
        );
        return;
      }
      var offset = 0;
      while (offset < blob.header.plaintextSize) {
        assertActive?.call();
        final len = math.min(batchBytes, blob.header.plaintextSize - offset);
        final slice = await readRangeFromRegularFile(
          reader: blob.reader,
          fileLength: blob.fileLength,
          cachedContext: blob.context,
          offset: offset,
          length: len,
          cachedHeader: blob.header,
          expectedItemUuid: expectedItemUuid,
        );
        if (slice.isEmpty) {
          throw const VaultCryptoException(
            'corrupted_container',
            'Unexpected empty decrypted slice before EOF.',
          );
        }
        try {
          await onSlice(slice);
        } finally {
          PqCrypto.zeroize(slice);
        }
        offset += slice.length;
      }
    } finally {
      blob.context.dispose();
      try {
        await blob.reader.close();
      } catch (_) {}
    }
  }

  /// Streams decryption of [encryptedFile] in bounded 256 KiB batches into an
  /// O(1)-RAM SHA-256 sink, rejecting symlinks and zeroizing every plaintext
  /// batch immediately after hashing.
  static Future<String> computeEncryptedFileSha256({
    required File encryptedFile,
    required Uint8List masterKey,
    required String expectedItemUuid,
    void Function()? assertActive,
  }) async {
    assertActive?.call();
    if (await FileSystemEntity.isLink(encryptedFile.path)) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Refusing to hash symlinked item blob.',
      );
    }
    final sink = Sha256().toSync().newHashSink();
    await streamDecrypt(
      encryptedFile: encryptedFile,
      masterKey: masterKey,
      expectedItemUuid: expectedItemUuid,
      assertActive: assertActive,
      onSlice: (slice) async {
        sink.add(slice);
      },
    );
    sink.close();
    final digest = await sink.hash();
    return _bytesToHex(digest.bytes);
  }

  /// Encrypts [plaintext] into an `TML2` container in memory via [CryptoWorker].
  static Future<Uint8List> encryptBytes({
    required Uint8List plaintext,
    required Uint8List masterKey,
    required String itemUuid,
    int chunkSize = ChunkedHeaderV2.defaultChunkSize,
  }) async {
    final canonical = itemUuid.toLowerCase();
    final header = ChunkedHeaderV2(
      itemUuid: canonical,
      plaintextSize: plaintext.length,
      chunkSize: chunkSize,
    );
    final ctx = await ItemCipherContext.derive(
      masterKey: masterKey,
      itemUuid: canonical,
    );
    try {
      final out = Uint8List(header.expectedEncryptedSize);
      out.setRange(0, ChunkedHeaderV2.headerSize, header.serialize());

      final payload = await CryptoWorker.instance.encryptChunks(
        fileKey: ctx.fileKey,
        noncePrefix: ctx.noncePrefix,
        uuidBytes: ctx.uuidBytes,
        plaintext: plaintext,
        chunkSize: chunkSize,
        startChunkIndex: 0,
        totalChunks: header.chunkCount,
        isEmptyFile: plaintext.isEmpty,
      );
      out.setRange(
        ChunkedHeaderV2.headerSize,
        ChunkedHeaderV2.headerSize + payload.length,
        payload,
      );
      return out;
    } finally {
      ctx.dispose();
    }
  }

  /// Decrypts and authenticates an entire in-memory `TML2` container via
  /// [CryptoWorker].
  static Future<Uint8List> decryptBytes({
    required Uint8List encrypted,
    required Uint8List masterKey,
    String? expectedItemUuid,
  }) async {
    final header = ChunkedHeaderV2.deserialize(encrypted);
    if (expectedItemUuid != null &&
        header.itemUuid.toLowerCase() != expectedItemUuid.toLowerCase()) {
      throw const VaultCryptoException(
        'authentication_failed',
        'Encrypted blob UUID does not match requested item.',
      );
    }
    if (encrypted.length != header.expectedEncryptedSize) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Encrypted payload size mismatch.',
      );
    }

    final ctx = await ItemCipherContext.derive(
      masterKey: masterKey,
      itemUuid: header.itemUuid,
    );
    try {
      final blocks = Uint8List.sublistView(
        encrypted,
        ChunkedHeaderV2.headerSize,
      );
      return await CryptoWorker.instance.decryptChunks(
        fileKey: ctx.fileKey,
        noncePrefix: ctx.noncePrefix,
        uuidBytes: ctx.uuidBytes,
        encryptedBlocks: blocks,
        chunkSize: header.chunkSize,
        plaintextSize: header.plaintextSize,
        firstChunk: 0,
        lastChunk: header.chunkCount - 1,
        totalChunks: header.chunkCount,
        sliceOffsetInFirstChunk: 0,
        outputLength: header.plaintextSize,
      );
    } finally {
      ctx.dispose();
    }
  }

  /// Streams [sourceFile] chunk-by-chunk into an atomically written encrypted
  /// [destFile] using O(1) memory (`~256 KiB` working buffer) with AES-256-GCM
  /// offloaded to [CryptoWorker].
  static Future<ChunkedHeaderV2> encryptFile({
    required File sourceFile,
    required File destFile,
    required Uint8List masterKey,
    required String itemUuid,
    int chunkSize = ChunkedHeaderV2.defaultChunkSize,
    void Function()? assertActive,
  }) => _encryptFileInternal(
    sourceFile: sourceFile,
    destFile: destFile,
    masterKey: masterKey,
    itemUuid: itemUuid,
    chunkSize: chunkSize,
    assertActive: assertActive,
  );

  /// Streams [sourceFile] into [destFile] while computing the lowercase hex
  /// SHA-256 digest of the exact plaintext bytes encrypted in a single pass.
  static Future<({ChunkedHeaderV2 header, String contentSha256})>
  encryptFileWithHash({
    required File sourceFile,
    required File destFile,
    required Uint8List masterKey,
    required String itemUuid,
    int chunkSize = ChunkedHeaderV2.defaultChunkSize,
    void Function()? assertActive,
  }) async {
    // Uses toSync().newHashSink() for O(1) streaming RAM usage and synchronous
    // consumption before each plaintext batch is zeroized.
    final sink = Sha256().toSync().newHashSink();
    final header = await _encryptFileInternal(
      sourceFile: sourceFile,
      destFile: destFile,
      masterKey: masterKey,
      itemUuid: itemUuid,
      chunkSize: chunkSize,
      assertActive: assertActive,
      plaintextHashSink: sink,
    );
    sink.close();
    final digest = await sink.hash();
    return (header: header, contentSha256: _bytesToHex(digest.bytes));
  }

  /// Streams plaintext from [readRange] in encrypted chunk batches into
  /// [destFile] while computing the lowercase hex SHA-256 digest of the exact
  /// plaintext bytes encrypted in a single pass, zeroizing every batch buffer.
  static Future<({ChunkedHeaderV2 header, String contentSha256})>
  encryptFromReaderWithHash({
    required int plaintextSize,
    required Future<Uint8List> Function(int offset, int length) readRange,
    required File destFile,
    required Uint8List masterKey,
    required String itemUuid,
    int chunkSize = ChunkedHeaderV2.defaultChunkSize,
    void Function()? assertActive,
  }) async {
    final sink = Sha256().toSync().newHashSink();
    final header = await _encryptFromSourceInternal(
      plaintextSize: plaintextSize,
      readBatch: readRange,
      destFile: destFile,
      masterKey: masterKey,
      itemUuid: itemUuid,
      chunkSize: chunkSize,
      assertActive: assertActive,
      plaintextHashSink: sink,
    );
    sink.close();
    final digest = await sink.hash();
    return (header: header, contentSha256: _bytesToHex(digest.bytes));
  }

  static Future<ChunkedHeaderV2> _encryptFileInternal({
    required File sourceFile,
    required File destFile,
    required Uint8List masterKey,
    required String itemUuid,
    int chunkSize = ChunkedHeaderV2.defaultChunkSize,
    void Function()? assertActive,
    Sink<List<int>>? plaintextHashSink,
  }) async {
    assertActive?.call();
    final RegularFileReader reader;
    try {
      reader = await NativeFileHandles.openRegularFileReadOnly(sourceFile);
    } on BoundedFileReadException catch (e) {
      throw VaultCryptoException(
        'corrupted_container',
        'Refusing to encrypt symlinked, missing, or non-regular file: ${e.message}',
      );
    }
    try {
      final plaintextSize = await reader.length();
      return await _encryptFromSourceInternal(
        plaintextSize: plaintextSize,
        readBatch: (offset, expectedLen) => reader.read(expectedLen),
        destFile: destFile,
        masterKey: masterKey,
        itemUuid: itemUuid,
        chunkSize: chunkSize,
        assertActive: assertActive,
        plaintextHashSink: plaintextHashSink,
      );
    } finally {
      try {
        await reader.close();
      } catch (_) {}
    }
  }

  static Future<ChunkedHeaderV2> _encryptFromSourceInternal({
    required int plaintextSize,
    required Future<Uint8List> Function(int offset, int length) readBatch,
    required File destFile,
    required Uint8List masterKey,
    required String itemUuid,
    int chunkSize = ChunkedHeaderV2.defaultChunkSize,
    void Function()? assertActive,
    Sink<List<int>>? plaintextHashSink,
  }) async {
    assertActive?.call();
    final canonical = itemUuid.toLowerCase();
    final tempFile = File('${destFile.path}.tmp.${VaultUuid.generateV4()}');
    ExclusivePrivateFileWriter? writer;
    ItemCipherContext? ctx;
    try {
      final header = ChunkedHeaderV2(
        itemUuid: canonical,
        plaintextSize: plaintextSize,
        chunkSize: chunkSize,
      );
      ctx = await ItemCipherContext.derive(
        masterKey: masterKey,
        itemUuid: canonical,
      );

      final chunksPerBatch = math.max(
        1,
        _fileEncryptBatchTargetBytes ~/ chunkSize,
      );
      assertActive?.call();
      await destFile.parent.create(recursive: true);
      assertActive?.call();
      writer = await NativeFileHandles.openExclusivePrivateFile(tempFile.path);
      await writer.writeFrom(header.serialize());

      final totalChunks = header.chunkCount;
      if (plaintextSize == 0) {
        assertActive?.call();
        final tag = await CryptoWorker.instance.encryptChunks(
          fileKey: ctx.fileKey,
          noncePrefix: ctx.noncePrefix,
          uuidBytes: ctx.uuidBytes,
          plaintext: Uint8List(0),
          chunkSize: chunkSize,
          startChunkIndex: 0,
          totalChunks: 1,
          isEmptyFile: true,
        );
        assertActive?.call();
        await writer.writeFrom(tag);
      } else {
        for (var index = 0; index < totalChunks; index += chunksPerBatch) {
          assertActive?.call();
          final batchChunks = math.min(chunksPerBatch, totalChunks - index);
          final startOffset = index * chunkSize;
          final expectedLen = math.min(
            batchChunks * chunkSize,
            plaintextSize - startOffset,
          );
          final batch = await readBatch(startOffset, expectedLen);
          try {
            if (batch.length != expectedLen) {
              throw const VaultCryptoException(
                'io_error',
                'Unexpected EOF while encrypting file.',
              );
            }
            plaintextHashSink?.add(batch);
            final encryptedBatch = await CryptoWorker.instance.encryptChunks(
              fileKey: ctx.fileKey,
              noncePrefix: ctx.noncePrefix,
              uuidBytes: ctx.uuidBytes,
              plaintext: batch,
              chunkSize: chunkSize,
              startChunkIndex: index,
              totalChunks: totalChunks,
            );
            assertActive?.call();
            await writer.writeFrom(encryptedBatch);
          } finally {
            PqCrypto.zeroize(batch);
          }
        }
      }
      await writer.flush();
      await writer.close();
      writer = null;

      assertActive?.call();
      await _atomicReplace(tempFile, destFile);
      return header;
    } catch (_) {
      try {
        await writer?.close();
      } catch (_) {}
      if (await tempFile.exists()) {
        try {
          await tempFile.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      ctx?.dispose();
    }
  }

  static Future<void> _atomicReplace(File tempFile, File destFile) async {
    NativeFileHandles.setPrivatePermissions(tempFile.path);
    await NativeFileHandles.replaceAtomically(tempFile, destFile);
  }

  /// Reads and validates the 48-byte `TML2` header from [encryptedFile] using
  /// a single `O_NOFOLLOW | O_NONBLOCK` regular-file handle.
  static Future<ChunkedHeaderV2> readHeaderFromFile(
    File encryptedFile, {
    String? expectedItemUuid,
  }) async {
    final RegularFileReader reader;
    try {
      reader = await NativeFileHandles.openRegularFileReadOnly(encryptedFile);
    } on BoundedFileReadException catch (e) {
      throw VaultCryptoException(
        'corrupted_container',
        'Refusing to read symlinked, missing, or non-regular item blob: ${e.message}',
      );
    }
    try {
      await reader.setPosition(0);
      final header = ChunkedHeaderV2.deserialize(
        await reader.read(ChunkedHeaderV2.headerSize),
      );
      if (expectedItemUuid != null &&
          header.itemUuid.toLowerCase() != expectedItemUuid.toLowerCase()) {
        throw const VaultCryptoException(
          'authentication_failed',
          'Encrypted blob UUID does not match requested item.',
        );
      }
      return header;
    } finally {
      await reader.close();
    }
  }

  /// O(1) random-access byte-range decryption directly from disk using a single
  /// `O_NOFOLLOW | O_NONBLOCK` regular-file handle.
  static Future<Uint8List> readRangeFromFile({
    required File encryptedFile,
    required Uint8List masterKey,
    required int offset,
    required int length,
    String? expectedItemUuid,
  }) async {
    if (offset < 0 || length < 0) {
      throw const VaultCryptoException(
        'invalid_argument',
        'Offset and length must be non-negative.',
      );
    }
    final RegularFileReader reader;
    try {
      reader = await NativeFileHandles.openRegularFileReadOnly(encryptedFile);
    } on BoundedFileReadException catch (e) {
      throw VaultCryptoException(
        'corrupted_container',
        'Refusing to read symlinked, missing, or non-regular item blob: ${e.message}',
      );
    }
    try {
      return await readRangeFromRegularFile(
        reader: reader,
        fileLength: await reader.length(),
        masterKey: masterKey,
        offset: offset,
        length: length,
        expectedItemUuid: expectedItemUuid,
      );
    } finally {
      await reader.close();
    }
  }

  /// O(1) random-access range decryption on an already-open verified
  /// [RegularFileReader].
  static Future<Uint8List> readRangeFromRegularFile({
    required RegularFileReader reader,
    required int fileLength,
    Uint8List? masterKey,
    ItemCipherContext? cachedContext,
    required int offset,
    required int length,
    ChunkedHeaderV2? cachedHeader,
    String? expectedItemUuid,
    Future<Uint8List> Function(Future<Uint8List> Function() action)?
    serializeRead,
  }) => _readRangeWithReader(
    readAt: (position, count) {
      Future<Uint8List> doRead() async {
        await reader.setPosition(position);
        return reader.read(count);
      }

      return serializeRead != null ? serializeRead(doRead) : doRead();
    },
    fileLength: fileLength,
    masterKey: masterKey,
    cachedContext: cachedContext,
    offset: offset,
    length: length,
    cachedHeader: cachedHeader,
    expectedItemUuid: expectedItemUuid,
  );

  static Future<Uint8List> _readRangeWithReader({
    required Future<Uint8List> Function(int position, int count) readAt,
    required int fileLength,
    Uint8List? masterKey,
    ItemCipherContext? cachedContext,
    required int offset,
    required int length,
    ChunkedHeaderV2? cachedHeader,
    String? expectedItemUuid,
  }) async {
    if (offset < 0 || length < 0) {
      throw const VaultCryptoException(
        'invalid_argument',
        'Offset and length must be non-negative.',
      );
    }
    if (cachedContext == null && masterKey == null) {
      throw const VaultCryptoException(
        'invalid_argument',
        'Either masterKey or cachedContext must be provided.',
      );
    }
    final header =
        cachedHeader ??
        ChunkedHeaderV2.deserialize(
          await readAt(0, ChunkedHeaderV2.headerSize),
        );
    if (expectedItemUuid != null &&
        header.itemUuid.toLowerCase() != expectedItemUuid.toLowerCase()) {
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

    final ownsContext = cachedContext == null;
    final ctx =
        cachedContext ??
        await ItemCipherContext.derive(
          masterKey: masterKey!,
          itemUuid: header.itemUuid,
        );
    try {
      if (header.plaintextSize == 0) {
        // Always verify the empty-file final GCM tag even when offset >= 0 or length == 0.
        final tag = await readAt(
          ChunkedHeaderV2.headerSize,
          ChunkedHeaderV2.tagSize,
        );
        if (tag.length != ChunkedHeaderV2.tagSize) {
          throw const VaultCryptoException(
            'corrupted_container',
            'Truncated empty-file GCM tag.',
          );
        }
        await CryptoWorker.instance.decryptChunks(
          fileKey: ctx.fileKey,
          noncePrefix: ctx.noncePrefix,
          uuidBytes: ctx.uuidBytes,
          encryptedBlocks: tag,
          chunkSize: header.chunkSize,
          plaintextSize: 0,
          firstChunk: 0,
          lastChunk: 0,
          totalChunks: 1,
          sliceOffsetInFirstChunk: 0,
          outputLength: 0,
        );
        return Uint8List(0);
      }
      if (length == 0 || offset >= header.plaintextSize) return Uint8List(0);

      final remaining = header.plaintextSize - offset;
      final bytesToReturn = math.min(remaining, length);
      if (bytesToReturn <= 0) return Uint8List(0);
      final clampedEnd = offset + bytesToReturn;

      final cs = header.chunkSize;
      final encryptedStride = cs + ChunkedHeaderV2.tagSize;
      final firstChunk = offset ~/ cs;
      final lastChunk = (clampedEnd - 1) ~/ cs;
      final totalChunks = header.chunkCount;

      final chunksPerBatch = math.max(1, _fileDecryptBatchTargetBytes ~/ cs);
      if (lastChunk - firstChunk + 1 <= chunksPerBatch) {
        return await _readAndDecryptChunkRange(
          readAt: readAt,
          header: header,
          ctx: ctx,
          firstChunk: firstChunk,
          lastChunk: lastChunk,
          encryptedStride: encryptedStride,
          totalChunks: totalChunks,
          sliceOffsetInFirstChunk: offset - firstChunk * cs,
          outputLength: bytesToReturn,
        );
      }

      final result = Uint8List(bytesToReturn);
      try {
        var outCursor = 0;
        for (
          var batchFirst = firstChunk;
          batchFirst <= lastChunk;
          batchFirst += chunksPerBatch
        ) {
          final batchLast = math.min(
            lastChunk,
            batchFirst + chunksPerBatch - 1,
          );
          final batchPlainStart = batchFirst * cs;
          final batchPlainEnd = math.min(
            (batchLast + 1) * cs,
            header.plaintextSize,
          );
          final sliceStart = batchFirst == firstChunk
              ? offset - batchPlainStart
              : 0;
          final sliceEnd = batchLast == lastChunk
              ? clampedEnd - batchPlainStart
              : batchPlainEnd - batchPlainStart;
          final sliceLen = sliceEnd - sliceStart;
          final batchPlain = await _readAndDecryptChunkRange(
            readAt: readAt,
            header: header,
            ctx: ctx,
            firstChunk: batchFirst,
            lastChunk: batchLast,
            encryptedStride: encryptedStride,
            totalChunks: totalChunks,
            sliceOffsetInFirstChunk: sliceStart,
            outputLength: sliceLen,
          );
          try {
            result.setRange(
              outCursor,
              outCursor + batchPlain.length,
              batchPlain,
            );
            outCursor += batchPlain.length;
          } finally {
            PqCrypto.zeroize(batchPlain);
          }
        }
        return result;
      } catch (_) {
        PqCrypto.zeroize(result);
        rethrow;
      }
    } finally {
      if (ownsContext) ctx.dispose();
    }
  }

  static Future<Uint8List> _readAndDecryptChunkRange({
    required Future<Uint8List> Function(int position, int count) readAt,
    required ChunkedHeaderV2 header,
    required ItemCipherContext ctx,
    required int firstChunk,
    required int lastChunk,
    required int encryptedStride,
    required int totalChunks,
    required int sliceOffsetInFirstChunk,
    required int outputLength,
  }) async {
    final cs = header.chunkSize;
    final lastChunkPlainStart = lastChunk * cs;
    final lastChunkPlainLen = math.min(
      cs,
      header.plaintextSize - lastChunkPlainStart,
    );
    final totalEncryptedLen =
        (lastChunk - firstChunk) * encryptedStride +
        lastChunkPlainLen +
        ChunkedHeaderV2.tagSize;

    final blocks = await readAt(
      ChunkedHeaderV2.headerSize + firstChunk * encryptedStride,
      totalEncryptedLen,
    );
    if (blocks.length != totalEncryptedLen) {
      throw VaultCryptoException(
        'corrupted_container',
        'Truncated chunk range $firstChunk..$lastChunk.',
      );
    }

    return CryptoWorker.instance.decryptChunks(
      fileKey: ctx.fileKey,
      noncePrefix: ctx.noncePrefix,
      uuidBytes: ctx.uuidBytes,
      encryptedBlocks: blocks,
      chunkSize: cs,
      plaintextSize: header.plaintextSize,
      firstChunk: firstChunk,
      lastChunk: lastChunk,
      totalChunks: totalChunks,
      sliceOffsetInFirstChunk: sliceOffsetInFirstChunk,
      outputLength: outputLength,
    );
  }

  /// Decrypts an entire encrypted [encryptedFile] into memory in a single
  /// verified `O_NOFOLLOW | O_NONBLOCK` handle via [CryptoWorker].
  static Future<Uint8List> decryptFile({
    required File encryptedFile,
    required Uint8List masterKey,
    String? expectedItemUuid,
    int? maxPlaintextBytes,
  }) async {
    final blob = await openVerifiedBlob(
      encryptedFile: encryptedFile,
      masterKey: masterKey,
      expectedItemUuid: expectedItemUuid,
      maxPlaintextBytes: maxPlaintextBytes,
    );
    try {
      return await readRangeFromRegularFile(
        reader: blob.reader,
        fileLength: blob.fileLength,
        cachedContext: blob.context,
        offset: 0,
        length: blob.header.plaintextSize,
        cachedHeader: blob.header,
        expectedItemUuid: expectedItemUuid,
      );
    } finally {
      blob.context.dispose();
      try {
        await blob.reader.close();
      } catch (_) {}
    }
  }
}
