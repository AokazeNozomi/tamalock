import 'dart:typed_data';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../app/i18n/strings.g.dart';
import '../../core/crypto/pq_crypto.dart';
import '../../core/models/vault_models.dart';
import 'box_catalog_controller.dart';
import 'vault_record_mapper.dart';

part 'vault_comic_service.g.dart';

/// Narrow vault service for comic/PDF reader sessions, reading progress, page
/// bookmarks, and wide-spread overrides.
class VaultComicService {
  const VaultComicService({required this._catalog});

  final BoxCatalogController _catalog;

  Future<ComicSessionManifest> openComicSession({
    required String boxId,
    required String itemId,
  }) => _catalog.comicSessions.openSession(
    store: _catalog.requireStore,
    boxId: boxId,
    itemId: itemId,
  );

  Future<Uint8List> readComicPage({
    required String sessionId,
    required int pageIndex,
  }) => _catalog.comicSessions.readPage(
    sessionId: sessionId,
    pageIndex: pageIndex,
  );

  Future<void> closeComicSession(String sessionId) =>
      _catalog.comicSessions.closeSession(sessionId);

  Future<VaultItem> updateComicProgress({
    required String boxId,
    required String itemId,
    required int pageIndex,
    required int totalPages,
    required String readingDirection,
    required String layoutMode,
    required bool offsetFirstPage,
  }) async {
    final store = _catalog.requireStore;
    await store.upsertReadingProgress(
      boxId: boxId,
      itemId: itemId,
      pageIndex: pageIndex,
      totalPages: totalPages,
      readingDirection: readingDirection,
      layoutMode: layoutMode,
      offsetFirstPage: offsetFirstPage,
    );
    final session = store.requireUnlocked(boxId);
    final rec = session.index.itemById(itemId);
    if (rec == null) {
      throw VaultCryptoException(
        'not_found',
        t.vault.errors.itemNotFound(itemId: itemId),
      );
    }
    _catalog.bumpMetadataRevision(boxId);
    return VaultRecordMapper.itemFromRecord(rec, session.index);
  }

  List<VaultPageBookmark> pageBookmarksForItem(String boxId, String itemId) {
    final store = _catalog.storeOrNull;
    if (store == null || !store.isUnlocked(boxId)) return const [];
    final recs = store
        .requireUnlocked(boxId)
        .index
        .pageBookmarksForItem(itemId);
    return [for (final r in recs) VaultRecordMapper.pageBookmarkFromRecord(r)];
  }

  Future<VaultPageBookmark> upsertPageBookmark({
    required String boxId,
    required String itemId,
    required int pageIndex,
    String? bookmarkId,
    String? chapterLabel,
    String? note,
  }) async {
    final rec = await _catalog.requireStore.upsertPageBookmark(
      boxId: boxId,
      itemId: itemId,
      pageIndex: pageIndex,
      bookmarkId: bookmarkId,
      chapterLabel: chapterLabel,
      note: note,
    );
    _catalog.bumpMetadataRevision(boxId);
    return VaultRecordMapper.pageBookmarkFromRecord(rec);
  }

  Future<void> deletePageBookmark({
    required String boxId,
    required String itemId,
    required String bookmarkId,
    required int pageIndex,
  }) async {
    await _catalog.requireStore.deletePageBookmark(
      boxId: boxId,
      itemId: itemId,
      pageIndex: pageIndex,
      bookmarkId: bookmarkId,
    );
    _catalog.bumpMetadataRevision(boxId);
  }

  Set<int> wideSpreadPagesForItem(String boxId, String itemId) {
    final store = _catalog.storeOrNull;
    if (store == null || !store.isUnlocked(boxId)) return const {};
    return store.requireUnlocked(boxId).index.wideSpreadPagesForItem(itemId);
  }

  Future<void> setWideSpreadOverride({
    required String boxId,
    required String itemId,
    required int pageIndex,
    required bool isWideSpread,
  }) async {
    await _catalog.requireStore.setWideSpreadOverride(
      boxId: boxId,
      itemId: itemId,
      pageIndex: pageIndex,
      isWideSpread: isWideSpread,
    );
    _catalog.bumpMetadataRevision(boxId);
  }
}

@Riverpod(keepAlive: true)
VaultComicService vaultComicService(Ref ref) => VaultComicService(
  catalog: ref.watch(boxCatalogControllerProvider.notifier),
);
