import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../layout/spread_layout_engine.dart';

/// Chapter descriptor for manga/comic navigation in [TabletopReaderDeck] and
/// [AdaptiveMangaReader].
@immutable
class ComicChapter {
  const ComicChapter({
    required this.id,
    required this.title,
    required this.startPageIndex,
    required this.pageCount,
    this.subtitle,
    this.isRead = false,
  });

  final String id;
  final String title;
  final int startPageIndex;
  final int pageCount;
  final String? subtitle;
  final bool isRead;
}

/// Saved page bookmark with optional user note.
@immutable
class ComicPageBookmark {
  const ComicPageBookmark({
    required this.id,
    required this.pageIndex,
    required this.title,
    this.note,
    this.createdAt,
  });

  final String id;
  final int pageIndex;
  final String title;
  final String? note;
  final DateTime? createdAt;
}

/// Pluggable data source contract for [AdaptiveMangaReader] so **Tamalock**
/// (encrypted RAM-only vault pages), **Manga App** (CBZ/ZIP/HTTP/local sources),
/// and **Backup Converter** previews can share the exact same reader widget.
abstract class ComicPageSource {
  String get title;
  int get pageCount;
  List<ComicPageMeta> get pages;
  List<ComicChapter> get chapters => const [];

  /// Loads raw encoded image bytes for [pageIndex] (or returns `null` when
  /// using a custom [buildPage] widget).
  Future<Uint8List?> loadPageBytes(int pageIndex);

  /// Optional custom widget builder (e.g. procedural art, cached texture, or
  /// encrypted memory image provider).
  Widget? buildPageWidget(BuildContext context, int pageIndex) => null;
}

/// Pure in-memory [ComicPageSource] handy for widget tests, previews, and
/// pre-decoded page collections.
class MemoryComicPageSource extends ComicPageSource {
  MemoryComicPageSource({
    required this.title,
    required this.pages,
    this.chapters = const [],
    this.bytesLoader,
    this.pageWidgetBuilder,
  });

  @override
  final String title;

  @override
  final List<ComicPageMeta> pages;

  @override
  final List<ComicChapter> chapters;

  final Future<Uint8List?> Function(int pageIndex)? bytesLoader;
  final Widget Function(BuildContext context, int pageIndex)? pageWidgetBuilder;

  @override
  int get pageCount => pages.length;

  @override
  Future<Uint8List?> loadPageBytes(int pageIndex) =>
      bytesLoader?.call(pageIndex) ?? Future.value(null);

  @override
  Widget? buildPageWidget(BuildContext context, int pageIndex) =>
      pageWidgetBuilder?.call(context, pageIndex);
}
