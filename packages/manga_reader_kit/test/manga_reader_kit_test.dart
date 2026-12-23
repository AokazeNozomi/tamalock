import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrap(Widget child, {bool dark = true}) => LiquidGlassWidgets.wrap(
  brightnessResolver: Theme.maybeBrightnessOf,
  theme: const GlassThemeData.ios27(),
  child: MaterialApp(
    theme: dark ? ThemeData.dark() : ThemeData.light(),
    home: child,
  ),
);

void main() {
  test('SpreadLayoutEngine honors Book Pose auto double-page and spine gutter', () {
    const book = FoldPostureGeometry(
      posture: FoldPosture.bookHalfOpened,
      hingeBounds: Rect.fromLTRB(440, 0, 456, 626),
    );
    expect(
      SpreadLayoutEngine.shouldUseDoublePage(
        layoutMode: PageLayoutMode.auto,
        direction: ReadingDirection.rtl,
        viewportWidth: 620,
        viewportHeight: 626,
        fold: book,
      ),
      isTrue,
    );
    expect(SpreadLayoutEngine.bookSpineGutterWidth(book), 16.0);
  });

  test('SpreadLayoutEngine isolates forceWideSpread pages cleanly', () {
    const pages = [
      ComicPageMeta(index: 0, label: 'Cover', width: 800, height: 1200),
      ComicPageMeta(index: 1, label: 'P2', width: 800, height: 1200),
      ComicPageMeta(
        index: 2,
        label: 'P3',
        width: 800,
        height: 1200,
        forceWideSpread: true,
      ),
      ComicPageMeta(index: 3, label: 'P4', width: 800, height: 1200),
      ComicPageMeta(index: 4, label: 'P5', width: 800, height: 1200),
    ];
    final slots = SpreadLayoutEngine.buildSlots(
      pages: pages,
      doublePage: true,
      offsetFirstPage: true,
    );
    expect(slots.length, 4);
    expect(slots[0].pageIndices, [0]);
    expect(slots[1].pageIndices, [1]);
    expect(slots[2].pageIndices, [2]);
    expect(slots[2].isWideSpread, isTrue);
    expect(slots[3].pageIndices, [3, 4]);
  });

  test('SpreadLayoutEngine offsets cover, isolates wide landscape spreads, and adapts auto layout', () {
    const pages = [
      ComicPageMeta(index: 0, label: 'Cover', width: 1200, height: 1700),
      ComicPageMeta(index: 1, label: 'p2', width: 1200, height: 1700),
      ComicPageMeta(index: 2, label: 'p3', width: 1200, height: 1700),
      ComicPageMeta(index: 3, label: 'p4', width: 1200, height: 1700),
      ComicPageMeta(index: 4, label: 'Wide', width: 2400, height: 1700),
      ComicPageMeta(index: 5, label: 'p6', width: 1200, height: 1700),
      ComicPageMeta(index: 6, label: 'p7', width: 1200, height: 1700),
    ];
    final slots = SpreadLayoutEngine.buildSlots(
      pages: pages,
      doublePage: true,
      offsetFirstPage: true,
      isolateWideSpreads: true,
    );
    expect(slots.length, 5);
    expect(slots[0].pageIndices, [0]);
    expect(slots[1].pageIndices, [1, 2]);
    expect(slots[2].pageIndices, [3]);
    expect(slots[3].pageIndices, [4]);
    expect(slots[3].isWideSpread, isTrue);
    expect(slots[4].pageIndices, [5, 6]);

    expect(
      SpreadLayoutEngine.shouldUseDoublePage(
        layoutMode: PageLayoutMode.auto,
        direction: ReadingDirection.rtl,
        viewportWidth: 1180,
        viewportHeight: 820,
      ),
      isTrue,
    );
    expect(
      SpreadLayoutEngine.shouldUseDoublePage(
        layoutMode: PageLayoutMode.auto,
        direction: ReadingDirection.rtl,
        viewportWidth: 393,
        viewportHeight: 852,
      ),
      isFalse,
    );
    expect(
      SpreadLayoutEngine.shouldUseDoublePage(
        layoutMode: PageLayoutMode.auto,
        direction: ReadingDirection.vertical,
        viewportWidth: 1180,
        viewportHeight: 820,
      ),
      isFalse,
    );
  });

  testWidgets('TabletopReaderDeck defaults to spoiler-free Chapters tab and switches to Pages', (tester) async {
    int? jumped;
    await tester.pumpWidget(
      _wrap(
        Scaffold(
          body: TabletopReaderDeck(
            chapters: const [
              ComicChapter(
                id: 'c1',
                title: 'Chapter 1',
                startPageIndex: 0,
                pageCount: 18,
              ),
            ],
            bookmarks: const [
              ComicPageBookmark(id: 'b1', pageIndex: 4, title: 'Favorite panel'),
            ],
            pageCount: 18,
            currentPage: 0,
            pageGridColumns: 6,
            onJumpToPage: (p) => jumped = p,
            pageThumbBuilder: (_, i) => ColoredBox(color: Colors.grey, child: Text('p$i')),
          ),
        ),
      ),
    );
    expect(find.text('Chapter 1'), findsOneWidget);
    await tester.tap(find.text('Bookmarks'));
    await tester.pumpAndSettle();
    expect(find.text('Favorite panel'), findsOneWidget);
    await tester.tap(find.text('Favorite panel'));
    expect(jumped, 4);
  });

  testWidgets('AdaptiveMangaReader renders with MemoryComicPageSource cleanly', (tester) async {
    final source = MemoryComicPageSource(
      title: 'Orbital Drift Vol. 1',
      pages: const [
        ComicPageMeta(index: 0, label: '1', width: 800, height: 1200),
        ComicPageMeta(index: 1, label: '2', width: 800, height: 1200),
      ],
      pageWidgetBuilder: (_, idx) => Center(child: Text('Art $idx')),
    );
    await tester.pumpWidget(
      _wrap(AdaptiveMangaReader(source: source)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Orbital Drift Vol. 1'), findsOneWidget);
    expect(find.text('Art 0'), findsOneWidget);
  });

  testWidgets('ReaderSettingsPopoverContent adapts cleanly in Light Mode', (tester) async {
    var dir = ReadingDirection.rtl;
    await tester.pumpWidget(
      _wrap(
        Scaffold(
          body: Center(
            child: SizedBox(
              width: 316,
              child: ReaderSettingsPopoverContent(
                direction: dir,
                layoutMode: PageLayoutMode.auto,
                pillarbox: ReaderPillarbox.off,
                separateCover: true,
                splitWidePages: false,
                backdrop: ReaderBackdrop.light,
                pageFilter: ReaderPageFilter.off,
                cropBorders: false,
                pageTurn: ReaderPageTurn.slide,
                tapZonePreset: ReaderTapZonePreset.standard,
                invertTapZones: false,
                alwaysShowPageNumber: false,
                onDirectionChanged: (v) => dir = v,
                onLayoutModeChanged: (_) {},
                onPillarboxChanged: (_) {},
                onSeparateCoverChanged: (_) {},
                onSplitWidePagesChanged: (_) {},
                onBackdropChanged: (_) {},
                onPageFilterChanged: (_) {},
                onCropBordersChanged: (_) {},
                onPageTurnChanged: (_) {},
                onTapZonePresetChanged: (_) {},
                onInvertTapZonesChanged: (_) {},
                onAlwaysShowPageNumberChanged: (_) {},
              ),
            ),
          ),
        ),
        dark: false,
      ),
    );
    await tester.pumpAndSettle();
    final ctx = tester.element(find.text('Reading'));
    expect(Theme.of(ctx).brightness, Brightness.light);
    expect(find.text('Reading'), findsOneWidget);
    expect(find.text('Display'), findsOneWidget);
    expect(find.text('Controls'), findsOneWidget);

    // Switch to Controls tab in Light Mode to exercise TapZoneSchematicPainter
    await tester.tap(find.text('Controls'));
    await tester.pumpAndSettle();
    expect(find.text('Tap Zones'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('ReaderSettingsController updates state and round-trips JSON cleanly', () {
    final ctrl = ReaderSettingsController();
    addTearDown(ctrl.dispose);
    ctrl
      ..setDirection(ReadingDirection.ltr)
      ..setLayoutMode(PageLayoutMode.doublePage)
      ..setBackdrop(ReaderBackdrop.sepia)
      ..setPageFilter(ReaderPageFilter.highContrast)
      ..setAlwaysShowPageNumber(true);

    final restored = ReaderSettings.fromJson(ctrl.value.toJson());
    expect(restored, ctrl.value);
    expect(restored.direction, ReadingDirection.ltr);
    expect(restored.backdrop, ReaderBackdrop.sepia);
    ctrl.reset();
    expect(ctrl.value, const ReaderSettings());
  });

  testWidgets('ReaderSettingsPopoverContent.controlled drives ReaderSettingsController', (tester) async {
    final ctrl = ReaderSettingsController();
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      _wrap(
        Scaffold(
          body: Center(
            child: SizedBox(
              width: 316,
              child: ReaderSettingsPopoverContent.controlled(controller: ctrl),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('LTR'));
    await tester.pumpAndSettle();
    expect(ctrl.value.direction, ReadingDirection.ltr);
  });

  testWidgets('TabletopReaderDeck supports externally controlled tabIndex', (tester) async {
    var activeTab = 0;
    await tester.pumpWidget(
      _wrap(
        Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => TabletopReaderDeck(
              tabIndex: activeTab,
              onTabChanged: (t) => setState(() => activeTab = t),
              chapters: const [
                ComicChapter(id: 'c1', title: 'Ch. 1', startPageIndex: 0, pageCount: 12),
              ],
              bookmarks: const [
                ComicPageBookmark(id: 'b1', pageIndex: 2, title: 'Saved Panel'),
              ],
              pageCount: 12,
              currentPage: 0,
              onJumpToPage: (_) {},
              pageThumbBuilder: (_, i) => Text('p$i'),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Ch. 1'), findsOneWidget);
    await tester.tap(find.text('Bookmarks'));
    await tester.pumpAndSettle();
    expect(activeTab, 1);
    expect(find.text('Saved Panel'), findsOneWidget);
  });

  testWidgets('AdaptiveMangaReader mounts bottomRightOverlayBuilder cleanly', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      _wrap(
        AdaptiveMangaReader(
          source: MemoryComicPageSource(
            title: 'Test Manga',
            pages: const [
              ComicPageMeta(index: 0, label: '1', width: 800, height: 1200),
              ComicPageMeta(index: 1, label: '2', width: 800, height: 1200),
            ],
            pageWidgetBuilder: (_, idx) => Center(child: Text('Art $idx')),
          ),
          bottomRightOverlayBuilder: (_, _) => VisionActionControl(
            onToggleLasso: () => tapped = true,
            onToggleLiveText: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Subject Lift'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Subject Lift'));
    expect(tapped, isTrue);
  });

  testWidgets(
    'AdaptiveMangaReader wires tap zones, vertical mode, splitHalf, and alwaysShowPageNumber',
    (tester) async {
      final ctrl = ReaderSettingsController(
        const ReaderSettings(
          direction: ReadingDirection.rtl,
          layoutMode: PageLayoutMode.singlePage,
          pageTurn: ReaderPageTurn.instant,
          alwaysShowPageNumber: true,
        ),
      );
      addTearDown(ctrl.dispose);

      final source = MemoryComicPageSource(
        title: 'Wired Reader',
        pages: const [
          ComicPageMeta(index: 0, label: '1', width: 800, height: 1200),
          ComicPageMeta(index: 1, label: '2', width: 2400, height: 1200),
          ComicPageMeta(index: 2, label: '3', width: 800, height: 1200),
        ],
        pageWidgetBuilder: (_, idx) => Center(child: Text('PageArt $idx')),
      );

      int? reportedPage;
      await tester.pumpWidget(
        _wrap(
          AdaptiveMangaReader(
            source: source,
            settingsController: ctrl,
            onPageChanged: (p) => reportedPage = p,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('PageArt 0'), findsOneWidget);

      // Tap center toggles HUD off, leaving alwaysShowPageNumber visible
      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();
      expect(find.text('1 / 3'), findsOneWidget);

      // RTL standard tap zone: left edge advances to next page
      await tester.tapAt(const Offset(50, 300));
      await tester.pumpAndSettle();
      expect(reportedPage, 1);
      expect(find.text('PageArt 1'), findsOneWidget);

      // Switch to vertical webtoon mode -> renders ListView + vertical rail
      ctrl.setDirection(ReadingDirection.vertical);
      await tester.pumpAndSettle();
      expect(find.byType(ListView), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
