import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/crypto/chunked_cipher_v2.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/theme/app_theme.dart';
import 'package:tamalock/ui/features/file_viewer/view_models/file_viewer_view_model.dart';
import 'package:tamalock/ui/features/file_viewer/views/file_viewer_view.dart';

import '../fakes/mock_vault_repository.dart';

Future<void> _waitUntil(
  ChangeNotifier notifier,
  bool Function() predicate,
) async {
  if (predicate()) return;
  final c = Completer<void>();
  void listener() {
    if (predicate() && !c.isCompleted) {
      notifier.removeListener(listener);
      c.complete();
    }
  }

  notifier.addListener(listener);
  await c.future.timeout(const Duration(seconds: 2));
}

void main() {
  Widget wrap(Widget child) => GlassTheme(
    data: const GlassThemeData(),
    child: MaterialApp(theme: AppTheme.darkTheme(), home: child),
  );

  VaultItem makeFile(String id, String name, String mime) => VaultItem(
    id: id,
    parentFolderId: null,
    kind: VaultItemKind.file,
    name: name,
    mimeType: mime,
    sizeBytes: 128,
    createdAt: DateTime(2026, 12, 1),
    hasThumbnail: false,
  );

  group('FileViewerViewModel', () {
    test('zeroizes source buffer immediately after load and sanitizedSvgBytes on lock', () async {
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'Docs',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      const svgText =
          '<svg viewBox="0 0 10 10"><rect width="10" height="10"/></svg>';
      final source = Uint8List.fromList(utf8.encode(svgText));
      final item = VaultItem(
        id: 'svg-1',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'icon.svg',
        mimeType: 'image/svg+xml',
        sizeBytes: source.length,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo.bytesByItem[item.id] = source;

      final vm = FileViewerViewModel(
        vaultRepository: repo,
        boxId: box.id,
        item: item,
      );
      addTearDown(vm.dispose);
      await _waitUntil(vm, () => !vm.state.isLoading);

      expect(source.every((b) => b == 0), isTrue);
      final sanitized = vm.state.sanitizedSvgBytes!;
      expect(sanitized.any((b) => b != 0), isTrue);

      await repo.lockBox(box.id);
      expect(sanitized.every((b) => b == 0), isTrue);
    });

    test('ChunkedCipherV2.decryptFile and FileViewerViewModel enforce maxPlaintextBytes single-handle cap', () async {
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

      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'PreviewCap',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final doc = VaultItem(
        id: 'toctou-doc',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'big.md',
        mimeType: 'text/markdown',
        sizeBytes: 100,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo
        ..reportedSizeByItem[doc.id] = 100
        ..actualSizeByItem[doc.id] = FileViewerViewModel.maxPreviewBytes + 1;

      final vm = FileViewerViewModel(
        vaultRepository: repo,
        boxId: box.id,
        item: doc,
      );
      addTearDown(vm.dispose);
      await _waitUntil(vm, () => !vm.state.isLoading);
      expect(vm.state.exceedsPreviewLimit, isTrue);
      expect(vm.state.mode, FileViewerMode.binaryFallback);
      expect(vm.state.errorMessage, isNull);
    });
  });

  group('FileViewerView offline document rendering', () {
    testWidgets(
      'renders Markdown, HTML blocking remote https:// media, SVG, JSON, CSV, and binary fallback',
      (tester) async {
        final repo = MockVaultRepository(seeded: true)..copyBytesOnRead = true;
        addTearDown(repo.dispose);
        await repo.initialize();

        final blockedUrls = <String>[];
        final htmlItem = makeFile('f-html', 'page.html', 'text/html');
        repo.putUtf8(
          htmlItem.id,
          '<h1>Offline Doc</h1><script>alert(1)</script><img src="https://example.com/tracker.png">',
        );
        await tester.pumpWidget(
          wrap(
            FileViewerView(
              vaultRepository: repo,
              boxId: 'box-manga',
              item: htmlItem,
              onBlockedExternalMedia: blockedUrls.add,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Offline Doc', findRichText: true),
          findsWidgets,
        );
        expect(find.text('External media blocked'), findsOneWidget);
        expect(blockedUrls, contains('https://example.com/tracker.png'));

        final mdItem = makeFile('f-md', 'notes.md', 'text/markdown');
        repo.putUtf8(mdItem.id, '# Vault Notes\n\nOffline **bold** text.');
        await tester.pumpWidget(
          wrap(
            FileViewerView(
              vaultRepository: repo,
              boxId: 'box-manga',
              item: mdItem,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Vault Notes', findRichText: true),
          findsWidgets,
        );
        expect(find.text('Raw'), findsOneWidget);

        final svgItem = makeFile('f-svg', 'icon.svg', 'image/svg+xml');
        repo.putUtf8(
          svgItem.id,
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><circle cx="12" cy="12" r="10"/></svg>',
        );
        await tester.pumpWidget(
          wrap(
            FileViewerView(
              vaultRepository: repo,
              boxId: 'box-manga',
              item: svgItem,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ZoomableMediaViewport), findsOneWidget);

        final jsonItem = makeFile('f-json', 'data.json', 'application/json');
        repo.putUtf8(jsonItem.id, '{"hello":"world"}');
        await tester.pumpWidget(
          wrap(
            FileViewerView(
              vaultRepository: repo,
              boxId: 'box-manga',
              item: jsonItem,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('"hello": "world"'), findsOneWidget);

        final csvItem = makeFile('f-csv', 'rows.csv', 'text/csv');
        repo.putUtf8(csvItem.id, 'Name,Count\nAlpha,3\nBeta,5');
        await tester.pumpWidget(
          wrap(
            FileViewerView(
              vaultRepository: repo,
              boxId: 'box-manga',
              item: csvItem,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(DataTable), findsOneWidget);
        expect(find.text('Alpha'), findsOneWidget);

        final binItem = makeFile(
          'f-bin',
          'archive.bin',
          'application/octet-stream',
        );
        await tester.pumpWidget(
          wrap(
            FileViewerView(
              vaultRepository: repo,
              boxId: 'box-manga',
              item: binItem,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Export…'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
