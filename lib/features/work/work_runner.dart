import 'dart:typed_data';

import '../../core/crypto/chunked_cipher_v2.dart';
import '../../core/crypto/pq_crypto.dart';
import '../../core/models/vault_models.dart';
import '../../core/storage/tamalock_bundle_store.dart';
import '../../platform/import_staging_cleaner.dart';
import '../vault/box_catalog_controller.dart';
import '../vault/vault_comic_service.dart';
import '../vault/vault_items_service.dart';
import '../vault/vault_media_data_service.dart';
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

  static const int maxFolderDepth = 64;

  final BoxCatalogController catalog;
  final VaultItemsService itemsService;
  final VaultMediaDataService mediaService;
  final VaultComicService comicService;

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
        if (!isMounted() || token.lockAborted) {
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
      if (isMounted() && !token.lockAborted) {
        onProgress(i + 1, work.files.length);
      }
    }

    if (imported.isNotEmpty && isMounted() && !token.lockAborted) {
      await catalog.refreshBoxes();
    }

    var deletedOriginals = false;
    if (work.deletePhotoOriginals &&
        verifiedPhotoAssetIds.isNotEmpty &&
        isMounted() &&
        !token.lockAborted) {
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

  Future<int> runTransferItems(
    TransferItemsBetweenBoxes work, {
    required WorkExecutionToken token,
    required void Function(int completed, int total) onProgress,
    required bool Function() isMounted,
  }) async {
    final sourceBoxId = work.sourceBoxId;
    final destinationBoxId = work.destinationBoxId;
    if (work.itemIds.isEmpty || sourceBoxId == destinationBoxId) return 0;

    if (!itemsService.isBoxUnlocked(sourceBoxId) ||
        !itemsService.isBoxUnlocked(destinationBoxId)) {
      if (token.lockAborted) return 0;
      throw StateError('Both boxes must be unlocked to transfer items.');
    }

    bool isActive() =>
        isMounted() &&
        !token.isStopped &&
        itemsService.isBoxUnlocked(sourceBoxId) &&
        itemsService.isBoxUnlocked(destinationBoxId);

    void assertActive() {
      if (!isActive()) {
        throw const VaultCryptoException(
          'operation_cancelled',
          'Cross-box transfer cancelled or box locked.',
        );
      }
    }

    final collected = await _collectRootItems(
      sourceBoxId,
      work.itemIds.toSet(),
    );
    if (!isMounted() || token.lockAborted) return 0;
    if (work.deleteSourceAfterCopy && collected.truncated) {
      throw StateError(
        'Cannot move items across boxes: folder hierarchy is cyclic, exceeds max depth, or contains unresolved items.',
      );
    }
    final roots = collected.roots;
    if (roots.isEmpty) return 0;

    final plan = <({VaultItem item, String? destinationParentId})>[];
    final folderTargets = <String, String>{};
    final planTruncated = await _flattenTransferPlan(
      sourceBoxId: sourceBoxId,
      items: roots,
      destinationParentId: work.destinationFolderId,
      outPlan: plan,
      visitedFolders: <String>{},
      depth: 0,
    );
    if (!isMounted() || token.lockAborted) return 0;
    if (work.deleteSourceAfterCopy && planTruncated) {
      throw StateError(
        'Cannot move items across boxes: folder hierarchy is cyclic or exceeds max depth.',
      );
    }

    final total = plan.length;
    onProgress(0, total);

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
        final copied = await _copySingleItemStreaming(
          sourceBoxId: sourceBoxId,
          destinationBoxId: destinationBoxId,
          sourceItem: sourceItem,
          destinationFolderId: mappedParent,
          isActive: isActive,
          assertActive: assertActive,
        );
        if (!copied) break;
      }

      transferredCount++;
      if (isMounted() && !token.lockAborted) {
        onProgress(i + 1, total);
      }
    }

    if (transferredCount > 0 && isMounted() && !token.lockAborted) {
      await catalog.refreshBoxes();
    }

    if (work.deleteSourceAfterCopy &&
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

  Future<bool> _copySingleItemStreaming({
    required String sourceBoxId,
    required String destinationBoxId,
    required VaultItem sourceItem,
    required String? destinationFolderId,
    required bool Function() isActive,
    required void Function() assertActive,
  }) async {
    if (!isActive()) return false;
    VaultItemRangeReader? sourceReader;
    Uint8List? thumbnailBytes;
    Uint8List? trickplayBytes;
    try {
      try {
        final ({VaultItem item, bool isDuplicate}) outcome;
        try {
          sourceReader = await mediaService.openItemRangeReader(
            boxId: sourceBoxId,
            itemId: sourceItem.id,
          );
          if (!isActive()) return false;

          if (sourceReader.plaintextSize == 0) {
            assertActive();
            final emptyAuth = await sourceReader.readRange(
              offset: 0,
              length: 0,
            );
            PqCrypto.zeroize(emptyAuth);
            assertActive();
          }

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

          final reader = sourceReader;
          outcome = await itemsService.importItemFromReaderDetailed(
            boxId: destinationBoxId,
            plaintextSize: reader.plaintextSize,
            readRange: (offset, length) =>
                reader.readRange(offset: offset, length: length),
            name: sourceItem.name,
            kind: sourceItem.kind,
            mimeType: sourceItem.mimeType,
            parentFolderId: destinationFolderId,
            width: sourceItem.width,
            height: sourceItem.height,
            durationSeconds: sourceItem.durationSeconds,
            thumbnailBytes: thumbnailBytes,
            exif: sourceItem.exif,
            knownContentSha256: sourceItem.contentSha256,
            deferRefresh: true,
            assertActive: assertActive,
          );
        } finally {
          try {
            await sourceReader?.close();
          } catch (_) {}
          sourceReader = null;
        }

        if (!isActive()) return false;
        final target = outcome.item;

      // 1. Trickplay sprite pack (.tpt)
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

      // 2. Encrypted subtitle tracks (.tms), deduplicated by SHA-256 while
      // recording sourceSubId -> destinationSubId for playback progress remap.
      final subtitleIdMap = <String, String>{};
      final subtitles = mediaService.subtitleTracksForItem(
        sourceBoxId,
        sourceItem.id,
      );
      if (subtitles.isNotEmpty) {
        final existingIdByHash = <String, String>{};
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
                final hash = await ChunkedCipherV2.computeBytesSha256(
                  existingBytes,
                );
                existingIdByHash.putIfAbsent(hash, () => existing.subId);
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
              final existingSubId = existingIdByHash[hash];
              if (existingSubId != null) {
                subtitleIdMap[track.subId] = existingSubId;
                continue;
              }
              if (!isActive()) return false;
              final attached = await mediaService.attachSubtitleBytes(
                boxId: destinationBoxId,
                itemId: target.id,
                subtitleBytes: subtitleBytes,
                label: track.label,
                languageCode: track.languageCode,
                format: track.format,
                source: track.source,
              );
              if (attached != null) {
                existingIdByHash[hash] = attached.subId;
                subtitleIdMap[track.subId] = attached.subId;
              }
            } else {
              if (!isActive()) return false;
              final attached = await mediaService.attachSubtitleBytes(
                boxId: destinationBoxId,
                itemId: target.id,
                subtitleBytes: subtitleBytes,
                label: track.label,
                languageCode: track.languageCode,
                format: track.format,
                source: track.source,
              );
              if (attached != null) {
                subtitleIdMap[track.subId] = attached.subId;
              }
            }
          } finally {
            PqCrypto.zeroize(subtitleBytes);
          }
        }
      }

      // 3. Media playback progress (with remapped subtitle IDs).
      final mediaProgress = mediaService.mediaProgressForItem(
        sourceBoxId,
        sourceItem.id,
      );
      if (mediaProgress != null) {
        if (!isActive()) return false;
        final destProgress = outcome.isDuplicate
            ? mediaService.mediaProgressForItem(destinationBoxId, target.id)
            : null;
        if (!outcome.isDuplicate || destProgress == null) {
          final remappedPrimary = mediaProgress.primarySubtitleId == null
              ? null
              : subtitleIdMap[mediaProgress.primarySubtitleId];
          final remappedSecondary = mediaProgress.secondarySubtitleId == null
              ? null
              : subtitleIdMap[mediaProgress.secondarySubtitleId];
          await mediaService.updateMediaProgress(
            boxId: destinationBoxId,
            itemId: target.id,
            positionMilliseconds: mediaProgress.positionMilliseconds,
            durationMilliseconds: mediaProgress.durationMilliseconds,
            playbackRate: mediaProgress.playbackRate,
            audioTrackId: mediaProgress.audioTrackId,
            primarySubtitleId: remappedPrimary,
            secondarySubtitleId: remappedSecondary,
            lastOpenedAtMilliseconds: mediaProgress.lastOpenedAtMilliseconds,
          );
        }
      }

      // 4. Audio/video clip bookmarks (deduped on duplicate destination item).
      final clips = mediaService.clipBookmarksForItem(
        sourceBoxId,
        sourceItem.id,
      );
      if (clips.isNotEmpty) {
        final existingClipKeys = outcome.isDuplicate
            ? {
                for (final c in mediaService.clipBookmarksForItem(
                  destinationBoxId,
                  target.id,
                ))
                  (c.startMs, c.endMs, c.label, c.isLooping),
              }
            : <(int, int?, String, bool)>{};
        for (final clip in clips) {
          if (!isActive()) return false;
          final key = (clip.startMs, clip.endMs, clip.label, clip.isLooping);
          if (!existingClipKeys.add(key)) continue;
          await mediaService.upsertClipBookmark(
            boxId: destinationBoxId,
            itemId: target.id,
            startMs: clip.startMs,
            endMs: clip.endMs,
            label: clip.label,
            isLooping: clip.isLooping,
          );
        }
      }

      // 5. Comic reading progress.
      final comicProgress = sourceItem.comicProgress;
      if (comicProgress != null) {
        if (!isActive()) return false;
        if (!outcome.isDuplicate || target.comicProgress == null) {
          await comicService.updateComicProgress(
            boxId: destinationBoxId,
            itemId: target.id,
            pageIndex: comicProgress.pageIndex,
            totalPages: comicProgress.totalPages,
            readingDirection: comicProgress.readingDirection,
            layoutMode: comicProgress.layoutMode,
            offsetFirstPage: comicProgress.offsetFirstPage,
          );
        }
      }

      // 6. Comic page bookmarks (deduped on duplicate destination item).
      final pageBookmarks = comicService.pageBookmarksForItem(
        sourceBoxId,
        sourceItem.id,
      );
      if (pageBookmarks.isNotEmpty) {
        final existingPageKeys = outcome.isDuplicate
            ? {
                for (final b in comicService.pageBookmarksForItem(
                  destinationBoxId,
                  target.id,
                ))
                  (b.pageIndex, b.chapterLabel ?? '', b.note ?? ''),
              }
            : <(int, String, String)>{};
        for (final bookmark in pageBookmarks) {
          if (!isActive()) return false;
          final key = (
            bookmark.pageIndex,
            bookmark.chapterLabel ?? '',
            bookmark.note ?? '',
          );
          if (!existingPageKeys.add(key)) continue;
          await comicService.upsertPageBookmark(
            boxId: destinationBoxId,
            itemId: target.id,
            pageIndex: bookmark.pageIndex,
            chapterLabel: bookmark.chapterLabel,
            note: bookmark.note,
          );
        }
      }

      // 7. Comic wide-spread overrides.
      final wideSpreads = comicService.wideSpreadPagesForItem(
        sourceBoxId,
        sourceItem.id,
      );
      if (wideSpreads.isNotEmpty) {
        final existingWide = outcome.isDuplicate
            ? comicService.wideSpreadPagesForItem(destinationBoxId, target.id)
            : const <int>{};
        for (final pageIndex in wideSpreads) {
          if (!isActive()) return false;
          if (existingWide.contains(pageIndex)) continue;
          await comicService.setWideSpreadOverride(
            boxId: destinationBoxId,
            itemId: target.id,
            pageIndex: pageIndex,
            isWideSpread: true,
          );
        }
      }

      return isActive();
      } catch (_) {
        if (!isActive()) return false;
        rethrow;
      }
    } finally {
      if (thumbnailBytes != null) PqCrypto.zeroize(thumbnailBytes);
      if (trickplayBytes != null) PqCrypto.zeroize(trickplayBytes);
      try {
        await sourceReader?.close();
      } catch (_) {}
    }
  }
}
