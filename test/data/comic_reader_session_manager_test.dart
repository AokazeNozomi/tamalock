import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/data/repositories/comic_reader_session_manager.dart';
import 'package:tamalock/data/services/tamalock_platform_bridge.dart';

import '../fakes/test_media_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ComicReaderSessionManager regressions', () {
    test('readPage on closed or unknown session throws StateError without calling native bridge', () async {
      const channel = MethodChannel('tamalock.test.comic.closed');
      final nativeCalls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        nativeCalls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final manager = ComicReaderSessionManager(
        bridge: TamalockPlatformBridge(channel: channel),
      );
      addTearDown(manager.dispose);

      await expectLater(
        manager.readPage(sessionId: 'cbz-99', pageIndex: 0),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        manager.readPage(sessionId: 'pdfium-99', pageIndex: 0),
        throwsA(isA<StateError>()),
      );
      expect(nativeCalls, isEmpty);
    });

    test('CBZ session opens one persistent range reader and closes it on closeSession', () async {
      final ctx = await createFastTestStore(prefix: 'tamalock_cbz_handle_');
      final session = await ctx.store.createBox(name: 'Comics', password: 'pw');
      final cbzBytes = buildMinimalTestZip({
        '001.png': kTestPng1x1,
        '002.png': kTestPng1x1,
      });
      final item = await ctx.store.importBytes(
        boxId: session.boxId,
        bytes: cbzBytes,
        name: 'issue01.cbz',
        kind: 'comic',
        mimeType: 'application/vnd.comicbook+zip',
      );
      final manager = ComicReaderSessionManager(bridge: TamalockPlatformBridge());
      addTearDown(manager.dispose);

      final manifest = await manager.openSession(
        store: ctx.store,
        boxId: session.boxId,
        itemId: item.id,
      );
      expect(session.openRangeReaderCount, 1);

      final p0 = await manager.readPage(sessionId: manifest.sessionId, pageIndex: 0);
      final p1 = await manager.readPage(sessionId: manifest.sessionId, pageIndex: 1);
      expect(p0, isNotEmpty);
      expect(p1, isNotEmpty);
      expect(session.openRangeReaderCount, 1);

      await manager.closeSession(manifest.sessionId);
      expect(session.openRangeReaderCount, 0);
    });

    test('corrupt PDF fails cleanly without falling through to native comic open', () async {
      const channel = MethodChannel('tamalock.test.comic.pdf_fallback');
      final nativeCalls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        nativeCalls.add(call.method);
        if (call.method == 'pdfOpenFromBytes') return null;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final ctx = await createFastTestStore(prefix: 'tamalock_pdf_fail_');
      final session = await ctx.store.createBox(name: 'Docs', password: 'pw');
      final item = await ctx.store.importBytes(
        boxId: session.boxId,
        bytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x00, 0x01]),
        name: 'corrupt.pdf',
        kind: 'comic',
        mimeType: 'application/pdf',
      );
      final manager = ComicReaderSessionManager(
        bridge: TamalockPlatformBridge(channel: channel),
      );
      addTearDown(manager.dispose);

      await expectLater(
        manager.openSession(
          store: ctx.store,
          boxId: session.boxId,
          itemId: item.id,
        ),
        throwsA(isA<StateError>()),
      );
      expect(nativeCalls.contains('openComicSession'), isFalse);
      if (!Platform.isIOS && !Platform.isMacOS) {
        expect(nativeCalls, isEmpty);
      }
    });
  });
}
