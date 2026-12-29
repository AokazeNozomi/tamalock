import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/ui/core/encrypted_media_session.dart';
import 'package:tamalock/data/services/encrypted_media_server.dart';
import 'package:tamalock/core/models/vault_models.dart';

import '../fakes/mock_vault_repository.dart';
import '../fakes/test_media_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EncryptedMediaLoopbackServer', () {
    test('serves byte-range chunks and subtitles strictly in memory with token auth', () async {
      final payload = Uint8List.fromList(List.generate(4096, (i) => i & 0xFF));
      final subBytes = Uint8List.fromList(
        utf8.encode('[Script Info]\nPlayResY: 720\n'),
      );
      final fixedTimestamp = DateTime.utc(2026, 1, 1);
      final api = MockVaultRepository(seeded: false);
      api.onFindBox = (boxId) => boxId == 'box-1'
          ? BoxSummary(
              id: 'box-1',
              name: 'Test Box',
              unlockPolicy: UnlockPolicy.passwordOnly,
              storageMode: StorageMode.local,
              isUnlocked: true,
              itemCount: 2,
              createdAt: fixedTimestamp,
              updatedAt: fixedTimestamp,
            )
          : null;
      api.bytesByItem['vid-1'] = payload;
      api.bytesByItem['sub-1'] = subBytes;
      api.copyBytesOnRead = true;
      addTearDown(api.dispose);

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
        vaultRepository: api,
        boxId: 'box-1',
        videoItem: videoItem,
      );
      await HttpOverrides.runWithHttpOverrides(() async {
        final client = HttpClient();
        try {
          final req = await client.getUrl(server.videoUri);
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

          final badUri = server.videoUri.replace(
            path: '/video/wrong-token/vid-1.mkv',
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
        final ctx = await createFastTestRepo(prefix: 'tamalock_srv_sec_');
        final repo = ctx.repo;

        final box = await repo.createBox(
          name: 'Media Vault',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        final mediaFile = File('${ctx.root.path}/clip.mp4');
        await mediaFile.writeAsBytes(List<int>.generate(4096, (i) => i & 0xFF));
        final item = await repo.importStagedFile(
          boxId: box.id,
          file: StagedImportFile(
            path: mediaFile.path,
            name: 'clip.mp4',
            kind: VaultItemKind.video,
            mimeType: 'video/mp4',
          ),
        );

        final server = await EncryptedMediaLoopbackServer.start(
          vaultRepository: repo,
          boxId: box.id,
          videoItem: item,
        );
        await HttpOverrides.runWithHttpOverrides(() async {
          final client = HttpClient();
          try {
            final uri = server.videoUri;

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

            await repo.lockBox(box.id);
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
      final repo = MockVaultRepository(seeded: true)
        ..bytesByItem['item-video-1'] = payload
        ..bytesByItem['sub-fallback-1'] = payload
        ..copyBytesOnRead = true
        ..onReadSubtitleBytes = (boxId, subId) async {
          throw PathNotFoundException(subId, const OSError('No such file', 2));
        };
      addTearDown(repo.dispose);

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
        vaultRepository: repo,
        boxId: 'box-manga',
        videoItem: videoItem,
      );
      await HttpOverrides.runWithHttpOverrides(() async {
        final client = HttpClient();
        try {
          final videoReq = await client.getUrl(server.videoUri);
          videoReq.headers.set(HttpHeaders.rangeHeader, 'bytes=0-15');
          final videoResp = await videoReq.close();
          final videoBody = await videoResp.fold<List<int>>(
            [],
            (acc, chunk) => acc..addAll(chunk),
          );
          expect(videoResp.statusCode, HttpStatus.partialContent);
          expect(videoBody, payload.sublist(0, 16));

          final videoReq2 = await client.getUrl(server.videoUri);
          videoReq2.headers.set(HttpHeaders.rangeHeader, 'bytes=16-31');
          final videoResp2 = await videoReq2.close();
          final videoBody2 = await videoResp2.fold<List<int>>(
            [],
            (acc, chunk) => acc..addAll(chunk),
          );
          expect(videoResp2.statusCode, HttpStatus.partialContent);
          expect(videoBody2, payload.sublist(16, 32));
          expect(repo.rangeReaderOpenedCount, 1);
          expect(repo.rangeReaderClosedCount, 0);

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
      expect(repo.rangeReaderClosedCount, 1);
    });

    test('serves 200 OK empty body for valid 0-byte .tms subtitle with no .tmi item', () async {
      final repo = MockVaultRepository(seeded: true)
        ..bytesByItem['vid-zero-sub'] = Uint8List(16)
        ..onReadItemPlaintextSize = (boxId, itemId) async {
          if (itemId == 'vid-zero-sub') return 16;
          throw PathNotFoundException(itemId, const OSError('No .tmi item', 2));
        }
        ..onReadSubtitleBytes = (boxId, subId) async => Uint8List(0);
      addTearDown(repo.dispose);
      await repo.initialize();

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
        vaultRepository: repo,
        boxId: 'box-manga',
        videoItem: videoItem,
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
        final repo = MockVaultRepository(seeded: false);
        await repo.initialize();
        addTearDown(repo.dispose);
        final box = await repo.createBox(
          name: 'MediaSub',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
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
          vaultRepository: repo,
          boxId: box.id,
          videoItem: video,
        );
        addTearDown(server.close);
        final subUrl = server.subtitleUri(sub);

        final subBuf = Uint8List.fromList(
          utf8.encode('1\n00:00:00,000 --> 00:00:01,000\nHi\n'),
        );
        repo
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

            repo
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
  });
}
