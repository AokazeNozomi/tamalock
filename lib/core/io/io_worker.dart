import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'file_handles.dart';

sealed class _IoRequest {
  const _IoRequest();
}

final class _ShutdownRequest extends _IoRequest {
  const _ShutdownRequest();
}

final class _ReadBoundedRequest extends _IoRequest {
  const _ReadBoundedRequest({
    required this.id,
    required this.path,
    required this.maxBytes,
  });

  final int id;
  final String path;
  final int maxBytes;
}

final class _CopyPrivateRequest extends _IoRequest {
  const _CopyPrivateRequest({
    required this.id,
    required this.sourcePath,
    required this.destinationPath,
  });

  final int id;
  final String sourcePath;
  final String destinationPath;
}

sealed class _IoResponse {
  const _IoResponse();
}

final class _WorkerReady extends _IoResponse {
  const _WorkerReady(this.sendPort);
  final SendPort sendPort;
}

final class _IoOk extends _IoResponse {
  const _IoOk(this.id, this.value);
  final int id;
  final Object? value;
}

final class _IoBoundedError extends _IoResponse {
  const _IoBoundedError(this.id, this.kind, this.message);
  final int id;
  final BoundedReadErrorKind kind;
  final String message;
}

final class _IoFsError extends _IoResponse {
  const _IoFsError(
    this.id,
    this.message,
    this.path, {
    this.osErrorCode,
    this.osErrorMessage,
  });
  final int id;
  final String message;
  final String? path;
  final int? osErrorCode;
  final String? osErrorMessage;
}

final class _IoGenericError extends _IoResponse {
  const _IoGenericError(this.id, this.message);
  final int id;
  final String message;
}

/// Lazy, reusable persistent background [Isolate] worker for bounded
/// regular-file reads and private streaming copies off the main UI isolate.
///
/// Mirrors `CryptoWorker`'s idle-shutdown, `Zone.root` port binding, and
/// clean disposal so `flutter test` / Dart VM processes exit cleanly without
/// hanging or spawning a fresh isolate per file.
final class IoWorker {
  IoWorker({
    this.idleTimeout = const Duration(seconds: 2),
    this.forceInIsolate = false,
  });

  static final IoWorker instance = IoWorker();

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

  bool get isRunning => _workerSendPort != null;

  Future<Uint8List> readBoundedRegularFile(
    String path, {
    required int maxBytes,
  }) async {
    final callGen = _disposeGeneration;
    final port = await _ensureWorker();
    if (_disposeGeneration != callGen) {
      throw StateError('IoWorker disposed while request in flight.');
    }
    if (port == null || !identical(port, _workerSendPort)) {
      return NativeFileHandles.readBoundedRegularFileLocal(
        File(path),
        maxBytes: maxBytes,
      );
    }
    final result = await _sendRequest(
      port,
      (id) => _ReadBoundedRequest(id: id, path: path, maxBytes: maxBytes),
    );
    return (result as TransferableTypedData).materialize().asUint8List();
  }

  Future<void> copyRegularFilePrivate(
    String sourcePath,
    String destinationPath,
  ) async {
    final callGen = _disposeGeneration;
    final port = await _ensureWorker();
    if (_disposeGeneration != callGen) {
      throw StateError('IoWorker disposed while request in flight.');
    }
    if (port == null || !identical(port, _workerSendPort)) {
      return NativeFileHandles.copyRegularFilePrivateLocal(
        File(sourcePath),
        File(destinationPath),
      );
    }
    await _sendRequest(
      port,
      (id) => _CopyPrivateRequest(
        id: id,
        sourcePath: sourcePath,
        destinationPath: destinationPath,
      ),
    );
  }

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
      final err = StateError('IoWorker disposed while request in flight.');
      final copy = _pending.values.toList(growable: false);
      _pending.clear();
      for (final c in copy) {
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
          _ioWorkerEntryPoint,
          responsePort.sendPort,
          debugName: 'TamalockIoWorker',
          errorsAreFatal: true,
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
        final port = await handshake.future.timeout(
          const Duration(seconds: 10),
          onTimeout: () => null,
        );
        if (_disposeGeneration != spawnGen ||
            !identical(_responsePort, responsePort)) {
          if (port != null) {
            try {
              port.send(const _ShutdownRequest());
            } catch (_) {}
          }
          isolate.kill(priority: Isolate.immediate);
          responsePort.close();
          return null;
        }
        if (port == null) {
          isolate.kill(priority: Isolate.immediate);
          _cleanupDeadWorker(responsePort);
          if (_disposeGeneration == spawnGen) {
            _spawnFailed = true;
          }
          return null;
        }
        return port;
      } catch (_) {
        if (identical(_responsePort, responsePort)) {
          _cleanupDeadWorker(responsePort);
        } else {
          responsePort.close();
        }
        if (_disposeGeneration == spawnGen) {
          _spawnFailed = true;
        }
        return null;
      }
    });
  }

  void _onWorkerMessage(ReceivePort sourcePort, Object? message) {
    if (!identical(_responsePort, sourcePort)) return;
    if (message == null) {
      _cleanupDeadWorker(sourcePort);
      return;
    }
    if (message is _WorkerReady) {
      _workerSendPort = message.sendPort;
      final hs = _handshakeCompleter;
      _handshakeCompleter = null;
      if (hs != null && !hs.isCompleted) {
        hs.complete(message.sendPort);
      }
      return;
    }
    if (message is _IoOk) {
      final c = _pending.remove(message.id);
      _scheduleIdleShutdownIfEmpty();
      if (c != null && !c.isCompleted) c.complete(message.value);
      return;
    }
    if (message is _IoBoundedError) {
      final c = _pending.remove(message.id);
      _scheduleIdleShutdownIfEmpty();
      if (c != null && !c.isCompleted) {
        c.completeError(
          BoundedFileReadException(message.kind, message.message),
        );
      }
      return;
    }
    if (message is _IoFsError) {
      final c = _pending.remove(message.id);
      _scheduleIdleShutdownIfEmpty();
      if (c != null && !c.isCompleted) {
        final osError =
            (message.osErrorMessage != null || message.osErrorCode != null)
            ? OSError(
                message.osErrorMessage ?? '',
                message.osErrorCode ?? OSError.noErrorCode,
              )
            : null;
        c.completeError(
          FileSystemException(message.message, message.path, osError),
        );
      }
      return;
    }
    if (message is _IoGenericError) {
      final c = _pending.remove(message.id);
      _scheduleIdleShutdownIfEmpty();
      if (c != null && !c.isCompleted) {
        c.completeError(StateError(message.message));
      }
    }
  }

  Future<Object?> _sendRequest(
    SendPort port,
    _IoRequest Function(int id) buildMessage,
  ) {
    if (!identical(port, _workerSendPort)) {
      return Future<Object?>.error(
        StateError('IoWorker disposed while request in flight.'),
      );
    }
    _idleTimer?.cancel();
    _idleTimer = null;
    final id = _nextRequestId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    try {
      port.send(buildMessage(id));
    } catch (e) {
      _pending.remove(id);
      _scheduleIdleShutdownIfEmpty();
      completer.completeError(e);
    }
    return completer.future;
  }

  void _scheduleIdleShutdownIfEmpty() {
    if (_pending.isNotEmpty || _workerSendPort == null) return;
    _idleTimer?.cancel();
    _idleTimer = Zone.root.createTimer(idleTimeout, _shutdownIdle);
  }

  void _shutdownIdle() {
    _idleTimer?.cancel();
    _idleTimer = null;
    if (_pending.isNotEmpty) return;
    final sendPort = _workerSendPort;
    final responsePort = _responsePort;
    _workerSendPort = null;
    _responsePort = null;
    _isolate = null;
    _starting = null;
    _handshakeCompleter = null;
    if (sendPort != null) {
      try {
        sendPort.send(const _ShutdownRequest());
      } catch (_) {}
    }
    responsePort?.close();
  }

  void _cleanupDeadWorker(ReceivePort sourcePort) {
    if (!identical(_responsePort, sourcePort)) return;
    _idleTimer?.cancel();
    _idleTimer = null;
    final responsePort = _responsePort;
    _workerSendPort = null;
    _responsePort = null;
    _isolate = null;
    _starting = null;
    final hs = _handshakeCompleter;
    _handshakeCompleter = null;
    if (hs != null && !hs.isCompleted) {
      hs.complete(null);
    }
    if (_pending.isNotEmpty) {
      final err = StateError('IoWorker isolate terminated unexpectedly.');
      final copy = _pending.values.toList(growable: false);
      _pending.clear();
      for (final c in copy) {
        if (!c.isCompleted) c.completeError(err);
      }
    }
    responsePort?.close();
  }
}

void _ioWorkerEntryPoint(SendPort replyPort) {
  final inbox = ReceivePort();
  replyPort.send(_WorkerReady(inbox.sendPort));

  inbox.listen((message) async {
    if (message is _ShutdownRequest) {
      inbox.close();
      return;
    }
    if (message is _ReadBoundedRequest) {
      try {
        final bytes = await NativeFileHandles.readBoundedRegularFileLocal(
          File(message.path),
          maxBytes: message.maxBytes,
        );
        replyPort.send(
          _IoOk(message.id, TransferableTypedData.fromList([bytes])),
        );
      } on BoundedFileReadException catch (e) {
        replyPort.send(_IoBoundedError(message.id, e.kind, e.message));
      } on FileSystemException catch (e) {
        replyPort.send(
          _IoFsError(
            message.id,
            e.message,
            e.path,
            osErrorCode: e.osError?.errorCode,
            osErrorMessage: e.osError?.message,
          ),
        );
      } catch (e) {
        replyPort.send(_IoGenericError(message.id, e.toString()));
      }
      return;
    }
    if (message is _CopyPrivateRequest) {
      try {
        await NativeFileHandles.copyRegularFilePrivateLocal(
          File(message.sourcePath),
          File(message.destinationPath),
        );
        replyPort.send(_IoOk(message.id, null));
      } on BoundedFileReadException catch (e) {
        replyPort.send(_IoBoundedError(message.id, e.kind, e.message));
      } on FileSystemException catch (e) {
        replyPort.send(
          _IoFsError(
            message.id,
            e.message,
            e.path,
            osErrorCode: e.osError?.errorCode,
            osErrorMessage: e.osError?.message,
          ),
        );
      } catch (e) {
        replyPort.send(_IoGenericError(message.id, e.toString()));
      }
    }
  });
}
