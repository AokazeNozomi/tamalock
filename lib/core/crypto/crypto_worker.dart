import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'pq_crypto.dart';

sealed class _CryptoRequest {
  const _CryptoRequest();
}

final class _ShutdownRequest extends _CryptoRequest {
  const _ShutdownRequest();
}

final class _EncryptChunksRequest extends _CryptoRequest {
  const _EncryptChunksRequest({
    required this.id,
    required this.fileKey,
    required this.noncePrefix,
    required this.uuidBytes,
    required this.plaintext,
    required this.chunkSize,
    required this.startChunkIndex,
    required this.totalChunks,
    required this.isEmptyFile,
  });

  final int id;
  final TransferableTypedData fileKey;
  final TransferableTypedData noncePrefix;
  final TransferableTypedData uuidBytes;
  final TransferableTypedData plaintext;
  final int chunkSize;
  final int startChunkIndex;
  final int totalChunks;
  final bool isEmptyFile;
}

final class _DecryptChunksRequest extends _CryptoRequest {
  const _DecryptChunksRequest({
    required this.id,
    required this.fileKey,
    required this.noncePrefix,
    required this.uuidBytes,
    required this.encryptedBlocks,
    required this.chunkSize,
    required this.plaintextSize,
    required this.firstChunk,
    required this.lastChunk,
    required this.totalChunks,
    required this.sliceOffsetInFirstChunk,
    required this.outputLength,
  });

  final int id;
  final TransferableTypedData fileKey;
  final TransferableTypedData noncePrefix;
  final TransferableTypedData uuidBytes;
  final TransferableTypedData encryptedBlocks;
  final int chunkSize;
  final int plaintextSize;
  final int firstChunk;
  final int lastChunk;
  final int totalChunks;
  final int sliceOffsetInFirstChunk;
  final int outputLength;
}

final class _SealMetadataLogRequest extends _CryptoRequest {
  const _SealMetadataLogRequest({
    required this.id,
    required this.masterKey,
    required this.canonicalDeviceId,
    required this.aad,
    required this.logJson,
    this.nonceOverride,
  });

  final int id;
  final TransferableTypedData masterKey;
  final String canonicalDeviceId;
  final TransferableTypedData aad;
  final Map<String, dynamic> logJson;
  final TransferableTypedData? nonceOverride;
}

final class _OpenMetadataLogRequest extends _CryptoRequest {
  const _OpenMetadataLogRequest({
    required this.id,
    required this.sealedBytes,
    required this.masterKey,
    required this.canonicalDeviceId,
    required this.aad,
  });

  final int id;
  final TransferableTypedData sealedBytes;
  final TransferableTypedData masterKey;
  final String canonicalDeviceId;
  final TransferableTypedData aad;
}

sealed class _CryptoResponse {
  const _CryptoResponse();
}

final class _CryptoWorkerReady extends _CryptoResponse {
  const _CryptoWorkerReady(this.sendPort);
  final SendPort sendPort;
}

final class _CryptoOkResponse extends _CryptoResponse {
  const _CryptoOkResponse(this.id, this.payload);
  final int id;
  final Object? payload;
}

final class _CryptoVaultErrorResponse extends _CryptoResponse {
  const _CryptoVaultErrorResponse(this.id, this.code, this.message);
  final int id;
  final String code;
  final String message;
}

final class _CryptoErrorResponse extends _CryptoResponse {
  const _CryptoErrorResponse(this.id, this.message);
  final int id;
  final String message;
}

/// Lazy, reusable persistent background [Isolate] worker for offloading
/// CPU-bound AES-256-GCM chunk encryption/decryption and `.tmm` metadata
/// sealing/opening off the main UI isolate.
///
/// - Spawns at most ONE background isolate lazily on first use and reuses it
///   across all chunk, range, and metadata operations.
/// - Automatically shuts down after [idleTimeout] of inactivity and closes its
///   [ReceivePort] so `flutter test` / Dart VM processes exit cleanly without
///   hanging.
/// - Zeroizes all transferred key and plaintext buffers in worker `finally`
///   blocks.
/// - Gracefully falls back to in-isolate execution if [Isolate.spawn] fails in
///   restricted zones/environments.
final class CryptoWorker {
  CryptoWorker({
    this.idleTimeout = const Duration(seconds: 2),
    this.forceInIsolate = false,
  });

  /// Shared default worker instance used by `ChunkedCipherV2` and
  /// `EncryptedMetadataLog`.
  static final CryptoWorker instance = CryptoWorker();

  final Duration idleTimeout;
  final bool forceInIsolate;

  Isolate? _isolate;
  ReceivePort? _responsePort;
  SendPort? _workerSendPort;
  Completer<SendPort?>? _handshakeCompleter;
  Future<SendPort?>? _starting;
  Timer? _idleTimer;
  bool _spawnFailed = false;
  int _disposeGeneration = 0;
  int _nextRequestId = 1;
  final Map<int, Completer<Object?>> _pending = {};

  /// Whether a live background worker isolate is currently active.
  bool get isRunning => _workerSendPort != null;

  /// Encrypts one or more contiguous chunks using AES-256-GCM in the worker
  /// isolate, returning `[ct_0 || tag_0 || ct_1 || tag_1 ...]`.
  Future<Uint8List> encryptChunks({
    required Uint8List fileKey,
    required Uint8List noncePrefix,
    required Uint8List uuidBytes,
    required Uint8List plaintext,
    required int chunkSize,
    required int startChunkIndex,
    required int totalChunks,
    bool isEmptyFile = false,
  }) async {
    final callGen = _disposeGeneration;
    final port = await _ensureWorker();
    if (_disposeGeneration != callGen) {
      throw StateError('CryptoWorker disposed while request in flight.');
    }
    if (port == null || !identical(port, _workerSendPort)) {
      return _encryptChunksLocal(
        fileKey: fileKey,
        noncePrefix: noncePrefix,
        uuidBytes: uuidBytes,
        plaintext: plaintext,
        chunkSize: chunkSize,
        startChunkIndex: startChunkIndex,
        totalChunks: totalChunks,
        isEmptyFile: isEmptyFile,
      );
    }

    final result = await _sendRequest(
      port,
      (id) => _EncryptChunksRequest(
        id: id,
        fileKey: TransferableTypedData.fromList([fileKey]),
        noncePrefix: TransferableTypedData.fromList([noncePrefix]),
        uuidBytes: TransferableTypedData.fromList([uuidBytes]),
        plaintext: TransferableTypedData.fromList([plaintext]),
        chunkSize: chunkSize,
        startChunkIndex: startChunkIndex,
        totalChunks: totalChunks,
        isEmptyFile: isEmptyFile,
      ),
    );
    return (result as TransferableTypedData).materialize().asUint8List();
  }

  /// Decrypts and authenticates contiguous encrypted chunk blocks
  /// (`[ct_first || tag_first || ... || ct_last || tag_last]`) in the worker
  /// isolate, slicing `[sliceOffsetInFirstChunk .. sliceOffsetInFirstChunk + outputLength)`.
  Future<Uint8List> decryptChunks({
    required Uint8List fileKey,
    required Uint8List noncePrefix,
    required Uint8List uuidBytes,
    required Uint8List encryptedBlocks,
    required int chunkSize,
    required int plaintextSize,
    required int firstChunk,
    required int lastChunk,
    required int totalChunks,
    required int sliceOffsetInFirstChunk,
    required int outputLength,
  }) async {
    final callGen = _disposeGeneration;
    final port = await _ensureWorker();
    if (_disposeGeneration != callGen) {
      throw StateError('CryptoWorker disposed while request in flight.');
    }
    if (port == null || !identical(port, _workerSendPort)) {
      return _decryptChunksLocal(
        fileKey: fileKey,
        noncePrefix: noncePrefix,
        uuidBytes: uuidBytes,
        encryptedBlocks: encryptedBlocks,
        chunkSize: chunkSize,
        plaintextSize: plaintextSize,
        firstChunk: firstChunk,
        lastChunk: lastChunk,
        totalChunks: totalChunks,
        sliceOffsetInFirstChunk: sliceOffsetInFirstChunk,
        outputLength: outputLength,
      );
    }

    final result = await _sendRequest(
      port,
      (id) => _DecryptChunksRequest(
        id: id,
        fileKey: TransferableTypedData.fromList([fileKey]),
        noncePrefix: TransferableTypedData.fromList([noncePrefix]),
        uuidBytes: TransferableTypedData.fromList([uuidBytes]),
        encryptedBlocks: TransferableTypedData.fromList([encryptedBlocks]),
        chunkSize: chunkSize,
        plaintextSize: plaintextSize,
        firstChunk: firstChunk,
        lastChunk: lastChunk,
        totalChunks: totalChunks,
        sliceOffsetInFirstChunk: sliceOffsetInFirstChunk,
        outputLength: outputLength,
      ),
    );
    return (result as TransferableTypedData).materialize().asUint8List();
  }

  /// Encodes and AES-256-GCM seals an `.tmm` metadata log payload off the UI
  /// isolate.
  Future<Uint8List> sealMetadataLog({
    required Uint8List masterKey,
    required String canonicalDeviceId,
    required Uint8List aad,
    required Map<String, dynamic> logJson,
    Uint8List? nonceOverride,
  }) async {
    final callGen = _disposeGeneration;
    final port = await _ensureWorker();
    if (_disposeGeneration != callGen) {
      throw StateError('CryptoWorker disposed while request in flight.');
    }
    if (port == null || !identical(port, _workerSendPort)) {
      return _sealMetadataLogLocal(
        masterKey: masterKey,
        canonicalDeviceId: canonicalDeviceId,
        aad: aad,
        logJson: logJson,
        nonceOverride: nonceOverride,
      );
    }

    final result = await _sendRequest(
      port,
      (id) => _SealMetadataLogRequest(
        id: id,
        masterKey: TransferableTypedData.fromList([masterKey]),
        canonicalDeviceId: canonicalDeviceId,
        aad: TransferableTypedData.fromList([aad]),
        logJson: logJson,
        nonceOverride: nonceOverride != null
            ? TransferableTypedData.fromList([nonceOverride])
            : null,
      ),
    );
    return (result as TransferableTypedData).materialize().asUint8List();
  }

  /// Opens, authenticates, and JSON-decodes an `.tmm` metadata log payload off
  /// the UI isolate.
  Future<Map<String, dynamic>> openMetadataLog({
    required Uint8List sealedBytes,
    required Uint8List masterKey,
    required String canonicalDeviceId,
    required Uint8List aad,
  }) async {
    final callGen = _disposeGeneration;
    final port = await _ensureWorker();
    if (_disposeGeneration != callGen) {
      throw StateError('CryptoWorker disposed while request in flight.');
    }
    if (port == null || !identical(port, _workerSendPort)) {
      return _openMetadataLogLocal(
        sealedBytes: sealedBytes,
        masterKey: masterKey,
        canonicalDeviceId: canonicalDeviceId,
        aad: aad,
      );
    }

    final result = await _sendRequest(
      port,
      (id) => _OpenMetadataLogRequest(
        id: id,
        sealedBytes: TransferableTypedData.fromList([sealedBytes]),
        masterKey: TransferableTypedData.fromList([masterKey]),
        canonicalDeviceId: canonicalDeviceId,
        aad: TransferableTypedData.fromList([aad]),
      ),
    );
    return result as Map<String, dynamic>;
  }

  /// Immediately shuts down any running background worker isolate and closes
  /// open ports. Safe to call multiple times; subsequent operations will
  /// lazily respawn the worker.
  Future<void> dispose() async {
    _disposeGeneration++;
    _idleTimer?.cancel();
    _idleTimer = null;
    final sendPort = _workerSendPort;
    final responsePort = _responsePort;
    final isolate = _isolate;
    _workerSendPort = null;
    _responsePort = null;
    _isolate = null;
    _starting = null;

    final handshake = _handshakeCompleter;
    _handshakeCompleter = null;
    if (handshake != null && !handshake.isCompleted) {
      handshake.complete(null);
    }

    if (_pending.isNotEmpty) {
      final err = StateError('CryptoWorker disposed while request in flight.');
      final pendingCopy = _pending.values.toList(growable: false);
      _pending.clear();
      for (final c in pendingCopy) {
        if (!c.isCompleted) c.completeError(err);
      }
    }

    if (sendPort != null) {
      try {
        sendPort.send(const _ShutdownRequest());
      } catch (_) {}
    }
    responsePort?.close();
    if (isolate != null && sendPort == null) {
      isolate.kill(priority: Isolate.immediate);
    }
  }

  Future<SendPort?> _ensureWorker() async {
    if (forceInIsolate || _spawnFailed) return null;
    _idleTimer?.cancel();
    _idleTimer = null;
    if (_workerSendPort != null) return _workerSendPort;
    final inflight = _starting;
    if (inflight != null) return inflight;

    final future = _spawnWorker();
    _starting = future;
    try {
      return await future;
    } finally {
      if (identical(_starting, future)) {
        _starting = null;
      }
    }
  }

  Future<SendPort?> _spawnWorker() async {
    final spawnGen = _disposeGeneration;
    // Bind ReceivePort and idle timers to Zone.root so individual flutter_test
    // zones never capture long-lived ports or timers across tests.
    return Zone.root.run(() async {
      final responsePort = ReceivePort();
      final handshake = Completer<SendPort?>();
      _responsePort = responsePort;
      _handshakeCompleter = handshake;

      responsePort.listen((message) {
        _onWorkerMessage(responsePort, message);
      });

      try {
        final isolate = await Isolate.spawn<SendPort>(
          _cryptoWorkerEntryPoint,
          responsePort.sendPort,
          debugName: 'tamalock_crypto_worker',
          onExit: responsePort.sendPort,
        );
        if (_disposeGeneration != spawnGen ||
            !identical(_responsePort, responsePort)) {
          isolate.kill(priority: Isolate.immediate);
          responsePort.close();
          if (!handshake.isCompleted) handshake.complete(null);
          return null;
        }
        _isolate = isolate;
        final sendPort = await handshake.future;
        if (_disposeGeneration != spawnGen ||
            !identical(_responsePort, responsePort)) {
          isolate.kill(priority: Isolate.immediate);
          responsePort.close();
          return null;
        }
        if (sendPort == null) {
          _cleanupDeadWorker(responsePort);
          if (_disposeGeneration == spawnGen) {
            _spawnFailed = true;
          }
          return null;
        }
        return sendPort;
      } catch (_) {
        _cleanupDeadWorker(responsePort);
        if (_disposeGeneration == spawnGen) {
          _spawnFailed = true;
        }
        return null;
      }
    });
  }

  void _onWorkerMessage(ReceivePort port, Object? message) {
    if (!identical(_responsePort, port)) return;

    if (message == null) {
      // Worker isolate exited (either expected shutdown or unexpected crash).
      _cleanupDeadWorker(port);
      return;
    }

    if (message is _CryptoWorkerReady) {
      _workerSendPort = message.sendPort;
      final hs = _handshakeCompleter;
      _handshakeCompleter = null;
      if (hs != null && !hs.isCompleted) {
        hs.complete(message.sendPort);
      }
      _scheduleIdleShutdownIfEmpty();
      return;
    }

    if (message is _CryptoOkResponse) {
      final completer = _pending.remove(message.id);
      _scheduleIdleShutdownIfEmpty();
      if (completer != null && !completer.isCompleted) {
        completer.complete(message.payload);
      }
      return;
    }

    if (message is _CryptoVaultErrorResponse) {
      final completer = _pending.remove(message.id);
      _scheduleIdleShutdownIfEmpty();
      if (completer != null && !completer.isCompleted) {
        completer.completeError(
          VaultCryptoException(message.code, message.message),
        );
      }
      return;
    }

    if (message is _CryptoErrorResponse) {
      final completer = _pending.remove(message.id);
      _scheduleIdleShutdownIfEmpty();
      if (completer != null && !completer.isCompleted) {
        completer.completeError(StateError(message.message));
      }
    }
  }

  void _cleanupDeadWorker(ReceivePort port) {
    final isCurrent = identical(_responsePort, port);
    port.close();
    if (!isCurrent) return;

    _idleTimer?.cancel();
    _idleTimer = null;
    _responsePort = null;
    _workerSendPort = null;
    _isolate = null;

    final hs = _handshakeCompleter;
    _handshakeCompleter = null;
    if (hs != null && !hs.isCompleted) {
      hs.complete(null);
    }

    if (_pending.isNotEmpty) {
      final err = const VaultCryptoException(
        'crypto_worker_exited',
        'Background crypto worker exited unexpectedly.',
      );
      final pendingCopy = _pending.values.toList(growable: false);
      _pending.clear();
      for (final c in pendingCopy) {
        if (!c.isCompleted) c.completeError(err);
      }
    }
  }

  void _scheduleIdleShutdownIfEmpty() {
    if (_pending.isNotEmpty || _workerSendPort == null) return;
    _idleTimer?.cancel();
    _idleTimer = Zone.root.createTimer(idleTimeout, _shutdownIdle);
  }

  void _shutdownIdle() {
    _idleTimer = null;
    if (_pending.isNotEmpty) return;
    final sendPort = _workerSendPort;
    final responsePort = _responsePort;
    _workerSendPort = null;
    _responsePort = null;
    _isolate = null;
    if (sendPort != null) {
      try {
        sendPort.send(const _ShutdownRequest());
      } catch (_) {}
    }
    responsePort?.close();
  }

  Future<Object?> _sendRequest(
    SendPort port,
    _CryptoRequest Function(int id) buildMessage,
  ) {
    if (!identical(port, _workerSendPort)) {
      return Future<Object?>.error(
        StateError('CryptoWorker disposed while request in flight.'),
      );
    }
    _idleTimer?.cancel();
    _idleTimer = null;
    final id = _nextRequestId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    try {
      port.send(buildMessage(id));
    } catch (e, st) {
      _pending.remove(id);
      _scheduleIdleShutdownIfEmpty();
      completer.completeError(e, st);
    }
    return completer.future;
  }
}

// ---------------------------------------------------------------------------
// Worker Isolate Entry Point & Shared Crypto Implementations
// ---------------------------------------------------------------------------

final AesGcm _workerAesGcm = AesGcm.with256bits();

void _cryptoWorkerEntryPoint(SendPort replyPort) {
  final commandPort = ReceivePort();
  replyPort.send(_CryptoWorkerReady(commandPort.sendPort));

  commandPort.listen((message) async {
    if (message is! _CryptoRequest) return;
    switch (message) {
      case _ShutdownRequest():
        commandPort.close();
      case _EncryptChunksRequest():
        final fileKey = message.fileKey.materialize().asUint8List();
        final noncePrefix = message.noncePrefix.materialize().asUint8List();
        final uuidBytes = message.uuidBytes.materialize().asUint8List();
        final plaintext = message.plaintext.materialize().asUint8List();
        try {
          final encrypted = await _encryptChunksLocal(
            fileKey: fileKey,
            noncePrefix: noncePrefix,
            uuidBytes: uuidBytes,
            plaintext: plaintext,
            chunkSize: message.chunkSize,
            startChunkIndex: message.startChunkIndex,
            totalChunks: message.totalChunks,
            isEmptyFile: message.isEmptyFile,
          );
          replyPort.send(
            _CryptoOkResponse(
              message.id,
              TransferableTypedData.fromList([encrypted]),
            ),
          );
        } on VaultCryptoException catch (e) {
          replyPort.send(
            _CryptoVaultErrorResponse(message.id, e.code, e.message),
          );
        } catch (e) {
          replyPort.send(_CryptoErrorResponse(message.id, e.toString()));
        } finally {
          PqCrypto.zeroize(fileKey);
          PqCrypto.zeroize(noncePrefix);
          PqCrypto.zeroize(uuidBytes);
          PqCrypto.zeroize(plaintext);
        }
      case _DecryptChunksRequest():
        final fileKey = message.fileKey.materialize().asUint8List();
        final noncePrefix = message.noncePrefix.materialize().asUint8List();
        final uuidBytes = message.uuidBytes.materialize().asUint8List();
        final encryptedBlocks = message.encryptedBlocks
            .materialize()
            .asUint8List();
        Uint8List? decrypted;
        try {
          decrypted = await _decryptChunksLocal(
            fileKey: fileKey,
            noncePrefix: noncePrefix,
            uuidBytes: uuidBytes,
            encryptedBlocks: encryptedBlocks,
            chunkSize: message.chunkSize,
            plaintextSize: message.plaintextSize,
            firstChunk: message.firstChunk,
            lastChunk: message.lastChunk,
            totalChunks: message.totalChunks,
            sliceOffsetInFirstChunk: message.sliceOffsetInFirstChunk,
            outputLength: message.outputLength,
          );
          replyPort.send(
            _CryptoOkResponse(
              message.id,
              TransferableTypedData.fromList([decrypted]),
            ),
          );
        } on VaultCryptoException catch (e) {
          replyPort.send(
            _CryptoVaultErrorResponse(message.id, e.code, e.message),
          );
        } catch (e) {
          replyPort.send(_CryptoErrorResponse(message.id, e.toString()));
        } finally {
          PqCrypto.zeroize(fileKey);
          PqCrypto.zeroize(noncePrefix);
          PqCrypto.zeroize(uuidBytes);
          PqCrypto.zeroize(encryptedBlocks);
          if (decrypted != null) PqCrypto.zeroize(decrypted);
        }
      case _SealMetadataLogRequest():
        final masterKey = message.masterKey.materialize().asUint8List();
        final aad = message.aad.materialize().asUint8List();
        final nonceOverride = message.nonceOverride
            ?.materialize()
            .asUint8List();
        try {
          final sealed = await _sealMetadataLogLocal(
            masterKey: masterKey,
            canonicalDeviceId: message.canonicalDeviceId,
            aad: aad,
            logJson: message.logJson,
            nonceOverride: nonceOverride,
          );
          replyPort.send(
            _CryptoOkResponse(
              message.id,
              TransferableTypedData.fromList([sealed]),
            ),
          );
        } on VaultCryptoException catch (e) {
          replyPort.send(
            _CryptoVaultErrorResponse(message.id, e.code, e.message),
          );
        } catch (e) {
          replyPort.send(_CryptoErrorResponse(message.id, e.toString()));
        } finally {
          PqCrypto.zeroize(masterKey);
          if (nonceOverride != null) PqCrypto.zeroize(nonceOverride);
        }
      case _OpenMetadataLogRequest():
        final sealedBytes = message.sealedBytes.materialize().asUint8List();
        final masterKey = message.masterKey.materialize().asUint8List();
        final aad = message.aad.materialize().asUint8List();
        try {
          final decoded = await _openMetadataLogLocal(
            sealedBytes: sealedBytes,
            masterKey: masterKey,
            canonicalDeviceId: message.canonicalDeviceId,
            aad: aad,
          );
          replyPort.send(_CryptoOkResponse(message.id, decoded));
        } on VaultCryptoException catch (e) {
          replyPort.send(
            _CryptoVaultErrorResponse(message.id, e.code, e.message),
          );
        } catch (e) {
          replyPort.send(_CryptoErrorResponse(message.id, e.toString()));
        } finally {
          PqCrypto.zeroize(masterKey);
        }
    }
  });
}

Uint8List _chunkNonce(Uint8List noncePrefix, int chunkIndex) {
  final nonce = Uint8List(12);
  nonce.setRange(0, 4, noncePrefix);
  ByteData.sublistView(nonce).setUint64(4, chunkIndex, Endian.big);
  return nonce;
}

Uint8List _chunkAad(
  Uint8List uuidBytes,
  int chunkIndex, {
  required bool isFinal,
}) {
  final aad = Uint8List(25);
  aad.setRange(0, 16, uuidBytes);
  ByteData.sublistView(aad).setUint64(16, chunkIndex, Endian.big);
  aad[24] = isFinal ? 1 : 0;
  return aad;
}

Future<Uint8List> _encryptChunksLocal({
  required Uint8List fileKey,
  required Uint8List noncePrefix,
  required Uint8List uuidBytes,
  required Uint8List plaintext,
  required int chunkSize,
  required int startChunkIndex,
  required int totalChunks,
  required bool isEmptyFile,
}) async {
  final secretKey = SecretKey(fileKey);
  try {
    if (isEmptyFile) {
      final box = await _workerAesGcm.encrypt(
        Uint8List(0),
        secretKey: secretKey,
        nonce: _chunkNonce(noncePrefix, 0),
        aad: _chunkAad(uuidBytes, 0, isFinal: true),
      );
      return Uint8List.fromList(box.mac.bytes);
    }

    final chunkCount = plaintext.isEmpty
        ? 0
        : ((plaintext.length - 1) ~/ chunkSize) + 1;
    final out = Uint8List(plaintext.length + chunkCount * 16);
    var writeCursor = 0;

    for (var i = 0; i < chunkCount; i++) {
      final start = i * chunkSize;
      final end = math.min(start + chunkSize, plaintext.length);
      final chunkIndex = startChunkIndex + i;
      final box = await _workerAesGcm.encrypt(
        Uint8List.sublistView(plaintext, start, end),
        secretKey: secretKey,
        nonce: _chunkNonce(noncePrefix, chunkIndex),
        aad: _chunkAad(
          uuidBytes,
          chunkIndex,
          isFinal: chunkIndex == totalChunks - 1,
        ),
      );
      out.setRange(
        writeCursor,
        writeCursor + box.cipherText.length,
        box.cipherText,
      );
      writeCursor += box.cipherText.length;
      out.setRange(writeCursor, writeCursor + 16, box.mac.bytes);
      writeCursor += 16;
    }
    return out;
  } finally {
    secretKey.destroy();
  }
}

Future<Uint8List> _decryptChunksLocal({
  required Uint8List fileKey,
  required Uint8List noncePrefix,
  required Uint8List uuidBytes,
  required Uint8List encryptedBlocks,
  required int chunkSize,
  required int plaintextSize,
  required int firstChunk,
  required int lastChunk,
  required int totalChunks,
  required int sliceOffsetInFirstChunk,
  required int outputLength,
}) async {
  final secretKey = SecretKey(fileKey);
  try {
    if (plaintextSize == 0) {
      if (encryptedBlocks.length != 16) {
        throw const VaultCryptoException(
          'corrupted_container',
          'Truncated empty-file GCM tag.',
        );
      }
      try {
        await _workerAesGcm.decrypt(
          SecretBox(
            Uint8List(0),
            nonce: _chunkNonce(noncePrefix, 0),
            mac: Mac(encryptedBlocks),
          ),
          secretKey: secretKey,
          aad: _chunkAad(uuidBytes, 0, isFinal: true),
        );
      } on SecretBoxAuthenticationError {
        throw const VaultCryptoException(
          'authentication_failed',
          'Chunk authentication failed.',
        );
      }
      return Uint8List(0);
    }

    final result = Uint8List(outputLength);
    try {
      var inCursor = 0;
      var outCursor = 0;
      final rangeEnd =
          firstChunk * chunkSize + sliceOffsetInFirstChunk + outputLength;

      for (var chunkIndex = firstChunk; chunkIndex <= lastChunk; chunkIndex++) {
        final chunkPlainStart = chunkIndex * chunkSize;
        final chunkPlainLen = math.min(
          chunkSize,
          plaintextSize - chunkPlainStart,
        );
        final blockLen = chunkPlainLen + 16;
        if (inCursor + blockLen > encryptedBlocks.length) {
          throw VaultCryptoException(
            'corrupted_container',
            'Truncated chunk $chunkIndex.',
          );
        }

        List<int> decryptedRaw;
        try {
          decryptedRaw = await _workerAesGcm.decrypt(
            SecretBox(
              Uint8List.sublistView(
                encryptedBlocks,
                inCursor,
                inCursor + chunkPlainLen,
              ),
              nonce: _chunkNonce(noncePrefix, chunkIndex),
              mac: Mac(
                Uint8List.sublistView(
                  encryptedBlocks,
                  inCursor + chunkPlainLen,
                  inCursor + blockLen,
                ),
              ),
            ),
            secretKey: secretKey,
            aad: _chunkAad(
              uuidBytes,
              chunkIndex,
              isFinal: chunkIndex == totalChunks - 1,
            ),
          );
        } on SecretBoxAuthenticationError {
          throw const VaultCryptoException(
            'authentication_failed',
            'Chunk authentication failed.',
          );
        }

        inCursor += blockLen;
        final decrypted = decryptedRaw is Uint8List
            ? decryptedRaw
            : Uint8List.fromList(decryptedRaw);
        try {
          final sliceStart = chunkIndex == firstChunk
              ? sliceOffsetInFirstChunk
              : 0;
          final sliceEnd = chunkIndex == lastChunk
              ? rangeEnd - chunkPlainStart
              : chunkPlainLen;
          final copyLen = sliceEnd - sliceStart;
          if (copyLen > 0) {
            result.setRange(
              outCursor,
              outCursor + copyLen,
              decrypted,
              sliceStart,
            );
            outCursor += copyLen;
          }
        } finally {
          PqCrypto.zeroize(decrypted);
          if (!identical(decryptedRaw, decrypted)) {
            decryptedRaw.fillRange(0, decryptedRaw.length, 0);
          }
        }
      }
      return result;
    } catch (_) {
      PqCrypto.zeroize(result);
      rethrow;
    }
  } finally {
    secretKey.destroy();
  }
}

Future<Uint8List> _sealMetadataLogLocal({
  required Uint8List masterKey,
  required String canonicalDeviceId,
  required Uint8List aad,
  required Map<String, dynamic> logJson,
  Uint8List? nonceOverride,
}) async {
  final key = await PqCrypto.deriveMetaKey(masterKey, canonicalDeviceId);
  final plain = Uint8List.fromList(utf8.encode(jsonEncode(logJson)));
  try {
    return await PqCrypto.sealBlob(
      plaintext: plain,
      key: key,
      aad: aad,
      nonceOverride: nonceOverride,
    );
  } finally {
    PqCrypto.zeroize(plain);
    PqCrypto.zeroize(key);
  }
}

Future<Map<String, dynamic>> _openMetadataLogLocal({
  required Uint8List sealedBytes,
  required Uint8List masterKey,
  required String canonicalDeviceId,
  required Uint8List aad,
}) async {
  final key = await PqCrypto.deriveMetaKey(masterKey, canonicalDeviceId);
  Uint8List? plain;
  try {
    plain = await PqCrypto.openBlob(
      sealedBlob: sealedBytes,
      key: key,
      aad: aad,
    );
    return jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
  } finally {
    if (plain != null) PqCrypto.zeroize(plain);
    PqCrypto.zeroize(key);
  }
}
