import 'dart:collection';
import 'dart:typed_data';

import '../crypto/pq_crypto.dart';
import 'metadata_log.dart';

/// Encrypted folder node materialized strictly in RAM while unlocked.
final class VaultFolderRecord {
  const VaultFolderRecord({
    required this.id,
    required this.name,
    this.parentFolderId,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  final String id;
  final String name;
  final String? parentFolderId;
  final int createdAtMs;
  final int updatedAtMs;
}

/// Encrypted item metadata materialized strictly in RAM while unlocked.
final class VaultItemRecord {
  const VaultItemRecord({
    required this.id,
    required this.kind,
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
    required this.createdAtMs,
    required this.updatedAtMs,
    this.parentFolderId,
    this.width,
    this.height,
    this.durationSeconds,
    this.hasThumbnail = false,
    this.hasTrickplay = false,
    this.attachedToItemId,
    this.exif = const {},
    this.contentSha256,
  });

  final String id;
  final String kind;
  final String name;
  final String mimeType;
  final int sizeBytes;
  final int createdAtMs;
  final int updatedAtMs;
  final String? parentFolderId;
  final int? width;
  final int? height;
  final double? durationSeconds;
  final bool hasThumbnail;
  final bool hasTrickplay;
  final String? attachedToItemId;
  final Map<String, dynamic> exif;
  final String? contentSha256;

  /// Builds an [UpsertItemOp] copying every field of this record, applying only
  /// the explicitly provided overrides.
  UpsertItemOp toUpsertOp({
    required String opId,
    required HlcTimestamp timestamp,
    String? name,
    String? parentFolderId,
    bool updateParent = false,
    bool? hasTrickplay,
    String? contentSha256,
  }) => UpsertItemOp(
    opId: opId,
    timestamp: timestamp,
    targetId: id,
    itemKind: kind,
    name: name ?? this.name,
    mimeType: mimeType,
    sizeBytes: sizeBytes,
    createdAtMs: createdAtMs,
    parentFolderId: updateParent ? parentFolderId : this.parentFolderId,
    width: width,
    height: height,
    durationSeconds: durationSeconds,
    hasThumbnail: hasThumbnail,
    hasTrickplay: hasTrickplay ?? this.hasTrickplay,
    attachedToItemId: attachedToItemId,
    exif: exif,
    contentSha256: contentSha256 ?? this.contentSha256,
  );
}

/// User-created collection materialized strictly in RAM while unlocked.
final class VaultCollectionRecord {
  const VaultCollectionRecord({
    required this.id,
    required this.name,
    required this.updatedAtMs,
  });

  final String id;
  final String name;
  final int updatedAtMs;
}

/// Comic/manga reading progress materialized strictly in RAM.
final class ReadingProgressRecord {
  const ReadingProgressRecord({
    required this.itemId,
    required this.pageIndex,
    required this.totalPages,
    required this.readingDirection,
    required this.layoutMode,
    required this.offsetFirstPage,
    required this.updatedAtMs,
  });

  final String itemId;
  final int pageIndex;
  final int totalPages;
  final String readingDirection;
  final String layoutMode;
  final bool offsetFirstPage;
  final int updatedAtMs;
}

/// Audio/video playback resume progress materialized strictly in RAM.
final class MediaProgressRecord {
  const MediaProgressRecord({
    required this.itemId,
    required this.positionMilliseconds,
    required this.durationMilliseconds,
    required this.playbackRate,
    this.audioTrackId,
    this.primarySubtitleId,
    this.secondarySubtitleId,
    required this.lastOpenedAtMilliseconds,
    required this.updatedAtMs,
  });

  final String itemId;
  final int positionMilliseconds;
  final int durationMilliseconds;
  final double playbackRate;
  final String? audioTrackId;
  final String? primarySubtitleId;
  final String? secondarySubtitleId;
  final int lastOpenedAtMilliseconds;
  final int updatedAtMs;
}

/// Manga/comic page bookmark materialized strictly in RAM.
final class PageBookmarkRecord {
  const PageBookmarkRecord({
    required this.id,
    required this.itemId,
    required this.pageIndex,
    this.chapterLabel,
    this.note,
    required this.updatedAtMs,
  });

  final String id;
  final String itemId;
  final int pageIndex;
  final String? chapterLabel;
  final String? note;
  final int updatedAtMs;
}

/// Video/audio clip or timestamp bookmark materialized strictly in RAM.
final class ClipBookmarkRecord {
  const ClipBookmarkRecord({
    required this.id,
    required this.itemId,
    required this.startMs,
    this.endMs,
    required this.label,
    this.isLooping = false,
    required this.updatedAtMs,
  });

  final String id;
  final String itemId;
  final int startMs;
  final int? endMs;
  final String label;
  final bool isLooping;
  final int updatedAtMs;
}

/// Encrypted sidecar / imported / transcribed subtitle track descriptor.
final class SubtitleTrackRecord {
  const SubtitleTrackRecord({
    required this.subId,
    required this.itemId,
    required this.label,
    required this.languageCode,
    required this.format,
    required this.source,
    required this.updatedAtMs,
  });

  final String subId;
  final String itemId;
  final String label;
  final String languageCode;
  final String format;
  final String source;
  final int updatedAtMs;
}

final class _LwwSlot<V> {
  const _LwwSlot(this.ts, this.value, {this.deleted = false});
  final HlcTimestamp ts;
  final V? value;
  final bool deleted;
}

/// Reusable Last-Write-Wins CRDT table guaranteeing deterministic HLC ordering
/// with tombstone support (eliminates repeated LWW guard boilerplate).
final class LwwTable<K, V> {
  final Map<K, _LwwSlot<V>> _map = {};

  void putIfNewer(K key, HlcTimestamp ts, V value) {
    final prev = _map[key];
    if (prev != null && ts <= prev.ts) return;
    _map[key] = _LwwSlot(ts, value);
  }

  void deleteIfNewer(K key, HlcTimestamp ts) {
    final prev = _map[key];
    if (prev != null && ts <= prev.ts) return;
    _map[key] = _LwwSlot(ts, null, deleted: true);
  }

  void applyToggle(K key, HlcTimestamp ts, {required bool deleted, V? value}) {
    if (deleted) {
      deleteIfNewer(key, ts);
    } else if (value != null) {
      putIfNewer(key, ts, value);
    }
  }

  V? get(K key) {
    final e = _map[key];
    return (e == null || e.deleted) ? null : e.value;
  }

  Iterable<MapEntry<K, V>> get activeEntries sync* {
    for (final e in _map.entries) {
      if (!e.value.deleted && e.value.value != null) {
        yield MapEntry(e.key, e.value.value as V);
      }
    }
  }

  Iterable<V> get activeValues sync* {
    for (final e in _map.values) {
      if (!e.deleted && e.value != null) {
        yield e.value as V;
      }
    }
  }

  void clear() => _map.clear();
}

/// Bounded LRU RAM cache for decrypted thumbnails & trickplay sprites.
/// Explicitly zeroizes every cached buffer on eviction or [wipe].
final class RamThumbnailLruCache {
  RamThumbnailLruCache({this.maxBytes = 64 * 1024 * 1024});

  final int maxBytes;
  final LinkedHashMap<String, Uint8List> _entries = LinkedHashMap();
  int _currentBytes = 0;

  int get currentBytes => _currentBytes;
  int get length => _entries.length;

  Uint8List? get(String key) {
    final val = _entries.remove(key);
    if (val == null) return null;
    _entries[key] = val;
    return val;
  }

  void put(String key, Uint8List bytes) {
    final copy = Uint8List.fromList(bytes);
    remove(key);
    if (copy.length > maxBytes) {
      PqCrypto.zeroize(copy);
      return;
    }
    _entries[key] = copy;
    _currentBytes += copy.length;
    while (_currentBytes > maxBytes && _entries.isNotEmpty) {
      final oldestVal = _entries.remove(_entries.keys.first)!;
      _currentBytes -= oldestVal.length;
      PqCrypto.zeroize(oldestVal);
    }
  }

  void remove(String key) {
    final existing = _entries.remove(key);
    if (existing != null) {
      _currentBytes -= existing.length;
      PqCrypto.zeroize(existing);
    }
  }

  void wipe() {
    for (final buf in _entries.values) {
      PqCrypto.zeroize(buf);
    }
    _entries.clear();
    _currentBytes = 0;
  }
}

/// Reason why an index item matched a [VaultIndexInMemory.searchWithReasons] query.
enum VaultIndexSearchMatchReason { itemName, folderName, collection, bookmark }

/// RAM-only deterministic CRDT/LWW vault index & search engine.
final class VaultIndexInMemory {
  final LwwTable<String, VaultFolderRecord> _folders = LwwTable();
  final LwwTable<String, VaultItemRecord> _items = LwwTable();
  final LwwTable<String, VaultCollectionRecord> _collections = LwwTable();
  final LwwTable<String, Set<String>> _itemCollections = LwwTable();
  final LwwTable<String, ReadingProgressRecord> _readingProgress = LwwTable();
  final LwwTable<String, MediaProgressRecord> _mediaProgress = LwwTable();
  final LwwTable<String, PageBookmarkRecord> _pageBookmarks = LwwTable();
  final LwwTable<String, bool> _wideSpreads = LwwTable();
  final LwwTable<String, ClipBookmarkRecord> _clipBookmarks = LwwTable();
  final LwwTable<String, SubtitleTrackRecord> _subtitles = LwwTable();
  final LwwTable<String, List<String>> _manualOrders = LwwTable();
  Set<String>? _activeCollectionIdsCache;

  Set<String> get _activeCollectionIds => _activeCollectionIdsCache ??= {
    for (final c in _collections.activeValues) c.id,
  };

  /// Rebuilds the index deterministically from all decrypted device logs.
  void rebuildFromLogs(Iterable<EncryptedMetadataLog> logs) {
    wipe();
    final allOps = [for (final log in logs) ...log.ops]
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    for (final op in allOps) {
      applyOp(op);
    }
  }

  /// Exhaustively applies a strongly-typed [VaultMetaOp] in deterministic LWW order.
  void applyOp(VaultMetaOp op) {
    final ts = op.timestamp;
    switch (op) {
      case UpsertFolderOp():
        _folders.putIfNewer(
          op.targetId,
          ts,
          VaultFolderRecord(
            id: op.targetId,
            name: op.name,
            parentFolderId: op.parentFolderId,
            createdAtMs: op.createdAtMs,
            updatedAtMs: ts.wallMs,
          ),
        );
      case DeleteFolderOp():
        _folders.deleteIfNewer(op.targetId, ts);
      case UpsertItemOp():
        _items.putIfNewer(
          op.targetId,
          ts,
          VaultItemRecord(
            id: op.targetId,
            kind: op.itemKind,
            name: op.name,
            mimeType: op.mimeType,
            sizeBytes: op.sizeBytes,
            createdAtMs: op.createdAtMs,
            updatedAtMs: ts.wallMs,
            parentFolderId: op.parentFolderId,
            width: op.width,
            height: op.height,
            durationSeconds: op.durationSeconds,
            hasThumbnail: op.hasThumbnail,
            hasTrickplay: op.hasTrickplay,
            attachedToItemId: op.attachedToItemId,
            exif: op.exif,
            contentSha256: op.contentSha256?.toLowerCase(),
          ),
        );
      case DeleteItemOp():
        _items.deleteIfNewer(op.targetId, ts);
      case UpsertCollectionOp():
        _collections.putIfNewer(
          op.targetId,
          ts,
          VaultCollectionRecord(
            id: op.targetId,
            name: op.name,
            updatedAtMs: ts.wallMs,
          ),
        );
        _activeCollectionIdsCache = null;
      case DeleteCollectionOp():
        _collections.deleteIfNewer(op.targetId, ts);
        _activeCollectionIdsCache = null;
      case SetItemCollectionsOp():
        _itemCollections.putIfNewer(op.targetId, ts, op.collectionIds);
      case UpsertReadingProgressOp():
        _readingProgress.putIfNewer(
          op.targetId,
          ts,
          ReadingProgressRecord(
            itemId: op.targetId,
            pageIndex: op.pageIndex,
            totalPages: op.totalPages,
            readingDirection: op.readingDirection,
            layoutMode: op.layoutMode,
            offsetFirstPage: op.offsetFirstPage,
            updatedAtMs: ts.wallMs,
          ),
        );
      case UpsertPageBookmarkOp():
        _pageBookmarks.applyToggle(
          op.targetId,
          ts,
          deleted: op.deleted,
          value: PageBookmarkRecord(
            id: op.targetId,
            itemId: op.itemId,
            pageIndex: op.pageIndex,
            chapterLabel: op.chapterLabel,
            note: op.note,
            updatedAtMs: ts.wallMs,
          ),
        );
      case SetWideSpreadOverrideOp():
        _wideSpreads.putIfNewer(
          '${op.targetId}:${op.pageIndex}',
          ts,
          op.isWideSpread,
        );
      case UpsertClipBookmarkOp():
        _clipBookmarks.applyToggle(
          op.targetId,
          ts,
          deleted: op.deleted,
          value: ClipBookmarkRecord(
            id: op.targetId,
            itemId: op.itemId,
            startMs: op.startMs,
            endMs: op.endMs,
            label: op.label,
            isLooping: op.isLooping,
            updatedAtMs: ts.wallMs,
          ),
        );
      case AttachSubtitleTrackOp():
        _subtitles.applyToggle(
          op.targetId,
          ts,
          deleted: op.deleted,
          value: SubtitleTrackRecord(
            subId: op.targetId,
            itemId: op.itemId,
            label: op.label,
            languageCode: op.languageCode,
            format: op.format,
            source: op.source,
            updatedAtMs: ts.wallMs,
          ),
        );
      case SetManualOrderOp():
        _manualOrders.putIfNewer(
          op.targetId,
          ts,
          List.unmodifiable(op.orderedIds),
        );
      case UpsertMediaProgressOp():
        _mediaProgress.putIfNewer(
          op.targetId,
          ts,
          MediaProgressRecord(
            itemId: op.targetId,
            positionMilliseconds: op.positionMilliseconds,
            durationMilliseconds: op.durationMilliseconds,
            playbackRate: op.playbackRate,
            audioTrackId: op.audioTrackId,
            primarySubtitleId: op.primarySubtitleId,
            secondarySubtitleId: op.secondarySubtitleId,
            lastOpenedAtMilliseconds: op.lastOpenedAtMilliseconds,
            updatedAtMs: ts.wallMs,
          ),
        );
      case UnknownMetaOp():
        // Forward-compatible: ignore unknown future op kinds in index materialization.
        break;
    }
  }

  List<VaultFolderRecord> get allFolders => _folders.activeValues.toList();
  List<VaultItemRecord> get allItems => _items.activeValues.toList();
  List<VaultCollectionRecord> get allCollections =>
      _collections.activeValues.toList();

  VaultFolderRecord? folderById(String id) => _folders.get(id);
  VaultItemRecord? itemById(String id) => _items.get(id);

  /// Finds a deterministic active non-sidecar item whose encrypted
  /// `contentSha256` matches [sha256] (case-insensitive lowercase hex).
  /// If multiple exist (e.g. concurrent offline CRDT merge), picks oldest
  /// `createdAtMs` then lexicographical `id`.
  VaultItemRecord? findActiveByContentSha256(String sha256) {
    final normalized = sha256.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    VaultItemRecord? best;
    for (final item in _items.activeValues) {
      if (item.attachedToItemId != null) continue;
      if (item.contentSha256?.toLowerCase() != normalized) continue;
      if (best == null ||
          item.createdAtMs < best.createdAtMs ||
          (item.createdAtMs == best.createdAtMs &&
              item.id.compareTo(best.id) < 0)) {
        best = item;
      }
    }
    return best;
  }

  /// Returns active non-sidecar legacy items missing `contentSha256` that match
  /// [sizeBytes], ordered deterministically by `createdAtMs` then `id`.
  List<VaultItemRecord> activeLegacyItemsBySize(int sizeBytes) =>
      _items.activeValues
          .where(
            (i) =>
                i.attachedToItemId == null &&
                i.contentSha256 == null &&
                i.sizeBytes == sizeBytes,
          )
          .toList()
        ..sort((a, b) {
          final byTime = a.createdAtMs.compareTo(b.createdAtMs);
          if (byTime != 0) return byTime;
          return a.id.compareTo(b.id);
        });

  List<VaultFolderRecord> childFolders(String? parentFolderId) =>
      _folders.activeValues
          .where((f) => f.parentFolderId == parentFolderId)
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  List<VaultItemRecord> childItems(String? parentFolderId) =>
      _items.activeValues
          .where(
            (i) =>
                i.parentFolderId == parentFolderId &&
                i.attachedToItemId == null,
          )
          .toList()
        ..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));

  Set<String> collectionIdsForItem(String itemId) {
    final raw = _itemCollections.get(itemId);
    if (raw == null || raw.isEmpty) return const <String>{};
    final activeCols = _activeCollectionIds;
    if (activeCols.isEmpty) return const <String>{};
    return {
      for (final id in raw)
        if (activeCols.contains(id)) id,
    };
  }

  /// Computes active item counts per active collection in O(N) time, excluding
  /// attached sidecar items (`attachedToItemId != null`).
  Map<String, int> collectionItemCounts() {
    final activeCols = _activeCollectionIds;
    final counts = <String, int>{for (final id in activeCols) id: 0};
    if (activeCols.isEmpty) return counts;
    for (final item in _items.activeValues) {
      if (item.attachedToItemId != null) continue;
      final itemCols = _itemCollections.get(item.id);
      if (itemCols == null || itemCols.isEmpty) continue;
      for (final colId in itemCols) {
        final current = counts[colId];
        if (current != null) {
          counts[colId] = current + 1;
        }
      }
    }
    return counts;
  }

  ReadingProgressRecord? readingProgress(String itemId) =>
      _readingProgress.get(itemId);

  MediaProgressRecord? mediaProgress(String itemId) =>
      _mediaProgress.get(itemId);

  int? lastOpenedAtMilliseconds(String itemId) {
    final reading = _readingProgress.get(itemId)?.updatedAtMs;
    final media = _mediaProgress.get(itemId)?.lastOpenedAtMilliseconds;
    if (reading == null) return media;
    if (media == null) return reading;
    return media > reading ? media : reading;
  }

  List<PageBookmarkRecord> pageBookmarksForItem(String itemId) =>
      _pageBookmarks.activeValues.where((b) => b.itemId == itemId).toList()
        ..sort((a, b) => a.pageIndex.compareTo(b.pageIndex));

  Set<int> wideSpreadPagesForItem(String itemId) {
    final prefix = '$itemId:';
    final out = <int>{};
    for (final entry in _wideSpreads.activeEntries) {
      if (entry.value && entry.key.startsWith(prefix)) {
        final idx = int.tryParse(entry.key.substring(prefix.length));
        if (idx != null) out.add(idx);
      }
    }
    return out;
  }

  List<ClipBookmarkRecord> clipBookmarksForItem(String itemId) =>
      _clipBookmarks.activeValues.where((c) => c.itemId == itemId).toList()
        ..sort((a, b) => a.startMs.compareTo(b.startMs));

  List<SubtitleTrackRecord> subtitlesForItem(String itemId) =>
      _subtitles.activeValues.where((s) => s.itemId == itemId).toList()..sort(
        (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
      );

  List<String> manualOrderForFolder(String? parentFolderId) =>
      _manualOrders.get(parentFolderId?.toLowerCase() ?? '__root__') ??
      const [];

  /// Collects all descendant folder IDs and item IDs under [folderId] for
  /// complete recursive folder deletion.
  ({Set<String> folderIds, Set<String> itemIds, Set<String> subIds})
  collectDescendants(String folderId) {
    final folderIds = <String>{folderId};
    final itemIds = <String>{};
    var changed = true;
    while (changed) {
      changed = false;
      for (final f in _folders.activeValues) {
        if (f.parentFolderId != null &&
            folderIds.contains(f.parentFolderId) &&
            folderIds.add(f.id)) {
          changed = true;
        }
      }
    }
    var itemsChanged = true;
    while (itemsChanged) {
      itemsChanged = false;
      for (final i in _items.activeValues) {
        if (itemIds.contains(i.id)) continue;
        if (i.parentFolderId != null && folderIds.contains(i.parentFolderId)) {
          itemIds.add(i.id);
          itemsChanged = true;
        }
      }
    }
    itemIds.addAll(collectAttachedItems(itemIds));
    final subIds = _subtitles.activeValues
        .where((s) => itemIds.contains(s.itemId))
        .map((s) => s.subId)
        .toSet();
    return (folderIds: folderIds, itemIds: itemIds, subIds: subIds);
  }

  /// Transitively collects active items attached via `attachedToItemId` to any
  /// item in [seedItemIds].
  Set<String> collectAttachedItems(Set<String> seedItemIds) {
    final result = Set<String>.from(seedItemIds);
    var changed = true;
    while (changed) {
      changed = false;
      for (final item in _items.activeValues) {
        if (result.contains(item.id)) continue;
        if (item.attachedToItemId != null &&
            result.contains(item.attachedToItemId)) {
          result.add(item.id);
          changed = true;
        }
      }
    }
    return result;
  }

  /// RAM-only substring search returning both matching folders and typed
  /// `(item, reason)` match records so callers never re-scan collections or
  /// re-run substring matching.
  ({
    List<VaultFolderRecord> folders,
    List<({VaultItemRecord item, VaultIndexSearchMatchReason reason})> items,
  })
  searchWithReasons(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      return (
        folders: allFolders,
        items: [
          for (final item in allItems)
            if (item.attachedToItemId == null)
              (item: item, reason: VaultIndexSearchMatchReason.itemName),
        ],
      );
    }

    final matchedColIds = _collections.activeValues
        .where((c) => c.name.toLowerCase().contains(q))
        .map((c) => c.id)
        .toSet();

    final matchedBookmarkItemIds = <String>{
      for (final bm in _pageBookmarks.activeValues)
        if ((bm.note?.toLowerCase().contains(q) ?? false) ||
            (bm.chapterLabel?.toLowerCase().contains(q) ?? false))
          bm.itemId,
      for (final clip in _clipBookmarks.activeValues)
        if (clip.label.toLowerCase().contains(q)) clip.itemId,
    };

    final folders = _folders.activeValues
        .where((f) => f.name.toLowerCase().contains(q))
        .toList();
    final items =
        <({VaultItemRecord item, VaultIndexSearchMatchReason reason})>[];
    for (final item in _items.activeValues) {
      if (item.attachedToItemId != null) continue;
      if (item.name.toLowerCase().contains(q)) {
        items.add((item: item, reason: VaultIndexSearchMatchReason.itemName));
        continue;
      }
      if (matchedColIds.isNotEmpty &&
          collectionIdsForItem(item.id)
              .intersection(matchedColIds)
              .isNotEmpty) {
        items.add((item: item, reason: VaultIndexSearchMatchReason.collection));
        continue;
      }
      if (matchedBookmarkItemIds.contains(item.id)) {
        items.add((item: item, reason: VaultIndexSearchMatchReason.bookmark));
      }
    }

    return (folders: folders, items: items);
  }

  /// RAM-only substring search across decrypted item names, folder names,
  /// collection names, and bookmark notes/labels.
  ({List<VaultFolderRecord> folders, List<VaultItemRecord> items}) search(
    String query,
  ) {
    final matched = searchWithReasons(query);
    return (
      folders: matched.folders,
      items: [for (final entry in matched.items) entry.item],
    );
  }

  /// Discards all decrypted metadata from RAM immediately on Lock / Lock on Fold.
  void wipe() {
    _folders.clear();
    _items.clear();
    _collections.clear();
    _itemCollections.clear();
    _readingProgress.clear();
    _mediaProgress.clear();
    _pageBookmarks.clear();
    _wideSpreads.clear();
    _clipBookmarks.clear();
    _subtitles.clear();
    _manualOrders.clear();
    _activeCollectionIdsCache = null;
  }
}
