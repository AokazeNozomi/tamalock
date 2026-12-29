import '../crypto/vault_uuid.dart';
import '../vault/metadata_log.dart';
import '../vault/vault_index.dart';
import 'box_lock_coordinator.dart';

/// Handles encrypted CRDT metadata mutations (collections, reading/media
/// progress, page/clip bookmarks, wide-spread overrides, and manual ordering).
final class BoxMetadataMutator {
  BoxMetadataMutator({required this.coordinator});

  final BoxLockCoordinator coordinator;

  /// Sets collection membership for multiple items in a single atomic `.tmm` write.
  Future<void> setItemsCollections({
    required String boxId,
    required Map<String, Set<String>> itemCollectionIds,
  }) {
    if (itemCollectionIds.isEmpty) return Future<void>.value();
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return coordinator.withBoxLock(safeId, () async {
      final session = coordinator.requireUnlocked(safeId);
      final ops = <VaultMetaOp>[
        for (final entry in itemCollectionIds.entries)
          SetItemCollectionsOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: entry.key,
            collectionIds: entry.value,
          ),
      ];
      await coordinator.commitOpsUnlocked(session, ops);
    });
  }

  Future<VaultCollectionRecord> upsertCollection({
    required String boxId,
    String? collectionId,
    required String name,
  }) {
    return coordinator.commitLocked(boxId, (session) {
      final id = collectionId ?? VaultUuid.generateV4();
      return (
        [
          UpsertCollectionOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: id,
            name: name,
          ),
        ],
        () => session.index.allCollections.firstWhere((c) => c.id == id),
      );
    });
  }

  Future<void> deleteCollection({
    required String boxId,
    required String collectionId,
  }) {
    return coordinator.commitLocked(
      boxId,
      (session) => (
        [
          DeleteCollectionOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: collectionId,
          ),
        ],
        () {},
      ),
    );
  }

  Future<void> setItemCollections({
    required String boxId,
    required String itemId,
    required Set<String> collectionIds,
  }) {
    return coordinator.commitLocked(
      boxId,
      (session) => (
        [
          SetItemCollectionsOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: itemId,
            collectionIds: collectionIds,
          ),
        ],
        () {},
      ),
    );
  }

  Future<void> upsertReadingProgress({
    required String boxId,
    required String itemId,
    required int pageIndex,
    required int totalPages,
    String readingDirection = 'rtl',
    String layoutMode = 'auto',
    bool offsetFirstPage = true,
  }) {
    return coordinator.commitLocked(
      boxId,
      (session) => (
        [
          UpsertReadingProgressOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: itemId,
            pageIndex: pageIndex,
            totalPages: totalPages,
            readingDirection: readingDirection,
            layoutMode: layoutMode,
            offsetFirstPage: offsetFirstPage,
          ),
        ],
        () {},
      ),
    );
  }

  Future<void> upsertMediaProgress({
    required String boxId,
    required String itemId,
    required int positionMilliseconds,
    required int durationMilliseconds,
    double playbackRate = 1.0,
    String? audioTrackId,
    String? primarySubtitleId,
    String? secondarySubtitleId,
    int? lastOpenedAtMilliseconds,
  }) {
    return coordinator.commitLocked(boxId, (session) {
      final ts = session.clock.tick();
      return (
        [
          UpsertMediaProgressOp(
            opId: VaultUuid.generateV4(),
            timestamp: ts,
            targetId: itemId,
            positionMilliseconds: positionMilliseconds,
            durationMilliseconds: durationMilliseconds,
            playbackRate: playbackRate,
            audioTrackId: audioTrackId,
            primarySubtitleId: primarySubtitleId,
            secondarySubtitleId: secondarySubtitleId,
            lastOpenedAtMilliseconds: lastOpenedAtMilliseconds ?? ts.wallMs,
          ),
        ],
        () {},
      );
    });
  }

  Future<PageBookmarkRecord> upsertPageBookmark({
    required String boxId,
    String? bookmarkId,
    required String itemId,
    required int pageIndex,
    String? chapterLabel,
    String? note,
  }) {
    return coordinator.commitLocked(boxId, (session) {
      final id = bookmarkId ?? VaultUuid.generateV4();
      return (
        [
          UpsertPageBookmarkOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: id,
            itemId: itemId,
            pageIndex: pageIndex,
            chapterLabel: chapterLabel,
            note: note,
          ),
        ],
        () => session.index
            .pageBookmarksForItem(itemId)
            .firstWhere((b) => b.id == id),
      );
    });
  }

  Future<void> deletePageBookmark({
    required String boxId,
    required String bookmarkId,
    required String itemId,
    required int pageIndex,
  }) {
    return coordinator.commitLocked(
      boxId,
      (session) => (
        [
          UpsertPageBookmarkOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: bookmarkId,
            itemId: itemId,
            pageIndex: pageIndex,
            deleted: true,
          ),
        ],
        () {},
      ),
    );
  }

  Future<void> setWideSpreadOverride({
    required String boxId,
    required String itemId,
    required int pageIndex,
    required bool isWideSpread,
  }) {
    return coordinator.commitLocked(
      boxId,
      (session) => (
        [
          SetWideSpreadOverrideOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: itemId,
            pageIndex: pageIndex,
            isWideSpread: isWideSpread,
          ),
        ],
        () {},
      ),
    );
  }

  Future<void> setManualOrder({
    required String boxId,
    required String? parentFolderId,
    required List<String> orderedIds,
  }) {
    final targetId = parentFolderId?.toLowerCase() ?? '__root__';
    final seen = <String>{};
    final deduped = <String>[
      for (final id in orderedIds)
        if (seen.add(id)) id,
    ];
    return coordinator.commitLocked(
      boxId,
      (session) => (
        [
          SetManualOrderOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: targetId,
            orderedIds: deduped,
          ),
        ],
        () {},
      ),
    );
  }

  Future<ClipBookmarkRecord> upsertClipBookmark({
    required String boxId,
    String? clipId,
    required String itemId,
    required int startMs,
    int? endMs,
    required String label,
    bool isLooping = false,
  }) {
    return coordinator.commitLocked(boxId, (session) {
      final id = clipId ?? VaultUuid.generateV4();
      return (
        [
          UpsertClipBookmarkOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: id,
            itemId: itemId,
            startMs: startMs,
            endMs: endMs,
            label: label,
            isLooping: isLooping,
          ),
        ],
        () => session.index
            .clipBookmarksForItem(itemId)
            .firstWhere((c) => c.id == id),
      );
    });
  }

  Future<void> deleteClipBookmark({
    required String boxId,
    required String clipId,
    required String itemId,
  }) {
    return coordinator.commitLocked(
      boxId,
      (session) => (
        [
          UpsertClipBookmarkOp(
            opId: VaultUuid.generateV4(),
            timestamp: session.clock.tick(),
            targetId: clipId,
            itemId: itemId,
            startMs: 0,
            label: '',
            deleted: true,
          ),
        ],
        () {},
      ),
    );
  }
}
