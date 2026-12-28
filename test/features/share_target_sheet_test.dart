import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/ui/core/tamalock_shell.dart';
import 'package:tamalock/ui/features/share_target/view_models/share_target_view_model.dart';
import 'package:tamalock/ui/features/share_target/views/share_target_sheet.dart';

import '../fakes/mock_vault_repository.dart';
import '../fakes/test_app_dependencies.dart';

void main() {
  group('ShareTargetViewModel', () {
    test('batch save flushes refreshBoxes on partial failure and tracks savedCount', () async {
      final repo = MockVaultRepository(seeded: true);
      addTearDown(repo.dispose);
      await repo.initialize();

      repo.onBeforeImport = (idx) async {
        if (idx == 1) {
          throw StateError('Disk full');
        }
      };

      const files = [
        StagedImportFile(
          path: '/tmp/a.jpg',
          name: 'a.jpg',
          kind: VaultItemKind.photo,
          mimeType: 'image/jpeg',
        ),
        StagedImportFile(
          path: '/tmp/b.jpg',
          name: 'b.jpg',
          kind: VaultItemKind.photo,
          mimeType: 'image/jpeg',
        ),
      ];
      final vm = ShareTargetViewModel(
        vaultRepository: repo,
        files: files,
        initialBoxId: 'box-manga',
      );
      addTearDown(vm.dispose);

      final ok = await vm.saveItems();
      expect(ok, isFalse);
      expect(vm.savedCount, 1);
      expect(vm.isSaving, isFalse);
      expect(vm.error, contains('Disk full'));
      expect(repo.refreshBoxesCalls, 1);
    });

    test('createFolder selects created folder and resets on box lock', () async {
      final repo = MockVaultRepository(seeded: true);
      addTearDown(repo.dispose);
      await repo.initialize();

      final vm = ShareTargetViewModel(
        vaultRepository: repo,
        files: const [
          StagedImportFile(
            path: '/tmp/note.txt',
            name: 'note.txt',
            kind: VaultItemKind.file,
            mimeType: 'text/plain',
          ),
        ],
        initialBoxId: 'box-manga',
      );
      addTearDown(vm.dispose);
      await vm.loadFolderTree();

      await vm.createFolder('Shared Drops');
      expect(vm.selectedFolderId, isNotNull);
      expect(vm.selectedFolderLabel, 'Shared Drops');

      await repo.lockBox('box-manga');
      expect(vm.selectedFolderId, isNull);
      expect(vm.selectedFolderLabel, 'Root');
      expect(vm.folderTree, isEmpty);
    });
  });

  group('SaveToTamalockSheet', () {
    testWidgets('renders unified 2-step unlock & folder save flow', (
      tester,
    ) async {
      final vaultRepo = MockVaultRepository(seeded: true);
      final deps = createMockAppDependencies(vaultRepository: vaultRepo);
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        TamalockMaterialShell(
          dependencies: deps,
          home: Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () {
                  showSaveToTamalockSheet(
                    context: ctx,
                    vaultRepository: vaultRepo,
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
      );
      await tester.tap(find.text('Open Share'));
      await tester.pumpAndSettle();

      expect(find.text('Save to Tamalock'), findsOneWidget);
      expect(find.text('Save 1 Item'), findsOneWidget);
    });

    testWidgets('clears decrypted folder state when selected box locks', (
      tester,
    ) async {
      final vaultRepo = MockVaultRepository(seeded: true);
      final deps = createMockAppDependencies(vaultRepository: vaultRepo);
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        TamalockMaterialShell(
          dependencies: deps,
          home: Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () {
                  showSaveToTamalockSheet(
                    context: ctx,
                    vaultRepository: vaultRepo,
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
      );

      await tester.tap(find.text('Open Share'));
      await tester.pumpAndSettle();
      expect(find.text('Save 1 Item'), findsOneWidget);

      await tester.tap(find.text('Root'));
      await tester.pumpAndSettle();
      expect(find.text('Destination Folder'), findsOneWidget);

      await vaultRepo.lockAllBoxes();
      await tester.pumpAndSettle();
      expect(find.text('Destination Folder'), findsNothing);
      expect(find.text('Unlock'), findsOneWidget);
    });
  });
}
