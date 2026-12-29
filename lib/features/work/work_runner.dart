import '../../core/models/vault_models.dart';
import '../vault/box_catalog_controller.dart';
import '../vault/vault_comic_service.dart';
import '../vault/vault_items_service.dart';
import '../vault/vault_media_data_service.dart';
import 'cross_box_transfer_runner.dart';
import 'staged_import_runner.dart';
import 'work_model.dart';

/// Mutable cooperative cancellation token shared between `WorkController` and
/// [VaultWorkExecutor].
final class WorkExecutionToken {
  bool cancelRequested = false;
  bool lockAborted = false;

  bool get isStopped => cancelRequested || lockAborted;
}

/// Executes RAM-only [VaultWork] operations with zero plaintext temp files for
/// cross-box transfers and guaranteed staging cleanup on cancel/abort/failure.
final class VaultWorkExecutor {
  const VaultWorkExecutor({
    required this.catalog,
    required this.itemsService,
    required this.mediaService,
    required this.comicService,
  });

  static const int maxFolderDepth = CrossBoxTransferRunner.maxFolderDepth;

  final BoxCatalogController catalog;
  final VaultItemsService itemsService;
  final VaultMediaDataService mediaService;
  final VaultComicService comicService;

  Future<ImportResult> runImportStagedFiles(
    ImportStagedFiles work, {
    required WorkExecutionToken token,
    required void Function(int completed, int total) onProgress,
    required bool Function() isMounted,
  }) => StagedImportRunner(catalog: catalog, itemsService: itemsService)
      .runImportStagedFiles(
        work,
        token: token,
        onProgress: onProgress,
        isMounted: isMounted,
      );

  Future<ImportResult> runSaveSharedItems(
    SaveSharedItems work, {
    required WorkExecutionToken token,
    required void Function(int completed, int total) onProgress,
    required bool Function() isMounted,
  }) => StagedImportRunner(catalog: catalog, itemsService: itemsService)
      .runSaveSharedItems(
        work,
        token: token,
        onProgress: onProgress,
        isMounted: isMounted,
      );

  Future<int> runTransferItems(
    TransferItemsBetweenBoxes work, {
    required WorkExecutionToken token,
    required void Function(int completed, int total) onProgress,
    required bool Function() isMounted,
  }) =>
      CrossBoxTransferRunner(
        catalog: catalog,
        itemsService: itemsService,
        mediaService: mediaService,
        comicService: comicService,
      ).runTransferItems(
        work,
        token: token,
        onProgress: onProgress,
        isMounted: isMounted,
      );
}
