import 'package:dart_mappable/dart_mappable.dart';

part 'media_reader_models.mapper.dart';

@MappableClass()
class ComicReadingProgress with ComicReadingProgressMappable {
  const ComicReadingProgress({
    required this.pageIndex,
    required this.totalPages,
    this.readingDirection = 'rtl',
    this.layoutMode = 'auto',
    this.offsetFirstPage = true,
  });

  final int pageIndex;
  final int totalPages;
  final String readingDirection;
  final String layoutMode;
  final bool offsetFirstPage;
}

@MappableClass()
class MediaPlaybackProgress with MediaPlaybackProgressMappable {
  const MediaPlaybackProgress({
    required this.positionMilliseconds,
    required this.durationMilliseconds,
    this.playbackRate = 1.0,
    this.audioTrackId,
    this.primarySubtitleId,
    this.secondarySubtitleId,
    required this.lastOpenedAtMilliseconds,
  });

  final int positionMilliseconds;
  final int durationMilliseconds;
  final double playbackRate;
  final String? audioTrackId;
  final String? primarySubtitleId;
  final String? secondarySubtitleId;
  final int lastOpenedAtMilliseconds;

  double get positionSeconds => positionMilliseconds / 1000.0;
  double get durationSeconds => durationMilliseconds / 1000.0;
  double get fraction => durationMilliseconds <= 0
      ? 0.0
      : (positionMilliseconds / durationMilliseconds).clamp(0.0, 1.0);
}

@MappableClass()
class ComicPageEntry with ComicPageEntryMappable {
  const ComicPageEntry({
    required this.index,
    this.name = '',
    this.width,
    this.height,
  });

  final int index;
  final String name;
  final double? width;
  final double? height;
}

@MappableClass()
class ComicChapterEntry with ComicChapterEntryMappable {
  const ComicChapterEntry({required this.title, required this.startPageIndex});

  final String title;
  final int startPageIndex;
}

@MappableClass()
class ComicSessionManifest with ComicSessionManifestMappable {
  const ComicSessionManifest({
    required this.sessionId,
    this.title = 'Comic',
    this.format = 'CBZ',
    this.pageCount = 0,
    required this.pages,
    this.chapters = const [],
  });

  final String sessionId;
  final String title;
  final String format;
  final int pageCount;
  final List<ComicPageEntry> pages;
  final List<ComicChapterEntry> chapters;
}

/// Encrypted manga/comic page bookmark persisted in CRDT `.tmm` logs.
@MappableClass()
class VaultPageBookmark with VaultPageBookmarkMappable {
  const VaultPageBookmark({
    required this.id,
    required this.itemId,
    required this.pageIndex,
    this.chapterLabel,
    this.note,
    required this.updatedAt,
  });

  final String id;
  final String itemId;
  final int pageIndex;
  final String? chapterLabel;
  final String? note;
  final DateTime updatedAt;
}

/// Encrypted audio/video timestamp or A–B clip bookmark persisted in `.tmm`.
@MappableClass()
class VaultClipBookmark with VaultClipBookmarkMappable {
  const VaultClipBookmark({
    required this.id,
    required this.itemId,
    required this.startMs,
    this.endMs,
    required this.label,
    this.isLooping = false,
    required this.updatedAt,
  });

  final String id;
  final String itemId;
  final int startMs;
  final int? endMs;
  final String label;
  final bool isLooping;
  final DateTime updatedAt;

  double get startSeconds => startMs / 1000.0;
  double? get endSeconds => endMs == null ? null : endMs! / 1000.0;
  bool get isRange => endMs != null && endMs! > startMs;
}

/// Encrypted sidecar / imported / transcribed subtitle track descriptor.
@MappableClass()
class VaultSubtitleTrack with VaultSubtitleTrackMappable {
  const VaultSubtitleTrack({
    required this.subId,
    required this.itemId,
    required this.label,
    required this.languageCode,
    required this.format,
    required this.source,
  });

  final String subId;
  final String itemId;
  final String label;
  final String languageCode;
  final String format;
  final String source;
}
