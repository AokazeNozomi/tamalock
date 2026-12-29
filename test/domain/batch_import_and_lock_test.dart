import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/domain/use_cases/batch_import_use_case.dart';
import 'package:tamalock/domain/use_cases/lock_vault_use_case.dart';

import '../fakes/mock_vault_repository.dart';

void main() {
  group('BatchImportUseCase & LockVaultUseCase', () {
    test('keeps encrypted items on Cancel and aborts on LockVaultUseCase', () async {
      final repo = MockVaultRepository(seeded: true);
      addTearDown(repo.dispose);
      await repo.initialize();
      final batchImport = BatchImportUseCase(vaultRepository: repo);
      addTearDown(batchImport.dispose);
      final lockUseCase = LockVaultUseCase(
        vaultRepository: repo,
        batchImport: batchImport,
      );

      final files = List.generate(
        5,
        (i) => StagedImportFile(
          path: '/mock/f$i.jpg',
          name: 'f$i.jpg',
          kind: VaultItemKind.photo,
          mimeType: 'image/jpeg',
        ),
      );

      final firstDone = Completer<void>();
      final secondGate = Completer<void>();
      repo.onBeforeImport = (index) async {
        if (index == 1) {
          firstDone.complete();
          await secondGate.future;
        }
      };
      final cancelFuture = batchImport.importFiles(
        boxId: 'box-manga',
        files: files,
      );
      await firstDone.future;
      batchImport.cancel();
      secondGate.complete();
      final cancelResult = await cancelFuture;
      expect(cancelResult.importedItems.length, greaterThanOrEqualTo(1));
      expect(cancelResult.importedItems.length, lessThan(5));
      expect(batchImport.progress.value, isNull);

      final lockStarted = Completer<void>();
      final lockGate = Completer<void>();
      repo.resetImportCounter();
      repo.onBeforeImport = (index) async {
        if (index == 1) {
          lockStarted.complete();
          await lockGate.future;
        }
      };
      final lockFuture = batchImport.importFiles(
        boxId: 'box-manga',
        files: files,
      );
      await lockStarted.future;
      await lockUseCase.lockBox('box-manga');
      lockGate.complete();
      await lockFuture;
      expect(batchImport.progress.value, isNull);
      expect(repo.findBox('box-manga')?.isUnlocked, isFalse);
    });

    test(
      'mixed batch skips duplicate, deletes duplicate staging file, and excludes duplicate assetId from deletePhotoAssets',
      () async {
        final tmp = await Directory.systemTemp.createTemp('tamalock_batch_dup_');
        addTearDown(() async {
          if (await tmp.exists()) await tmp.delete(recursive: true);
        });
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final batchImport = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batchImport.dispose);

        final uniqueBytes = [1, 2, 3, 4, 5, 6];
        final firstFile = File('${tmp.path}/first.jpg')
          ..writeAsBytesSync(uniqueBytes);
        final dupFile = File('${tmp.path}/dup.jpg')
          ..writeAsBytesSync(uniqueBytes);
        final badFile = File('${tmp.path}/bad.jpg')
          ..writeAsBytesSync([9, 9, 9]);

        repo.onBeforeImport = (index) async {
          if (index == 2) throw StateError('Simulated read failure');
        };

        final result = await batchImport.importFiles(
          boxId: 'box-manga',
          deletePhotoOriginals: true,
          files: [
            StagedImportFile(
              path: firstFile.path,
              name: 'first.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
              assetId: 'asset-new-1',
              deleteStagingFileAfterImport: true,
            ),
            StagedImportFile(
              path: dupFile.path,
              name: 'dup.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
              assetId: 'asset-dup-1',
              deleteStagingFileAfterImport: true,
            ),
            StagedImportFile(
              path: badFile.path,
              name: 'bad.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
              assetId: 'asset-bad-1',
              deleteStagingFileAfterImport: true,
            ),
          ],
        );

        expect(result.importedItems, hasLength(1));
        expect(result.duplicateCount, 1);
        expect(result.skippedCount, 1);
        expect(result.originalsDeleted, isTrue);
        expect(repo.deletedPhotoAssetIds, ['asset-new-1']);
        expect(firstFile.existsSync(), isFalse);
        expect(dupFile.existsSync(), isFalse);
        expect(badFile.existsSync(), isFalse);
      },
    );
  });
}
