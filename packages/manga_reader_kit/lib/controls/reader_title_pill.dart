import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../source/comic_page_source.dart';

/// Approved floating `[Title ⌄]` Liquid Glass pill for the manga reader top bar
/// built on `liquid_glass_widgets`'s [GlassTitlePill] + [GlassMenuItem].
class ReaderTitlePill extends StatelessWidget {
  const ReaderTitlePill({
    super.key,
    required this.title,
    required this.currentPage,
    required this.totalPages,
    required this.isCurrentPageBookmarked,
    required this.bookmarks,
    required this.onToggleBookmarkCurrentPage,
    required this.onJumpToPage,
    this.chapters = const [],
    this.maxWidth = 240,
    this.clear = false,
  });

  final String title;
  final int currentPage;
  final int totalPages;
  final bool isCurrentPageBookmarked;
  final List<ComicPageBookmark> bookmarks;
  final VoidCallback onToggleBookmarkCurrentPage;
  final ValueChanged<int> onJumpToPage;
  final List<ComicChapter> chapters;
  final double maxWidth;
  final bool clear;

  @override
  Widget build(BuildContext context) {
    final colors = AdaptiveGlassColors.of(context);
    final labelPrimary = colors.labelPrimary;
    final labelSecondary = colors.labelSecondary;
    final labelTertiary = colors.labelTertiary;
    final accent = colors.accent;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: GlassTitlePill(
        title: title,
        clear: clear,
        popoverWidth: 276,
        popoverBorderRadius: 28,
        popoverBuilder: (ctx, close) => Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GlassMenuItem(
                title: isCurrentPageBookmarked
                    ? 'Remove Bookmark (Page ${currentPage + 1})'
                    : 'Bookmark Page ${currentPage + 1}',
                icon: GlassIcon.bookmark(
                  size: 16,
                  filled: isCurrentPageBookmarked,
                  color: isCurrentPageBookmarked ? accent : labelPrimary,
                ),
                isSelected: isCurrentPageBookmarked,
                onTap: () {
                  close();
                  onToggleBookmarkCurrentPage();
                },
              ),
              if (bookmarks.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                  child: Text(
                    'BOOKMARKS',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                      color: labelTertiary,
                    ),
                  ),
                ),
                for (final b in bookmarks.take(5))
                  GlassMenuItem(
                    title: b.title,
                    icon: GlassIcon.bookmark(
                      size: 14,
                      filled: true,
                      color: colors.accent,
                    ),
                    trailing: Text(
                      'p.${b.pageIndex + 1}',
                      style: TextStyle(
                        fontSize: 12,
                        color: labelSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    onTap: () {
                      close();
                      onJumpToPage(b.pageIndex);
                    },
                  ),
              ],
              if (chapters.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                  child: Text(
                    'CHAPTERS',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                      color: labelTertiary,
                    ),
                  ),
                ),
                for (final c in chapters.take(5))
                  GlassMenuItem(
                    title: c.title,
                    icon: GlassIcon.chapters(size: 15, color: labelSecondary),
                    trailing: Text(
                      '${c.pageCount}p',
                      style: TextStyle(
                        fontSize: 12,
                        color: labelTertiary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    onTap: () {
                      close();
                      onJumpToPage(c.startPageIndex);
                    },
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
