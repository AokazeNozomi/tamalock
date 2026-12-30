import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/crypto/chunked_cipher_v2.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/features/file_viewer/file_viewer_controller.dart';
import 'package:tamalock/features/file_viewer/file_viewer_model.dart';
import 'package:tamalock/features/file_viewer/file_viewer_view.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/vault_media_data_service.dart';
import 'package:tamalock/features/vault/vault_providers.dart';
import 'package:tamalock/i18n/strings.g.dart';
import 'package:tamalock/shared/theme.dart';

import '../fakes/test_vault_harness.dart';

class _FaultyMediaDataService extends VaultMediaDataService {
  _FaultyMediaDataService({
    required super.catalog,
    required super.bridge,
    this.plaintextSizeOverride,
    this.readBytesOverride,
  });

  int? Function(String boxId, String itemId)? plaintextSizeOverride;
  Future<Uint8List>? Function(
    String boxId,
    String itemId,
    int? maxPlaintextBytes,
  )?
  readBytesOverride;

  @override
  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) async {
    final override = plaintextSizeOverride?.call(boxId, itemId);
    if (override != null) return override;
    return super.readItemPlaintextSize(boxId: boxId, itemId: itemId);
  }

  @override
  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) {
    final override = readBytesOverride?.call(boxId, itemId, maxPlaintextBytes);
    if (override != null) return override;
    return super.readItemBytes(
      boxId: boxId,
      itemId: itemId,
      maxPlaintextBytes: maxPlaintextBytes,
    );
  }
}

Future<void> _waitForController<T>(
  ProviderContainer container,
  ProviderListenable<T> provider,
  bool Function(T state) predicate,
) async {
  final current = container.read(provider);
  if (predicate(current)) return;
  final c = Completer<void>();
  final sub = container.listen<T>(provider, (_, next) {
    if (predicate(next) && !c.isCompleted) {
      c.complete();
    }
  });
  try {
    await c.future.timeout(const Duration(seconds: 5));
  } finally {
    sub.close();
  }
}

Future<void> _pumpUntilLoaded(
  WidgetTester tester,
  TestVaultEnv env,
  FileViewerArgs args,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump();
    if (!env.container.read(fileViewerControllerProvider(args)).isLoading) {
      await tester.pumpAndSettle();
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  throw TimeoutException('Timed out waiting for FileViewerController to load.');
}

void main() {
  Widget wrapEnv(TestVaultEnv env, Widget child) => UncontrolledProviderScope(
    container: env.container,
    child: TranslationProvider(
      child: GlassTheme(
        data: const GlassThemeData(),
        child: MaterialApp(theme: AppTheme.darkTheme(), home: child),
      ),
    ),
  );

  group('FileViewerController', () {
    test('zeroizes source buffer immediately after load and sanitizedSvgBytes on lock', () async {
      const svgText =
          '<svg viewBox="0 0 10 10"><rect width="10" height="10"/></svg>';
      final source = Uint8List.fromList(utf8.encode(svgText));
      String? targetItemId;

      final env = createTestVaultEnv(
        extraOverrides: [
          vaultMediaDataServiceProvider.overrideWith(
            (ref) => _FaultyMediaDataService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              plaintextSizeOverride: (boxId, itemId) =>
                  itemId == targetItemId ? source.length : null,
              readBytesOverride: (boxId, itemId, maxPlaintextBytes) =>
                  itemId == targetItemId ? Future.value(source) : null,
            ),
          ),
        ],
      );
      await env.initialize();
      final box = await env.catalog.createBox(
        name: 'Docs',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final item = await env.importUtf8(
        boxId: box.id,
        name: 'icon.svg',
        text: svgText,
        mimeType: 'image/svg+xml',
      );
      targetItemId = item.id;

      final args = FileViewerArgs(boxId: box.id, item: item);
      final sub = env.container.listen(
        fileViewerControllerProvider(args),
        (_, _) {},
      );
      addTearDown(sub.close);

      await _waitForController<FileViewerState>(
        env.container,
        fileViewerControllerProvider(args),
        (s) => !s.isLoading,
      );

      expect(source.every((b) => b == 0), isTrue);
      final sanitized = env.container
          .read(fileViewerControllerProvider(args))
          .sanitizedSvgBytes!;
      expect(sanitized.any((b) => b != 0), isTrue);

      await env.catalog.lockBox(box.id);
      expect(sanitized.every((b) => b == 0), isTrue);
    });

    test('ChunkedCipherV2.decryptFile and FileViewerController enforce maxPlaintextBytes single-handle cap', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tamalock_tmi_cap_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final masterKey = Uint8List.fromList(List.generate(32, (i) => i + 7));
      const itemUuid = '33333333-3333-4333-8333-333333333333';
      final tmiFile = File('${tempDir.path}/$itemUuid.tmi');
      final encrypted = await ChunkedCipherV2.encryptBytes(
        plaintext: Uint8List(512),
        masterKey: masterKey,
        itemUuid: itemUuid,
      );
      await tmiFile.writeAsBytes(encrypted, flush: true);

      await expectLater(
        ChunkedCipherV2.decryptFile(
          encryptedFile: tmiFile,
          masterKey: masterKey,
          expectedItemUuid: itemUuid,
          maxPlaintextBytes: 128,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'size_limit_exceeded',
          ),
        ),
      );
      expect(
        (await ChunkedCipherV2.decryptFile(
          encryptedFile: tmiFile,
          masterKey: masterKey,
          expectedItemUuid: itemUuid,
          maxPlaintextBytes: 512,
        )).length,
        512,
      );

      String? toctouItemId;
      int? observedMaxPlaintextBytes;
      final env = createTestVaultEnv(
        extraOverrides: [
          vaultMediaDataServiceProvider.overrideWith(
            (ref) => _FaultyMediaDataService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              plaintextSizeOverride: (boxId, itemId) =>
                  itemId == toctouItemId ? 100 : null,
              readBytesOverride: (boxId, itemId, maxPlaintextBytes) {
                if (itemId != toctouItemId) return null;
                observedMaxPlaintextBytes = maxPlaintextBytes;
                const actualSize = FileViewerController.maxPreviewBytes + 1;
                if (maxPlaintextBytes != null &&
                    actualSize > maxPlaintextBytes) {
                  return Future<Uint8List>.error(
                    const VaultCryptoException(
                      'size_limit_exceeded',
                      'Plaintext exceeds maxPlaintextBytes.',
                    ),
                  );
                }
                return null;
              },
            ),
          ),
        ],
      );
      await env.initialize();
      final box = await env.catalog.createBox(
        name: 'PreviewCap',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final doc = await env.importUtf8(
        boxId: box.id,
        name: 'big.md',
        text: '# Small header\n',
        mimeType: 'text/markdown',
      );
      toctouItemId = doc.id;

      final args = FileViewerArgs(boxId: box.id, item: doc);
      final sub = env.container.listen(
        fileViewerControllerProvider(args),
        (_, _) {},
      );
      addTearDown(sub.close);

      await _waitForController<FileViewerState>(
        env.container,
        fileViewerControllerProvider(args),
        (s) => !s.isLoading,
      );

      final state = env.container.read(fileViewerControllerProvider(args));
      expect(observedMaxPlaintextBytes, FileViewerController.maxPreviewBytes);
      expect(state.exceedsPreviewLimit, isTrue);
      expect(state.mode, FileViewerMode.binaryFallback);
      expect(state.errorMessage, isNull);
    });
  });

  group('FileViewerView offline document rendering', () {
    testWidgets(
      'renders Markdown, HTML blocking remote https:// media, SVG, JSON, CSV, and binary fallback',
      (tester) async {
        final env = createTestVaultEnv();
        final fixtures = await tester.runAsync(() async {
          final seeded = await seedTestVault(env);
          final boxId = seeded.primaryBox.id;
          final htmlItem = await env.importUtf8(
            boxId: boxId,
            name: 'page.html',
            text: '<h1>Offline Doc</h1><script>alert(1)</script><img src="https://example.com/tracker.png">',
            mimeType: 'text/html',
          );
          final mdItem = await env.importUtf8(
            boxId: boxId,
            name: 'notes_viewer.md',
            text: '# Vault Notes\n\nOffline **bold** text.',
            mimeType: 'text/markdown',
          );
          final svgItem = await env.importUtf8(
            boxId: boxId,
            name: 'icon.svg',
            text: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><circle cx="12" cy="12" r="10"/></svg>',
            mimeType: 'image/svg+xml',
          );
          final jsonItem = await env.importUtf8(
            boxId: boxId,
            name: 'data.json',
            text: '{"hello":"world"}',
            mimeType: 'application/json',
          );
          final csvItem = await env.importUtf8(
            boxId: boxId,
            name: 'rows.csv',
            text: 'Name,Count\nAlpha,3\nBeta,5',
            mimeType: 'text/csv',
          );
          final binItem = await env.importBytes(
            boxId: boxId,
            name: 'archive.bin',
            bytes: List<int>.filled(128, 9),
            kind: VaultItemKind.file,
            mimeType: 'application/octet-stream',
          );
          return (
            boxId: boxId,
            htmlItem: htmlItem,
            mdItem: mdItem,
            svgItem: svgItem,
            jsonItem: jsonItem,
            csvItem: csvItem,
            binItem: binItem,
          );
        });
        expect(fixtures, isNotNull);
        final boxId = fixtures!.boxId;

        final blockedUrls = <String>[];
        await tester.pumpWidget(
          wrapEnv(
            env,
            FileViewerView(
              boxId: boxId,
              item: fixtures.htmlItem,
              onBlockedExternalMedia: blockedUrls.add,
            ),
          ),
        );
        await _pumpUntilLoaded(
          tester,
          env,
          FileViewerArgs(boxId: boxId, item: fixtures.htmlItem),
        );
        expect(
          find.textContaining('Offline Doc', findRichText: true),
          findsWidgets,
        );
        expect(find.text('External media blocked'), findsOneWidget);
        expect(blockedUrls, contains('https://example.com/tracker.png'));

        await tester.pumpWidget(
          wrapEnv(env, FileViewerView(boxId: boxId, item: fixtures.mdItem)),
        );
        await _pumpUntilLoaded(
          tester,
          env,
          FileViewerArgs(boxId: boxId, item: fixtures.mdItem),
        );
        expect(
          find.textContaining('Vault Notes', findRichText: true),
          findsWidgets,
        );
        expect(find.text('Raw'), findsOneWidget);

        await tester.pumpWidget(
          wrapEnv(env, FileViewerView(boxId: boxId, item: fixtures.svgItem)),
        );
        await _pumpUntilLoaded(
          tester,
          env,
          FileViewerArgs(boxId: boxId, item: fixtures.svgItem),
        );
        expect(find.byType(ZoomableMediaViewport), findsOneWidget);

        await tester.pumpWidget(
          wrapEnv(env, FileViewerView(boxId: boxId, item: fixtures.jsonItem)),
        );
        await _pumpUntilLoaded(
          tester,
          env,
          FileViewerArgs(boxId: boxId, item: fixtures.jsonItem),
        );
        expect(find.textContaining('"hello": "world"'), findsOneWidget);

        await tester.pumpWidget(
          wrapEnv(env, FileViewerView(boxId: boxId, item: fixtures.csvItem)),
        );
        await _pumpUntilLoaded(
          tester,
          env,
          FileViewerArgs(boxId: boxId, item: fixtures.csvItem),
        );
        expect(find.byType(DataTable), findsOneWidget);
        expect(find.text('Alpha'), findsOneWidget);

        await tester.pumpWidget(
          wrapEnv(env, FileViewerView(boxId: boxId, item: fixtures.binItem)),
        );
        await _pumpUntilLoaded(
          tester,
          env,
          FileViewerArgs(boxId: boxId, item: fixtures.binItem),
        );
        expect(find.text('Export…'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'supportsFind gating, >500 find hits trailing text, UTF-16 case-fold, 0-byte SVG, and .svgz',
      (tester) async {
        final env = createTestVaultEnv();
        final fixtures = await tester.runAsync(() async {
          final seeded = await seedTestVault(env);
          final boxId = seeded.primaryBox.id;
          final bigText = '${List.filled(505, 'foo').join(' ')} TRAILING_END';
          final textItem = await env.importUtf8(
            boxId: boxId,
            name: 'hits.txt',
            text: bigText,
            mimeType: 'text/plain',
          );
          final utf16Item = await env.importUtf8(
            boxId: boxId,
            name: 'utf16.txt',
            text: 'prefix İ suffix match',
            mimeType: 'text/plain',
          );
          final emptySvgItem = await env.importBytes(
            boxId: boxId,
            name: 'empty.svg',
            bytes: const [],
            kind: VaultItemKind.file,
            mimeType: 'image/svg+xml',
          );
          final validSvgz = gzip.encode(
            utf8.encode(
              '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><rect width="10" height="10"/></svg>',
            ),
          );
          final svgzItem = await env.importBytes(
            boxId: boxId,
            name: 'compressed.svgz',
            bytes: validSvgz,
            kind: VaultItemKind.file,
            mimeType: 'image/svg+xml',
          );
          final badSvgzItem = await env.importBytes(
            boxId: boxId,
            name: 'corrupt.svgz',
            bytes: const [0x1F, 0x8B, 0x00, 0xFF, 0xDE, 0xAD],
            kind: VaultItemKind.file,
            mimeType: 'image/svg+xml',
          );
          final mdItem = await env.importUtf8(
            boxId: boxId,
            name: 'guide.md',
            text: '# Heading\nBody',
            mimeType: 'text/markdown',
          );
          return (
            boxId: boxId,
            textItem: textItem,
            utf16Item: utf16Item,
            emptySvgItem: emptySvgItem,
            svgzItem: svgzItem,
            badSvgzItem: badSvgzItem,
            mdItem: mdItem,
          );
        });
        expect(fixtures, isNotNull);
        final boxId = fixtures!.boxId;

        // >500 find hits preserves text after hit #500.
        final hitsArgs = FileViewerArgs(boxId: boxId, item: fixtures.textItem);
        await tester.pumpWidget(
          wrapEnv(env, FileViewerView(boxId: boxId, item: fixtures.textItem)),
        );
        await _pumpUntilLoaded(tester, env, hitsArgs);
        env.container
            .read(fileViewerControllerProvider(hitsArgs).notifier)
            .setFindVisible(true);
        env.container
            .read(fileViewerControllerProvider(hitsArgs).notifier)
            .updateFindQuery('foo');
        await tester.pump();
        expect(
          env.container
              .read(fileViewerControllerProvider(hitsArgs))
              .matchOffsets,
          hasLength(500),
        );
        expect(
          find.textContaining('TRAILING_END', findRichText: true),
          findsOneWidget,
        );

        // UTF-16 case-expanding 'İ' does not throw RangeError.
        final utf16Args = FileViewerArgs(
          boxId: boxId,
          item: fixtures.utf16Item,
        );
        await tester.pumpWidget(
          wrapEnv(env, FileViewerView(boxId: boxId, item: fixtures.utf16Item)),
        );
        await _pumpUntilLoaded(tester, env, utf16Args);
        env.container
            .read(fileViewerControllerProvider(utf16Args).notifier)
            .setFindVisible(true);
        env.container
            .read(fileViewerControllerProvider(utf16Args).notifier)
            .updateFindQuery('match');
        await tester.pump();
        expect(
          env.container
              .read(fileViewerControllerProvider(utf16Args))
              .matchOffsets,
          hasLength(1),
        );
        expect(tester.takeException(), isNull);

        // 0-byte SVG renders placeholder cleanly.
        final emptySvgArgs = FileViewerArgs(
          boxId: boxId,
          item: fixtures.emptySvgItem,
        );
        await tester.pumpWidget(
          wrapEnv(
            env,
            FileViewerView(boxId: boxId, item: fixtures.emptySvgItem),
          ),
        );
        await _pumpUntilLoaded(tester, env, emptySvgArgs);
        expect(find.byType(ZoomableMediaViewport), findsNothing);
        expect(find.text('empty.svg'), findsWidgets);

        // Valid .svgz decompresses and renders zoomable canvas.
        final svgzArgs = FileViewerArgs(boxId: boxId, item: fixtures.svgzItem);
        await tester.pumpWidget(
          wrapEnv(env, FileViewerView(boxId: boxId, item: fixtures.svgzItem)),
        );
        await _pumpUntilLoaded(tester, env, svgzArgs);
        expect(find.byType(ZoomableMediaViewport), findsOneWidget);

        // Corrupt .svgz falls back cleanly to binaryFallback.
        final badSvgzArgs = FileViewerArgs(
          boxId: boxId,
          item: fixtures.badSvgzItem,
        );
        await tester.pumpWidget(
          wrapEnv(
            env,
            FileViewerView(boxId: boxId, item: fixtures.badSvgzItem),
          ),
        );
        await _pumpUntilLoaded(tester, env, badSvgzArgs);
        expect(
          env.container.read(fileViewerControllerProvider(badSvgzArgs)).mode,
          FileViewerMode.binaryFallback,
        );

        // Markdown preview hides Find until switched to Raw.
        final mdArgs = FileViewerArgs(boxId: boxId, item: fixtures.mdItem);
        await tester.pumpWidget(
          wrapEnv(env, FileViewerView(boxId: boxId, item: fixtures.mdItem)),
        );
        await _pumpUntilLoaded(tester, env, mdArgs);
        final mdCtrl = env.container.read(
          fileViewerControllerProvider(mdArgs).notifier,
        );
        expect(
          env.container.read(fileViewerControllerProvider(mdArgs)).supportsFind,
          isFalse,
        );
        mdCtrl.setFindVisible(true);
        expect(
          env.container.read(fileViewerControllerProvider(mdArgs)).findVisible,
          isFalse,
        );
        mdCtrl.toggleRaw();
        expect(
          env.container.read(fileViewerControllerProvider(mdArgs)).supportsFind,
          isTrue,
        );
        mdCtrl.setFindVisible(true);
        mdCtrl.updateFindQuery('Heading');
        expect(
          env.container.read(fileViewerControllerProvider(mdArgs)).findVisible,
          isTrue,
        );
        mdCtrl.toggleRaw();
        expect(
          env.container.read(fileViewerControllerProvider(mdArgs)).findVisible,
          isFalse,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
