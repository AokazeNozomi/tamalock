import 'dart:convert';
import 'dart:io';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/data/repositories/mock_vault_repository.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/data/repositories/vault_repository.dart';
import 'package:tamalock/data/services/tamalock_platform_bridge.dart';
import 'package:tamalock/data/services/preferences_service.dart';
import 'package:tamalock/data/services/share_target_service.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/domain/use_cases/batch_import_use_case.dart';
import 'package:tamalock/domain/use_cases/lock_vault_use_case.dart';
import 'package:tamalock/domain/use_cases/move_and_organize_items_use_case.dart';
import 'package:tamalock/services/encrypted_media_server.dart';
import 'package:tamalock/ui/core/fold_continuity_observer.dart';
import 'package:tamalock/ui/features/box_browser/view_models/box_browser_view_model.dart';
import 'package:tamalock/ui/features/manga_reader/view_models/manga_reader_view_model.dart';
import 'package:material_ui/material_ui.dart';

class _TrackingSubtitleFallbackRepo extends MockVaultRepository {
  _TrackingSubtitleFallbackRepo({required this.fallbackBytes})
    : super(seeded: true);

  final Uint8List fallbackBytes;
  int rangeReaderOpenedCount = 0;
  int rangeReaderClosedCount = 0;

  @override
  Future<Uint8List> readSubtitleBytes({
    required String boxId,
    required String subId,
  }) async {
    throw PathNotFoundException(subId, const OSError('No such file', 2));
  }

  @override
  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) async => fallbackBytes.length;

  @override
  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) async {
    if (maxPlaintextBytes != null && fallbackBytes.length > maxPlaintextBytes) {
      throw const VaultCryptoException(
        'size_limit_exceeded',
        'Item exceeds size limit.',
      );
    }
    return Uint8List.fromList(fallbackBytes);
  }

  @override
  Future<VaultItemRangeReader> openItemRangeReader({
    required String boxId,
    required String itemId,
  }) async {
    rangeReaderOpenedCount++;
    return _TestRangeReader(
      Uint8List.fromList(fallbackBytes),
      onClose: () => rangeReaderClosedCount++,
    );
  }
}

final class _TestRangeReader implements VaultItemRangeReader {
  _TestRangeReader(this._data, {required this.onClose});

  final Uint8List _data;
  final VoidCallback onClose;

  @override
  int get plaintextSize => _data.length;

  @override
  Future<Uint8List> readRange({
    required int offset,
    required int length,
  }) async {
    if (offset >= _data.length) return Uint8List(0);
    final end = (offset + length).clamp(offset, _data.length);
    return Uint8List.fromList(_data.sublist(offset, end));
  }

  @override
  Future<void> close() async => onClose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FoldContinuityObserver regression tests', () {
    testWidgets(
      'does NOT lock on 90-degree phone rotation (852x393 -> 393x852)',
      (tester) async {
        final vaultRepo = MockVaultRepository(seeded: true);
        final prefsRepo = PreferencesRepository(
          service: InMemoryPreferencesService(),
        );
        final batchImport = BatchImportUseCase(vaultRepository: vaultRepo);
        addTearDown(batchImport.dispose);
        final lockUseCase = LockVaultUseCase(
          vaultRepository: vaultRepo,
          batchImport: batchImport,
        );
        expect(vaultRepo.hasAnyUnlockedBox, isTrue);

        // Phone landscape (852x393).
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(852, 393)),
            child: FoldContinuityObserver(
              vaultRepository: vaultRepo,
              preferencesRepository: prefsRepo,
              lockVaultUseCase: lockUseCase,
              child: const SizedBox.shrink(),
            ),
          ),
        );
        expect(vaultRepo.hasAnyUnlockedBox, isTrue);

        // Rotate 90 degrees to portrait (393x852): same (minDim, maxDim).
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(393, 852)),
            child: FoldContinuityObserver(
              vaultRepository: vaultRepo,
              preferencesRepository: prefsRepo,
              lockVaultUseCase: lockUseCase,
              child: const SizedBox.shrink(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(vaultRepo.hasAnyUnlockedBox, isTrue);
      },
    );

    testWidgets(
      'does NOT lock on desktop window resize < 500px when supportsFoldPostures is false',
      (tester) async {
        final vaultRepo = MockVaultRepository(
          seeded: true,
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.touchID,
            isICloudAvailable: false,
            supportsFoldPostures: false,
          ),
        );
        final prefsRepo = PreferencesRepository(
          service: InMemoryPreferencesService(),
        );
        final batchImport = BatchImportUseCase(vaultRepository: vaultRepo);
        addTearDown(batchImport.dispose);
        final lockUseCase = LockVaultUseCase(
          vaultRepository: vaultRepo,
          batchImport: batchImport,
        );
        expect(vaultRepo.hasAnyUnlockedBox, isTrue);

        // Start wide desktop window (1200x800).
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(1200, 800)),
            child: FoldContinuityObserver(
              vaultRepository: vaultRepo,
              preferencesRepository: prefsRepo,
              lockVaultUseCase: lockUseCase,
              child: const SizedBox.shrink(),
            ),
          ),
        );

        // Resize narrow (< 500px) on desktop / non-foldable.
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(420, 800)),
            child: FoldContinuityObserver(
              vaultRepository: vaultRepo,
              preferencesRepository: prefsRepo,
              lockVaultUseCase: lockUseCase,
              child: const SizedBox.shrink(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(vaultRepo.hasAnyUnlockedBox, isTrue);
      },
    );

    testWidgets(
      'STILL locks on genuine foldable collapse (720x832 -> 344x832)',
      (tester) async {
        final vaultRepo = MockVaultRepository(seeded: true);
        final prefsRepo = PreferencesRepository(
          service: InMemoryPreferencesService(),
        );
        final batchImport = BatchImportUseCase(vaultRepository: vaultRepo);
        addTearDown(batchImport.dispose);
        final lockUseCase = LockVaultUseCase(
          vaultRepository: vaultRepo,
          batchImport: batchImport,
        );
        expect(vaultRepo.hasAnyUnlockedBox, isTrue);

        // Unfolded inner screen.
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(720, 832)),
            child: FoldContinuityObserver(
              vaultRepository: vaultRepo,
              preferencesRepository: prefsRepo,
              lockVaultUseCase: lockUseCase,
              child: const SizedBox.shrink(),
            ),
          ),
        );

        // Collapse to narrow cover display.
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(344, 832)),
            child: FoldContinuityObserver(
              vaultRepository: vaultRepo,
              preferencesRepository: prefsRepo,
              lockVaultUseCase: lockUseCase,
              child: const SizedBox.shrink(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(vaultRepo.hasAnyUnlockedBox, isFalse);
      },
    );
  });

  group('ShareTargetService cold-start buffering', () {
    test('buffers incoming batches until a listener subscribes', () async {
      final service = ShareTargetService(bindChannel: false);
      addTearDown(service.dispose);

      const batch1 = [
        StagedImportFile(
          path: '/tmp/import_staging/a.jpg',
          name: 'a.jpg',
          kind: VaultItemKind.photo,
          mimeType: 'image/jpeg',
          deleteStagingFileAfterImport: true,
        ),
      ];
      const batch2 = [
        StagedImportFile(
          path: '/tmp/import_staging/b.pdf',
          name: 'b.pdf',
          kind: VaultItemKind.comic,
          mimeType: 'application/pdf',
          deleteStagingFileAfterImport: true,
        ),
      ];

      // Emit before any subscriber attaches (simulates cold-start drain).
      service.emitSharedFiles(batch1);
      service.emitSharedFiles(batch2);

      final received = <List<StagedImportFile>>[];
      final sub = service.incomingFiles.listen(received.add);
      addTearDown(sub.cancel);

      await Future<void>.delayed(Duration.zero);
      expect(received, hasLength(2));
      expect(received[0].single.name, 'a.jpg');
      expect(received[1].single.name, 'b.pdf');
    });
  });

  group('TamalockPlatformBridge resilience & unlockBoxRequested', () {
    test(
      'getPrefs() and getBoxLabels() survive PlatformException without crashing',
      () async {
        const channel = MethodChannel('com.aokazenozomi.tamalock/test_corrupt');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              throw PlatformException(
                code: 'corrupt_store',
                message: 'DPAPI decryption failed',
              );
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final bridge = TamalockPlatformBridge(channel: channel);
        expect(await bridge.getPrefs(), isEmpty);
        expect(await bridge.getBoxLabels(), isEmpty);
      },
    );

    test('dispatches incoming unlockBoxRequested event with boxId', () async {
      const channel = MethodChannel('com.aokazenozomi.tamalock/test_unlock_req');
      final bridge = TamalockPlatformBridge(channel: channel);
      String? receivedBoxId;
      bridge.setUnlockBoxRequestedHandler((id) => receivedBoxId = id);
      addTearDown(() => bridge.setUnlockBoxRequestedHandler(null));

      final codec = const StandardMethodCodec();
      final encoded = codec.encodeMethodCall(
        const MethodCall('unlockBoxRequested', {'boxId': 'box-android-42'}),
      );
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(channel.name, encoded, (_) {});

      expect(receivedBoxId, 'box-android-42');
    });
  });

  group('showGlassTextPromptDialog lifecycle', () {
    testWidgets(
      'opens, edits, and dismisses cleanly without disposed TextEditingController error',
      (tester) async {
        String? result;
        await tester.pumpWidget(
          GlassTheme(
            data: const GlassThemeData(),
            child: MaterialApp(
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () async {
                        result = await showGlassTextPromptDialog(
                          context: ctx,
                          title: 'New Folder',
                          placeholder: 'Folder Name',
                          initialValue: 'Manga',
                          confirmLabel: 'Create',
                        );
                      },
                      child: const Text('Open Prompt'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Prompt'));
        await tester.pumpAndSettle();

        expect(find.text('New Folder'), findsOneWidget);
        await tester.enterText(find.byType(EditableText), 'Sci-Fi');
        await tester.pump();

        await tester.tap(find.text('Create'));
        // Pump through the entire exit animation; must not throw any
        // "TextEditingController was used after being disposed" error.
        await tester.pumpAndSettle();

        expect(result, 'Sci-Fi');
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('EncryptedMediaLoopbackServer range reader & subtitle fallback', () {
    test(
      'uses persistent VaultItemRangeReader and falls back on subtitle PathNotFoundException',
      () async {
        final prevOverrides = HttpOverrides.current;
        HttpOverrides.global = null;
        try {
          final payload = Uint8List.fromList(
            utf8.encode('1\n00:00:01,000 --> 00:00:03,000\nHello world\n'),
          );
          final repo = _TrackingSubtitleFallbackRepo(fallbackBytes: payload);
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
          final client = HttpClient();
          try {
            // 1. Multiple Range GETs reuse ONE persistent VaultItemRangeReader.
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

            // 2. Subtitle GET catches PathNotFoundException and falls back cleanly.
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
          expect(repo.rangeReaderClosedCount, 1);
        } finally {
          HttpOverrides.global = prevOverrides;
        }
      },
    );
  });

  group('BoxBrowserViewModel caching & MangaReaderViewModel debouncing', () {
    test('caches visibleItems and refreshes when metadataRevision changes', () async {
      final repo = MockVaultRepository(seeded: true);
      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      final batch = BatchImportUseCase(vaultRepository: repo);
      final move = MoveAndOrganizeItemsUseCase(vaultRepository: repo);
      final vm = BoxBrowserViewModel(
        vaultRepository: repo,
        preferencesRepository: prefs,
        batchImportUseCase: batch,
        moveAndOrganizeUseCase: move,
        boxId: 'box-manga',
      );
      addTearDown(() {
        vm.dispose();
        batch.dispose();
      });

      await Future<void>.delayed(Duration.zero);
      final first = vm.visibleItems;
      final second = vm.visibleItems;
      expect(identical(first, second), isTrue);

      // Mutate repository externally (e.g. Share Extension or sync) -> live refresh.
      await repo.createFolder(boxId: 'box-manga', name: 'Synced Folder');
      await Future<void>.delayed(Duration.zero);
      expect(vm.visibleItems.any((i) => i.name == 'Synced Folder'), isTrue);
    });

    test('debounces rapid manga page turns and flushes on dispose', () async {
      final repo = MockVaultRepository(seeded: true);
      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      final comic = (await repo.listItems(
        boxId: 'box-manga',
      )).firstWhere((i) => i.id == 'item-cbz-1');
      final vm = MangaReaderViewModel(
        vaultRepository: repo,
        preferencesRepository: prefs,
        boxId: 'box-manga',
        item: comic,
      );

      await Future<void>.delayed(Duration.zero);
      final revBefore = repo.metadataRevision('box-manga');
      vm.onPageChanged(5);
      vm.onPageChanged(6);
      vm.onPageChanged(7);
      // Debounced: not persisted immediately.
      expect(repo.metadataRevision('box-manga'), revBefore);

      // Disposing flushes dirty page progress immediately.
      vm.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(repo.metadataRevision('box-manga'), greaterThan(revBefore));
      final updated = (await repo.listItems(
        boxId: 'box-manga',
      )).firstWhere((i) => i.id == 'item-cbz-1');
      expect(updated.comicProgress?.pageIndex, 7);
    });
  });
}
