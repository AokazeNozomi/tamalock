import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../core/crypto/pq_crypto.dart';
import '../core/models/vault_models.dart';
import '../core/storage/tamalock_bundle_store.dart' show VaultItemRangeReader;

/// Narrow source contract used by [EncryptedMediaLoopbackServer] to stream
/// encrypted bytes and auto-close immediately on box lock without depending on
/// a monolithic repository or feature layer.
abstract interface class EncryptedMediaSource {
  bool isBoxUnlocked(String boxId);

  /// Emits the locked `boxId`, or `null` when all boxes are locking.
  Stream<String?> get onBoxLocked;

  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  });

  Future<VaultItemRangeReader> openItemRangeReader({
    required String boxId,
    required String itemId,
  });

  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  });

  Future<Uint8List> readSubtitleBytes({
    required String boxId,
    required String subId,
  });
}

/// Cross-platform RAM-only localhost HTTP byte-range proxy for `media_kit`
/// (`libmpv` + `libass`).
///
/// - Binds exclusively to `127.0.0.1` on an ephemeral OS port with a
///   256-bit cryptographically random per-session path token.
/// - Streams decrypted `512 KiB` chunks directly from
///   `EncryptedMediaSource.openItemRangeReader` with full RFC 7233
///   `206 Partial Content` seeking.
/// - Serves encrypted sidecar/imported subtitles (`.ass`, `.ssa`, `.srt`,
///   `.vtt`, `.sup`, `.sub`) straight from RAM with their exact filename
///   extension so `libmpv` + `libass` parses full fansub formatting with
///   **zero plaintext ever written to disk**.
class EncryptedMediaLoopbackServer {
  EncryptedMediaLoopbackServer._(
    this._server,
    this._rangeReader,
    this._token, {
    required this.source,
    required this.boxId,
    required this.mediaItem,
    required this.plaintextSize,
  }) {
    _lockSub = source.onBoxLocked.listen((lockedBoxId) {
      if (_closed) return;
      if (lockedBoxId == null ||
          lockedBoxId == boxId ||
          !source.isBoxUnlocked(boxId)) {
        unawaited(close());
      }
    });
  }

  final EncryptedMediaSource source;
  final String boxId;
  final VaultItem mediaItem;
  final int plaintextSize;
  final HttpServer _server;
  final VaultItemRangeReader _rangeReader;
  final String _token;

  // Cancelled in close().
  // ignore: cancel_subscriptions
  StreamSubscription<String?>? _lockSub;
  final Map<String, VaultItem> _registeredSubtitles = {};
  bool _closed = false;
  int _inFlightRequests = 0;

  static const int _streamChunkSize = 512 * 1024; // 512 KiB
  static const int _maxConcurrentRequests = 8;
  static const int _maxSubtitleBytes = 10 * 1024 * 1024; // 10 MiB
  static final RegExp _rangePattern = RegExp(r'^bytes=(\d*)-(\d*)$');

  static Future<EncryptedMediaLoopbackServer> start({
    required EncryptedMediaSource source,
    required String boxId,
    required VaultItem mediaItem,
  }) async {
    if (!source.isBoxUnlocked(boxId)) {
      throw StateError('Cannot start media loopback server for locked box.');
    }
    final size = await source.readItemPlaintextSize(
      boxId: boxId,
      itemId: mediaItem.id,
    );
    if (!source.isBoxUnlocked(boxId)) {
      throw StateError('Box locked while starting media loopback server.');
    }
    final token = _generateToken();
    HttpServer? server;
    VaultItemRangeReader? reader;
    EncryptedMediaLoopbackServer? instance;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.idleTimeout = const Duration(seconds: 30);
      reader = await source.openItemRangeReader(
        boxId: boxId,
        itemId: mediaItem.id,
      );
      instance = EncryptedMediaLoopbackServer._(
        server,
        reader,
        token,
        source: source,
        boxId: boxId,
        mediaItem: mediaItem,
        plaintextSize: size > 0 ? size : mediaItem.sizeBytes,
      );
      if (!source.isBoxUnlocked(boxId)) {
        throw StateError('Box locked while starting media loopback server.');
      }
      server.listen(instance._handleRequest);
      return instance;
    } catch (_) {
      if (instance != null) {
        await instance.close();
      } else {
        try {
          await reader?.close();
        } catch (_) {}
        try {
          await server?.close(force: true);
        } catch (_) {}
      }
      rethrow;
    }
  }

  /// Registers an encrypted subtitle item so `libmpv`/`libass` can fetch it
  /// in memory via [subtitleUri].
  void registerSubtitle(VaultItem subtitleItem) {
    _registeredSubtitles[subtitleItem.id] = subtitleItem;
  }

  Uri get mediaUri {
    final ext = _safeExt(mediaItem.name, fallback: 'mp4');
    return Uri.parse(
      'http://127.0.0.1:${_server.port}/media/$_token/${mediaItem.id}.$ext',
    );
  }

  Uri subtitleUri(VaultItem subtitleItem) {
    registerSubtitle(subtitleItem);
    final ext = _safeExt(subtitleItem.name, fallback: 'ass');
    return Uri.parse(
      'http://127.0.0.1:${_server.port}/subtitle/$_token/${subtitleItem.id}.$ext',
    );
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final sub = _lockSub;
    _lockSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    _registeredSubtitles.clear();
    try {
      await _rangeReader.close();
    } catch (_) {}
    await _server.close(force: true);
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final response = request.response;
    response.headers.set('X-Content-Type-Options', 'nosniff');
    response.headers.set('Cross-Origin-Resource-Policy', 'same-origin');

    if (_closed) {
      response.statusCode = HttpStatus.serviceUnavailable;
      await response.close();
      return;
    }
    if (_inFlightRequests >= _maxConcurrentRequests) {
      response.statusCode = HttpStatus.serviceUnavailable;
      await response.close();
      return;
    }
    _inFlightRequests++;
    var headersSent = false;
    try {
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
        headersSent = true;
        await response.close();
        return;
      }

      // Reject browser cross-origin / DNS-rebinding probes (require Host header).
      final host = request.headers.value(HttpHeaders.hostHeader);
      if (host == null ||
          (host != '127.0.0.1:${_server.port}' && host != '127.0.0.1')) {
        response.statusCode = HttpStatus.forbidden;
        headersSent = true;
        await response.close();
        return;
      }
      final fetchSite = request.headers.value('sec-fetch-site');
      if (request.headers.value('origin') != null ||
          (fetchSite != null && fetchSite != 'none')) {
        response.statusCode = HttpStatus.forbidden;
        headersSent = true;
        await response.close();
        return;
      }

      final segments = request.uri.pathSegments;
      if (segments.length != 3 || !_constantTimeEquals(segments[1], _token)) {
        response.statusCode = HttpStatus.forbidden;
        headersSent = true;
        await response.close();
        return;
      }

      final route = segments[0];
      final filePart = segments[2];
      final dotIdx = filePart.lastIndexOf('.');
      final requestedId = dotIdx > 0 ? filePart.substring(0, dotIdx) : filePart;

      if (route == 'media' && requestedId == mediaItem.id) {
        await _serveMedia(
          request,
          response,
          onHeadersSent: () => headersSent = true,
        );
      } else if (route == 'subtitle' &&
          _registeredSubtitles.containsKey(requestedId)) {
        await _serveSubtitle(
          request,
          response,
          _registeredSubtitles[requestedId]!,
          onHeadersSent: () => headersSent = true,
        );
      } else {
        response.statusCode = HttpStatus.notFound;
        headersSent = true;
        await response.close();
      }
    } catch (_) {
      if (!headersSent) {
        try {
          response.headers.removeAll(HttpHeaders.contentRangeHeader);
          response.contentLength = 0;
          response.statusCode = HttpStatus.internalServerError;
        } catch (_) {}
      }
      try {
        await response.close();
      } catch (_) {}
    } finally {
      _inFlightRequests--;
    }
  }

  Future<void> _serveMedia(
    HttpRequest request,
    HttpResponse response, {
    required void Function() onHeadersSent,
  }) async {
    final total = plaintextSize;
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.headers.set(
      HttpHeaders.contentTypeHeader,
      _mimeTypeFor(mediaItem.name, fallback: mediaItem.mimeType),
    );

    var start = 0;
    var end = total > 0 ? total - 1 : 0;
    final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);

    if (rangeHeader != null && total > 0) {
      final firstSpec = rangeHeader.split(',').first.trim();
      final match = _rangePattern.firstMatch(firstSpec);
      if (match == null) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
        onHeadersSent();
        await response.close();
        return;
      }
      final rawStart = match.group(1)!;
      final rawEnd = match.group(2)!;
      if (rawStart.isEmpty && rawEnd.isEmpty) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
        onHeadersSent();
        await response.close();
        return;
      }
      if (rawStart.isEmpty) {
        final suffix = int.tryParse(rawEnd);
        if (suffix == null || suffix <= 0) {
          response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes */$total',
          );
          onHeadersSent();
          await response.close();
          return;
        }
        start = max(0, total - suffix);
        end = total - 1;
      } else {
        final parsedStart = int.tryParse(rawStart);
        final parsedEnd = rawEnd.isEmpty ? total - 1 : int.tryParse(rawEnd);
        if (parsedStart == null || parsedEnd == null) {
          response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes */$total',
          );
          onHeadersSent();
          await response.close();
          return;
        }
        start = parsedStart;
        end = parsedEnd;
      }
      if (start < 0 || start >= total || end < start) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
        onHeadersSent();
        await response.close();
        return;
      }
      if (end >= total) end = total - 1;

      final length = end - start + 1;
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$total',
      );
      response.contentLength = length;
    } else {
      response.statusCode = HttpStatus.ok;
      response.contentLength = total;
    }

    if (request.method == 'HEAD' || total == 0) {
      onHeadersSent();
      await response.close();
      return;
    }

    var clientDisconnected = false;
    unawaited(
      response.done.then(
        (_) => clientDisconnected = true,
        onError: (_) => clientDisconnected = true,
      ),
    );

    var cursor = start;
    var remaining = end - start + 1;
    var wroteAnyChunk = false;
    while (remaining > 0 && !_closed && !clientDisconnected) {
      final batch = min(remaining, _streamChunkSize);
      final chunk = await _rangeReader.readRange(offset: cursor, length: batch);
      try {
        if (_closed || clientDisconnected || chunk.isEmpty) break;
        onHeadersSent();
        response.add(chunk);
        wroteAnyChunk = true;
        await response.flush();
        cursor += chunk.length;
        remaining -= chunk.length;
      } finally {
        chunk.fillRange(0, chunk.length, 0);
      }
    }
    if (!wroteAnyChunk && _closed) {
      response.headers.removeAll(HttpHeaders.contentRangeHeader);
      response.contentLength = 0;
      response.statusCode = HttpStatus.serviceUnavailable;
    }
    onHeadersSent();
    try {
      await response.close();
    } catch (_) {}
  }

  Future<void> _serveSubtitle(
    HttpRequest request,
    HttpResponse response,
    VaultItem subtitleItem, {
    required void Function() onHeadersSent,
  }) async {
    Uint8List bytes = Uint8List(0);
    try {
      var foundInSubs = true;
      try {
        bytes = await source.readSubtitleBytes(
          boxId: boxId,
          subId: subtitleItem.id,
        );
      } on PathNotFoundException {
        foundInSubs = false;
        bytes = Uint8List(0);
      }
      if (_closed) {
        response.statusCode = HttpStatus.serviceUnavailable;
        onHeadersSent();
        await response.close();
        return;
      }
      if (!foundInSubs || bytes.isEmpty) {
        var itemSize = -1;
        try {
          itemSize = await source.readItemPlaintextSize(
            boxId: boxId,
            itemId: subtitleItem.id,
          );
        } on PathNotFoundException {
          if (!foundInSubs) rethrow;
          // Valid 0-byte attached `.tms` subtitle has no corresponding `.tmi` item.
          itemSize = -1;
        }
        if (itemSize >= 0) {
          if (itemSize > _maxSubtitleBytes) {
            response.statusCode = HttpStatus.requestEntityTooLarge;
            onHeadersSent();
            await response.close();
            return;
          }
          try {
            bytes = await source.readItemBytes(
              boxId: boxId,
              itemId: subtitleItem.id,
              maxPlaintextBytes: _maxSubtitleBytes,
            );
          } on VaultCryptoException catch (e) {
            if (e.code == 'size_limit_exceeded') {
              response.statusCode = HttpStatus.requestEntityTooLarge;
              onHeadersSent();
              await response.close();
              return;
            }
            rethrow;
          }
        }
        if (_closed) {
          response.statusCode = HttpStatus.serviceUnavailable;
          onHeadersSent();
          await response.close();
          return;
        }
      }
      if (bytes.length > _maxSubtitleBytes) {
        response.statusCode = HttpStatus.requestEntityTooLarge;
        onHeadersSent();
        await response.close();
        return;
      }
      response.statusCode = HttpStatus.ok;
      response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      response.headers.set(
        HttpHeaders.contentTypeHeader,
        _mimeTypeFor(subtitleItem.name, fallback: 'text/plain; charset=utf-8'),
      );
      response.contentLength = bytes.length;
      onHeadersSent();
      if (request.method != 'HEAD') {
        response.add(bytes);
      }
      await response.close();
    } finally {
      PqCrypto.zeroize(bytes);
    }
  }

  static String _generateToken() {
    final rng = Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static String _safeExt(String filename, {required String fallback}) {
    final dot = filename.lastIndexOf('.');
    if (dot < 0 || dot == filename.length - 1) return fallback;
    final raw = filename.substring(dot + 1).toLowerCase();
    final clean = raw.replaceAll(RegExp(r'[^a-z0-9]'), '');
    return clean.isEmpty ? fallback : clean;
  }

  static String _mimeTypeFor(String filename, {required String fallback}) {
    switch (_safeExt(filename, fallback: '')) {
      case 'mp4':
      case 'm4v':
        return 'video/mp4';
      case 'mov':
        return 'video/quicktime';
      case 'mkv':
        return 'video/x-matroska';
      case 'webm':
        return 'video/webm';
      case 'ass':
      case 'ssa':
        return 'text/x-ssa; charset=utf-8';
      case 'srt':
        return 'application/x-subrip; charset=utf-8';
      case 'vtt':
        return 'text/vtt; charset=utf-8';
      default:
        return fallback.isEmpty ? 'application/octet-stream' : fallback;
    }
  }
}
