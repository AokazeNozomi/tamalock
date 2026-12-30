import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/platform/encrypted_media_server.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/features/media_playback/encrypted_media_session.dart';

import '../fakes/test_media_fixtures.dart';

final class _MemoryRangeReader implements VaultItemRangeReader {
  _MemoryRangeReader(
    this._data, {
    this.onClose,
    this.onCloseAsync,
    this.onReadRange,
  });

  final Uint8List _data;
  final void Function()? onClose;
  final Future<void> Function()? onCloseAsync;
  final Future<Uint8List> Function({required int offset, required int length})?
  onReadRange;

  @override
  int get plaintextSize => _data.length;

  @override
  Future<Uint8List> readRange({
    required int offset,
    required int length,
  }) async {
    if (onReadRange != null) {
      return onReadRange!(offset: offset, length: length);
    }
    if (offset >= _data.length) return Uint8List(0);
    final end = (offset + length).clamp(offset, _data.length);
    return Uint8List.fromList(_data.sublist(offset, end));
  }

  @override
  Future<void> close() async {
    onClose?.call();
    if (onCloseAsync != null) {
      await onCloseAsync!();
    }
  }
}

final class _FakeEncryptedMediaSource implements EncryptedMediaSource {
  final Set<String> unlockedBoxes = {'box-1'};
  final StreamController<String?> _lockController =
      StreamController<String?>.broadcast(sync: true);
  final Map<String, Uint8List> bytesByItem = {};
  final Map<String, Uint8List> subtitleBytesById = {};
  final Map<String, int> reportedSizeByItem = {};
  final Map<String, int> actualSizeByItem = {};
  bool copyBytesOnRead = false;
  Future<int> Function(String boxId, String itemId)? onReadItemPlaintextSize;
  Future<Uint8List> Function(String boxId, String subId)? onReadSubtitleBytes;
  Future<VaultItemRangeReader> Function(String boxId, String itemId)?
  onOpenItemRangeReader;
  int rangeReaderOpenedCount = 0;
  int rangeReaderClosedCount = 0;

  void lockBox(String boxId) {
    unlockedBoxes.remove(boxId);
    _lockController.add(boxId);
  }

  void dispose() => unawaited(_lockController.close());

  @override
  bool isBoxUnlocked(String boxId) => unlockedBoxes.contains(boxId);

  @override
  Stream<String?> get onBoxLocked => _lockController.stream;

  @override
  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) async {
    if (onReadItemPlaintextSize != null) {
      return onReadItemPlaintextSize!(boxId, itemId);
    }
    return reportedSizeByItem[itemId] ?? bytesByItem[itemId]?.length ?? 0;
  }

  @override
  Future<VaultItemRangeReader> openItemRangeReader({
    required String boxId,
    required String itemId,
  }) async {
    rangeReaderOpenedCount++;
    if (onOpenItemRangeReader != null) {
      return onOpenItemRangeReader!(boxId, itemId);
    }
    return _MemoryRangeReader(
      bytesByItem[itemId] ?? Uint8List(0),
      onClose: () => rangeReaderClosedCount++,
    );
  }

  @override
  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) async {
    final actual = actualSizeByItem[itemId] ?? bytesByItem[itemId]?.length ?? 0;
    if (maxPlaintextBytes != null && actual > maxPlaintextBytes) {
      throw const VaultCryptoException(
        'size_limit_exceeded',
        'Item exceeds maxPlaintextBytes.',
      );
    }
    final raw = bytesByItem[itemId] ?? Uint8List(0);
    return copyBytesOnRead ? Uint8List.fromList(raw) : raw;
  }

  @override
  Future<Uint8List> readSubtitleBytes({
    required String boxId,
    required String subId,
  }) async {
    if (onReadSubtitleBytes != null) {
      return onReadSubtitleBytes!(boxId, subId);
    }
    final raw = subtitleBytesById[subId] ?? Uint8List(0);
    return copyBytesOnRead ? Uint8List.fromList(raw) : raw;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EncryptedMediaLoopbackServer', () {
    test('serves byte-range chunks and subtitles strictly in memory with token auth', () async {
      final payload = Uint8List.fromList(List.generate(4096, (i) => i & 0xFF));
      final subBytes = Uint8List.fromList(
        utf8.encode('[Script Info]\nPlayResY: 720\n'),
      );
      final fixedTimestamp = DateTime.utc(2026, 1, 1);
      final source = _FakeEncryptedMediaSource()
        ..bytesByItem['vid-1'] = payload
        ..subtitleBytesById['sub-1'] = subBytes
        ..copyBytesOnRead = true;
      addTearDown(source.dispose);

      final videoItem = VaultItem(
        id: 'vid-1',
        parentFolderId: null,
        kind: VaultItemKind.video,
        name: 'episode01.mkv',
        mimeType: 'video/x-matroska',
        sizeBytes: payload.length,
        createdAt: fixedTimestamp,
        hasThumbnail: false,
      );
      final subItem = VaultItem(
        id: 'sub-1',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'episode01.en.ass',
        mimeType: 'text/x-ssa',
        sizeBytes: subBytes.length,
        createdAt: fixedTimestamp,
        hasThumbnail: false,
        attachedToItemId: 'vid-1',
      );

      final server = await EncryptedMediaLoopbackServer.start(
        source: source,
        boxId: 'box-1',
        mediaItem: videoItem,
      );
      await HttpOverrides.runWithHttpOverrides(() async {
        final client = HttpClient();
        try {
          final req = await client.getUrl(server.mediaUri);
          req.headers.set(HttpHeaders.rangeHeader, 'bytes=100-199');
          final res = await req.close();
          expect(res.statusCode, HttpStatus.partialContent);
          expect(
            res.headers.value(HttpHeaders.contentRangeHeader),
            'bytes 100-199/4096',
          );
          final body = await res.fold<List<int>>(
            [],
            (acc, c) => acc..addAll(c),
          );
          expect(body, payload.sublist(100, 200));

          final subReq = await client.getUrl(server.subtitleUri(subItem));
          final subRes = await subReq.close();
          expect(subRes.statusCode, HttpStatus.ok);
          final subBody = await subRes.fold<List<int>>(
            [],
            (acc, c) => acc..addAll(c),
          );
          expect(subBody, subBytes);

          final badUri = server.mediaUri.replace(
            path: '/media/wrong-token/vid-1.mkv',
          );
          final badReq = await client.getUrl(badUri);
          final badRes = await badReq.close();
          expect(badRes.statusCode, HttpStatus.forbidden);
          await badRes.drain<void>();
        } finally {
          client.close(force: true);
          await server.close();
        }
      }, RealLoopbackHttpOverrides());
    });

    test(
      'blocks DNS rebinding, CORS, bad Range, and auto-closes on lock',
      () async {
        final ctx = await createFastTestStore(prefix: 'tamalock_srv_sec_');
        final session = await ctx.store.createBox(
          name: 'Media Vault',
          password: 'pw',
        );
        final mediaFile = File('${ctx.root.path}/clip.mp4');
        await mediaFile.writeAsBytes(List<int>.generate(4096, (i) => i & 0xFF));
        final rec = (await ctx.store.importFileChecked(
          boxId: session.boxId,
          sourceFile: mediaFile,
          name: 'clip.mp4',
          kind: VaultItemKind.video,
          mimeType: 'video/mp4',
        )).record;
        final lockStream = StreamController<String?>.broadcast(sync: true);
        addTearDown(lockStream.close);
        final source = _StoreEncryptedMediaSource(ctx.store, lockStream.stream);
        final item = VaultItem(
          id: rec.id,
          parentFolderId: null,
          kind: VaultItemKind.video,
          name: rec.name,
          mimeType: rec.mimeType,
          sizeBytes: rec.sizeBytes,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            rec.createdAtMs,
            isUtc: true,
          ),
          hasThumbnail: false,
        );

        final server = await EncryptedMediaLoopbackServer.start(
          source: source,
          boxId: session.boxId,
          mediaItem: item,
        );
        await HttpOverrides.runWithHttpOverrides(() async {
          final client = HttpClient();
          try {
            final uri = server.mediaUri;

            final okReq = await client.getUrl(uri);
            final okRes = await okReq.close();
            expect(okRes.statusCode, HttpStatus.ok);
            expect(okRes.headers.value('x-content-type-options'), 'nosniff');
            expect(
              okRes.headers.value('cross-origin-resource-policy'),
              'same-origin',
            );
            await okRes.drain<void>();

            final rebindReq = await client.getUrl(uri);
            rebindReq.headers.set(
              HttpHeaders.hostHeader,
              'evil.attacker.example:${uri.port}',
            );
            final rebindRes = await rebindReq.close();
            expect(rebindRes.statusCode, HttpStatus.forbidden);
            await rebindRes.drain<void>();

            final corsReq = await client.getUrl(uri);
            corsReq.headers.set('origin', 'https://evil.example');
            final corsRes = await corsReq.close();
            expect(corsRes.statusCode, HttpStatus.forbidden);
            await corsRes.drain<void>();

            for (final badRange in [
              'bytes=-',
              'bytes=abc-def',
              'bytes=99999-100000',
            ]) {
              final badReq = await client.getUrl(uri);
              badReq.headers.set(HttpHeaders.rangeHeader, badRange);
              final badRes = await badReq.close();
              expect(
                badRes.statusCode,
                HttpStatus.requestedRangeNotSatisfiable,
              );
              await badRes.drain<void>();
            }

            ctx.store.lockBox(session.boxId);
            lockStream.add(session.boxId);
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await expectLater(() async {
              final afterLockReq = await client.getUrl(uri);
              final afterLockRes = await afterLockReq.close();
              await afterLockRes.drain<void>();
              return afterLockRes.statusCode;
            }(), throwsA(isA<SocketException>()));
          } finally {
            client.close(force: true);
            await server.close();
          }
        }, RealLoopbackHttpOverrides());
      },
    );

    test('uses persistent VaultItemRangeReader and falls back on subtitle PathNotFoundException', () async {
      final payload = Uint8List.fromList(
        utf8.encode('1\n00:00:01,000 --> 00:00:03,000\nHello world\n'),
      );
      final source = _FakeEncryptedMediaSource()
        ..unlockedBoxes.add('box-manga')
        ..bytesByItem['item-video-1'] = payload
        ..bytesByItem['sub-fallback-1'] = payload
        ..copyBytesOnRead = true
        ..onReadSubtitleBytes = (boxId, subId) async {
          throw PathNotFoundException(subId, const OSError('No such file', 2));
        };
      addTearDown(source.dispose);

      final videoItem = VaultItem(
        id: 'item-video-1',
        parentFolderId: null,
        kind: VaultItemKind.video,
        name: 'clip.mp4',
        mimeType: 'video/mp4',
        sizeBytes: payload.length,
        createdAt: DateTime.now(),
        hasThumbnail: false,
      );
      final subItem = VaultItem(
        id: 'sub-fallback-1',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'en.srt',
        mimeType: 'application/x-subrip',
        sizeBytes: payload.length,
        createdAt: DateTime.now(),
        hasThumbnail: false,
      );

      final server = await EncryptedMediaLoopbackServer.start(
        source: source,
        boxId: 'box-manga',
        mediaItem: videoItem,
      );
      await HttpOverrides.runWithHttpOverrides(() async {
        final client = HttpClient();
        try {
          final videoReq = await client.getUrl(server.mediaUri);
          videoReq.headers.set(HttpHeaders.rangeHeader, 'bytes=0-15');
          final videoResp = await videoReq.close();
          final videoBody = await videoResp.fold<List<int>>(
            [],
            (acc, chunk) => acc..addAll(chunk),
          );
          expect(videoResp.statusCode, HttpStatus.partialContent);
          expect(videoBody, payload.sublist(0, 16));

          final videoReq2 = await client.getUrl(server.mediaUri);
          videoReq2.headers.set(HttpHeaders.rangeHeader, 'bytes=16-31');
          final videoResp2 = await videoReq2.close();
          final videoBody2 = await videoResp2.fold<List<int>>(
            [],
            (acc, chunk) => acc..addAll(chunk),
          );
          expect(videoResp2.statusCode, HttpStatus.partialContent);
          expect(videoBody2, payload.sublist(16, 32));
          expect(source.rangeReaderOpenedCount, 1);
          expect(source.rangeReaderClosedCount, 0);

          final subReq = await client.getUrl(server.subtitleUri(subItem));
          final subResp = await subReq.close();
          final subBody = await subResp.fold<List<int>>(
            [],
            (acc, chunk) => acc..addAll(chunk),
          );
          expect(subResp.statusCode, HttpStatus.ok);
          expect(utf8.decode(subBody), contains('Hello world'));
        } finally {
          client.close(force: true);
          await server.close();
        }
      }, RealLoopbackHttpOverrides());
      expect(source.rangeReaderClosedCount, 1);
    });

    test('serves 200 OK empty body for valid 0-byte .tms subtitle with no .tmi item', () async {
      final source = _FakeEncryptedMediaSource()
        ..unlockedBoxes.add('box-manga')
        ..bytesByItem['vid-zero-sub'] = Uint8List(16)
        ..onReadItemPlaintextSize = (boxId, itemId) async {
          if (itemId == 'vid-zero-sub') return 16;
          throw PathNotFoundException(itemId, const OSError('No .tmi item', 2));
        }
        ..onReadSubtitleBytes = (boxId, subId) async => Uint8List(0);
      addTearDown(source.dispose);

      final videoItem = VaultItem(
        id: 'vid-zero-sub',
        parentFolderId: null,
        kind: VaultItemKind.video,
        name: 'movie.mp4',
        mimeType: 'video/mp4',
        sizeBytes: 16,
        createdAt: DateTime.utc(2026, 1, 1),
        hasThumbnail: false,
      );
      final subItem = VaultItem(
        id: 'sub-zero-bytes',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'empty.srt',
        mimeType: 'application/x-subrip',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026, 1, 1),
        hasThumbnail: false,
      );

      final server = await EncryptedMediaLoopbackServer.start(
        source: source,
        boxId: 'box-manga',
        mediaItem: videoItem,
      );
      addTearDown(server.close);

      await HttpOverrides.runWithHttpOverrides(() async {
        final client = HttpClient();
        try {
          final req = await client.getUrl(server.subtitleUri(subItem));
          final res = await req.close();
          final body = await res.fold<List<int>>(
            [],
            (acc, chunk) => acc..addAll(chunk),
          );
          expect(res.statusCode, HttpStatus.ok);
          expect(body, isEmpty);
        } finally {
          client.close(force: true);
        }
      }, RealLoopbackHttpOverrides());
    });

    test(
      'enforces maxPlaintextBytes on subtitles and zeroizes served buffer',
      () async {
        final source = _FakeEncryptedMediaSource();
        addTearDown(source.dispose);
        final video = VaultItem(
          id: 'vid-p9',
          parentFolderId: null,
          kind: VaultItemKind.video,
          name: 'clip.mp4',
          mimeType: 'video/mp4',
          sizeBytes: 64,
          createdAt: DateTime.utc(2026),
          hasThumbnail: false,
        );
        final sub = VaultItem(
          id: 'sub-p9',
          parentFolderId: null,
          kind: VaultItemKind.file,
          name: 'track.srt',
          mimeType: 'application/x-subrip',
          sizeBytes: 32,
          createdAt: DateTime.utc(2026),
          hasThumbnail: false,
        );

        final server = await EncryptedMediaLoopbackServer.start(
          source: source,
          boxId: 'box-1',
          mediaItem: video,
        );
        addTearDown(server.close);
        final subUrl = server.subtitleUri(sub);

        final subBuf = Uint8List.fromList(
          utf8.encode('1\n00:00:00,000 --> 00:00:01,000\nHi\n'),
        );
        source
          ..reportedSizeByItem[sub.id] = subBuf.length
          ..bytesByItem[sub.id] = subBuf;

        await HttpOverrides.runWithHttpOverrides(() async {
          final client = HttpClient();
          try {
            final okReq = await client.getUrl(subUrl);
            final okRes = await okReq.close();
            final body = await utf8.decodeStream(okRes);
            expect(okRes.statusCode, HttpStatus.ok);
            expect(body, contains('Hi'));
            final zeroizeDeadline = DateTime.now().add(
              const Duration(seconds: 1),
            );
            while (subBuf.any((b) => b != 0) &&
                DateTime.now().isBefore(zeroizeDeadline)) {
              await Future<void>.delayed(const Duration(milliseconds: 5));
            }
            expect(subBuf.every((b) => b == 0), isTrue);

            source
              ..reportedSizeByItem[sub.id] = 32
              ..actualSizeByItem[sub.id] = 10 * 1024 * 1024 + 1;
            final bigReq = await client.getUrl(subUrl);
            final bigRes = await bigReq.close();
            await bigRes.drain<void>();
            expect(bigRes.statusCode, HttpStatus.requestEntityTooLarge);
          } finally {
            client.close(force: true);
          }
        }, RealLoopbackHttpOverrides());
      },
    );

    test('teardownPlayerHandle disposes player even when stop throws sync or async', () async {
      var disposedSync = 0;
      await EncryptedMediaSession.teardownPlayerHandle(
        stop: () => throw StateError('sync stop failure'),
        dispose: () async {
          disposedSync++;
        },
      );
      expect(disposedSync, 1);

      var disposedAsync = 0;
      await EncryptedMediaSession.teardownPlayerHandle(
        stop: () => Future<void>.error(StateError('async stop failure')),
        dispose: () async {
          disposedAsync++;
        },
      );
      expect(disposedAsync, 1);
    });

    test('returns 500 without Content-Range and contentLength 0 when first readRange throws', () async {
      final payload = Uint8List.fromList(List<int>.filled(64, 0x42));
      final source = _FakeEncryptedMediaSource()
        ..bytesByItem['vid-err'] = payload
        ..onOpenItemRangeReader = (boxId, itemId) async => _MemoryRangeReader(
          payload,
          onReadRange: ({required offset, required length}) async =>
              throw StateError('simulated read failure'),
        );
      addTearDown(source.dispose);

      final videoItem = VaultItem(
        id: 'vid-err',
        parentFolderId: null,
        kind: VaultItemKind.video,
        name: 'broken.mp4',
        mimeType: 'video/mp4',
        sizeBytes: payload.length,
        createdAt: DateTime.utc(2026, 1, 1),
        hasThumbnail: false,
      );
      final server = await EncryptedMediaLoopbackServer.start(
        source: source,
        boxId: 'box-1',
        mediaItem: videoItem,
      );
      addTearDown(server.close);

      await HttpOverrides.runWithHttpOverrides(() async {
        final client = HttpClient();
        try {
          final req = await client.getUrl(server.mediaUri);
          req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-15');
          final res = await req.close();
          final body = await res.fold<List<int>>(
            [],
            (acc, chunk) => acc..addAll(chunk),
          );
          expect(res.statusCode, HttpStatus.internalServerError);
          expect(res.headers.value(HttpHeaders.contentRangeHeader), isNull);
          expect(res.contentLength, 0);
          expect(body, isEmpty);
        } finally {
          client.close(force: true);
        }
      }, RealLoopbackHttpOverrides());
    });

    test('returns 503 with empty body when server closes while first readRange is suspended', () async {
      final payload = Uint8List.fromList(List<int>.filled(64, 0x41));
      final readEntered = Completer<void>();
      final readGate = Completer<Uint8List>();
      final closeGate = Completer<void>();
      final source = _FakeEncryptedMediaSource()
        ..bytesByItem['vid-lock'] = payload
        ..onOpenItemRangeReader = (boxId, itemId) async => _MemoryRangeReader(
          payload,
          onReadRange: ({required offset, required length}) async {
            if (!readEntered.isCompleted) {
              readEntered.complete();
            }
            return readGate.future;
          },
          // Mirror TamalockItemRangeReader.close() awaiting its in-flight
          // read lock so HttpServer.close(force: true) runs after the handler
          // writes the 503 response.
          onCloseAsync: () => closeGate.future,
        );
      addTearDown(source.dispose);

      final videoItem = VaultItem(
        id: 'vid-lock',
        parentFolderId: null,
        kind: VaultItemKind.video,
        name: 'locked.mp4',
        mimeType: 'video/mp4',
        sizeBytes: payload.length,
        createdAt: DateTime.utc(2026, 1, 1),
        hasThumbnail: false,
      );
      final server = await EncryptedMediaLoopbackServer.start(
        source: source,
        boxId: 'box-1',
        mediaItem: videoItem,
      );
      addTearDown(() async {
        if (!closeGate.isCompleted) closeGate.complete();
        await server.close();
      });

      await HttpOverrides.runWithHttpOverrides(() async {
        final client = HttpClient();
        try {
          final req = await client.getUrl(server.mediaUri);
          req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-15');
          final resFuture = req.close();
          await readEntered.future;

          source.lockBox('box-1');
          readGate.complete(Uint8List.fromList(List<int>.filled(16, 0x41)));

          final res = await resFuture;
          final body = await res.fold<List<int>>(
            [],
            (acc, chunk) => acc..addAll(chunk),
          );
          expect(res.statusCode, HttpStatus.serviceUnavailable);
          expect(res.headers.value(HttpHeaders.contentRangeHeader), isNull);
          expect(res.contentLength, 0);
          expect(body, isEmpty);
        } finally {
          if (!closeGate.isCompleted) closeGate.complete();
          client.close(force: true);
          await server.close();
        }
      }, RealLoopbackHttpOverrides());
    });
  });
}

final class _StoreEncryptedMediaSource implements EncryptedMediaSource {
  const _StoreEncryptedMediaSource(this._store, this.onBoxLocked);

  final TamalockBundleStore _store;

  @override
  final Stream<String?> onBoxLocked;

  @override
  bool isBoxUnlocked(String boxId) => _store.isUnlocked(boxId);

  @override
  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) => _store.readItemPlaintextSize(boxId: boxId, itemId: itemId);

  @override
  Future<VaultItemRangeReader> openItemRangeReader({
    required String boxId,
    required String itemId,
  }) => _store.openItemRangeReader(boxId: boxId, itemId: itemId);

  @override
  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) => _store.readItemBytes(
    boxId: boxId,
    itemId: itemId,
    maxPlaintextBytes: maxPlaintextBytes,
  );

  @override
  Future<Uint8List> readSubtitleBytes({
    required String boxId,
    required String subId,
  }) => _store.readSubtitleBytes(boxId: boxId, subId: subId);
}
