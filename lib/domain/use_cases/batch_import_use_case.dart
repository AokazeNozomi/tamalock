import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/models/vault_models.dart';
import '../repositories/vault_repository.dart';

/// Orchestrates non-blocking background encryption of picked photos/files with
/// strict cancellation & lock-time zeroization guarantees:
/// - **Cancel**: stops remaining files cleanly while keeping already-encrypted items.
/// - **Tamalock (`abortForBox` / `abortAll`)**: immediately halts in-flight work,
///   clears progress state, and deletes any temporary staged copies.
class BatchImportUseCase {
  BatchImportUseCase({required this.vaultRepository});

  final VaultRepository vaultRepository;
  final ValueNotifier<ImportBatchProgress?> progress =
      ValueNotifier<ImportBatchProgress?>(null);

  bool _cancelRequested = false;
  String? _activeBoxId;
  int _generation = 0;

  bool get isRunning => progress.value != null;

  /// Requests graceful cancellation: already-encrypted items remain saved.
  void cancel() {
    if (progress.value == null) return;
    _cancelRequested = true;
    final current = progress.value!;
    progress.value = ImportBatchProgress(
      boxId: current.boxId,
      completed: current.completed,
      total: current.total,
      isCancelling: true,
    );
  }

  /// Hard abort called by [LockVaultUseCase] when a box is locked mid-import.
  void abortForBox(String boxId) {
    if (_activeBoxId != boxId) return;
    _cancelRequested = true;
    _generation++;
    _activeBoxId = null;
    progress.value = null;
  }

  void abortAll() {
    if (_activeBoxId == null && progress.value == null) return;
    _cancelRequested = true;
    _generation++;
    _activeBoxId = null;
    progress.value = null;
  }

  Future<ImportResult> importFiles({
    required String boxId,
    required List<StagedImportFile> files,
    String? parentFolderId,
    bool deletePhotoOriginals = false,
  }) async {
    if (files.isEmpty) {
      return const ImportResult(
        importedItems: [],
        originalsDeleted: false,
        skippedCount: 0,
      );
    }

    final myGen = ++_generation;
    _cancelRequested = false;
    _activeBoxId = boxId;
    progress.value = ImportBatchProgress(
      boxId: boxId,
      completed: 0,
      total: files.length,
    );

    final imported = <VaultItem>[];
    final verifiedPhotoAssetIds = <String>[];
    var skipped = 0;
    var duplicateCount = 0;

    // Abort immediately if the box locks externally (e.g., via Files/Finder
    // Darwin notification or TTL revocation) without going through LockVaultUseCase.
    void onVaultLockWatch() {
      if (_generation != myGen) return;
      if (vaultRepository.findBox(boxId)?.isUnlocked != true) {
        abortForBox(boxId);
      }
    }

    vaultRepository.addListener(onVaultLockWatch);

    try {
      for (var i = 0; i < files.length; i++) {
        if (_cancelRequested || _generation != myGen) {
          await _cleanupRemainingStaging(files.sublist(i));
          break;
        }
        final staged = files[i];
        try {
          final outcome = await vaultRepository.importStagedFileDetailed(
            boxId: boxId,
            file: staged,
            parentFolderId: parentFolderId,
            deferRefresh: true,
          );
          if (_generation != myGen) {
            await _cleanupRemainingStaging(files.sublist(i + 1));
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
        }
        if (_generation == myGen) {
          progress.value = ImportBatchProgress(
            boxId: boxId,
            completed: i + 1,
            total: files.length,
            isCancelling: _cancelRequested,
          );
        }
      }

      if (imported.isNotEmpty && _generation == myGen) {
        await vaultRepository.refreshBoxes();
      }

      var deletedOriginals = false;
      if (deletePhotoOriginals &&
          verifiedPhotoAssetIds.isNotEmpty &&
          _generation == myGen) {
        deletedOriginals = await vaultRepository.deletePhotoAssets(
          verifiedPhotoAssetIds,
        );
      }

      return ImportResult(
        importedItems: imported,
        originalsDeleted: deletedOriginals,
        skippedCount: skipped,
        duplicateCount: duplicateCount,
      );
    } finally {
      vaultRepository.removeListener(onVaultLockWatch);
      if (_generation == myGen) {
        _activeBoxId = null;
        _cancelRequested = false;
        progress.value = null;
      }
    }
  }

  Future<void> _cleanupRemainingStaging(
    List<StagedImportFile> remaining,
  ) async {
    for (final f in remaining) {
      if (!f.deleteStagingFileAfterImport) continue;
      final file = File(f.path);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }
  }

  void dispose() {
    abortAll();
    progress.dispose();
  }
}
