import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/crypto/pq_crypto.dart';
import '../../../../data/repositories/preferences_repository.dart';
import '../../../../data/repositories/vault_repository.dart';
import '../../../../domain/models/vault_models.dart';
import '../../../../reader/encrypted_cbz_reader.dart';
import '../views/synthetic_manga_page_card.dart';

@immutable
class MangaReaderState {
  const MangaReaderState({
    required this.title,
    this.isLoading = true,
    this.currentPage = 0,
    this.bookmarks = const [],
    this.wideSpreadPages = const {},
    this.pageGridColumns = 6,
    this.errorMessage,
  });

  final String title;
  final bool isLoading;
  final int currentPage;
  final List<ComicPageBookmark> bookmarks;
  final Set<int> wideSpreadPages;
  final int pageGridColumns;
  final String? errorMessage;

  MangaReaderState copyWith({
    String? title,
    bool? isLoading,
    int? currentPage,
    List<ComicPageBookmark>? bookmarks,
    Set<int>? wideSpreadPages,
    int? pageGridColumns,
    String? errorMessage,
    bool clearError = false,
  }) {
    return MangaReaderState(
      title: title ?? this.title,
      isLoading: isLoading ?? this.isLoading,
      currentPage: currentPage ?? this.currentPage,
      bookmarks: bookmarks ?? this.bookmarks,
      wideSpreadPages: wideSpreadPages ?? this.wideSpreadPages,
      pageGridColumns: pageGridColumns ?? this.pageGridColumns,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Encrypted RAM-only [ComicPageSource] feeding [AdaptiveMangaReader] from
/// `VaultRepository` (pure-Dart CBZ, Apple PDFKit, or Swift CBR/CB7) with a
/// bounded 14-page LRU cache and neighbor prefetching.
class VaultComicPageSource extends ComicPageSource {
  VaultComicPageSource({
    required this.vaultRepository,
    required this.sessionId,
    required this.title,
    required this.pages,
    required this.chapters,
  });

  final VaultRepository vaultRepository;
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
  final LinkedHashMap<int, Future<Uint8List?>> _cache = LinkedHashMap();
  final Map<int, Uint8List> _resolvedPages = {};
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

  void _evictOldestIfNeeded() {
    if (_cache.length < _maxCachedPages) return;
    final evictedIndex = _cache.keys.first;
    _cache.remove(evictedIndex);
    final evictedBytes = _resolvedPages.remove(evictedIndex);
    if (evictedBytes != null) {
      PqCrypto.zeroize(evictedBytes);
    }
  }

  Future<Uint8List?> _cachePageLoad(int pageIndex) {
    _evictOldestIfNeeded();
    late final Future<Uint8List?> tracked;
    tracked = vaultRepository
        .readComicPage(sessionId: sessionId, pageIndex: pageIndex)
        .then<Uint8List?>((bytes) {
          if (_closed || !identical(_cache[pageIndex], tracked)) {
            if (bytes.isNotEmpty) PqCrypto.zeroize(bytes);
            return null;
          }
          if (bytes.isEmpty) return null;
          final previous = _resolvedPages[pageIndex];
          if (previous != null && !identical(previous, bytes)) {
            PqCrypto.zeroize(previous);
          }
          _resolvedPages[pageIndex] = bytes;
          _recordSniffedDimensions(pageIndex, bytes);
          return bytes;
        })
        .catchError((Object e, StackTrace st) {
          if (identical(_cache[pageIndex], tracked)) {
            _cache.remove(pageIndex);
            final stale = _resolvedPages.remove(pageIndex);
            if (stale != null) PqCrypto.zeroize(stale);
          }
          return Future<Uint8List?>.error(e, st);
        });
    _cache[pageIndex] = tracked;
    return tracked;
  }

  @override
  Future<Uint8List?> loadPageBytes(int pageIndex) {
    if (_closed) return Future<Uint8List?>.value(null);
    final existing = _cache.remove(pageIndex);
    if (existing != null) {
      _cache[pageIndex] = existing;
      return existing;
    }

    final future = _cachePageLoad(pageIndex);
    _prefetchNeighbors(pageIndex);
    return future;
  }

  void _prefetchNeighbors(int center) {
    if (_closed) return;
    for (final delta in const [1, 2, -1]) {
      final target = center + delta;
      if (target >= 0 && target < pages.length && !_cache.containsKey(target)) {
        _cachePageLoad(target).catchError((Object _) => null).ignore();
      }
    }
  }

  @override
  Widget? buildPageWidget(BuildContext context, int pageIndex) {
    final meta = pages[pageIndex];
    return FutureBuilder<Uint8List?>(
      future: loadPageBytes(pageIndex),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes != null && bytes.isNotEmpty) {
          return Image.memory(
            bytes,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(strokeWidth: 2),
          );
        }
        return SyntheticMangaPageCard(
          title: title,
          pageIndex: pageIndex,
          isWide: meta.isWideSpread,
        );
      },
    );
  }

  void clearCache() {
    _closed = true;
    for (final bytes in _resolvedPages.values) {
      PqCrypto.zeroize(bytes);
    }
    _resolvedPages.clear();
    _cache.clear();
    _discoveredDimensions.clear();
    pageDimensionsListenable.dispose();
  }
}

/// ViewModel for Tamalock's encrypted Manga Reader:
/// - Persists **global LG1 reader defaults** (Backdrop, Filter, Pillarbox,
///   Crop Borders, Page Turn, Tap Zones, app-wide `4↔6↔8` Pages grid) in
///   [PreferencesRepository]
/// - Persists **per-book CRDT overrides** (`pageIndex`, `ReadingDirection`,
///   `PageLayoutMode`, `separateCover`, `PageBookmark`s, `WideSpreadOverride`s)
///   in encrypted `meta/<device>.tmm` logs via [VaultRepository].
class MangaReaderViewModel extends ChangeNotifier {
  MangaReaderViewModel({
    required this.vaultRepository,
    required this.preferencesRepository,
    required this.boxId,
    required this.item,
  }) : _state = MangaReaderState(
         title: item.displayTitle,
         currentPage: item.comicProgress?.pageIndex ?? 0,
         pageGridColumns:
             preferencesRepository.preferences.mangaPagesGridColumns,
       ),
       settingsController = ReaderSettingsController(
         _initialSettings(preferencesRepository, item.comicProgress),
       ) {
    settingsController.addListener(_onSettingsChanged);
    vaultRepository.addListener(_onVaultChanged);
    _openSession();
  }

  final VaultRepository vaultRepository;
  final PreferencesRepository preferencesRepository;
  final String boxId;
  final VaultItem item;
  final ReaderSettingsController settingsController;

  MangaReaderState _state;
  MangaReaderState get state => _state;

  VaultComicPageSource? _source;
  VaultComicPageSource? get source => _source;

  String? _sessionId;
  Timer? _progressDebounceTimer;
  bool _hasPendingProgress = false;
  bool _disposed = false;
  bool _boxLockedOut = false;

  bool get isBoxLockedOut => _boxLockedOut;

  static ReaderSettings _initialSettings(
    PreferencesRepository prefsRepo,
    ComicReadingProgress? bookProgress,
  ) {
    var base = const ReaderSettings();
    final rawJson = prefsRepo.preferences.readerDefaultsJson;
    if (rawJson != null && rawJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is Map) {
          base = ReaderSettings.fromJson(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }

    if (bookProgress != null) {
      base = base.copyWith(
        direction: _parseDirection(bookProgress.readingDirection),
        layoutMode: _parseLayoutMode(bookProgress.layoutMode),
        separateCover: bookProgress.offsetFirstPage,
      );
    }
    return base;
  }

  static ReadingDirection _parseDirection(String wire) => switch (wire) {
    'ltr' => ReadingDirection.ltr,
    'vertical' => ReadingDirection.vertical,
    _ => ReadingDirection.rtl,
  };

  static PageLayoutMode _parseLayoutMode(String wire) => switch (wire) {
    'single' => PageLayoutMode.singlePage,
    'double' || 'doublePage' => PageLayoutMode.doublePage,
    _ => PageLayoutMode.auto,
  };

  static String _directionToWire(ReadingDirection dir) => switch (dir) {
    ReadingDirection.rtl => 'rtl',
    ReadingDirection.ltr => 'ltr',
    ReadingDirection.vertical => 'vertical',
  };

  static String _layoutToWire(PageLayoutMode mode) => switch (mode) {
    PageLayoutMode.auto => 'auto',
    PageLayoutMode.singlePage => 'single',
    PageLayoutMode.doublePage => 'double',
  };

  Future<void> _openSession() async {
    try {
      final manifest = await vaultRepository.openComicSession(
        boxId: boxId,
        itemId: item.id,
      );
      if (_disposed || _boxLockedOut) {
        await vaultRepository.closeComicSession(manifest.sessionId);
        return;
      }

      _sessionId = manifest.sessionId;
      final pages = [
        for (final p in manifest.pages)
          ComicPageMeta(
            index: p.index,
            label: p.name,
            width: p.width,
            height: p.height,
          ),
      ];
      final chapters = _buildChapters(manifest.chapters, pages.length);

      _source = VaultComicPageSource(
        vaultRepository: vaultRepository,
        sessionId: manifest.sessionId,
        title: manifest.title.isNotEmpty ? manifest.title : _state.title,
        pages: pages,
        chapters: chapters,
      );

      _syncBookmarksAndSpreads();
      _state = _state.copyWith(
        title: _source!.title,
        isLoading: false,
        currentPage: _state.currentPage.clamp(
          0,
          (pages.length - 1).clamp(0, 1 << 20),
        ),
        clearError: true,
      );
      _safeNotify();
    } catch (e) {
      if (_disposed || _boxLockedOut) return;
      _state = _state.copyWith(
        isLoading: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
      _safeNotify();
    }
  }

  List<ComicChapter> _buildChapters(
    List<ComicChapterEntry> entries,
    int totalPages,
  ) {
    if (entries.isEmpty) {
      return [
        ComicChapter(
          id: 'ch-0',
          title: 'Pages 1–$totalPages',
          startPageIndex: 0,
          pageCount: totalPages,
        ),
      ];
    }
    final out = <ComicChapter>[];
    for (var i = 0; i < entries.length; i++) {
      final cur = entries[i];
      final nextStart = i + 1 < entries.length
          ? entries[i + 1].startPageIndex
          : totalPages;
      out.add(
        ComicChapter(
          id: 'ch-$i',
          title: cur.title,
          startPageIndex: cur.startPageIndex,
          pageCount: (nextStart - cur.startPageIndex).clamp(1, totalPages),
        ),
      );
    }
    return out;
  }

  void _syncBookmarksAndSpreads() {
    final rawBookmarks = vaultRepository.pageBookmarksForItem(boxId, item.id);
    final bookmarks = [
      for (final b in rawBookmarks)
        ComicPageBookmark(
          id: b.id,
          pageIndex: b.pageIndex,
          title: b.chapterLabel ?? 'Page ${b.pageIndex + 1}',
          note: b.note,
          createdAt: b.updatedAt,
        ),
    ];
    final wideSpreads = vaultRepository.wideSpreadPagesForItem(boxId, item.id);
    _state = _state.copyWith(
      bookmarks: bookmarks,
      wideSpreadPages: wideSpreads,
    );
  }

  void onPageChanged(int pageIndex) {
    if (_state.currentPage == pageIndex) return;
    _state = _state.copyWith(currentPage: pageIndex);
    _safeNotify();
    _persistBookProgress();
  }

  void _onSettingsChanged() {
    if (_disposed) return;
    // Persist global defaults in PreferencesRepository
    preferencesRepository.setReaderDefaultsJson(
      jsonEncode(settingsController.value.toJson()),
    );
    // Persist per-book direction/layout/cover in encrypted CRDT log
    _persistBookProgress();
  }

  void _persistBookProgress() {
    if (_source == null || _boxLockedOut) return;
    _hasPendingProgress = true;
    _progressDebounceTimer?.cancel();
    _progressDebounceTimer = Timer(
      const Duration(milliseconds: 750),
      _flushBookProgress,
    );
  }

  void _flushBookProgress() {
    _progressDebounceTimer?.cancel();
    _progressDebounceTimer = null;
    final src = _source;
    if (!_hasPendingProgress || src == null || _boxLockedOut) return;
    _hasPendingProgress = false;
    final s = settingsController.value;
    vaultRepository
        .updateComicProgress(
          boxId: boxId,
          itemId: item.id,
          pageIndex: _state.currentPage,
          totalPages: src.pageCount,
          readingDirection: _directionToWire(s.direction),
          layoutMode: _layoutToWire(s.layoutMode),
          offsetFirstPage: s.separateCover,
        )
        .ignore();
  }

  Future<void> toggleBookmark(int pageIndex) async {
    if (_disposed || _boxLockedOut) return;
    final existing = vaultRepository
        .pageBookmarksForItem(boxId, item.id)
        .where((b) => b.pageIndex == pageIndex)
        .firstOrNull;
    if (existing != null) {
      await vaultRepository.deletePageBookmark(
        boxId: boxId,
        itemId: item.id,
        bookmarkId: existing.id,
        pageIndex: pageIndex,
      );
    } else {
      final chapter = _chapterForPage(pageIndex);
      await vaultRepository.upsertPageBookmark(
        boxId: boxId,
        itemId: item.id,
        pageIndex: pageIndex,
        chapterLabel: chapter?.title,
      );
    }
    if (_disposed || _boxLockedOut) return;
    _syncBookmarksAndSpreads();
    _safeNotify();
  }

  Future<void> toggleWideSpread(int pageIndex) async {
    if (_disposed || _boxLockedOut) return;
    final next = !_state.wideSpreadPages.contains(pageIndex);
    await vaultRepository.setWideSpreadOverride(
      boxId: boxId,
      itemId: item.id,
      pageIndex: pageIndex,
      isWideSpread: next,
    );
    if (_disposed || _boxLockedOut) return;
    _syncBookmarksAndSpreads();
    _safeNotify();
  }

  Future<void> setPageGridColumns(int columns) async {
    final clamped = columns.clamp(4, 8);
    if (_state.pageGridColumns == clamped) return;
    _state = _state.copyWith(pageGridColumns: clamped);
    _safeNotify();
    await preferencesRepository.setMangaPagesGridColumns(clamped);
  }

  Future<bool> exportPage(int pageIndex) async {
    final src = _source;
    if (src == null || _disposed || _boxLockedOut) return false;
    final bytes = await src.loadPageBytes(pageIndex);
    if (_disposed || _boxLockedOut || bytes == null || bytes.isEmpty) {
      return false;
    }
    final safeTitle = _state.title.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final copy = Uint8List.fromList(bytes);
    try {
      return await vaultRepository.exportDecryptedBytes(
        name: '${safeTitle}_page_${pageIndex + 1}.jpg',
        bytes: copy,
      );
    } finally {
      PqCrypto.zeroize(copy);
    }
  }

  ComicChapter? _chapterForPage(int pageIndex) {
    final chapters = _source?.chapters ?? const [];
    ComicChapter? match;
    for (final c in chapters) {
      if (c.startPageIndex <= pageIndex) match = c;
    }
    return match;
  }

  void _onVaultChanged() {
    if (_disposed) return;
    final box = vaultRepository.findBox(boxId);
    if (box == null || !box.isUnlocked) {
      _boxLockedOut = true;
      _progressDebounceTimer?.cancel();
      _progressDebounceTimer = null;
      _hasPendingProgress = false;
      _source?.clearCache();
      _source = null;
      final sid = _sessionId;
      _sessionId = null;
      if (sid != null) {
        unawaited(vaultRepository.closeComicSession(sid).catchError((_) {}));
      }
      _state = const MangaReaderState(
        title: '',
        isLoading: false,
      );
      _safeNotify();
    }
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _flushBookProgress();
    _disposed = true;
    _progressDebounceTimer?.cancel();
    settingsController.removeListener(_onSettingsChanged);
    settingsController.dispose();
    vaultRepository.removeListener(_onVaultChanged);
    _source?.clearCache();
    final sid = _sessionId;
    if (sid != null) {
      vaultRepository.closeComicSession(sid).ignore();
    }
    super.dispose();
  }
}
