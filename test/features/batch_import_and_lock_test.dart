import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/vault_items_service.dart';
import 'package:tamalock/features/vault/vault_providers.dart';
import 'package:tamalock/features/work/work_controller.dart';

import '../fakes/test_vault_harness.dart';

class _ImportFaultControl {
  int _counter = 0;
  Future<void> Function(int index)? onBeforeImport;

  void reset() => _counter = 0;

  int nextIndex() => _counter++;
}

class _FaultInjectingVaultItemsService extends VaultItemsService {
  const _FaultInjectingVaultItemsService({
    required super.catalog,
    required super.bridge,
    required this.control,
  });

  final _ImportFaultControl control;

  @override
  Future<({VaultItem item, bool isDuplicate})> importStagedFileDetailed({
    required String boxId,
    required StagedImportFile file,
    String? parentFolderId,
    bool deferRefresh = false,
  }) async {
    final idx = control.nextIndex();
    try {
      final hook = control.onBeforeImport;
      if (hook != null) {
        await hook(idx);
      }
      return await super.importStagedFileDetailed(
        boxId: boxId,
        file: file,
        parentFolderId: parentFolderId,
        deferRefresh: deferRefresh,
      );
    } finally {
      if (file.deleteStagingFileAfterImport) {
        final source = File(file.path);
        if (await source.exists()) {
          try {
            await source.delete();
          } catch (_) {}
        }
      }
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WorkController imports & BoxCatalogController.lockBox', () {
    test('keeps encrypted items on Cancel and aborts on lockBox', () async {
      final faultControl = _ImportFaultControl();
      final env = createTestVaultEnv(
        prefix: 'tamalock_batch_cancel_',
        extraOverrides: [
          vaultItemsServiceProvider.overrideWith(
            (ref) => _FaultInjectingVaultItemsService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              control: faultControl,
            ),
          ),
        ],
      );
      final seeded = await seedTestVault(env);
      faultControl.reset();
      final boxId = seeded.primaryBox.id;

      final progressSub = env.container.listen(
        workProgressForBoxProvider(boxId),
        (_, _) {},
      );
      addTearDown(progressSub.close);
      final work = env.container.read(workControllerProvider.notifier);

      final files = List.generate(5, (i) {
        final f = env.writeTempFile('f$i.jpg', [10 + i, 20 + i, 30 + i]);
        return StagedImportFile(
          path: f.path,
          name: 'f$i.jpg',
          kind: VaultItemKind.photo,
          mimeType: 'image/jpeg',
        );
      });

      final firstDone = Completer<void>();
      final secondGate = Completer<void>();
      faultControl.onBeforeImport = (index) async {
        if (index == 1) {
          firstDone.complete();
          await secondGate.future;
        }
      };
      final cancelFuture = work.importFiles(boxId: boxId, files: files);
      await firstDone.future;
      work.cancelForBox(boxId);
      secondGate.complete();
      final cancelResult = await cancelFuture;
      expect(cancelResult.importedItems.length, greaterThanOrEqualTo(1));
      expect(cancelResult.importedItems.length, lessThan(5));
      expect(env.container.read(workProgressForBoxProvider(boxId)), isNull);

      final lockStarted = Completer<void>();
      final lockGate = Completer<void>();
      final lockFiles = List.generate(5, (i) {
        final f = env.writeTempFile('l$i.jpg', [50 + i, 60 + i, 70 + i]);
        return StagedImportFile(
          path: f.path,
          name: 'l$i.jpg',
          kind: VaultItemKind.photo,
          mimeType: 'image/jpeg',
        );
      });
      faultControl.reset();
      faultControl.onBeforeImport = (index) async {
        if (index == 1) {
          lockStarted.complete();
          await lockGate.future;
        }
      };
      final lockFuture = work.importFiles(boxId: boxId, files: lockFiles);
      await lockStarted.future;
      await env.catalog.lockBox(boxId);
      expect(env.container.read(workProgressForBoxProvider(boxId)), isNull);
      lockGate.complete();
      await lockFuture;
      expect(env.container.read(workProgressForBoxProvider(boxId)), isNull);
      expect(
        env.container.read(boxSummaryProvider(boxId))?.isUnlocked,
        isFalse,
      );
    });

    test('mixed batch skips duplicate, deletes duplicate staging file, and excludes duplicate assetId from deletePhotoAssets', () async {
      final tmp = await Directory.systemTemp.createTemp('tamalock_batch_dup_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });
      final faultControl = _ImportFaultControl();
      final env = createTestVaultEnv(
        prefix: 'tamalock_batch_mixed_',
        extraOverrides: [
          vaultItemsServiceProvider.overrideWith(
            (ref) => _FaultInjectingVaultItemsService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              control: faultControl,
            ),
          ),
        ],
      );
      final seeded = await seedTestVault(env);
      faultControl.reset();
      final boxId = seeded.primaryBox.id;

      final progressSub = env.container.listen(
        workProgressForBoxProvider(boxId),
        (_, _) {},
      );
      addTearDown(progressSub.close);
      final work = env.container.read(workControllerProvider.notifier);

      final uniqueBytes = [1, 2, 3, 4, 5, 6];
      final firstFile = File('${tmp.path}/first.jpg')
        ..writeAsBytesSync(uniqueBytes);
      final dupFile = File('${tmp.path}/dup.jpg')
        ..writeAsBytesSync(uniqueBytes);
      final badFile = File('${tmp.path}/bad.jpg')..writeAsBytesSync([9, 9, 9]);

      faultControl.onBeforeImport = (index) async {
        if (index == 2) throw StateError('Simulated read failure');
      };

      final result = await work.importFiles(
        boxId: boxId,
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
      expect(env.bridge.deletedPhotoAssetIds, ['asset-new-1']);
      expect(firstFile.existsSync(), isFalse);
      expect(dupFile.existsSync(), isFalse);
      expect(badFile.existsSync(), isFalse);
    });

    test('cancel and lock-abort remove remaining staged files and empty tamalock_stage dir', () async {
      final faultControl = _ImportFaultControl();
      final env = createTestVaultEnv(
        prefix: 'tamalock_batch_stage_',
        extraOverrides: [
          vaultItemsServiceProvider.overrideWith(
            (ref) => _FaultInjectingVaultItemsService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              control: faultControl,
            ),
          ),
        ],
      );
      final seeded = await seedTestVault(env);
      faultControl.reset();
      final boxId = seeded.primaryBox.id;
      final work = env.container.read(workControllerProvider.notifier);

      // Cancel case
      final cancelDir = await Directory.systemTemp.createTemp(
        'tamalock_stage_cancel_',
      );
      addTearDown(() {
        if (cancelDir.existsSync()) cancelDir.deleteSync(recursive: true);
      });
      final cancelFiles = List.generate(3, (i) {
        final f = File('${cancelDir.path}/c$i.jpg')
          ..writeAsBytesSync([1 + i, 2 + i, 3 + i]);
        return StagedImportFile(
          path: f.path,
          name: 'c$i.jpg',
          kind: VaultItemKind.photo,
          mimeType: 'image/jpeg',
          deleteStagingFileAfterImport: true,
        );
      });
      final cancelEntered = Completer<void>();
      final cancelGate = Completer<void>();
      faultControl.onBeforeImport = (index) async {
        if (index == 0) {
          cancelEntered.complete();
          await cancelGate.future;
        }
      };
      final cancelFuture = work.importFiles(boxId: boxId, files: cancelFiles);
      await cancelEntered.future;
      work.cancelForBox(boxId);
      cancelGate.complete();
      await cancelFuture;
      expect(cancelDir.existsSync(), isFalse);

      // Lock-abort case
      final lockDir = await Directory.systemTemp.createTemp(
        'tamalock_stage_lock_',
      );
      addTearDown(() {
        if (lockDir.existsSync()) lockDir.deleteSync(recursive: true);
      });
      final lockFiles = List.generate(3, (i) {
        final f = File('${lockDir.path}/l$i.jpg')
          ..writeAsBytesSync([4 + i, 5 + i, 6 + i]);
        return StagedImportFile(
          path: f.path,
          name: 'l$i.jpg',
          kind: VaultItemKind.photo,
          mimeType: 'image/jpeg',
          deleteStagingFileAfterImport: true,
        );
      });
      faultControl.reset();
      final lockEntered = Completer<void>();
      final lockGate = Completer<void>();
      faultControl.onBeforeImport = (index) async {
        if (index == 0) {
          lockEntered.complete();
          await lockGate.future;
        }
      };
      final lockFuture = work.importFiles(boxId: boxId, files: lockFiles);
      await lockEntered.future;
      await env.catalog.lockBox(boxId);
      lockGate.complete();
      await lockFuture;
      expect(lockDir.existsSync(), isFalse);
    });
  });
}
