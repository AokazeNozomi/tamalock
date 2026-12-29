import '../../app/i18n/strings.g.dart';
import '../../core/crypto/vault_manifest.dart';
import '../../core/models/vault_models.dart';
import '../../core/storage/tamalock_bundle_store.dart';
import '../../core/vault/vault_index.dart';

/// Pure projection helpers mapping `.tamalock` v2 storage records and in-memory
/// CRDT indexes into immutable [VaultItem], [BoxSummary], folder trees, search
/// hits, collections, bookmarks, and playback progress DTOs.
abstract final class VaultRecordMapper {
  static const int maxFolderTreeDepth = 64;

  static BoxSummary summaryFromManifest(
    VaultManifestV2 manifest, {
    required UnlockedBoxSession? session,
    required StorageMode fallbackMode,
    required Map<String, String> cachedBoxLabels,
  }) {
    final policy = manifest.hasPasswordSlot && manifest.hasBiometricPqSlot
        ? UnlockPolicy.biometricOrPassword
        : manifest.hasBiometricPqSlot
        ? UnlockPolicy.biometricOnly
        : UnlockPolicy.passwordOnly;
    final storage = session != null
        ? StorageMode.fromWire(session.header.storageLocation)
        : fallbackMode;
    return BoxSummary(
      id: manifest.boxId,
      name:
          session?.header.name ??
          cachedBoxLabels[manifest.boxId.toLowerCase()] ??
          t.app.common.lockedBox,
      unlockPolicy: policy,
      storageMode: storage,
      isUnlocked: session != null,
      itemCount: session == null
          ? null
          : session.index.allItems
                    .where((i) => i.attachedToItemId == null)
                    .length +
                session.index.allFolders.length,
      createdAt:
          session?.header.createdAt ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      updatedAt:
          session?.header.updatedAt ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  static VaultItem folderToVaultItem(VaultFolderRecord folder) => VaultItem(
    id: folder.id,
    parentFolderId: folder.parentFolderId,
    kind: VaultItemKind.folder,
    name: folder.name,
    mimeType: 'inode/directory',
    sizeBytes: 0,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      folder.createdAtMs,
      isUtc: true,
    ),
    hasThumbnail: false,
  );

  static VaultItem itemFromRecord(
    VaultItemRecord rec,
    VaultIndexInMemory index,
  ) {
    final prog = index.readingProgress(rec.id);
    final mediaProg = index.mediaProgress(rec.id);
    return VaultItem(
      id: rec.id,
      parentFolderId: rec.parentFolderId,
      kind: VaultItemKind.fromWire(rec.kind),
      name: rec.name,
      mimeType: rec.mimeType,
      sizeBytes: rec.sizeBytes,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        rec.createdAtMs,
        isUtc: true,
      ),
      width: rec.width,
      height: rec.height,
      durationSeconds: rec.durationSeconds,
      hasThumbnail: rec.hasThumbnail,
      hasTrickplay: rec.hasTrickplay,
      contentSha256: rec.contentSha256,
      exif: rec.exif,
      comicProgress: prog == null
          ? null
          : ComicReadingProgress(
              pageIndex: prog.pageIndex,
              totalPages: prog.totalPages,
              readingDirection: prog.readingDirection,
              layoutMode: prog.layoutMode,
              offsetFirstPage: prog.offsetFirstPage,
            ),
      mediaProgress: mediaProg == null
          ? null
          : MediaPlaybackProgress(
              positionMilliseconds: mediaProg.positionMilliseconds,
              durationMilliseconds: mediaProg.durationMilliseconds,
              playbackRate: mediaProg.playbackRate,
              audioTrackId: mediaProg.audioTrackId,
              primarySubtitleId: mediaProg.primarySubtitleId,
              secondarySubtitleId: mediaProg.secondarySubtitleId,
              lastOpenedAtMilliseconds: mediaProg.lastOpenedAtMilliseconds,
            ),
      lastOpenedAtMilliseconds: index.lastOpenedAtMilliseconds(rec.id),
    );
  }

  static List<VaultFolderNode> buildFolderTree(
    VaultIndexInMemory index, {
    BrowserSortMode sortMode = BrowserSortMode.newest,
  }) {
    final allFolders = index.allFolders;
    final allItems = index.allItems;

    final itemsByFolder = <String?, List<VaultItem>>{};
    for (final item in allItems) {
      if (item.attachedToItemId != null) continue;
      itemsByFolder
          .putIfAbsent(item.parentFolderId, () => <VaultItem>[])
          .add(itemFromRecord(item, index));
    }

    final childrenByParent = <String?, List<VaultItem>>{};
    for (final f in allFolders) {
      childrenByParent
          .putIfAbsent(f.parentFolderId, () => <VaultItem>[])
          .add(folderToVaultItem(f));
    }

    final activePath = <String>{};

    List<VaultFolderNode> buildChildren(String? parentId, int depth) {
      if (depth >= maxFolderTreeDepth) return const [];
      final rawChildren = childrenByParent[parentId];
      if (rawChildren == null || rawChildren.isEmpty) return const [];
      final parentOrder = sortMode == BrowserSortMode.manual
          ? index.manualOrderForFolder(parentId)
          : const <String>[];
      final sortedChildren = sortVaultItems(
        rawChildren,
        sortMode: sortMode,
        manualOrder: parentOrder,
        foldersFirst: false,
      );
      final nodes = <VaultFolderNode>[];
      for (final f in sortedChildren) {
        if (!activePath.add(f.id)) continue;
        try {
          final nestedChildren = buildChildren(f.id, depth + 1);
          final folderOrder = sortMode == BrowserSortMode.manual
              ? index.manualOrderForFolder(f.id)
              : const <String>[];
          final directItems = itemsByFolder[f.id] ?? const <VaultItem>[];
          final sortedDirect = sortVaultItems(
            directItems,
            sortMode: sortMode,
            manualOrder: folderOrder,
            foldersFirst: false,
          );
          final previews = <String>[];
          for (final item in sortedDirect) {
            if (item.hasThumbnail) {
              previews.add(item.id);
              if (previews.length == 4) break;
            }
          }
          if (previews.length < 4) {
            for (final child in nestedChildren) {
              for (final id in child.previewItemIds) {
                previews.add(id);
                if (previews.length == 4) break;
              }
              if (previews.length == 4) break;
            }
          }
          nodes.add(
            VaultFolderNode(
              id: f.id,
              name: f.name,
              parentFolderId: f.parentFolderId,
              itemCount: directItems.length,
              previewItemIds: List<String>.unmodifiable(previews),
              children: nestedChildren,
            ),
          );
        } finally {
          activePath.remove(f.id);
        }
      }
      return nodes;
    }

    return buildChildren(null, 0);
  }

  static List<VaultSearchHit> searchIndex(
    VaultIndexInMemory index,
    String query,
  ) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final matched = index.searchWithReasons(trimmed);

    List<String> resolveFolderPath(String? parentFolderId) {
      final path = <String>[];
      final visited = <String>{};
      var cursor = parentFolderId;
      while (cursor != null && visited.add(cursor)) {
        final folder = index.folderById(cursor);
        if (folder == null) break;
        path.add(folder.name);
        cursor = folder.parentFolderId;
      }
      return path.reversed.toList(growable: false);
    }

    VaultSearchMatchReason mapReason(
      VaultIndexSearchMatchReason reason,
    ) => switch (reason) {
      VaultIndexSearchMatchReason.itemName => VaultSearchMatchReason.itemName,
      VaultIndexSearchMatchReason.folderName =>
        VaultSearchMatchReason.folderName,
      VaultIndexSearchMatchReason.collection =>
        VaultSearchMatchReason.collection,
      VaultIndexSearchMatchReason.bookmark => VaultSearchMatchReason.bookmark,
    };

    final hits = <VaultSearchHit>[];
    for (final folder in matched.folders) {
      hits.add(
        VaultSearchHit(
          item: folderToVaultItem(folder),
          folderPathNames: resolveFolderPath(folder.parentFolderId),
          matchReason: VaultSearchMatchReason.folderName,
        ),
      );
    }
    for (final match in matched.items) {
      hits.add(
        VaultSearchHit(
          item: itemFromRecord(match.item, index),
          folderPathNames: resolveFolderPath(match.item.parentFolderId),
          matchReason: mapReason(match.reason),
        ),
      );
    }
    return hits;
  }

  static List<VaultCollection> collectionsFromIndex(VaultIndexInMemory index) {
    final cols = index.allCollections
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (cols.isEmpty) return const [];
    final counts = index.collectionItemCounts();
    return [
      for (final c in cols)
        VaultCollection(id: c.id, name: c.name, itemCount: counts[c.id] ?? 0),
    ];
  }

  static VaultPageBookmark pageBookmarkFromRecord(PageBookmarkRecord r) =>
      VaultPageBookmark(
        id: r.id,
        itemId: r.itemId,
        pageIndex: r.pageIndex,
        chapterLabel: r.chapterLabel,
        note: r.note,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          r.updatedAtMs,
          isUtc: true,
        ),
      );

  static VaultClipBookmark clipBookmarkFromRecord(ClipBookmarkRecord r) =>
      VaultClipBookmark(
        id: r.id,
        itemId: r.itemId,
        startMs: r.startMs,
        endMs: r.endMs,
        label: r.label,
        isLooping: r.isLooping,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          r.updatedAtMs,
          isUtc: true,
        ),
      );

  static VaultSubtitleTrack subtitleTrackFromRecord(SubtitleTrackRecord r) =>
      VaultSubtitleTrack(
        subId: r.subId,
        itemId: r.itemId,
        label: r.label,
        languageCode: r.languageCode,
        format: r.format,
        source: r.source,
      );

  static MediaPlaybackProgress? mediaProgressFromRecord(
    MediaProgressRecord? rec,
  ) => rec == null
      ? null
      : MediaPlaybackProgress(
          positionMilliseconds: rec.positionMilliseconds,
          durationMilliseconds: rec.durationMilliseconds,
          playbackRate: rec.playbackRate,
          audioTrackId: rec.audioTrackId,
          primarySubtitleId: rec.primarySubtitleId,
          secondarySubtitleId: rec.secondarySubtitleId,
          lastOpenedAtMilliseconds: rec.lastOpenedAtMilliseconds,
        );
}
