import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter/foundation.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';

import '../../core/models/vault_models.dart';

part 'manga_reader_model.mapper.dart';

/// Value-equality family argument for [MangaReaderController].
@immutable
final class MangaReaderArgs {
  const MangaReaderArgs({required this.boxId, required this.item});

  final String boxId;
  final VaultItem item;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MangaReaderArgs &&
          other.boxId == boxId &&
          other.item.id == item.id;

  @override
  int get hashCode => Object.hash(boxId, item.id);
}

@MappableClass(
  generateMethods:
      GenerateMethods.copy | GenerateMethods.equals | GenerateMethods.stringify,
)
class MangaReaderState with MangaReaderStateMappable {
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
}
