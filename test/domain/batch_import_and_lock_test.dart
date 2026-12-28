import 'dart:async';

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
  });
}
