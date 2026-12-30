import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/chunked_cipher_v2.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/features/vault/comic_reader_session_manager.dart';
import 'package:tamalock/platform/generated/apple_media_api.g.dart';
import 'package:tamalock/platform/tamalock_platform_bridge.dart';

import '../../fakes/test_media_fixtures.dart';

class _RecordingAppleMediaApi extends AppleMediaApi {
  _RecordingAppleMediaApi({
    this.pdfDocumentToReturn,
    this.onPdfOpen,
    this.comicManifestToReturn,
    this.onComicOpen,
  });

  final HostPdfDocumentInfo? pdfDocumentToReturn;
  final void Function()? onPdfOpen;
  final HostComicSessionManifest? comicManifestToReturn;
  final void Function()? onComicOpen;
  final List<String> calls = [];
  final List<String> closedPdfSessionIds = [];
  final List<String> closedComicSessionIds = [];
  String? lastComicExt;
  String? lastComicTitle;
  Uint8List? lastComicBytesRef;

  @override
  Future<HostComicSessionManifest> openComicArchive(
    Uint8List bytes,
    String fileExtension,
    String title,
  ) async {
    calls.add('openComicArchive');
    lastComicExt = fileExtension;
    lastComicTitle = title;
    lastComicBytesRef = bytes;
    onComicOpen?.call();
    if (comicManifestToReturn != null) return comicManifestToReturn!;
    throw StateError('Should not be called');
  }

  @override
  Future<Uint8List> readComicPage(String sessionId, int pageIndex) async {
    calls.add('readComicPage');
    return Uint8List(0);
  }

  @override
  Future<void> closeComicSession(String sessionId) async {
    calls.add('closeComicSession');
    closedComicSessionIds.add(sessionId);
  }

  @override
  Future<HostPdfDocumentInfo?> pdfOpenFromBytes(Uint8List bytes) async {
    calls.add('pdfOpenFromBytes');
    onPdfOpen?.call();
    return pdfDocumentToReturn;
  }

  @override
  Future<Uint8List?> pdfRenderPage(
    String sessionId,
    int pageIndex,
    int maxPixelDimension,
  ) async {
    calls.add('pdfRenderPage');
    return null;
  }

  @override
  Future<void> pdfClose(String sessionId) async {
    calls.add('pdfClose');
    closedPdfSessionIds.add(sessionId);
  }

  @override
  Future<void> setPageContextMenus(
    List<HostPageContextMenuRegion> regions,
  ) async {
    calls.add('setPageContextMenus');
  }

  @override
  Future<String> visionPresentOverlay(
    Uint8List bytes,
    double x,
    double y,
    double width,
    double height,
    String mode,
  ) async {
    calls.add('visionPresentOverlay');
    return 'unsupported';
  }

  @override
  Future<HostVisionCapabilities> visionDetectCapabilities(
    Uint8List bytes,
  ) async {
    calls.add('visionDetectCapabilities');
    return HostVisionCapabilities(hasSubject: false, hasText: false);
  }

  @override
  Future<void> visionDismissOverlay() async {
    calls.add('visionDismissOverlay');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ComicReaderSessionManager regressions', () {
    test('readPage on closed or unknown session throws StateError without calling native bridge', () async {
      final api = _RecordingAppleMediaApi();
      final manager = ComicReaderSessionManager(
        bridge: TamalockPlatformBridge(appleMedia: AppleMediaClient(api: api)),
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
      expect(api.calls, isEmpty);
    });

    test('CBZ session opens one persistent range reader and closes it on closeSession', () async {
      final ctx = await createFastTestStore(prefix: 'tamalock_cbz_handle_');
      final session = await ctx.store.createBox(name: 'Comics', password: 'pw');
      final cbzBytes = buildMinimalTestZip({
        '001.png': kTestPng1x1,
        '002.png': kTestPng1x1,
      });
      final item = (await ctx.store.importBytesChecked(
        boxId: session.boxId,
        bytes: cbzBytes,
        name: 'issue01.cbz',
        kind: VaultItemKind.comic,
        mimeType: 'application/vnd.comicbook+zip',
      )).record;
      final manager = ComicReaderSessionManager(
        bridge: TamalockPlatformBridge(
          appleMedia: AppleMediaClient(api: _RecordingAppleMediaApi()),
        ),
      );
      addTearDown(manager.dispose);

      final manifest = await manager.openSession(
        store: ctx.store,
        boxId: session.boxId,
        itemId: item.id,
      );
      expect(session.openRangeReaderCount, 1);

      final p0 = await manager.readPage(
        sessionId: manifest.sessionId,
        pageIndex: 0,
      );
      final p1 = await manager.readPage(
        sessionId: manifest.sessionId,
        pageIndex: 1,
      );
      expect(p0, isNotEmpty);
      expect(p1, isNotEmpty);
      expect(session.openRangeReaderCount, 1);

      await manager.closeSession(manifest.sessionId);
      expect(session.openRangeReaderCount, 0);
    });

    test(
      'corrupt PDF fails cleanly without falling through to native comic open',
      () async {
        final api = _RecordingAppleMediaApi();
        final ctx = await createFastTestStore(prefix: 'tamalock_pdf_fail_');
        final session = await ctx.store.createBox(name: 'Docs', password: 'pw');
        final item = (await ctx.store.importBytesChecked(
          boxId: session.boxId,
          bytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x00, 0x01]),
          name: 'corrupt.pdf',
          kind: VaultItemKind.comic,
          mimeType: 'application/pdf',
        )).record;
        final manager = ComicReaderSessionManager(
          bridge: TamalockPlatformBridge(
            appleMedia: AppleMediaClient(api: api),
          ),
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
        expect(api.calls.contains('openComicArchive'), isFalse);
        if (!Platform.isIOS && !Platform.isMacOS) {
          expect(api.calls, isEmpty);
        }
      },
    );

    test(
      'Apple PDFKit open returns typed indexed pages and closes cleanly',
      () async {
        final api = _RecordingAppleMediaApi(
          pdfDocumentToReturn: HostPdfDocumentInfo(
            sessionId: 'pdfkit-1',
            pageCount: 2,
            pages: [
              HostPdfPageInfo(width: 612, height: 792),
              HostPdfPageInfo(width: 595, height: 842),
            ],
          ),
        );
        final ctx = await createFastTestStore(prefix: 'tamalock_pdfkit_ok_');
        final session = await ctx.store.createBox(name: 'Docs', password: 'pw');
        final item = (await ctx.store.importBytesChecked(
          boxId: session.boxId,
          bytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31]),
          name: 'manual.pdf',
          kind: VaultItemKind.comic,
          mimeType: 'application/pdf',
        )).record;
        final manager = ComicReaderSessionManager(
          bridge: TamalockPlatformBridge(
            appleMedia: AppleMediaClient(api: api),
          ),
        );
        addTearDown(manager.dispose);

        final manifest = await manager.openSession(
          store: ctx.store,
          boxId: session.boxId,
          itemId: item.id,
        );
        expect(manifest.sessionId, 'pdfkit-1');
        expect(manifest.pageCount, 2);
        expect(manifest.pages.map((p) => p.index).toList(), [0, 1]);
        expect(manifest.pages.map((p) => p.name).toList(), [
          'Page 1',
          'Page 2',
        ]);
        expect(manifest.pages[0].width, 612);
        expect(manifest.pages[1].height, 842);

        await manager.closeSession(manifest.sessionId);
        expect(api.closedPdfSessionIds, ['pdfkit-1']);
      },
      skip: !Platform.isIOS && !Platform.isMacOS,
    );

    test(
      'Apple PDFKit open closes native session if box locks mid-open',
      () async {
        final ctx = await createFastTestStore(prefix: 'tamalock_pdfkit_lock_');
        final session = await ctx.store.createBox(name: 'Docs', password: 'pw');
        final item = (await ctx.store.importBytesChecked(
          boxId: session.boxId,
          bytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31]),
          name: 'manual.pdf',
          kind: VaultItemKind.comic,
          mimeType: 'application/pdf',
        )).record;
        final api = _RecordingAppleMediaApi(
          pdfDocumentToReturn: HostPdfDocumentInfo(
            sessionId: 'pdfkit-locked',
            pageCount: 1,
            pages: [HostPdfPageInfo(width: 612, height: 792)],
          ),
          onPdfOpen: () => ctx.store.lockBox(session.boxId),
        );
        final manager = ComicReaderSessionManager(
          bridge: TamalockPlatformBridge(
            appleMedia: AppleMediaClient(api: api),
          ),
        );
        addTearDown(manager.dispose);

        await expectLater(
          manager.openSession(
            store: ctx.store,
            boxId: session.boxId,
            itemId: item.id,
          ),
          throwsA(isA<Exception>()),
        );
        expect(api.closedPdfSessionIds, ['pdfkit-locked']);
        await expectLater(
          manager.readPage(sessionId: 'pdfkit-locked', pageIndex: 0),
          throwsA(isA<StateError>()),
        );
      },
      skip: !Platform.isIOS && !Platform.isMacOS,
    );

    test('Apple openComicArchive passes decrypted bytes and closes if locked mid-open', () async {
      final ctx = await createFastTestStore(prefix: 'tamalock_cbr_lock_');
      final session = await ctx.store.createBox(name: 'Comics', password: 'pw');
      final item = (await ctx.store.importBytesChecked(
        boxId: session.boxId,
        bytes: Uint8List.fromList([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01]),
        name: 'vol1.cbr',
        kind: VaultItemKind.comic,
        mimeType: 'application/vnd.comicbook-rar',
      )).record;
      final api = _RecordingAppleMediaApi(
        comicManifestToReturn: HostComicSessionManifest(
          sessionId: 'comic-locked',
          title: 'vol1',
          format: 'CBR',
          pageCount: 1,
          pages: [HostComicPageEntry(index: 0, name: '001.png')],
        ),
        onComicOpen: () => ctx.store.lockBox(session.boxId),
      );
      final manager = ComicReaderSessionManager(
        bridge: TamalockPlatformBridge(appleMedia: AppleMediaClient(api: api)),
      );
      addTearDown(manager.dispose);

      await expectLater(
        manager.openSession(
          store: ctx.store,
          boxId: session.boxId,
          itemId: item.id,
        ),
        throwsA(isA<Exception>()),
      );
      expect(api.lastComicExt, 'cbr');
      expect(api.lastComicTitle, 'vol1');
      expect(api.closedComicSessionIds, ['comic-locked']);
    }, skip: !Platform.isIOS && !Platform.isMacOS);

    test('Apple openSession rejects archive >256 MiB before invoking openComicArchive', () async {
      final ctx = await createFastTestStore(prefix: 'tamalock_cbr_big_');
      final session = await ctx.store.createBox(name: 'Comics', password: 'pw');
      final item = (await ctx.store.importBytesChecked(
        boxId: session.boxId,
        bytes: Uint8List.fromList([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01]),
        name: 'huge.cbr',
        kind: VaultItemKind.comic,
        mimeType: 'application/vnd.comicbook-rar',
      )).record;
      // TamalockBundleStore is a final class, so overwrite the item's TML2
      // header with a plaintextSize exceeding 256 MiB directly.
      final itemFile = ctx.store.paths.itemFile(session.bundleDir, item.id);
      await itemFile.writeAsBytes(
        ChunkedHeaderV2(
          itemUuid: item.id,
          plaintextSize: 256 * 1024 * 1024 + 1,
        ).serialize(),
        flush: true,
      );
      final api = _RecordingAppleMediaApi();
      final manager = ComicReaderSessionManager(
        bridge: TamalockPlatformBridge(appleMedia: AppleMediaClient(api: api)),
      );
      addTearDown(manager.dispose);

      await expectLater(
        manager.openSession(
          store: ctx.store,
          boxId: session.boxId,
          itemId: item.id,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );
      expect(api.calls, isEmpty);
    }, skip: !Platform.isIOS && !Platform.isMacOS);

    test('Apple openComicArchive zeroizes decrypted archive bytes on return and throw', () async {
      final ctx = await createFastTestStore(prefix: 'tamalock_cbr_zero_');
      final session = await ctx.store.createBox(name: 'Comics', password: 'pw');
      final item = (await ctx.store.importBytesChecked(
        boxId: session.boxId,
        bytes: Uint8List.fromList([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01]),
        name: 'vol1.cbr',
        kind: VaultItemKind.comic,
        mimeType: 'application/vnd.comicbook-rar',
      )).record;

      var sawNonZeroOnReturn = false;
      late _RecordingAppleMediaApi returnApi;
      returnApi = _RecordingAppleMediaApi(
        comicManifestToReturn: HostComicSessionManifest(
          sessionId: 'comic-ok',
          title: 'vol1',
          format: 'CBR',
          pageCount: 1,
          pages: [HostComicPageEntry(index: 0, name: '001.png')],
        ),
        onComicOpen: () {
          sawNonZeroOnReturn = returnApi.lastComicBytesRef!.any((b) => b != 0);
        },
      );
      final returnManager = ComicReaderSessionManager(
        bridge: TamalockPlatformBridge(
          appleMedia: AppleMediaClient(api: returnApi),
        ),
      );
      addTearDown(returnManager.dispose);

      final manifest = await returnManager.openSession(
        store: ctx.store,
        boxId: session.boxId,
        itemId: item.id,
      );
      expect(manifest.sessionId, 'comic-ok');
      expect(sawNonZeroOnReturn, isTrue);
      expect(returnApi.lastComicBytesRef!.every((b) => b == 0), isTrue);

      var sawNonZeroOnThrow = false;
      late _RecordingAppleMediaApi throwApi;
      throwApi = _RecordingAppleMediaApi(
        onComicOpen: () {
          sawNonZeroOnThrow = throwApi.lastComicBytesRef!.any((b) => b != 0);
        },
      );
      final throwManager = ComicReaderSessionManager(
        bridge: TamalockPlatformBridge(
          appleMedia: AppleMediaClient(api: throwApi),
        ),
      );
      addTearDown(throwManager.dispose);

      await expectLater(
        throwManager.openSession(
          store: ctx.store,
          boxId: session.boxId,
          itemId: item.id,
        ),
        throwsA(isA<StateError>()),
      );
      expect(sawNonZeroOnThrow, isTrue);
      expect(throwApi.lastComicBytesRef!.every((b) => b == 0), isTrue);
    }, skip: !Platform.isIOS && !Platform.isMacOS);
  });
}
