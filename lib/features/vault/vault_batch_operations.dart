import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/crypto/chunked_cipher_v2.dart';
import '../../core/crypto/pq_crypto.dart';
import '../../core/models/vault_models.dart';
import '../../core/storage/native_file_handles.dart';
import 'box_catalog_controller.dart';
import 'vault_items_service.dart';
import 'vault_media_data_service.dart';

part 'vault_batch_operations.g.dart';

/// Temporary Pass 2C–2D Riverpod controller for non-blocking batch imports
/// (replaced by the declarative RAM-only `lib/features/work/` layer in Pass 2E).
@Riverpod(keepAlive: true)
class BatchImportController extends _$BatchImportController {
  bool _cancelRequested = false;
  String? _activeBoxId;
  int _generation = 0;

  @override
  ImportBatchProgress? build() {
    final catalog = ref.watch(boxCatalogControllerProvider.notifier);
    final sub = catalog.onBoxLocking.listen((lockedBoxId) {
      if (lockedBoxId == null) {
        abortAll();
      } else {
        abortForBox(lockedBoxId);
      }
    });
    ref.onDispose(() {
      abortAll();
      unawaited(sub.cancel());
    });
    return null;
  }

  bool get isRunning => state != null;

  void cancel() {
    final current = state;
    if (current == null) return;
    _cancelRequested = true;
    state = ImportBatchProgress(
      boxId: current.boxId,
      completed: current.completed,
      total: current.total,
      isCancelling: true,
    );
  }

  void abortForBox(String boxId) {
    if (_activeBoxId != boxId) return;
    _cancelRequested = true;
    _generation++;
    _activeBoxId = null;
    if (ref.mounted) {
      state = null;
    }
  }

  void abortAll() {
    if (_activeBoxId == null && (!ref.mounted || state == null)) return;
    _cancelRequested = true;
    _generation++;
    _activeBoxId = null;
    if (ref.mounted) {
      state = null;
    }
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

    final catalog = ref.read(boxCatalogControllerProvider.notifier);
    final itemsService = ref.read(vaultItemsServiceProvider);
    final myGen = ++_generation;
    _cancelRequested = false;
    _activeBoxId = boxId;
    state = ImportBatchProgress(
      boxId: boxId,
      completed: 0,
      total: files.length,
    );

    final imported = <VaultItem>[];
    final verifiedPhotoAssetIds = <String>[];
    var skipped = 0;
    var duplicateCount = 0;

    try {
      for (var i = 0; i < files.length; i++) {
        if (_cancelRequested ||
            _generation != myGen ||
            !itemsService.isBoxUnlocked(boxId)) {
          await _cleanupRemainingStaging(files.sublist(i));
          break;
        }
        final staged = files[i];
        try {
          final outcome = await itemsService.importStagedFileDetailed(
            boxId: boxId,
            file: staged,
            parentFolderId: parentFolderId,
            deferRefresh: true,
          );
          if (!ref.mounted || _generation != myGen) {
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
        if (ref.mounted && _generation == myGen) {
          state = ImportBatchProgress(
            boxId: boxId,
            completed: i + 1,
            total: files.length,
            isCancelling: _cancelRequested,
          );
        }
      }

      if (imported.isNotEmpty && ref.mounted && _generation == myGen) {
        await catalog.refreshBoxes();
      }

      var deletedOriginals = false;
      if (deletePhotoOriginals &&
          verifiedPhotoAssetIds.isNotEmpty &&
          ref.mounted &&
          _generation == myGen) {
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
    } finally {
      if (_generation == myGen) {
        _activeBoxId = null;
        _cancelRequested = false;
        if (ref.mounted) {
          state = null;
        }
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
}

/// Temporary Pass 2C–2D Riverpod controller for cross-box re-encryption
/// transfers (replaced by RAM-only `lib/features/work/` in Pass 2E).
@Riverpod(keepAlive: true)
class CrossBoxTransferController extends _$CrossBoxTransferController {
  static const int maxFolderDepth = 64;

  bool _cancelRequested = false;
  String? _sourceBoxId;
  String? _destinationBoxId;
  Directory? _activeStagingDir;
  int _generation = 0;

  @override
  ImportBatchProgress? build() {
    final catalog = ref.watch(boxCatalogControllerProvider.notifier);
    final sub = catalog.onBoxLocking.listen((lockedBoxId) {
      if (lockedBoxId == null) {
        abortAll();
      } else {
        abortForBox(lockedBoxId);
      }
    });
    ref.onDispose(() {
      abortAll();
      unawaited(sub.cancel());
    });
    return null;
  }

  bool get isRunning => state != null;

  void _deleteStagingDirBestEffort() {
    final dir = _activeStagingDir;
    _activeStagingDir = null;
    if (dir == null) return;
    try {
      if (FileSystemEntity.isLinkSync(dir.path)) {
        Link(dir.path).deleteSync();
      } else if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    } catch (_) {}
  }

  void cancel() {
    final current = state;
    if (current == null) return;
    _cancelRequested = true;
    state = ImportBatchProgress(
      boxId: current.boxId,
      completed: current.completed,
      total: current.total,
      isCancelling: true,
    );
  }

  void abortForBox(String boxId) {
    if (_sourceBoxId != boxId && _destinationBoxId != boxId) return;
    _cancelRequested = true;
    _generation++;
    _sourceBoxId = null;
    _destinationBoxId = null;
    _deleteStagingDirBestEffort();
    if (ref.mounted) {
      state = null;
    }
  }

  void abortAll() {
    if (_sourceBoxId == null &&
        _destinationBoxId == null &&
        _activeStagingDir == null &&
        (!ref.mounted || state == null)) {
      return;
    }
    _cancelRequested = true;
    _generation++;
    _sourceBoxId = null;
    _destinationBoxId = null;
    _deleteStagingDirBestEffort();
    if (ref.mounted) {
      state = null;
    }
  }

  Future<int> copyItems({
    required String sourceBoxId,
    required String destinationBoxId,
    required List<String> itemIds,
    String? destinationFolderId,
  }) => _transfer(
    sourceBoxId: sourceBoxId,
    destinationBoxId: destinationBoxId,
    itemIds: itemIds,
    destinationFolderId: destinationFolderId,
    deleteSourceAfterCopy: false,
  );

  Future<int> moveItems({
    required String sourceBoxId,
    required String destinationBoxId,
    required List<String> itemIds,
    String? destinationFolderId,
  }) => _transfer(
    sourceBoxId: sourceBoxId,
    destinationBoxId: destinationBoxId,
    itemIds: itemIds,
    destinationFolderId: destinationFolderId,
    deleteSourceAfterCopy: true,
  );

  Future<int> _transfer({
    required String sourceBoxId,
    required String destinationBoxId,
    required List<String> itemIds,
    required String? destinationFolderId,
    required bool deleteSourceAfterCopy,
  }) async {
    if (itemIds.isEmpty || sourceBoxId == destinationBoxId) return 0;
    final catalog = ref.read(boxCatalogControllerProvider.notifier);
    final itemsService = ref.read(vaultItemsServiceProvider);
    final mediaService = ref.read(vaultMediaDataServiceProvider);
    if (!itemsService.isBoxUnlocked(sourceBoxId) ||
        !itemsService.isBoxUnlocked(destinationBoxId)) {
      throw StateError('Both boxes must be unlocked to transfer items.');
    }

    final myGen = ++_generation;
    _cancelRequested = false;
    _sourceBoxId = sourceBoxId;
    _destinationBoxId = destinationBoxId;
    Directory? stagingDir;

    bool isActive() =>
        ref.mounted &&
        !_cancelRequested &&
        _generation == myGen &&
        itemsService.isBoxUnlocked(sourceBoxId) &&
        itemsService.isBoxUnlocked(destinationBoxId);

    try {
      final collected = await _collectRootItems(
        itemsService,
        sourceBoxId,
        itemIds.toSet(),
      );
      final roots = collected.roots;
      if (!ref.mounted || _generation != myGen) return 0;
      if (deleteSourceAfterCopy && collected.truncated) {
        throw StateError(
          'Cannot move items across boxes: folder hierarchy is cyclic, exceeds max depth, or contains unresolved items.',
        );
      }
      if (roots.isEmpty) return 0;

      final plan = <({VaultItem item, String? destinationParentId})>[];
      final folderTargets = <String, String>{};
      final planTruncated = await _flattenTransferPlan(
        itemsService: itemsService,
        sourceBoxId: sourceBoxId,
        items: roots,
        destinationParentId: destinationFolderId,
        outPlan: plan,
        visitedFolders: <String>{},
        depth: 0,
      );
      if (!ref.mounted || _generation != myGen) return 0;
      if (deleteSourceAfterCopy && planTruncated) {
        throw StateError(
          'Cannot move items across boxes: folder hierarchy is cyclic or exceeds max depth.',
        );
      }

      final total = plan.length;
      state = ImportBatchProgress(
        boxId: destinationBoxId,
        completed: 0,
        total: total,
      );

      stagingDir = await Directory.systemTemp.createTemp('tamalock_transfer_');
      _activeStagingDir = stagingDir;
      NativeFileHandles.setPrivatePermissions(
        stagingDir.path,
        isDirectory: true,
      );

      var transferredCount = 0;
      for (var i = 0; i < plan.length; i++) {
        if (!isActive()) break;
        final entry = plan[i];
        final sourceItem = entry.item;
        final mappedParent =
            sourceItem.parentFolderId != null &&
                folderTargets.containsKey(sourceItem.parentFolderId)
            ? folderTargets[sourceItem.parentFolderId]
            : entry.destinationParentId;

        if (sourceItem.isFolder) {
          final created = await itemsService.createFolder(
            boxId: destinationBoxId,
            name: sourceItem.name,
            parentFolderId: mappedParent,
          );
          folderTargets[sourceItem.id] = created.id;
        } else {
          final copied = await _copySingleItem(
            itemsService: itemsService,
            mediaService: mediaService,
            sourceBoxId: sourceBoxId,
            destinationBoxId: destinationBoxId,
            sourceItem: sourceItem,
            destinationFolderId: mappedParent,
            stagingDir: stagingDir,
            isActive: isActive,
          );
          if (!copied) break;
        }

        transferredCount++;
        if (ref.mounted && _generation == myGen) {
          state = ImportBatchProgress(
            boxId: destinationBoxId,
            completed: i + 1,
            total: total,
            isCancelling: _cancelRequested,
          );
        }
      }

      if (transferredCount > 0 && ref.mounted && _generation == myGen) {
        await catalog.refreshBoxes();
      }

      if (deleteSourceAfterCopy &&
          !collected.truncated &&
          !planTruncated &&
          isActive() &&
          transferredCount == total) {
        await itemsService.deleteItems(
          boxId: sourceBoxId,
          itemIds: [for (final root in roots) root.id],
        );
      }
      return transferredCount;
    } finally {
      if (stagingDir != null) {
        if (identical(_activeStagingDir, stagingDir)) {
          _activeStagingDir = null;
        }
        try {
          if (FileSystemEntity.isLinkSync(stagingDir.path)) {
            Link(stagingDir.path).deleteSync();
          } else if (await stagingDir.exists()) {
            await stagingDir.delete(recursive: true);
          }
        } catch (_) {}
      }
      if (_generation == myGen) {
        _sourceBoxId = null;
        _destinationBoxId = null;
        _cancelRequested = false;
        if (ref.mounted) {
          state = null;
        }
      }
    }
  }

  Future<({List<VaultItem> roots, bool truncated})> _collectRootItems(
    VaultItemsService itemsService,
    String boxId,
    Set<String> targetIds,
  ) async {
    final found = <VaultItem>[];
    final coveredIds = <String>{};
    final visitedFolders = <String>{};
    var truncated = false;

    Future<void> markDescendantsCovered(String folderId, int depth) async {
      if (depth >= maxFolderDepth) {
        truncated = true;
        return;
      }
      final children = await itemsService.listItems(
        boxId: boxId,
        parentFolderId: folderId,
      );
      for (final child in children) {
        if (targetIds.contains(child.id)) {
          coveredIds.add(child.id);
        }
        if (child.isFolder) {
          if (visitedFolders.add(child.id)) {
            await markDescendantsCovered(child.id, depth + 1);
          } else {
            truncated = true;
          }
        }
      }
    }

    Future<void> walk(String? parentId, int depth) async {
      if (depth >= maxFolderDepth) {
        truncated = true;
        return;
      }
      final children = await itemsService.listItems(
        boxId: boxId,
        parentFolderId: parentId,
      );
      for (final item in children) {
        if (targetIds.contains(item.id) && coveredIds.add(item.id)) {
          found.add(item);
          if (item.isFolder) {
            if (visitedFolders.add(item.id)) {
              await markDescendantsCovered(item.id, depth + 1);
            } else {
              truncated = true;
            }
          }
        } else if (item.isFolder) {
          if (visitedFolders.add(item.id)) {
            await walk(item.id, depth + 1);
          } else {
            truncated = true;
          }
        }
      }
    }

    await walk(null, 0);
    if (coveredIds.length != targetIds.length) {
      truncated = true;
    }
    return (roots: found, truncated: truncated);
  }

  Future<bool> _flattenTransferPlan({
    required VaultItemsService itemsService,
    required String sourceBoxId,
    required List<VaultItem> items,
    required String? destinationParentId,
    required List<({VaultItem item, String? destinationParentId})> outPlan,
    required Set<String> visitedFolders,
    required int depth,
  }) async {
    if (depth >= maxFolderDepth) return true;
    var truncated = false;
    for (final item in items) {
      if (item.isFolder) {
        if (!visitedFolders.add(item.id)) {
          truncated = true;
          continue;
        }
        outPlan.add((item: item, destinationParentId: destinationParentId));
        final children = await itemsService.listItems(
          boxId: sourceBoxId,
          parentFolderId: item.id,
        );
        if (await _flattenTransferPlan(
          itemsService: itemsService,
          sourceBoxId: sourceBoxId,
          items: children,
          destinationParentId: null,
          outPlan: outPlan,
          visitedFolders: visitedFolders,
          depth: depth + 1,
        )) {
          truncated = true;
        }
      } else {
        outPlan.add((item: item, destinationParentId: destinationParentId));
      }
    }
    return truncated;
  }

  Future<bool> _copySingleItem({
    required VaultItemsService itemsService,
    required VaultMediaDataService mediaService,
    required String sourceBoxId,
    required String destinationBoxId,
    required VaultItem sourceItem,
    required String? destinationFolderId,
    required Directory stagingDir,
    required bool Function() isActive,
  }) async {
    if (!isActive()) return false;
    final tempFile = File(
      '${stagingDir.path}/${PqCrypto.generateUuidV4()}.bin',
    );
    Uint8List? thumbnailBytes;
    Uint8List? trickplayBytes;
    try {
      try {
        await mediaService.decryptItemToFile(
          boxId: sourceBoxId,
          itemId: sourceItem.id,
          destFile: tempFile,
          isCancelled: () => !isActive(),
        );
      } catch (_) {
        if (!isActive()) return false;
        rethrow;
      }
      if (!isActive()) return false;

      if (sourceItem.hasThumbnail) {
        thumbnailBytes = await mediaService.loadThumbnail(
          sourceBoxId,
          sourceItem.id,
        );
      }
      if (sourceItem.hasTrickplay) {
        trickplayBytes = await mediaService.loadTrickplay(
          sourceBoxId,
          sourceItem.id,
        );
      }
      if (!isActive()) return false;

      final outcome = await itemsService.importStagedFileDetailed(
        boxId: destinationBoxId,
        file: StagedImportFile(
          path: tempFile.path,
          name: sourceItem.name,
          kind: sourceItem.kind,
          mimeType: sourceItem.mimeType,
          width: sourceItem.width,
          height: sourceItem.height,
          durationSeconds: sourceItem.durationSeconds,
          thumbnailBytes: thumbnailBytes,
          deleteStagingFileAfterImport: true,
        ),
        parentFolderId: destinationFolderId,
        deferRefresh: true,
      );

      final target = outcome.item;

      if (trickplayBytes != null && trickplayBytes.isNotEmpty) {
        if (!isActive()) return false;
        if (!outcome.isDuplicate || !target.hasTrickplay) {
          await mediaService.saveTrickplay(
            boxId: destinationBoxId,
            itemId: target.id,
            trickplayBytes: trickplayBytes,
          );
        }
      }

      final subtitles = mediaService.subtitleTracksForItem(
        sourceBoxId,
        sourceItem.id,
      );
      if (subtitles.isNotEmpty) {
        final existingHashes = <String>{};
        if (outcome.isDuplicate) {
          for (final existing in mediaService.subtitleTracksForItem(
            destinationBoxId,
            target.id,
          )) {
            if (!isActive()) return false;
            final existingBytes = await mediaService.readSubtitleBytes(
              boxId: destinationBoxId,
              subId: existing.subId,
            );
            try {
              if (existingBytes.isNotEmpty) {
                existingHashes.add(
                  await ChunkedCipherV2.computeBytesSha256(existingBytes),
                );
              }
            } finally {
              PqCrypto.zeroize(existingBytes);
            }
          }
        }
        for (final track in subtitles) {
          if (!isActive()) return false;
          final subtitleBytes = await mediaService.readSubtitleBytes(
            boxId: sourceBoxId,
            subId: track.subId,
          );
          try {
            if (subtitleBytes.isEmpty) continue;
            if (outcome.isDuplicate) {
              final hash = await ChunkedCipherV2.computeBytesSha256(
                subtitleBytes,
              );
              if (!existingHashes.add(hash)) continue;
            }
            if (!isActive()) return false;
            await mediaService.attachSubtitleBytes(
              boxId: destinationBoxId,
              itemId: target.id,
              subtitleBytes: subtitleBytes,
              label: track.label,
              languageCode: track.languageCode,
              format: track.format,
              source: track.source,
            );
          } finally {
            PqCrypto.zeroize(subtitleBytes);
          }
        }
      }
      return isActive();
    } finally {
      if (thumbnailBytes != null) PqCrypto.zeroize(thumbnailBytes);
      if (trickplayBytes != null) PqCrypto.zeroize(trickplayBytes);
      if (await tempFile.exists()) {
        try {
          await tempFile.delete();
        } catch (_) {}
      }
    }
  }
}
