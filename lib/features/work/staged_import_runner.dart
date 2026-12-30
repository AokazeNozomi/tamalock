import '../../core/crypto/pq_crypto.dart';
import '../../core/models/vault_models.dart';
import '../../platform/import_staging_cleaner.dart';
import '../vault/box_catalog_controller.dart';
import '../vault/vault_items_service.dart';
import 'work_model.dart';
import 'work_runner.dart';

/// Executes staged file imports and incoming share saves with cooperative
/// cancellation and guaranteed staging cleanup on cancel/abort/failure.
final class StagedImportRunner {
  const StagedImportRunner({required this.catalog, required this.itemsService});

  final BoxCatalogController catalog;
  final VaultItemsService itemsService;

  Future<ImportResult> runImportStagedFiles(
    ImportStagedFiles work, {
    required WorkExecutionToken token,
    required void Function(int completed, int total) onProgress,
    required bool Function() isMounted,
  }) async {
    if (work.files.isEmpty) {
      return const ImportResult(
        importedItems: [],
        originalsDeleted: false,
        skippedCount: 0,
      );
    }

    final imported = <VaultItem>[];
    final verifiedPhotoAssetIds = <String>[];
    var skipped = 0;
    var duplicateCount = 0;

    for (var i = 0; i < work.files.length; i++) {
      if (token.isStopped ||
          !isMounted() ||
          !itemsService.isBoxUnlocked(work.boxId)) {
        await ImportStagingCleaner.cleanupRemainingStagedFiles(
          work.files.sublist(i),
        );
        break;
      }
      final staged = work.files[i];
      try {
        final outcome = await itemsService.importStagedFileDetailed(
          boxId: work.boxId,
          file: staged,
          parentFolderId: work.parentFolderId,
          deferRefresh: true,
        );
        if (!isMounted() ||
            token.lockAborted ||
            !itemsService.isBoxUnlocked(work.boxId)) {
          await ImportStagingCleaner.cleanupRemainingStagedFiles(
            work.files.sublist(i + 1),
          );
          break;
        }
        if (outcome.isDuplicate) {
          duplicateCount++;
        } else {
          imported.add(outcome.item);
          if (staged.assetId != null) {
            verifiedPhotoAssetIds.add(staged.assetId!);
          }
        }
      } catch (_) {
        skipped++;
        await ImportStagingCleaner.cleanupRemainingStagedFiles([staged]);
      }
      if (isMounted() &&
          !token.lockAborted &&
          itemsService.isBoxUnlocked(work.boxId)) {
        onProgress(i + 1, work.files.length);
      }
    }

    if (imported.isNotEmpty &&
        isMounted() &&
        !token.lockAborted &&
        itemsService.isBoxUnlocked(work.boxId)) {
      await catalog.refreshBoxes();
    }

    var deletedOriginals = false;
    if (work.deletePhotoOriginals &&
        verifiedPhotoAssetIds.isNotEmpty &&
        isMounted() &&
        !token.lockAborted &&
        itemsService.isBoxUnlocked(work.boxId)) {
      deletedOriginals = await itemsService.deletePhotoAssets(
        verifiedPhotoAssetIds,
      );
    }

    return ImportResult(
      importedItems: imported,
      originalsDeleted: deletedOriginals,
      skippedCount: skipped,
      duplicateCount: duplicateCount,
    );
  }

  Future<ImportResult> runSaveSharedItems(
    SaveSharedItems work, {
    required WorkExecutionToken token,
    required void Function(int completed, int total) onProgress,
    required bool Function() isMounted,
  }) async {
    if (work.files.isEmpty) {
      return const ImportResult(
        importedItems: [],
        originalsDeleted: false,
        skippedCount: 0,
      );
    }

    final imported = <VaultItem>[];
    var duplicateCount = 0;
    var refreshed = false;
    try {
      for (var i = 0; i < work.files.length; i++) {
        if (token.lockAborted || !itemsService.isBoxUnlocked(work.boxId)) {
          await ImportStagingCleaner.cleanupRemainingStagedFiles(
            work.files.sublist(i),
          );
          throw VaultCryptoException(
            'box_locked',
            'Box ${work.boxId} is locked.',
          );
        }
        if (token.cancelRequested || !isMounted()) {
          await ImportStagingCleaner.cleanupRemainingStagedFiles(
            work.files.sublist(i),
          );
          break;
        }
        final staged = work.files[i];
        try {
          final outcome = await itemsService.importStagedFileDetailed(
            boxId: work.boxId,
            file: staged,
            parentFolderId: work.parentFolderId,
            deferRefresh: true,
          );
          if (token.lockAborted || !itemsService.isBoxUnlocked(work.boxId)) {
            await ImportStagingCleaner.cleanupRemainingStagedFiles(
              work.files.sublist(i + 1),
            );
            throw VaultCryptoException(
              'box_locked',
              'Box ${work.boxId} is locked.',
            );
          }
          if (outcome.isDuplicate) {
            duplicateCount++;
          } else {
            imported.add(outcome.item);
          }
          if (isMounted() && !token.lockAborted) {
            onProgress(i + 1, work.files.length);
          }
        } catch (_) {
          await ImportStagingCleaner.cleanupRemainingStagedFiles(
            work.files.sublist(i),
          );
          rethrow;
        }
      }
      if (imported.isNotEmpty &&
          !token.lockAborted &&
          itemsService.isBoxUnlocked(work.boxId)) {
        await catalog.refreshBoxes();
        refreshed = true;
      }
      return ImportResult(
        importedItems: imported,
        originalsDeleted: false,
        skippedCount: 0,
        duplicateCount: duplicateCount,
      );
    } finally {
      if (imported.isNotEmpty &&
          !refreshed &&
          !token.lockAborted &&
          itemsService.isBoxUnlocked(work.boxId)) {
        await catalog.refreshBoxes().catchError((Object _) {});
      }
    }
  }
}
