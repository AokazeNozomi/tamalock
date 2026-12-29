import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';

import '../../core/cache/zeroizing_lru_cache.dart';
import '../../core/media/encrypted_cbz_reader.dart';
import '../vault/vault_comic_service.dart';

/// Encrypted RAM-only [ComicPageSource] feeding [AdaptiveMangaReader] from
/// [VaultComicService] (pure-Dart CBZ, Apple PDFKit, PDFium, or native
/// CBR/CB7) with a bounded 14-page zeroizing LRU cache and neighbor
/// prefetching.
class VaultComicPageSource extends ComicPageSource {
  VaultComicPageSource({
    required this.comicService,
    required this.sessionId,
    required this.title,
    required this.pages,
    required this.chapters,
  });

  final VaultComicService comicService;
  final String sessionId;

  @override
  final String title;

  @override
  final List<ComicPageMeta> pages;

  @override
  final List<ComicChapter> chapters;

  @override
  int get pageCount => pages.length;

  static const int _maxCachedPages = 14;
  final ZeroizingLruByteCache<int> _cache = ZeroizingLruByteCache<int>(
    maxEntries: _maxCachedPages,
  );
  @override
  final ValueNotifier<Map<int, Size>> pageDimensionsListenable =
      ValueNotifier<Map<int, Size>>(const {});
  final Map<int, Size> _discoveredDimensions = {};
  bool _closed = false;

  void _recordSniffedDimensions(int pageIndex, Uint8List bytes) {
    if (_closed || _discoveredDimensions.containsKey(pageIndex)) return;
    final dims = EncryptedCbzReader.sniffDimensions(bytes);
    if (dims == null) return;
    _discoveredDimensions[pageIndex] = Size(
      dims.width.toDouble(),
      dims.height.toDouble(),
    );
    pageDimensionsListenable.value = Map<int, Size>.unmodifiable(
      _discoveredDimensions,
    );
  }

  Future<Uint8List?> _cachePageLoad(int pageIndex) {
    return _cache.getOrLoad(
      pageIndex,
      () => comicService.readComicPage(
        sessionId: sessionId,
        pageIndex: pageIndex,
      ),
      onLoaded: _recordSniffedDimensions,
    );
  }

  @override
  Future<Uint8List?> loadPageBytes(int pageIndex) {
    if (_closed) return Future<Uint8List?>.value(null);
    final alreadyCached = _cache.containsKey(pageIndex);
    final future = _cachePageLoad(pageIndex);
    if (!alreadyCached) {
      _prefetchNeighbors(pageIndex);
    }
    return future;
  }

  /// Evicts a single page entry so an explicit user retry re-fetches it.
  void evictPage(int pageIndex) => _cache.evict(pageIndex);

  void _prefetchNeighbors(int center) {
    if (_closed) return;
    for (final delta in const [1, 2, -1]) {
      final target = center + delta;
      if (target >= 0 && target < pages.length && !_cache.containsKey(target)) {
        _cachePageLoad(target).catchError((Object _) => null).ignore();
      }
    }
  }

  void clearCache() {
    if (_closed) return;
    _closed = true;
    _cache.closeAndZeroize();
    _discoveredDimensions.clear();
    pageDimensionsListenable.dispose();
  }
}
