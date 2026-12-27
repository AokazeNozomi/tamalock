import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/crypto/pq_crypto.dart';
import '../../core/storage/atomic_file_io.dart';
import '../../data/repositories/vault_repository.dart';
import '../../data/services/tamalock_platform_bridge.dart';
import '../models/vault_models.dart';

/// Streams items and nested folder trees between two unlocked `.tamalock` v2
/// boxes, re-encrypting every blob, thumbnail, trickplay pack, and subtitle
/// track under the destination box's master key.
///
/// Defaults to non-destructive [copyItems]; [moveItems] deletes source entries
/// only after every item transfers cleanly without cancellation or box lock.
class CrossBoxTransferUseCase {
  CrossBoxTransferUseCase({required this.vaultRepository});

  final VaultRepository vaultRepository;
  final ValueNotifier<ImportBatchProgress?> progress =
      ValueNotifier<ImportBatchProgress?>(null);

  bool _cancelRequested = false;
  String? _sourceBoxId;
  String? _destinationBoxId;
  int _generation = 0;

  bool get isRunning => progress.value != null;

  void cancel() {
    final current = progress.value;
    if (current == null) return;
    _cancelRequested = true;
    progress.value = ImportBatchProgress(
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
    progress.value = null;
  }

  void abortAll() {
    if (_sourceBoxId == null &&
        _destinationBoxId == null &&
        progress.value == null) {
      return;
    }
    _cancelRequested = true;
    _generation++;
    _sourceBoxId = null;
    _destinationBoxId = null;
    progress.value = null;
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
    if (vaultRepository.findBox(sourceBoxId)?.isUnlocked != true ||
        vaultRepository.findBox(destinationBoxId)?.isUnlocked != true) {
      throw StateError('Both boxes must be unlocked to transfer items.');
    }

    final myGen = ++_generation;
    _cancelRequested = false;
    _sourceBoxId = sourceBoxId;
    _destinationBoxId = destinationBoxId;

    void watchLock() {
      if (_generation != myGen) return;
      if (vaultRepository.findBox(sourceBoxId)?.isUnlocked != true ||
          vaultRepository.findBox(destinationBoxId)?.isUnlocked != true) {
        abortAll();
      }
    }

    vaultRepository.addListener(watchLock);
    Directory? stagingDir;

    try {
      final roots = await _collectRootItems(sourceBoxId, itemIds.toSet());
      if (roots.isEmpty || _generation != myGen) return 0;

      final plan = <({VaultItem item, String? destinationParentId})>[];
      final folderTargets = <String, String>{};
      await _flattenTransferPlan(
        sourceBoxId: sourceBoxId,
        items: roots,
        destinationParentId: destinationFolderId,
        outPlan: plan,
      );
      if (_generation != myGen) return 0;

      final total = plan.length;
      progress.value = ImportBatchProgress(
        boxId: destinationBoxId,
        completed: 0,
        total: total,
      );

      stagingDir = await Directory.systemTemp.createTemp('tamalock_transfer_');
      AtomicFileIo.setPrivatePermissions(stagingDir.path, isDirectory: true);

      var transferredCount = 0;
      for (var i = 0; i < plan.length; i++) {
        if (_cancelRequested || _generation != myGen) break;
        final entry = plan[i];
        final sourceItem = entry.item;
        final mappedParent = sourceItem.parentFolderId != null &&
                folderTargets.containsKey(sourceItem.parentFolderId)
            ? folderTargets[sourceItem.parentFolderId]
            : entry.destinationParentId;

        if (sourceItem.isFolder) {
          final created = await vaultRepository.createFolder(
            boxId: destinationBoxId,
            name: sourceItem.name,
            parentFolderId: mappedParent,
          );
          folderTargets[sourceItem.id] = created.id;
        } else {
          final copied = await _copySingleItem(
            sourceBoxId: sourceBoxId,
            destinationBoxId: destinationBoxId,
            sourceItem: sourceItem,
            destinationFolderId: mappedParent,
            stagingDir: stagingDir,
            isActive: () => !_cancelRequested && _generation == myGen,
          );
          if (!copied) break;
        }

        transferredCount++;
        if (_generation == myGen) {
          progress.value = ImportBatchProgress(
            boxId: destinationBoxId,
            completed: i + 1,
            total: total,
            isCancelling: _cancelRequested,
          );
        }
      }

      if (transferredCount > 0 && _generation == myGen) {
        await vaultRepository.refreshBoxes();
      }

      if (deleteSourceAfterCopy &&
          !_cancelRequested &&
          _generation == myGen &&
          transferredCount == total) {
        await vaultRepository.deleteItems(
          boxId: sourceBoxId,
          itemIds: itemIds,
        );
      }
      return transferredCount;
    } finally {
      vaultRepository.removeListener(watchLock);
      if (stagingDir != null && await stagingDir.exists()) {
        try {
          await stagingDir.delete(recursive: true);
        } catch (_) {}
      }
      if (_generation == myGen) {
        _sourceBoxId = null;
        _destinationBoxId = null;
        _cancelRequested = false;
        progress.value = null;
      }
    }
  }

  Future<List<VaultItem>> _collectRootItems(
    String boxId,
    Set<String> targetIds,
  ) async {
    final found = <VaultItem>[];
    final visited = <String>{};

    Future<void> walk(String? parentId) async {
      final children = await vaultRepository.listItems(
        boxId: boxId,
        parentFolderId: parentId,
      );
      for (final item in children) {
        if (targetIds.contains(item.id) && visited.add(item.id)) {
          found.add(item);
        } else if (item.isFolder) {
          await walk(item.id);
        }
      }
    }

    await walk(null);
    return found;
  }

  Future<void> _flattenTransferPlan({
    required String sourceBoxId,
    required List<VaultItem> items,
    required String? destinationParentId,
    required List<({VaultItem item, String? destinationParentId})> outPlan,
  }) async {
    for (final item in items) {
      outPlan.add((item: item, destinationParentId: destinationParentId));
      if (item.isFolder) {
        final children = await vaultRepository.listItems(
          boxId: sourceBoxId,
          parentFolderId: item.id,
        );
        await _flattenTransferPlan(
          sourceBoxId: sourceBoxId,
          items: children,
          destinationParentId: null,
          outPlan: outPlan,
        );
      }
    }
  }

  Future<bool> _copySingleItem({
    required String sourceBoxId,
    required String destinationBoxId,
    required VaultItem sourceItem,
    required String? destinationFolderId,
    required Directory stagingDir,
    required bool Function() isActive,
  }) async {
    if (!isActive()) return false;
    final tempFile = File('${stagingDir.path}/${PqCrypto.generateUuidV4()}.bin');
    Uint8List? thumbnailBytes;
    Uint8List? trickplayBytes;
    try {
      await vaultRepository.decryptItemToFile(
        boxId: sourceBoxId,
        itemId: sourceItem.id,
        destFile: tempFile,
      );
      if (!isActive()) return false;

      if (sourceItem.hasThumbnail) {
        thumbnailBytes = await vaultRepository.loadThumbnail(
          sourceBoxId,
          sourceItem.id,
        );
      }
      if (sourceItem.hasTrickplay) {
        trickplayBytes = await vaultRepository.loadTrickplay(
          sourceBoxId,
          sourceItem.id,
        );
      }
      if (!isActive()) return false;

      final imported = await vaultRepository.importStagedFile(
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

      if (trickplayBytes != null && trickplayBytes.isNotEmpty && isActive()) {
        await vaultRepository.saveTrickplay(
          boxId: destinationBoxId,
          itemId: imported.id,
          trickplayBytes: trickplayBytes,
        );
      }

      final subtitles = vaultRepository.subtitleTracksForItem(
        sourceBoxId,
        sourceItem.id,
      );
      for (final track in subtitles) {
        if (!isActive()) break;
        final subtitleBytes = await vaultRepository.readSubtitleBytes(
          boxId: sourceBoxId,
          subId: track.subId,
        );
        if (subtitleBytes.isEmpty) continue;
        try {
          await vaultRepository.attachSubtitleBytes(
            boxId: destinationBoxId,
            itemId: imported.id,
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
      return true;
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

  void dispose() {
    abortAll();
    progress.dispose();
  }
}
