import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../app/error_formatter.dart';
import '../../app/i18n/strings.g.dart';
import '../../core/crypto/pq_crypto.dart';
import '../../core/models/app_preferences.dart';
import '../../core/models/vault_models.dart';
import '../settings/preferences_controller.dart';
import '../vault/box_catalog_controller.dart';
import '../vault/vault_comic_service.dart';
import '../vault/vault_items_service.dart';
import 'manga_reader_model.dart';
import 'vault_comic_page_source.dart';

part 'manga_reader_controller.g.dart';

/// Riverpod controller for Tamalock's encrypted Manga Reader:
/// - Persists **global LG1 reader defaults** (Backdrop, Filter, Pillarbox,
///   Crop Borders, Page Turn, Tap Zones, app-wide `4↔6↔8` Pages grid) in
///   [PreferencesController]
/// - Persists **per-book CRDT overrides** (`pageIndex`, `ReadingDirection`,
///   `PageLayoutMode`, `separateCover`, `PageBookmark`s, `WideSpreadOverride`s)
///   in encrypted `meta/<device>.tmm` logs via [VaultComicService].
@riverpod
class MangaReaderController extends _$MangaReaderController {
  late VaultComicService _comicService;
  late VaultItemsService _itemsService;
  late PreferencesController _prefsController;
  late ReaderSettingsController _settingsController;

  VaultComicPageSource? _source;
  String? _sessionId;
  Timer? _progressDebounceTimer;
  bool _hasPendingProgress = false;
  bool _boxLockedOut = false;
  int _currentPageSnapshot = 0;

  ReaderSettingsController get settingsController => _settingsController;
  VaultComicPageSource? get source => _source;
  bool get isBoxLockedOut => _boxLockedOut;

  @override
  MangaReaderState build(MangaReaderArgs args) {
    final catalog = ref.read(boxCatalogControllerProvider.notifier);
    final comicService = ref.read(vaultComicServiceProvider);
    final itemsService = ref.read(vaultItemsServiceProvider);
    final prefsController = ref.read(preferencesControllerProvider.notifier);
    final prefs = ref.read(preferencesControllerProvider);

    _comicService = comicService;
    _itemsService = itemsService;
    _prefsController = prefsController;
    _source = null;
    _sessionId = null;
    _hasPendingProgress = false;
    _boxLockedOut = false;
    _currentPageSnapshot = args.item.comicProgress?.pageIndex ?? 0;

    final settingsController = ReaderSettingsController(
      _initialSettings(prefs, args.item.comicProgress),
    );
    _settingsController = settingsController;
    settingsController.addListener(_onSettingsChanged);

    final lockSub = catalog.onBoxLocking.listen((lockedBoxId) {
      if (lockedBoxId == null || lockedBoxId == args.boxId) {
        _lockOut();
      }
    });

    ref.listen<bool>(
      boxCatalogControllerProvider.select((s) => s.isUnlocked(args.boxId)),
      (_, unlocked) {
        if (!unlocked) _lockOut();
      },
    );

    final boxId = args.boxId;
    final itemId = args.item.id;
    ref.onDispose(() {
      unawaited(lockSub.cancel());
      _flushBookProgressForDispose(
        comicService: comicService,
        boxId: boxId,
        itemId: itemId,
        settings: settingsController.value,
      );
      _progressDebounceTimer?.cancel();
      _progressDebounceTimer = null;
      settingsController.removeListener(_onSettingsChanged);
      settingsController.dispose();
      _source?.clearCache();
      _source = null;
      final sid = _sessionId;
      _sessionId = null;
      if (sid != null) {
        unawaited(
          comicService.closeComicSession(sid).catchError((Object _) {}),
        );
      }
    });

    Future.microtask(_openSession);
    return MangaReaderState(
      title: args.item.displayTitle,
      currentPage: _currentPageSnapshot,
      pageGridColumns: prefs.mangaPagesGridColumns,
    );
  }

  static ReaderSettings _initialSettings(
    AppPreferences prefs,
    ComicReadingProgress? bookProgress,
  ) {
    var base = const ReaderSettings();
    final rawJson = prefs.readerDefaultsJson;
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
    if (!ref.mounted || _boxLockedOut) return;
    try {
      final manifest = await _comicService.openComicSession(
        boxId: args.boxId,
        itemId: args.item.id,
      );
      if (!ref.mounted || _boxLockedOut) {
        await _comicService.closeComicSession(manifest.sessionId);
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
      final nextTitle = manifest.title.isNotEmpty
          ? manifest.title
          : state.title;

      _source = VaultComicPageSource(
        comicService: _comicService,
        sessionId: manifest.sessionId,
        title: nextTitle,
        pages: pages,
        chapters: chapters,
      );

      final clampedPage = state.currentPage.clamp(
        0,
        (pages.length - 1).clamp(0, 1 << 20),
      );
      _currentPageSnapshot = clampedPage;
      final (bookmarks, wideSpreads) = _readBookmarksAndSpreads();
      state = state.copyWith(
        title: nextTitle,
        isLoading: false,
        currentPage: clampedPage,
        bookmarks: bookmarks,
        wideSpreadPages: wideSpreads,
        errorMessage: null,
      );
    } catch (e) {
      if (!ref.mounted || _boxLockedOut) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: VaultErrorFormatter.format(e),
      );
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
          title: t.mangaReader.pagesRange(totalPages: totalPages),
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

  (List<ComicPageBookmark>, Set<int>) _readBookmarksAndSpreads() {
    final rawBookmarks = _comicService.pageBookmarksForItem(
      args.boxId,
      args.item.id,
    );
    final bookmarks = [
      for (final b in rawBookmarks)
        ComicPageBookmark(
          id: b.id,
          pageIndex: b.pageIndex,
          title:
              b.chapterLabel ??
              t.mangaReader.pageFallback(page: b.pageIndex + 1),
          note: b.note,
          createdAt: b.updatedAt,
        ),
    ];
    final wideSpreads = _comicService.wideSpreadPagesForItem(
      args.boxId,
      args.item.id,
    );
    return (bookmarks, wideSpreads);
  }

  void onPageChanged(int pageIndex) {
    if (!ref.mounted || _boxLockedOut || state.currentPage == pageIndex) {
      return;
    }
    _currentPageSnapshot = pageIndex;
    state = state.copyWith(currentPage: pageIndex);
    _persistBookProgress();
  }

  void _onSettingsChanged() {
    if (!ref.mounted || _boxLockedOut) return;
    // Persist global defaults in PreferencesController
    unawaited(
      _prefsController.setReaderDefaultsJson(
        jsonEncode(_settingsController.value.toJson()),
      ),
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
    if (!ref.mounted || _boxLockedOut) return;
    _flushBookProgressForDispose(
      comicService: _comicService,
      boxId: args.boxId,
      itemId: args.item.id,
      settings: _settingsController.value,
    );
  }

  void _flushBookProgressForDispose({
    required VaultComicService comicService,
    required String boxId,
    required String itemId,
    required ReaderSettings settings,
  }) {
    _progressDebounceTimer?.cancel();
    _progressDebounceTimer = null;
    final src = _source;
    if (!_hasPendingProgress || src == null || _boxLockedOut) return;
    _hasPendingProgress = false;
    unawaited(
      comicService
          .updateComicProgress(
            boxId: boxId,
            itemId: itemId,
            pageIndex: _currentPageSnapshot,
            totalPages: src.pageCount,
            readingDirection: _directionToWire(settings.direction),
            layoutMode: _layoutToWire(settings.layoutMode),
            offsetFirstPage: settings.separateCover,
          )
          .then<void>((_) {}, onError: (Object _) {}),
    );
  }

  Future<void> toggleBookmark(int pageIndex) async {
    if (!ref.mounted || _boxLockedOut) return;
    final existing = _comicService
        .pageBookmarksForItem(args.boxId, args.item.id)
        .where((b) => b.pageIndex == pageIndex)
        .firstOrNull;
    if (existing != null) {
      await _comicService.deletePageBookmark(
        boxId: args.boxId,
        itemId: args.item.id,
        bookmarkId: existing.id,
        pageIndex: pageIndex,
      );
    } else {
      final chapter = _chapterForPage(pageIndex);
      await _comicService.upsertPageBookmark(
        boxId: args.boxId,
        itemId: args.item.id,
        pageIndex: pageIndex,
        chapterLabel: chapter?.title,
      );
    }
    if (!ref.mounted || _boxLockedOut) return;
    final (bookmarks, wideSpreads) = _readBookmarksAndSpreads();
    state = state.copyWith(bookmarks: bookmarks, wideSpreadPages: wideSpreads);
  }

  Future<void> toggleWideSpread(int pageIndex) async {
    if (!ref.mounted || _boxLockedOut) return;
    final next = !state.wideSpreadPages.contains(pageIndex);
    await _comicService.setWideSpreadOverride(
      boxId: args.boxId,
      itemId: args.item.id,
      pageIndex: pageIndex,
      isWideSpread: next,
    );
    if (!ref.mounted || _boxLockedOut) return;
    final (bookmarks, wideSpreads) = _readBookmarksAndSpreads();
    state = state.copyWith(bookmarks: bookmarks, wideSpreadPages: wideSpreads);
  }

  Future<void> setPageGridColumns(int columns) async {
    if (!ref.mounted || _boxLockedOut) return;
    final clamped = columns.clamp(4, 8);
    if (state.pageGridColumns == clamped) return;
    state = state.copyWith(pageGridColumns: clamped);
    await _prefsController.setMangaPagesGridColumns(clamped);
  }

  Future<bool> exportPage(int pageIndex) async {
    final src = _source;
    if (src == null || !ref.mounted || _boxLockedOut) return false;
    final bytes = await src.loadPageBytes(pageIndex);
    if (!ref.mounted || _boxLockedOut || bytes == null || bytes.isEmpty) {
      return false;
    }
    final safeTitle = state.title.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final copy = Uint8List.fromList(bytes);
    try {
      return await _itemsService.exportDecryptedBytes(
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

  void _lockOut() {
    if (_boxLockedOut) return;
    _boxLockedOut = true;
    _progressDebounceTimer?.cancel();
    _progressDebounceTimer = null;
    _hasPendingProgress = false;
    _source?.clearCache();
    _source = null;
    final sid = _sessionId;
    _sessionId = null;
    if (sid != null) {
      unawaited(_comicService.closeComicSession(sid).catchError((Object _) {}));
    }
    if (ref.mounted) {
      state = const MangaReaderState(title: '', isLoading: false);
    }
  }
}
