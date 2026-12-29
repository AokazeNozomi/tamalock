import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/crypto/chunked_cipher_v2.dart';
import '../../core/crypto/pq_crypto.dart';
import '../../core/storage/native_file_handles.dart';
import '../../core/models/vault_models.dart';
import '../repositories/vault_repository.dart';

/// Streams items and nested folder trees between two unlocked `.tamalock` v2
/// boxes, re-encrypting every blob, thumbnail, trickplay pack, and subtitle
/// track under the destination box's master key.
///
/// Defaults to non-destructive [copyItems]; [moveItems] deletes source entries
/// only after every item transfers cleanly without cancellation or box lock.
class CrossBoxTransferUseCase {
  CrossBoxTransferUseCase({required this.vaultRepository});

  static const int maxFolderDepth = 64;

  final VaultRepository vaultRepository;
  final ValueNotifier<ImportBatchProgress?> progress =
      ValueNotifier<ImportBatchProgress?>(null);

  bool _cancelRequested = false;
  String? _sourceBoxId;
  String? _destinationBoxId;
  Directory? _activeStagingDir;
  int _generation = 0;

  bool get isRunning => progress.value != null;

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
    _deleteStagingDirBestEffort();
    progress.value = null;
  }

  void abortAll() {
    if (_sourceBoxId == null &&
        _destinationBoxId == null &&
        _activeStagingDir == null &&
        progress.value == null) {
      return;
    }
    _cancelRequested = true;
    _generation++;
    _sourceBoxId = null;
    _destinationBoxId = null;
    _deleteStagingDirBestEffort();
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
      final collected = await _collectRootItems(sourceBoxId, itemIds.toSet());
      final roots = collected.roots;
      if (_generation != myGen) return 0;
      if (deleteSourceAfterCopy && collected.truncated) {
        throw StateError(
          'Cannot move items across boxes: folder hierarchy is cyclic, exceeds max depth, or contains unresolved items.',
        );
      }
      if (roots.isEmpty) return 0;

      final plan = <({VaultItem item, String? destinationParentId})>[];
      final folderTargets = <String, String>{};
      final planTruncated = await _flattenTransferPlan(
        sourceBoxId: sourceBoxId,
        items: roots,
        destinationParentId: destinationFolderId,
        outPlan: plan,
        visitedFolders: <String>{},
        depth: 0,
      );
      if (_generation != myGen) return 0;
      if (deleteSourceAfterCopy && planTruncated) {
        throw StateError(
          'Cannot move items across boxes: folder hierarchy is cyclic or exceeds max depth.',
        );
      }

      final total = plan.length;
      progress.value = ImportBatchProgress(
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
        if (_cancelRequested || _generation != myGen) break;
        final entry = plan[i];
        final sourceItem = entry.item;
        final mappedParent =
            sourceItem.parentFolderId != null &&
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
          !collected.truncated &&
          !planTruncated &&
          !_cancelRequested &&
          _generation == myGen &&
          transferredCount == total) {
        await vaultRepository.deleteItems(
          boxId: sourceBoxId,
          itemIds: [for (final root in roots) root.id],
        );
      }
      return transferredCount;
    } finally {
      vaultRepository.removeListener(watchLock);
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
        progress.value = null;
      }
    }
  }

  Future<({List<VaultItem> roots, bool truncated})> _collectRootItems(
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
      final children = await vaultRepository.listItems(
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
      final children = await vaultRepository.listItems(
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
        final children = await vaultRepository.listItems(
          boxId: sourceBoxId,
          parentFolderId: item.id,
        );
        if (await _flattenTransferPlan(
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
        await vaultRepository.decryptItemToFile(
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

      final outcome = await vaultRepository.importStagedFileDetailed(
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
          await vaultRepository.saveTrickplay(
            boxId: destinationBoxId,
            itemId: target.id,
            trickplayBytes: trickplayBytes,
          );
        }
      }

      final subtitles = vaultRepository.subtitleTracksForItem(
        sourceBoxId,
        sourceItem.id,
      );
      if (subtitles.isNotEmpty) {
        final existingHashes = <String>{};
        if (outcome.isDuplicate) {
          for (final existing in vaultRepository.subtitleTracksForItem(
            destinationBoxId,
            target.id,
          )) {
            if (!isActive()) return false;
            final existingBytes = await vaultRepository.readSubtitleBytes(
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
          final subtitleBytes = await vaultRepository.readSubtitleBytes(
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
            await vaultRepository.attachSubtitleBytes(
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

  void dispose() {
    abortAll();
    progress.dispose();
  }
}
