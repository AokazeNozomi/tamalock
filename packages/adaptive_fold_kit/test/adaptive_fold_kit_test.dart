import 'dart:ui' as ui;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_kit/liquid_glass_kit.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('AdaptiveLayoutSpec uses bottom dock on phones & portrait iPads, sidebar on landscape/desktop', () {
    final duoFolded = AdaptiveLayoutSpec.fromSize(const Size(466, 678));
    expect(duoFolded.usesBottomDock, isTrue);
    expect(duoFolded.isShortHeight, isTrue);

    final duoUnfolded = AdaptiveLayoutSpec.fromSize(const Size(626, 890));
    expect(duoUnfolded.usesBottomDock, isTrue);
    expect(duoUnfolded.centeredBottomDock, isTrue);

    final ipadPortrait = AdaptiveLayoutSpec.fromSize(const Size(1032, 1376));
    expect(ipadPortrait.usesBottomDock, isTrue);
    expect(ipadPortrait.centeredBottomDock, isTrue);
    expect(ipadPortrait.showInlineCollections, isTrue);

    final ipadLandscape = AdaptiveLayoutSpec.fromSize(const Size(1376, 1032));
    expect(ipadLandscape.usesSidebar, isTrue);

    final ipad1024 = AdaptiveLayoutSpec.fromSize(const Size(1024, 768));
    expect(ipad1024.usesSidebar, isTrue);
  });

  test('FoldPostureGeometry classifies Tabletop and Book Pose hinges safely', () {
    final tabletop = FoldPostureGeometry.fromDisplayFeatures(const [
      ui.DisplayFeature(
        bounds: Rect.fromLTWH(0, 437, 626, 16),
        type: ui.DisplayFeatureType.hinge,
        state: ui.DisplayFeatureState.postureHalfOpened,
      ),
    ]);
    expect(tabletop.isTabletop, isTrue);

    final book = FoldPostureGeometry.fromDisplayFeatures(const [
      ui.DisplayFeature(
        bounds: Rect.fromLTWH(437, 0, 16, 626),
        type: ui.DisplayFeatureType.fold,
        state: ui.DisplayFeatureState.postureHalfOpened,
      ),
    ]);
    expect(book.isBookHalfOpened, isTrue);
  });

  testWidgets('GlassIcon and AdaptiveGlassColors resolve distinct Light & Dark colors', (
    tester,
  ) async {
    late AdaptiveGlassColors darkColors;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Builder(
          builder: (ctx) {
            darkColors = AdaptiveGlassColors.of(ctx);
            return Scaffold(
              body: Center(
                child: GlassIcon.lasso(size: 20, semanticLabel: 'Lasso'),
              ),
            );
          },
        ),
      ),
    );
    expect(find.bySemanticsLabel('Lasso'), findsOneWidget);

    late AdaptiveGlassColors lightColors;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: Builder(
          builder: (ctx) {
            lightColors = AdaptiveGlassColors.of(ctx);
            return Scaffold(
              body: Center(
                child: GlassIcon.lasso(size: 20, semanticLabel: 'Lasso'),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Lasso'), findsOneWidget);
    expect(darkColors.labelPrimary, isNot(equals(lightColors.labelPrimary)));
    expect(darkColors.scrimBarrier, isNot(equals(lightColors.scrimBarrier)));
  });

  test('AdaptiveLayoutSpec value equality covers all fields', () {
    final a = AdaptiveLayoutSpec.fromSize(const Size(1032, 1376));
    final b = AdaptiveLayoutSpec.fromSize(const Size(1032, 1376));
    final c = AdaptiveLayoutSpec.fromSize(const Size(1376, 1032));
    expect(a, equals(b));
    expect(a.hashCode, equals(b.hashCode));
    expect(a, isNot(equals(c)));
  });

  testWidgets('showFoldAwareGlassModal opens GlassModalSheet on flat screens', (
    tester,
  ) async {
    await tester.pumpWidget(
      GlassTheme(
        data: const GlassThemeData(),
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showFoldAwareGlassModal<void>(
                    context: ctx,
                    builder: (_) => const Text('Modal Content'),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Modal Content'), findsOneWidget);
  });

  testWidgets('FoldSafeCenter pins callout to top pane above horizontal hinge in Tabletop pose', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(626, 890);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const tabletop = FoldPostureGeometry(
      posture: FoldPosture.tabletop,
      hingeBounds: Rect.fromLTWH(0, 437, 626, 16),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FoldSafeCenter(
            postureOverride: tabletop,
            topClearance: 60,
            child: SizedBox(height: 100, child: Text('Empty Box')),
          ),
        ),
      ),
    );
    final tabletopRect = tester.getRect(find.text('Empty Box'));
    expect(tabletopRect.bottom, lessThan(437.0));
    expect(tabletopRect.top, greaterThanOrEqualTo(60.0));

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FoldSafeCenter(
            postureOverride: FoldPostureGeometry(posture: FoldPosture.flat),
            topClearance: 60,
            child: SizedBox(height: 100, child: Text('Empty Box')),
          ),
        ),
      ),
    );
    final flatCenterY = tester.getCenter(find.text('Empty Box')).dy;
    expect(flatCenterY, closeTo(445.0, 2.0));
  });

  testWidgets('FannedFolderCard renders 0, 1, and 4 previews with Semantics label', (
    tester,
  ) async {
    Future<void> pumpFolder({
      required List<Widget> previews,
      Widget? emptyEmblem,
      required int itemCount,
    }) async {
      await tester.pumpWidget(
        GlassTheme(
          data: const GlassThemeData(),
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 180,
                  child: FannedFolderCard(
                    title: 'Trips',
                    itemCount: itemCount,
                    previews: previews,
                    emptyEmblem: emptyEmblem,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    // 0 previews — empty emblem
    await pumpFolder(
      previews: const [],
      emptyEmblem: const Icon(Icons.folder, key: ValueKey('empty-emblem')),
      itemCount: 0,
    );
    expect(find.byKey(const ValueKey('empty-emblem')), findsOneWidget);
    expect(find.bySemanticsLabel('Trips, 0 items'), findsOneWidget);
    expect(find.text('Trips'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);

    // 1 preview — full-bleed single image
    await pumpFolder(
      previews: const [ColoredBox(key: ValueKey('p0'), color: Colors.blue)],
      itemCount: 1,
    );
    expect(find.byKey(const ValueKey('p0')), findsOneWidget);
    expect(find.bySemanticsLabel('Trips, 1 items'), findsOneWidget);

    // 4 previews — 2x2 mosaic
    await pumpFolder(
      previews: const [
        ColoredBox(key: ValueKey('m0'), color: Colors.red),
        ColoredBox(key: ValueKey('m1'), color: Colors.green),
        ColoredBox(key: ValueKey('m2'), color: Colors.blue),
        ColoredBox(key: ValueKey('m3'), color: Colors.amber),
      ],
      itemCount: 4,
    );
    for (var i = 0; i < 4; i++) {
      expect(find.byKey(ValueKey('m$i')), findsOneWidget);
    }
    expect(find.bySemanticsLabel('Trips, 4 items'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
  });
}
