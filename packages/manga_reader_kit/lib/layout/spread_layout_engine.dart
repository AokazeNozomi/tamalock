import 'dart:math' as math;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';

enum ReadingDirection {
  rtl('rtl', 'Right to Left (Manga)'),
  ltr('ltr', 'Left to Right (Comic)'),
  vertical('vertical', 'Vertical (Webtoon)');

  const ReadingDirection(this.wireValue, this.label);
  final String wireValue;
  final String label;

  static ReadingDirection fromWire(String value) {
    return ReadingDirection.values.firstWhere(
      (e) => e.wireValue == value,
      orElse: () => ReadingDirection.rtl,
    );
  }
}

enum PageLayoutMode {
  auto('auto', 'Auto (iPad Double)'),
  doublePage('double', 'Double Page'),
  singlePage('single', 'Single Page');

  const PageLayoutMode(this.wireValue, this.label);
  final String wireValue;
  final String label;

  static PageLayoutMode fromWire(String value) {
    return PageLayoutMode.values.firstWhere(
      (e) => e.wireValue == value,
      orElse: () => PageLayoutMode.auto,
    );
  }
}

enum ReaderBackdrop {
  pureBlack('Pure Black', 0xFF000000),
  obsidian('Obsidian', 0xFF0B0D12),
  sepia('Warm Paper', 0xFF1E1A15),
  light('Light', 0xFFF3F4F6);

  const ReaderBackdrop(this.label, this.colorValue);
  final String label;
  final int colorValue;
}

enum ReaderPageFilter {
  off('Off'),
  highContrast('High Contrast'),
  sepia('Sepia'),
  invert('Invert');

  const ReaderPageFilter(this.label);
  final String label;

  /// True-to-life 4x5 RGBA color matrix for `ColorFilter.matrix`, or `null` when off.
  List<double>? get colorMatrix => switch (this) {
    ReaderPageFilter.off => null,
    ReaderPageFilter.highContrast => const <double>[
      1.32, 0, 0, 0, -40,
      0, 1.32, 0, 0, -40,
      0, 0, 1.32, 0, -40,
      0, 0, 0, 1, 0,
    ],
    ReaderPageFilter.sepia => const <double>[
      0.92, 0.08, 0.02, 0, 10,
      0.04, 0.85, 0.03, 0, 2,
      0.01, 0.03, 0.72, 0, -10,
      0, 0, 0, 1, 0,
    ],
    ReaderPageFilter.invert => const <double>[
      -1, 0, 0, 0, 255,
      0, -1, 0, 0, 255,
      0, 0, -1, 0, 255,
      0, 0, 0, 1, 0,
    ],
  };
}

enum ReaderPageTurn {
  slide('Slide'),
  fade('Fade'),
  instant('Instant');

  const ReaderPageTurn(this.label);
  final String label;
}

enum ReaderTapZonePreset {
  standard('Default'),
  lShaped('L-Shaped'),
  edge('Edge'),
  off('Off');

  const ReaderTapZonePreset(this.label);
  final String label;
}

enum ReaderPillarbox {
  off('Off', 0.0),
  percent15('15%', 0.15),
  percent30('30%', 0.30);

  const ReaderPillarbox(this.label, this.insetFraction);
  final String label;
  final double insetFraction;
}

enum PageSplitHalf { left, right }

class ComicPageMeta {
  const ComicPageMeta({
    required this.index,
    required this.label,
    this.width,
    this.height,
    this.forceWideSpread = false,
  });

  final int index;
  final String label;
  final double? width;
  final double? height;

  /// Explicit user override (`Set as Wide Spread`) from single-page context menu.
  final bool forceWideSpread;

  bool get isWideSpread {
    if (forceWideSpread) return true;
    final w = width;
    final h = height;
    if (w == null || h == null || h <= 0) return false;
    return (w / h) > 1.15;
  }
}

class PageSpreadSlot {
  const PageSpreadSlot({
    required this.primaryIndex,
    this.secondaryIndex,
    this.isWideSpread = false,
    this.splitHalf,
  });

  final int primaryIndex;
  final int? secondaryIndex;
  final bool isWideSpread;
  final PageSplitHalf? splitHalf;

  bool get isDouble => secondaryIndex != null;

  List<int> get pageIndices =>
      secondaryIndex != null ? [primaryIndex, secondaryIndex!] : [primaryIndex];

  bool containsPage(int pageIndex) =>
      primaryIndex == pageIndex || secondaryIndex == pageIndex;

  String displayRange(int totalPages) {
    final p1 = primaryIndex + 1;
    if (secondaryIndex != null) {
      final p2 = secondaryIndex! + 1;
      return 'Pages $p1–$p2 / $totalPages';
    }
    if (isWideSpread) {
      return 'Spread $p1 / $totalPages';
    }
    return 'Page $p1 / $totalPages';
  }
}

class SpreadLayoutEngine {
  /// Resolves whether double-page spreads should be active for the current
  /// viewport & fold posture (Book Pose automatically prefers double-page).
  static bool shouldUseDoublePage({
    required PageLayoutMode layoutMode,
    required ReadingDirection direction,
    required double viewportWidth,
    required double viewportHeight,
    FoldPostureGeometry? fold,
  }) {
    if (direction == ReadingDirection.vertical) return false;
    switch (layoutMode) {
      case PageLayoutMode.singlePage:
        return false;
      case PageLayoutMode.doublePage:
        return true;
      case PageLayoutMode.auto:
        if (fold != null && fold.isBookHalfOpened) return true;
        return viewportWidth >= 700 && viewportWidth > viewportHeight * 0.95;
    }
  }

  /// Returns center gutter width between double-page spreads so Book-Pose
  /// vertical hinges align cleanly with the book spine.
  static double bookSpineGutterWidth(FoldPostureGeometry? fold) {
    if (fold != null && fold.isBookHalfOpened && fold.hingeBounds != null) {
      return math.max(8.0, fold.hingeBounds!.width);
    }
    return 0.0;
  }

  static List<PageSpreadSlot> buildSlots({
    required List<ComicPageMeta> pages,
    required bool doublePage,
    required bool offsetFirstPage,
    bool isolateWideSpreads = true,
    bool splitWidePages = false,
    ReadingDirection direction = ReadingDirection.rtl,
  }) {
    if (pages.isEmpty) return const [];
    if (!doublePage) {
      final result = <PageSpreadSlot>[];
      for (final p in pages) {
        if (splitWidePages && p.isWideSpread) {
          final firstHalf = direction == ReadingDirection.rtl
              ? PageSplitHalf.right
              : PageSplitHalf.left;
          final secondHalf = direction == ReadingDirection.rtl
              ? PageSplitHalf.left
              : PageSplitHalf.right;
          result.add(
            PageSpreadSlot(
              primaryIndex: p.index,
              isWideSpread: true,
              splitHalf: firstHalf,
            ),
          );
          result.add(
            PageSpreadSlot(
              primaryIndex: p.index,
              isWideSpread: true,
              splitHalf: secondHalf,
            ),
          );
        } else {
          result.add(
            PageSpreadSlot(primaryIndex: p.index, isWideSpread: p.isWideSpread),
          );
        }
      }
      return result;
    }

    final slots = <PageSpreadSlot>[];
    var i = 0;

    if (offsetFirstPage && pages.isNotEmpty) {
      slots.add(
        PageSpreadSlot(
          primaryIndex: pages[0].index,
          isWideSpread: pages[0].isWideSpread,
        ),
      );
      i = 1;
    }

    while (i < pages.length) {
      final first = pages[i];
      if (isolateWideSpreads && first.isWideSpread) {
        slots.add(
          PageSpreadSlot(primaryIndex: first.index, isWideSpread: true),
        );
        i += 1;
        continue;
      }

      if (i + 1 < pages.length) {
        final second = pages[i + 1];
        if (isolateWideSpreads && second.isWideSpread) {
          slots.add(PageSpreadSlot(primaryIndex: first.index));
          i += 1;
          continue;
        }
        slots.add(
          PageSpreadSlot(
            primaryIndex: first.index,
            secondaryIndex: second.index,
          ),
        );
        i += 2;
      } else {
        slots.add(PageSpreadSlot(primaryIndex: first.index));
        i += 1;
      }
    }

    return slots;
  }

  static int slotIndexForPage(List<PageSpreadSlot> slots, int pageIndex) {
    if (slots.isEmpty) return 0;
    for (var i = 0; i < slots.length; i++) {
      if (slots[i].containsPage(pageIndex)) return i;
    }
    return math.max(0, math.min(pageIndex, slots.length - 1));
  }
}
