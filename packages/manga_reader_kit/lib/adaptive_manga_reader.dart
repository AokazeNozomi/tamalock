import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'controls/book_leaf_scrubber.dart';
import 'controls/page_context_menu.dart';
import 'controls/reader_settings_controller.dart';
import 'controls/reader_settings_popover.dart';
import 'controls/reader_title_pill.dart';
import 'controls/tabletop_reader_deck.dart';
import 'controls/vertical_leaf_rail.dart';
import 'layout/spread_layout_engine.dart';
import 'overlays/page_overlay_slot.dart';
import 'source/comic_page_source.dart';

/// Drop-in adaptive Manga/Comic Reader shell shared across Tamalock, Manga App,
/// and Backup Converter previews.
///
/// Composes:
/// - Pluggable [ComicPageSource] (zero vault/storage dependency)
/// - `SpreadLayoutEngine` (RTL, LTR, Vertical Webtoon, Book-Pose gutter)
/// - Apple HIG top-left Back (`<`) button across all orientations & fold postures
/// - `[Title ⌄]` morphing Bookmarks pill + LG1 Single-Crystal Reader Settings
/// - `LiquidGlassBookLeafScrubber` + `LiquidGlassVerticalBookLeafRail`
/// - `TabletopReaderDeck` (`[Chapters | Bookmarks | Pages]` with 6-col pinch 4–8)
/// - Per-page `MangaPageContextMenuHost` & pluggable `MangaPageOverlayBuilder`
class AdaptiveMangaReader extends StatefulWidget {
  const AdaptiveMangaReader({
    super.key,
    required this.source,
    this.settingsController,
    this.initialPage = 0,
    this.initialDirection = ReadingDirection.rtl,
    this.initialLayoutMode = PageLayoutMode.auto,
    this.initialBackdrop = ReaderBackdrop.pureBlack,
    this.bookmarks = const [],
    this.wideSpreadPages,
    this.pageGridColumns = 6,
    this.deckTabIndex,
    this.onDeckTabChanged,
    this.onPageChanged,
    this.onToggleBookmark,
    this.onToggleWideSpread,
    this.onExportPage,
    this.onPageGridColumnsChanged,
    this.onClose,
    this.pageContextMenuBuilder,
    this.pageOverlayBuilder,
    this.bottomRightOverlayBuilder,
    this.bottomRightOverlayVisible = true,
    this.keepHudVisible = false,
    this.trailingActions = const [],
    this.postureOverride,
  });

  final ComicPageSource source;

  /// Optional external [ReaderSettingsController] for controlled persistence.
  /// When omitted, [AdaptiveMangaReader] creates and disposes an internal one.
  final ReaderSettingsController? settingsController;
  final int initialPage;
  final ReadingDirection initialDirection;
  final PageLayoutMode initialLayoutMode;
  final ReaderBackdrop initialBackdrop;
  final List<ComicPageBookmark> bookmarks;
  final Set<int>? wideSpreadPages;
  final int pageGridColumns;
  final int? deckTabIndex;
  final ValueChanged<int>? onDeckTabChanged;
  final ValueChanged<int>? onPageChanged;
  final ValueChanged<int>? onToggleBookmark;
  final ValueChanged<int>? onToggleWideSpread;
  final ValueChanged<int>? onExportPage;
  final ValueChanged<int>? onPageGridColumnsChanged;
  final VoidCallback? onClose;
  final PageContextMenuBuilder? pageContextMenuBuilder;
  final MangaPageOverlayBuilder? pageOverlayBuilder;

  /// Optional bottom-right floating overlay (e.g. `VisionActionPlatter` for
  /// `[Lasso | Live Text]`), docked cleanly above the bottom scrubber in
  /// Flat/Book Pose and inside the primary reader pane in Tabletop.
  final Widget Function(BuildContext context, double visibility)?
  bottomRightOverlayBuilder;

  /// Controls whether [bottomRightOverlayBuilder] is visible (e.g., hidden
  /// until VisionKit detects a liftable subject or selectable text on the
  /// active page).
  final bool bottomRightOverlayVisible;

  /// Keeps the bottom-right overlay visible even while the rest of the HUD
  /// hides (for example while VisionKit Subject Lift or Live Text is active).
  final bool keepHudVisible;
  final List<Widget> trailingActions;
  final FoldPostureGeometry? postureOverride;

  @override
  State<AdaptiveMangaReader> createState() => _AdaptiveMangaReaderState();
}

class _AdaptiveMangaReaderState extends State<AdaptiveMangaReader> {
  late int _currentPage = widget.initialPage.clamp(
    0,
    (widget.source.pageCount - 1).clamp(0, 1 << 20),
  );
  ReaderSettingsController? _internalSettings;
  ScrollController? _verticalScrollController;
  bool _hudVisible = true;
  final Set<int> _wideSpreadOverrides = {};

  ScrollController get _verticalController =>
      _verticalScrollController ??= ScrollController();

  ReaderSettingsController get _settingsController =>
      widget.settingsController ??
      (_internalSettings ??= ReaderSettingsController(
        ReaderSettings(
          direction: widget.initialDirection,
          layoutMode: widget.initialLayoutMode,
          backdrop: widget.initialBackdrop,
        ),
      ));

  @override
  void didUpdateWidget(covariant AdaptiveMangaReader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settingsController == null &&
        widget.settingsController != null) {
      _internalSettings?.dispose();
      _internalSettings = null;
    }
    final maxIdx = (widget.source.pageCount - 1).clamp(0, 1 << 20);
    if (oldWidget.initialPage != widget.initialPage) {
      _currentPage = widget.initialPage.clamp(0, maxIdx);
    } else if (_currentPage > maxIdx) {
      _currentPage = maxIdx;
    }
  }

  @override
  void dispose() {
    _verticalScrollController?.dispose();
    _internalSettings?.dispose();
    super.dispose();
  }

  bool _isBookmarked(int pageIndex) =>
      widget.bookmarks.any((b) => b.pageIndex == pageIndex);

  void _jumpToPage(int index) {
    final clamped = index.clamp(0, (widget.source.pageCount - 1).clamp(0, 1 << 20));
    if (clamped == _currentPage) return;
    setState(() => _currentPage = clamped);
    widget.onPageChanged?.call(clamped);
  }

  void _stepSlot(List<PageSpreadSlot> slots, int activeSlotIndex, int delta) {
    if (slots.isEmpty) return;
    final nextSlot = (activeSlotIndex + delta).clamp(0, slots.length - 1);
    if (nextSlot == activeSlotIndex) return;
    _jumpToPage(slots[nextSlot].primaryIndex);
  }

  void _handleStageTapUp(
    TapUpDetails details,
    Size stageSize,
    ReaderSettings settings,
    List<PageSpreadSlot> slots,
    int activeSlotIndex,
  ) {
    if (settings.tapZonePreset == ReaderTapZonePreset.off ||
        settings.direction == ReadingDirection.vertical) {
      setState(() => _hudVisible = !_hudVisible);
      return;
    }

    final nx = stageSize.width > 0
        ? (details.localPosition.dx / stageSize.width).clamp(0.0, 1.0)
        : 0.5;
    final ny = stageSize.height > 0
        ? (details.localPosition.dy / stageSize.height).clamp(0.0, 1.0)
        : 0.5;

    final mirrored =
        (settings.direction == ReadingDirection.ltr) ^ settings.invertTapZones;
    final effX = mirrored ? (1.0 - nx) : nx;

    int delta = 0;
    switch (settings.tapZonePreset) {
      case ReaderTapZonePreset.standard:
        if (effX < 0.34) {
          delta = 1;
        } else if (effX > 0.66) {
          delta = -1;
        }
      case ReaderTapZonePreset.lShaped:
        if (effX < 0.30 || ny > 0.66) {
          delta = 1;
        } else if (effX > 0.66 && ny <= 0.66) {
          delta = -1;
        }
      case ReaderTapZonePreset.edge:
        if (effX < 0.20) {
          delta = 1;
        } else if (effX > 0.80) {
          delta = -1;
        }
      case ReaderTapZonePreset.off:
        break;
    }

    if (delta == 0) {
      setState(() => _hudVisible = !_hudVisible);
    } else {
      _stepSlot(slots, activeSlotIndex, delta);
    }
  }

  double _pillarboxInset(ReaderPillarbox pillarbox, double viewportWidth) {
    if (viewportWidth < 520) return 0.0;
    return viewportWidth * pillarbox.insetFraction * 0.5;
  }

  Set<int> get _effectiveWideSpreads =>
      widget.wideSpreadPages ?? _wideSpreadOverrides;

  void _toggleWideSpread(int pageIndex) {
    if (widget.onToggleWideSpread != null) {
      widget.onToggleWideSpread!(pageIndex);
      return;
    }
    setState(() {
      if (_wideSpreadOverrides.contains(pageIndex)) {
        _wideSpreadOverrides.remove(pageIndex);
      } else {
        _wideSpreadOverrides.add(pageIndex);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = _settingsController;
    return ValueListenableBuilder<ReaderSettings>(
      valueListenable: controller,
      builder: (context, settings, _) {
        final screenSize = MediaQuery.sizeOf(context);
        final viewPadding = MediaQuery.paddingOf(context);
        final fold = widget.postureOverride ?? FoldPostureGeometry.of(context);
        final pagesMeta = [
          for (final p in widget.source.pages)
            ComicPageMeta(
              index: p.index,
              label: p.label,
              width: p.width,
              height: p.height,
              forceWideSpread:
                  p.forceWideSpread || _effectiveWideSpreads.contains(p.index),
            ),
        ];

        final doublePage = SpreadLayoutEngine.shouldUseDoublePage(
          layoutMode: settings.layoutMode,
          direction: settings.direction,
          viewportWidth: screenSize.width,
          viewportHeight: screenSize.height,
          fold: fold,
        );
        final slots = SpreadLayoutEngine.buildSlots(
          pages: pagesMeta,
          doublePage: doublePage,
          offsetFirstPage: settings.separateCover,
          splitWidePages: settings.splitWidePages,
          direction: settings.direction,
        );
        final activeSlotIndex = SpreadLayoutEngine.slotIndexForPage(
          slots,
          _currentPage,
        );
        final activeSlot = slots.isNotEmpty ? slots[activeSlotIndex] : null;
        final reversed = settings.direction == ReadingDirection.rtl;
        final isVertical = settings.direction == ReadingDirection.vertical;
        final isLightBackdrop = settings.backdrop == ReaderBackdrop.light;
        final pillarInset = _pillarboxInset(
          settings.pillarbox,
          screenSize.width,
        );

        final Widget stageContent;
        if (isVertical) {
          stageContent = NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n is ScrollUpdateNotification &&
                  widget.source.pageCount > 1 &&
                  n.metrics.maxScrollExtent > 0) {
                final frac = (n.metrics.pixels / n.metrics.maxScrollExtent)
                    .clamp(0.0, 1.0);
                final idx = (frac * (widget.source.pageCount - 1)).round();
                if (idx != _currentPage) {
                  setState(() => _currentPage = idx);
                  widget.onPageChanged?.call(idx);
                }
              }
              return false;
            },
            child: ListView.builder(
              controller: _verticalController,
              padding: EdgeInsets.symmetric(horizontal: pillarInset),
              itemCount: widget.source.pageCount,
              itemBuilder: (ctx, pageIndex) => _MangaSinglePageView(
                source: widget.source,
                pageIndex: pageIndex,
                isDoublePageMode: false,
                isBookmarked: _isBookmarked(pageIndex),
                isWideSpread: _effectiveWideSpreads.contains(pageIndex),
                pageFilter: settings.pageFilter,
                cropBorders: settings.cropBorders,
                splitHalf: null,
                pageOverlayBuilder: widget.pageOverlayBuilder,
                pageContextMenuBuilder: widget.pageContextMenuBuilder,
                onToggleBookmark: widget.onToggleBookmark,
                onToggleWideSpread: _toggleWideSpread,
                onExportPage: widget.onExportPage,
              ),
            ),
          );
        } else {
          final pageStage = Padding(
            padding: EdgeInsets.symmetric(horizontal: pillarInset),
            child: _MangaPageStage(
              key: ValueKey<String>(
                'slot_${activeSlotIndex}_${activeSlot?.splitHalf?.name ?? 'full'}',
              ),
              source: widget.source,
              activeSlot: activeSlot,
              doublePage: doublePage,
              reversed: reversed,
              gutter: SpreadLayoutEngine.bookSpineGutterWidth(fold),
              pageFilter: settings.pageFilter,
              cropBorders: settings.cropBorders,
              bookmarks: widget.bookmarks,
              wideSpreadOverrides: _effectiveWideSpreads,
              pageOverlayBuilder: widget.pageOverlayBuilder,
              pageContextMenuBuilder: widget.pageContextMenuBuilder,
              onToggleBookmark: widget.onToggleBookmark,
              onToggleWideSpread: _toggleWideSpread,
              onExportPage: widget.onExportPage,
            ),
          );
          stageContent = settings.pageTurn == ReaderPageTurn.instant
              ? pageStage
              : AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  transitionBuilder: (child, anim) {
                    if (settings.pageTurn == ReaderPageTurn.fade) {
                      return FadeTransition(opacity: anim, child: child);
                    }
                    final offset = Tween<Offset>(
                      begin: Offset(reversed ? -0.04 : 0.04, 0),
                      end: Offset.zero,
                    ).animate(CurvedAnimation(
                      parent: anim,
                      curve: Curves.easeOutCubic,
                    ));
                    return FadeTransition(
                      opacity: anim,
                      child: SlideTransition(position: offset, child: child),
                    );
                  },
                  child: pageStage,
                );
        }

        final readerPane = LayoutBuilder(
          builder: (ctx, stageBox) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) => _handleStageTapUp(
              details,
              stageBox.biggest,
              settings,
              slots,
              activeSlotIndex,
            ),
            onHorizontalDragEnd: isVertical
                ? null
                : (details) {
                    final vx = details.primaryVelocity ?? 0;
                    if (vx.abs() < 180) return;
                    final swipeForward = reversed ? vx > 0 : vx < 0;
                    _stepSlot(slots, activeSlotIndex, swipeForward ? 1 : -1);
                  },
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: Color(settings.backdrop.colorValue)),
                Positioned.fill(child: stageContent),
                Positioned(
                  top: viewPadding.top + 8,
                  left: 14,
                  right: 14,
                  child: _ReaderTopHudBar(
                    hudVisible: _hudVisible,
                    isLightBackdrop: isLightBackdrop,
                    title: widget.source.title,
                    currentPage: _currentPage,
                    totalPages: widget.source.pageCount,
                    isCurrentPageBookmarked: _isBookmarked(_currentPage),
                    bookmarks: widget.bookmarks,
                    chapters: widget.source.chapters,
                    trailingActions: widget.trailingActions,
                    settingsController: controller,
                    onClose: widget.onClose,
                    onToggleBookmarkCurrentPage: () =>
                        widget.onToggleBookmark?.call(_currentPage),
                    onJumpToPage: _jumpToPage,
                  ),
                ),
                if (!fold.isTabletop && !isVertical && slots.isNotEmpty)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: viewPadding.bottom + 14,
                    child: _ReaderBottomScrubberOverlay(
                      hudVisible: _hudVisible,
                      source: widget.source,
                      slots: slots,
                      activeSlotIndex: activeSlotIndex,
                      reversed: reversed,
                      onJumpToPage: _jumpToPage,
                    ),
                  ),
                if (!fold.isTabletop && isVertical && widget.source.pageCount > 0)
                  Positioned(
                    top: viewPadding.top + 72,
                    bottom: viewPadding.bottom + 24,
                    right: 8,
                    child: GlassMaterialize(
                      visible: _hudVisible,
                      scaleFrom: 1.04,
                      maintainState: false,
                      child: LiquidGlassVerticalBookLeafRail(
                        totalPages: widget.source.pageCount,
                        currentIndex: _currentPage,
                        onPageChanged: (idx) {
                          _jumpToPage(idx);
                          if (_verticalController.hasClients &&
                              widget.source.pageCount > 1) {
                            final maxExt =
                                _verticalController.position.maxScrollExtent;
                            final target =
                                (idx / (widget.source.pageCount - 1)) * maxExt;
                            _verticalController.jumpTo(
                              target.clamp(0.0, maxExt),
                            );
                          }
                        },
                        pagePreviewBuilder: (c, pageIndex) =>
                            widget.source.buildPageWidget(c, pageIndex) ??
                            ColoredBox(
                              color: const Color(0xFF1A1C24),
                              child: Center(
                                child: Text(
                                  '${pageIndex + 1}',
                                  style: const TextStyle(color: Colors.white70),
                                ),
                              ),
                            ),
                      ),
                    ),
                  ),
                if (settings.alwaysShowPageNumber &&
                    !_hudVisible &&
                    widget.source.pageCount > 0)
                  Positioned(
                    bottom: viewPadding.bottom + 10,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: Center(
                        child: Text(
                          '${_currentPage + 1} / ${widget.source.pageCount}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isLightBackdrop
                                ? const Color(0xB81C1C1E)
                                : const Color(0xC8FFFFFF),
                            fontFeatures: const [FontFeature.tabularFigures()],
                            shadows: isLightBackdrop
                                ? null
                                : const [
                                    Shadow(
                                      color: Color(0x99000000),
                                      blurRadius: 6,
                                    ),
                                  ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (widget.bottomRightOverlayBuilder != null)
                  Positioned(
                    right: 14,
                    bottom: fold.isTabletop
                        ? 12
                        : viewPadding.bottom + (slots.isNotEmpty ? 72 : 16),
                    child: GlassMaterialize(
                      visible:
                          (_hudVisible || widget.keepHudVisible) &&
                          widget.bottomRightOverlayVisible,
                      scaleFrom: 1.04,
                      maintainState: false,
                      child: widget.bottomRightOverlayBuilder!(context, 1.0),
                    ),
                  ),
              ],
            ),
          ),
        );

        final backdropColor = Color(settings.backdrop.colorValue);
        if (!fold.isTabletop) {
          return Scaffold(backgroundColor: backdropColor, body: readerPane);
        }

        return Scaffold(
          backgroundColor: backdropColor,
          body: HingeSplitDeckLayout(
            postureOverride: fold,
            primaryPane: readerPane,
            secondaryDeck: TabletopReaderDeck(
              chapters: widget.source.chapters,
              bookmarks: widget.bookmarks,
              pageCount: widget.source.pageCount,
              currentPage: _currentPage,
              pageGridColumns: widget.pageGridColumns,
              tabIndex: widget.deckTabIndex,
              onTabChanged: widget.onDeckTabChanged,
              onPageGridColumnsChanged: widget.onPageGridColumnsChanged,
              isCurrentPageBookmarked: _isBookmarked(_currentPage),
              onToggleBookmarkCurrentPage: widget.onToggleBookmark != null
                  ? () => widget.onToggleBookmark!(_currentPage)
                  : null,
              onJumpToPage: _jumpToPage,
              pageThumbBuilder: (ctx, pageIndex) =>
                  widget.source.buildPageWidget(ctx, pageIndex) ??
                  ColoredBox(
                    color: const Color(0xFF1A1C24),
                    child: Center(
                      child: Text(
                        '${pageIndex + 1}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ),
            ),
          ),
        );
      },
    );
  }
}

class _MangaPageStage extends StatelessWidget {
  const _MangaPageStage({
    super.key,
    required this.source,
    required this.activeSlot,
    required this.doublePage,
    required this.reversed,
    required this.gutter,
    required this.pageFilter,
    required this.cropBorders,
    required this.bookmarks,
    required this.wideSpreadOverrides,
    required this.onToggleWideSpread,
    this.pageOverlayBuilder,
    this.pageContextMenuBuilder,
    this.onToggleBookmark,
    this.onExportPage,
  });

  final ComicPageSource source;
  final PageSpreadSlot? activeSlot;
  final bool doublePage;
  final bool reversed;
  final double gutter;
  final ReaderPageFilter pageFilter;
  final bool cropBorders;
  final List<ComicPageBookmark> bookmarks;
  final Set<int> wideSpreadOverrides;
  final MangaPageOverlayBuilder? pageOverlayBuilder;
  final PageContextMenuBuilder? pageContextMenuBuilder;
  final ValueChanged<int>? onToggleBookmark;
  final ValueChanged<int> onToggleWideSpread;
  final ValueChanged<int>? onExportPage;

  bool _isBookmarked(int pageIndex) =>
      bookmarks.any((b) => b.pageIndex == pageIndex);

  @override
  Widget build(BuildContext context) {
    final slot = activeSlot;
    if (slot == null) {
      return const Center(
        child: Text('No pages', style: TextStyle(color: Colors.white54)),
      );
    }

    if (!slot.isDouble) {
      return _MangaSinglePageView(
        source: source,
        pageIndex: slot.primaryIndex,
        isDoublePageMode: doublePage,
        isBookmarked: _isBookmarked(slot.primaryIndex),
        isWideSpread: wideSpreadOverrides.contains(slot.primaryIndex),
        pageFilter: pageFilter,
        cropBorders: cropBorders,
        splitHalf: slot.splitHalf,
        pageOverlayBuilder: pageOverlayBuilder,
        pageContextMenuBuilder: pageContextMenuBuilder,
        onToggleBookmark: onToggleBookmark,
        onToggleWideSpread: onToggleWideSpread,
        onExportPage: onExportPage,
      );
    }

    final leftIdx = reversed ? slot.secondaryIndex! : slot.primaryIndex;
    final rightIdx = reversed ? slot.primaryIndex : slot.secondaryIndex!;
    return Row(
      children: [
        Expanded(
          child: _MangaSinglePageView(
            source: source,
            pageIndex: leftIdx,
            isDoublePageMode: true,
            isBookmarked: _isBookmarked(leftIdx),
            isWideSpread: wideSpreadOverrides.contains(leftIdx),
            pageFilter: pageFilter,
            cropBorders: cropBorders,
            splitHalf: null,
            pageOverlayBuilder: pageOverlayBuilder,
            pageContextMenuBuilder: pageContextMenuBuilder,
            onToggleBookmark: onToggleBookmark,
            onToggleWideSpread: onToggleWideSpread,
            onExportPage: onExportPage,
          ),
        ),
        if (gutter > 0) SizedBox(width: gutter),
        Expanded(
          child: _MangaSinglePageView(
            source: source,
            pageIndex: rightIdx,
            isDoublePageMode: true,
            isBookmarked: _isBookmarked(rightIdx),
            isWideSpread: wideSpreadOverrides.contains(rightIdx),
            pageFilter: pageFilter,
            cropBorders: cropBorders,
            splitHalf: null,
            pageOverlayBuilder: pageOverlayBuilder,
            pageContextMenuBuilder: pageContextMenuBuilder,
            onToggleBookmark: onToggleBookmark,
            onToggleWideSpread: onToggleWideSpread,
            onExportPage: onExportPage,
          ),
        ),
      ],
    );
  }
}

class _MangaSinglePageView extends StatelessWidget {
  const _MangaSinglePageView({
    required this.source,
    required this.pageIndex,
    required this.isDoublePageMode,
    required this.isBookmarked,
    required this.isWideSpread,
    required this.pageFilter,
    required this.cropBorders,
    required this.splitHalf,
    required this.onToggleWideSpread,
    this.pageOverlayBuilder,
    this.pageContextMenuBuilder,
    this.onToggleBookmark,
    this.onExportPage,
  });

  final ComicPageSource source;
  final int pageIndex;
  final bool isDoublePageMode;
  final bool isBookmarked;
  final bool isWideSpread;
  final ReaderPageFilter pageFilter;
  final bool cropBorders;
  final PageSplitHalf? splitHalf;
  final MangaPageOverlayBuilder? pageOverlayBuilder;
  final PageContextMenuBuilder? pageContextMenuBuilder;
  final ValueChanged<int>? onToggleBookmark;
  final ValueChanged<int> onToggleWideSpread;
  final ValueChanged<int>? onExportPage;

  @override
  Widget build(BuildContext context) {
    Widget art =
        source.buildPageWidget(context, pageIndex) ??
        Center(
          child: Text(
            'Page ${pageIndex + 1}',
            style: const TextStyle(color: Colors.white70, fontSize: 16),
          ),
        );

    if (splitHalf != null) {
      art = ClipRect(
        child: Align(
          alignment: splitHalf == PageSplitHalf.left
              ? Alignment.centerLeft
              : Alignment.centerRight,
          widthFactor: 0.5,
          child: art,
        ),
      );
    }

    if (cropBorders) {
      art = ClipRect(child: Transform.scale(scale: 1.06, child: art));
    }

    final matrix = pageFilter.colorMatrix;
    final filtered = matrix != null
        ? ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: art)
        : art;

    final withOverlay = PageOverlaySlot(
      pageIndex: pageIndex,
      page: filtered,
      overlayBuilder: pageOverlayBuilder,
    );

    return MangaPageContextMenuHost(
      pageIndex: pageIndex,
      isDoublePageMode: isDoublePageMode,
      isBookmarked: isBookmarked,
      isWideSpread: isWideSpread,
      onToggleBookmark: onToggleBookmark != null
          ? () => onToggleBookmark!(pageIndex)
          : null,
      onToggleWideSpread: () => onToggleWideSpread(pageIndex),
      onExportPage: onExportPage != null
          ? () => onExportPage!(pageIndex)
          : null,
      nativeBuilder: pageContextMenuBuilder,
      child: withOverlay,
    );
  }
}

class _ReaderTopHudBar extends StatelessWidget {
  const _ReaderTopHudBar({
    required this.hudVisible,
    required this.isLightBackdrop,
    required this.title,
    required this.currentPage,
    required this.totalPages,
    required this.isCurrentPageBookmarked,
    required this.bookmarks,
    required this.chapters,
    required this.trailingActions,
    required this.settingsController,
    required this.onToggleBookmarkCurrentPage,
    required this.onJumpToPage,
    this.onClose,
  });

  final bool hudVisible;
  final bool isLightBackdrop;
  final String title;
  final int currentPage;
  final int totalPages;
  final bool isCurrentPageBookmarked;
  final List<ComicPageBookmark> bookmarks;
  final List<ComicChapter> chapters;
  final List<Widget> trailingActions;
  final ReaderSettingsController settingsController;
  final VoidCallback? onClose;
  final VoidCallback onToggleBookmarkCurrentPage;
  final ValueChanged<int> onJumpToPage;

  @override
  Widget build(BuildContext context) {
    final chromeFg = isLightBackdrop
        ? const Color(0xFF1C1C1E)
        : Colors.white;
    return GlassMaterialize(
      visible: hudVisible,
      scaleFrom: 1.04,
      maintainState: false,
      child: AdaptiveLiquidGlassLayer(
        quality: GlassQuality.premium,
        blendAmount: 24.0,
        child: Row(
          children: [
            GlassIconButton(
              semanticLabel: 'Back',
              quality: GlassQuality.premium,
              icon: GlassIcon.chevronLeft(size: 18, color: chromeFg),
              onPressed: onClose ?? () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: ReaderTitlePill(
                  title: title,
                  clear: !isLightBackdrop,
                  currentPage: currentPage,
                  totalPages: totalPages,
                  isCurrentPageBookmarked: isCurrentPageBookmarked,
                  bookmarks: bookmarks,
                  chapters: chapters,
                  onToggleBookmarkCurrentPage: onToggleBookmarkCurrentPage,
                  onJumpToPage: onJumpToPage,
                ),
              ),
            ),
            const SizedBox(width: 6),
            ...trailingActions,
            GlassPopover(
              popoverWidth: 316,
              popoverBorderRadius: 34,
              semanticLabel: 'Reader Settings',
              triggerBuilder: (_, toggle) => GlassIconButton(
                semanticLabel: 'Reader Settings',
                quality: GlassQuality.premium,
                icon: GlassIcon.sliders(size: 18, color: chromeFg),
                onPressed: toggle,
              ),
              contentBuilder: (_, _) => InheritedGlassSurfaceStyle(
                surfaceStyle: GlassSurfaceStyle.solid,
                child: ReaderSettingsPopoverContent.controlled(
                  controller: settingsController,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReaderBottomScrubberOverlay extends StatelessWidget {
  const _ReaderBottomScrubberOverlay({
    required this.hudVisible,
    required this.source,
    required this.slots,
    required this.activeSlotIndex,
    required this.reversed,
    required this.onJumpToPage,
  });

  final bool hudVisible;
  final ComicPageSource source;
  final List<PageSpreadSlot> slots;
  final int activeSlotIndex;
  final bool reversed;
  final ValueChanged<int> onJumpToPage;

  @override
  Widget build(BuildContext context) {
    return GlassMaterialize(
      visible: hudVisible,
      scaleFrom: 1.04,
      maintainState: false,
      child: LiquidGlassBookLeafScrubber(
        slots: [
          for (final s in slots)
            LiquidGlassBookLeafSlot(
              primaryIndex: s.primaryIndex,
              secondaryIndex: s.secondaryIndex,
              isWideSpread: s.isWideSpread,
            ),
        ],
        activeSlotIndex: activeSlotIndex,
        totalPages: source.pageCount,
        reversed: reversed,
        onSlotChanged: (idx) {
          if (idx >= 0 && idx < slots.length) {
            onJumpToPage(slots[idx].primaryIndex);
          }
        },
        pagePreviewBuilder: (ctx, pageIndex) =>
            source.buildPageWidget(ctx, pageIndex) ??
            ColoredBox(
              color: const Color(0xFF1A1C24),
              child: Center(
                child: Text(
                  '${pageIndex + 1}',
                  style: const TextStyle(color: Colors.white70),
                ),
              ),
            ),
      ),
    );
  }
}
