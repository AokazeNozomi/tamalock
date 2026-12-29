import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/features/share_target/share_target_controller.dart';
import 'package:tamalock/features/share_target/share_target_model.dart';
import 'package:tamalock/features/share_target/share_target_sheet.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/vault_items_service.dart';
import 'package:tamalock/features/vault/vault_providers.dart';
import 'package:tamalock/ui/core/tamalock_shell.dart';

import '../fakes/test_media_fixtures.dart';
import '../fakes/test_vault_harness.dart';

class _CountingBoxCatalogController extends BoxCatalogController {
  int refreshBoxesCalls = 0;

  @override
  Future<void> refreshBoxes() async {
    refreshBoxesCalls++;
    await super.refreshBoxes();
  }
}

class _FaultyVaultItemsService extends VaultItemsService {
  _FaultyVaultItemsService({
    required super.catalog,
    required super.bridge,
    required this.onBeforeImport,
  });

  final Future<void> Function(int callIndex) onBeforeImport;
  bool armed = false;
  int _importIndex = 0;

  @override
  Future<({VaultItem item, bool isDuplicate})> importStagedFileDetailed({
    required String boxId,
    required StagedImportFile file,
    String? parentFolderId,
    bool deferRefresh = false,
  }) async {
    if (armed) {
      await onBeforeImport(_importIndex++);
    }
    return super.importStagedFileDetailed(
      boxId: boxId,
      file: file,
      parentFolderId: parentFolderId,
      deferRefresh: deferRefresh,
    );
  }
}

ShareTargetArgs _argsFor(List<StagedImportFile> files, {String? boxId}) =>
    ShareTargetArgs(
      initialBoxId: boxId,
      filePaths: [for (final f in files) f.path],
    );

void main() {
  group('ShareTargetController', () {
    test('batch save flushes refreshBoxes on partial failure and tracks savedCount', () async {
      late _CountingBoxCatalogController countingCatalog;
      late _FaultyVaultItemsService faultyItems;
      final env = createTestVaultEnv(
        extraOverrides: [
          boxCatalogControllerProvider.overrideWith(() {
            countingCatalog = _CountingBoxCatalogController();
            return countingCatalog;
          }),
          vaultItemsServiceProvider.overrideWith((ref) {
            faultyItems = _FaultyVaultItemsService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              onBeforeImport: (idx) async {
                if (idx == 1) {
                  throw StateError('Disk full');
                }
              },
            );
            return faultyItems;
          }),
        ],
      );
      final seeded = await seedTestVault(env);
      final fileA = env.writeTempFile('a.png', [9, 8, 7, 6, 5, 4, 3, 2, 1]);
      final fileB = env.writeTempFile('b.png', [1, 2, 3, 4, 5]);
      final files = [
        StagedImportFile(
          path: fileA.path,
          name: 'a.png',
          kind: VaultItemKind.photo,
          mimeType: 'image/png',
        ),
        StagedImportFile(
          path: fileB.path,
          name: 'b.png',
          kind: VaultItemKind.photo,
          mimeType: 'image/png',
        ),
      ];
      final args = _argsFor(files, boxId: seeded.primaryBox.id);
      final sub = env.container.listen(
        shareTargetControllerProvider(args),
        (_, _) {},
      );
      addTearDown(sub.close);
      final ctrl = env.container.read(
        shareTargetControllerProvider(args).notifier,
      );

      faultyItems.armed = true;
      countingCatalog.refreshBoxesCalls = 0;
      final ok = await ctrl.saveItems(files);
      await Future<void>.delayed(Duration.zero);
      final state = env.container.read(shareTargetControllerProvider(args));

      expect(ok, isFalse);
      expect(state.savedCount, 1);
      expect(state.isSaving, isFalse);
      expect(state.error, contains('Disk full'));
      expect(countingCatalog.refreshBoxesCalls, 1);
    });

    test(
      'createFolder selects created folder and resets on box lock',
      () async {
        final env = createTestVaultEnv();
        final seeded = await seedTestVault(env);
        final boxId = seeded.primaryBox.id;
        final noteFile = env.writeTempFile('note.txt', [10, 20, 30]);
        final files = [
          StagedImportFile(
            path: noteFile.path,
            name: 'note.txt',
            kind: VaultItemKind.file,
            mimeType: 'text/plain',
          ),
        ];
        final args = _argsFor(files, boxId: boxId);
        final sub = env.container.listen(
          shareTargetControllerProvider(args),
          (_, _) {},
        );
        addTearDown(sub.close);
        final ctrl = env.container.read(
          shareTargetControllerProvider(args).notifier,
        );
        await ctrl.loadFolderTree();

        await ctrl.createFolder('Shared Drops');
        var state = env.container.read(shareTargetControllerProvider(args));
        expect(state.selectedFolderId, isNotNull);
        expect(state.selectedFolderLabel, 'Shared Drops');

        await env.catalog.lockBox(boxId);
        state = env.container.read(shareTargetControllerProvider(args));
        expect(state.selectedFolderId, isNull);
        expect(state.selectedFolderLabel, 'Root');
        expect(state.folderTree, isEmpty);
      },
    );

    test('saveItems refreshes once when last item is duplicate and skips refresh for duplicate-only batch', () async {
      final tmp = Directory.systemTemp.createTempSync('tamalock_share_dup_');
      addTearDown(() {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });
      final contentA = <int>[1, 2, 3, 4, 5, 6];
      final fileA1 = File('${tmp.path}/a1.jpg')..writeAsBytesSync(contentA);
      final fileA2 = File('${tmp.path}/a2.jpg')..writeAsBytesSync(contentA);

      late _CountingBoxCatalogController countingCatalog;
      final env = createTestVaultEnv(
        extraOverrides: [
          boxCatalogControllerProvider.overrideWith(() {
            countingCatalog = _CountingBoxCatalogController();
            return countingCatalog;
          }),
        ],
      );
      final seeded = await seedTestVault(env);
      final boxId = seeded.primaryBox.id;

      final mixedFiles = [
        StagedImportFile(
          path: fileA1.path,
          name: 'a1.jpg',
          kind: VaultItemKind.photo,
          mimeType: 'image/jpeg',
        ),
        StagedImportFile(
          path: fileA2.path,
          name: 'a2.jpg',
          kind: VaultItemKind.photo,
          mimeType: 'image/jpeg',
        ),
      ];
      final mixedArgs = _argsFor(mixedFiles, boxId: boxId);
      final mixedSub = env.container.listen(
        shareTargetControllerProvider(mixedArgs),
        (_, _) {},
      );
      addTearDown(mixedSub.close);
      final mixedCtrl = env.container.read(
        shareTargetControllerProvider(mixedArgs).notifier,
      );

      countingCatalog.refreshBoxesCalls = 0;
      expect(await mixedCtrl.saveItems(mixedFiles), isTrue);
      expect(
        env.container.read(shareTargetControllerProvider(mixedArgs)).savedCount,
        2,
      );
      expect(countingCatalog.refreshBoxesCalls, 1);

      // Duplicate-only batch after fileA1 is already in the vault.
      final dupFiles = [
        StagedImportFile(
          path: fileA2.path,
          name: 'a2_again.jpg',
          kind: VaultItemKind.photo,
          mimeType: 'image/jpeg',
        ),
      ];
      final dupArgs = _argsFor(dupFiles, boxId: boxId);
      final dupSub = env.container.listen(
        shareTargetControllerProvider(dupArgs),
        (_, _) {},
      );
      addTearDown(dupSub.close);
      final dupCtrl = env.container.read(
        shareTargetControllerProvider(dupArgs).notifier,
      );

      countingCatalog.refreshBoxesCalls = 0;
      expect(await dupCtrl.saveItems(dupFiles), isTrue);
      expect(
        env.container.read(shareTargetControllerProvider(dupArgs)).savedCount,
        1,
      );
      expect(countingCatalog.refreshBoxesCalls, 0);
    });
  });

  group('SaveToTamalockSheet', () {
    testWidgets('renders unified 2-step unlock & folder save flow', (
      tester,
    ) async {
      final env = createTestVaultEnv();
      await tester.runAsync(() => seedTestVault(env));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: env.container,
          child: TamalockMaterialShell(
            home: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () {
                    showSaveToTamalockSheet(
                      context: ctx,
                      files: const [
                        StagedImportFile(
                          path: '/tmp/sample.jpg',
                          name: 'sample.jpg',
                          kind: VaultItemKind.photo,
                          mimeType: 'image/jpeg',
                        ),
                      ],
                    );
                  },
                  child: const Text('Open Share'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Share'));
      await tester.pumpAndSettle();

      expect(find.text('Save to Tamalock'), findsOneWidget);
      expect(find.text('Save 1 Item'), findsOneWidget);
    });

    testWidgets('clears decrypted folder state when selected box locks', (
      tester,
    ) async {
      final env = createTestVaultEnv();
      await tester.runAsync(() => seedTestVault(env));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: env.container,
          child: TamalockMaterialShell(
            home: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () {
                    showSaveToTamalockSheet(
                      context: ctx,
                      files: const [
                        StagedImportFile(
                          path: '/tmp/sample.jpg',
                          name: 'sample.jpg',
                          kind: VaultItemKind.photo,
                          mimeType: 'image/jpeg',
                        ),
                      ],
                    );
                  },
                  child: const Text('Open Share'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Share'));
      await tester.pumpAndSettle();
      expect(find.text('Save 1 Item'), findsOneWidget);

      await tester.tap(find.text('Root'));
      await tester.pumpAndSettle();
      expect(find.text('Destination Folder'), findsOneWidget);

      await tester.runAsync(() => env.catalog.lockAllBoxes());
      await tester.pumpAndSettle();
      expect(find.text('Destination Folder'), findsNothing);
      expect(find.text('Unlock'), findsOneWidget);
    });

    test(
      'ShareTargetController.saveItems resets isSaving to false on success',
      () async {
        final env = createTestVaultEnv();
        await seedTestVault(env);
        final okFile = env.writeTempFile('ok.png', kTestPng1x1);
        final files = [
          StagedImportFile(
            path: okFile.path,
            name: 'ok.png',
            kind: VaultItemKind.photo,
            mimeType: 'image/png',
          ),
        ];
        final args = _argsFor(files);
        final sub = env.container.listen(
          shareTargetControllerProvider(args),
          (_, _) {},
        );
        addTearDown(sub.close);
        final ctrl = env.container.read(
          shareTargetControllerProvider(args).notifier,
        );

        expect(await ctrl.saveItems(files), isTrue);
        expect(
          env.container.read(shareTargetControllerProvider(args)).isSaving,
          isFalse,
        );
      },
    );
  });
}
