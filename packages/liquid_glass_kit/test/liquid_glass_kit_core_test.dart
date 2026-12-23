import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_kit/liquid_glass_kit.dart';
import 'package:material_ui/material_ui.dart';

Widget _harness({
  required Widget child,
  Brightness brightness = Brightness.dark,
  GlassThemeData theme = const GlassThemeData(),
  bool highContrast = false,
  bool disableAnimations = false,
}) {
  return MediaQuery(
    data: MediaQueryData(
      size: const Size(800, 600),
      highContrast: highContrast,
      disableAnimations: disableAnimations,
    ),
    child: MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: GlassTheme(
        data: theme,
        child: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  group('GlassPresets', () {
    test('clear dark chrome matches smoked-crystal parameters', () {
      final spec = GlassPresets.resolve(
        brightness: Brightness.dark,
        profile: GlassOpticalProfile.clear,
        role: GlassSurfaceRole.chrome,
      );
      expect(spec.settings.frost, 4.5);
      expect(spec.settings.refractionHeight, 20.0);
      expect(spec.settings.refractionAmount, 54.0);
      expect(spec.settings.refractionFitsShape, isTrue);
      expect(spec.settings.dispersion, -0.05);
      expect(spec.appearance.tint, const Color(0x66101218));
      expect(spec.shadows.single.blurRadius, 20);
      expect(spec.shadows.single.offset, const Offset(0, 6));
    });

    test('clear light chrome matches luminous-crystal parameters', () {
      final spec = GlassPresets.resolve(
        brightness: Brightness.light,
        profile: GlassOpticalProfile.clear,
        role: GlassSurfaceRole.chrome,
      );
      expect(spec.settings.frost, 4.5);
      expect(spec.settings.refractionHeight, 20.0);
      expect(spec.settings.refractionAmount, 54.0);
      expect(spec.settings.dispersion, -0.04);
      expect(spec.appearance.tint, const Color(0x58FFFFFF));
      expect(spec.shadows.single.blurRadius, 18);
      expect(spec.shadows.single.offset, const Offset(0, 5));
    });

    test('clear roles scale frost and refraction properly', () {
      final sidebar = GlassPresets.resolve(
        brightness: Brightness.dark,
        profile: GlassOpticalProfile.clear,
        role: GlassSurfaceRole.sidebar,
      );
      final popover = GlassPresets.resolve(
        brightness: Brightness.dark,
        profile: GlassOpticalProfile.clear,
        role: GlassSurfaceRole.popover,
      );
      final sheet = GlassPresets.resolve(
        brightness: Brightness.dark,
        profile: GlassOpticalProfile.clear,
        role: GlassSurfaceRole.sheet,
      );
      final dialog = GlassPresets.resolve(
        brightness: Brightness.dark,
        profile: GlassOpticalProfile.clear,
        role: GlassSurfaceRole.dialog,
      );
      expect(sidebar.settings.frost, 8.0);
      expect(sidebar.settings.refractionHeight, 22.0);
      expect(sidebar.settings.refractionAmount, 58.0);
      expect(popover.settings.frost, 9.0);
      expect(popover.settings.refractionAmount, 56.0);
      expect(sheet.settings.frost, 11.0);
      expect(sheet.settings.refractionAmount, 60.0);
      expect(dialog.settings.frost, 11.0);
      expect(dialog.appearance.tint, sheet.appearance.tint);
    });

    test('clearLens stays identical across clear and regular profiles', () {
      final a = GlassPresets.resolve(
        brightness: Brightness.dark,
        profile: GlassOpticalProfile.clear,
        role: GlassSurfaceRole.clearLens,
      );
      final b = GlassPresets.resolve(
        brightness: Brightness.dark,
        profile: GlassOpticalProfile.regular,
        role: GlassSurfaceRole.clearLens,
      );
      expect(a, b);
      expect(a.settings.frost, 0.2);
      expect(a.settings.refractionHeight, 11.5);
      expect(a.settings.refractionAmount, 26.0);
      expect(a.settings.refractionFitsShape, isFalse);
      expect(a.settings.highlight, 1.05);
    });

    test('regular profile uses ios27Regular settings and appearance', () {
      final dark = GlassPresets.resolve(
        brightness: Brightness.dark,
        profile: GlassOpticalProfile.regular,
        role: GlassSurfaceRole.popover,
      );
      final light = GlassPresets.resolve(
        brightness: Brightness.light,
        profile: GlassOpticalProfile.regular,
        role: GlassSurfaceRole.sheet,
      );
      expect(dark.settings.frost, 9.0);
      expect(
        dark.appearance.colorModel,
        LiquidGlassAppearance.ios27RegularDark().colorModel,
      );
      expect(light.settings.frost, 11.0);
      expect(
        light.appearance.colorModel,
        LiquidGlassAppearance.ios27RegularLight().colorModel,
      );
    });

    test('tintOverride blends opaque colors and preserves translucent alpha', () {
      const opaque = Color(0xFF0A84FF);
      const translucent = Color(0x55FF3B30);
      final darkOpaque = GlassPresets.resolve(
        brightness: Brightness.dark,
        profile: GlassOpticalProfile.clear,
        tintOverride: opaque,
      );
      final lightOpaque = GlassPresets.resolve(
        brightness: Brightness.light,
        profile: GlassOpticalProfile.clear,
        tintOverride: opaque,
      );
      final keptAlpha = GlassPresets.resolve(
        brightness: Brightness.dark,
        profile: GlassOpticalProfile.clear,
        tintOverride: translucent,
      );
      expect(darkOpaque.appearance.tint.a, closeTo(0.56, 0.005));
      expect(lightOpaque.appearance.tint.a, closeTo(0.80, 0.005));
      expect(keptAlpha.appearance.tint.a, closeTo(translucent.a, 0.005));
    });

    test('reduceTransparency raises appearance opacity', () {
      final normal = GlassPresets.resolve(
        brightness: Brightness.dark,
        profile: GlassOpticalProfile.clear,
      );
      final reduced = GlassPresets.resolve(
        brightness: Brightness.dark,
        profile: GlassOpticalProfile.clear,
        reduceTransparency: true,
      );
      final reducedRegular = GlassPresets.resolve(
        brightness: Brightness.light,
        profile: GlassOpticalProfile.regular,
        reduceTransparency: true,
      );
      expect(reduced.appearance.tint.a, greaterThan(normal.appearance.tint.a));
      expect(reducedRegular.appearance.tint.a, greaterThan(0.85));
    });
  });

  group('GlassTheme & InheritedGlassSurfaceStyle', () {
    testWidgets('propagates profile, surface style, and accessibility flags',
        (tester) async {
      GlassThemeData? resolvedTheme;
      GlassSurfaceStyle? defaultStyle;
      GlassSurfaceStyle? overriddenStyle;
      bool? reduceTransparency;
      bool? reduceMotion;

      await tester.pumpWidget(
        _harness(
          theme: const GlassThemeData(
            profile: GlassOpticalProfile.regular,
            accentColor: Color(0xFFFF453A),
          ),
          highContrast: true,
          disableAnimations: true,
          child: Builder(
            builder: (context) {
              resolvedTheme = GlassTheme.of(context);
              defaultStyle = InheritedGlassSurfaceStyle.of(context);
              reduceTransparency = GlassTheme.reduceTransparencyOf(context);
              reduceMotion = GlassTheme.reduceMotionOf(context);
              return InheritedGlassSurfaceStyle(
                surfaceStyle: GlassSurfaceStyle.solid,
                child: Builder(
                  builder: (innerContext) {
                    overriddenStyle =
                        InheritedGlassSurfaceStyle.of(innerContext);
                    return const SizedBox.shrink();
                  },
                ),
              );
            },
          ),
        ),
      );

      expect(resolvedTheme?.profile, GlassOpticalProfile.regular);
      expect(resolvedTheme?.accentColor, const Color(0xFFFF453A));
      expect(defaultStyle, GlassSurfaceStyle.glass);
      expect(overriddenStyle, GlassSurfaceStyle.solid);
      expect(reduceTransparency, isTrue);
      expect(reduceMotion, isTrue);
    });
  });

  group('LiquidMorphPhysics & GlassMorphController', () {
    test('open trajectory exhibits J-curve overshoot and metaball blend', () {
      final idle = LiquidMorphPhysics.compute(
        rawValue: 0.0,
        finalDx: 0,
        finalDy: 120,
      );
      final mid = LiquidMorphPhysics.compute(
        rawValue: 0.55,
        finalDx: 0,
        finalDy: 120,
      );
      final settled = LiquidMorphPhysics.compute(
        rawValue: 1.0,
        finalDx: 0,
        finalDy: 120,
      );
      expect(idle.phase, MorphPhase.idle);
      expect(idle.anchorScale, 1.0);
      expect(mid.phase, MorphPhase.travelling);
      expect(mid.blend, greaterThan(0.0));
      expect(mid.pathT, greaterThan(0.55));
      expect(settled.phase, MorphPhase.settled);
      expect(settled.pathT, closeTo(1.0, 1e-6));
      expect(settled.anchorScale, 0.0);
    });

    test('close trajectory scales platter 1.0 -> 0.20 with recoil and blur', () {
      final start = LiquidMorphPhysics.compute(
        rawValue: 1.0,
        finalDx: 0,
        finalDy: 180,
        isClosing: true,
        elapsedSeconds: 0.0,
      );
      final peak = LiquidMorphPhysics.compute(
        rawValue: 0.45,
        finalDx: 0,
        finalDy: 180,
        isClosing: true,
        elapsedSeconds: 0.183,
      );
      final tail = LiquidMorphPhysics.compute(
        rawValue: 0.0,
        finalDx: 0,
        finalDy: 180,
        isClosing: true,
        elapsedSeconds: 0.55,
        isSettled: true,
      );
      expect(start.platterScale, closeTo(1.0, 1e-6));
      expect(peak.platterScale, closeTo(0.20 + 0.80 * 0.45, 1e-6));
      expect(peak.triggerPushDy, lessThan(0.0));
      expect(peak.triggerImpactScale, lessThan(1.0));
      expect(peak.contentBlurSigma, greaterThan(0.0));
      expect(peak.contentOpacity, lessThan(1.0));
      expect(tail.platterScale, closeTo(0.20, 1e-6));
      expect(tail.isPlatterActive, isFalse);
      expect(tail.triggerWidthProgress, closeTo(1.0, 1e-6));
    });

    testWidgets('GlassMorphController opens, closes, and resets cleanly',
        (tester) async {
      final controller = GlassMorphController(
        vsync: const TestVSync(),
        speed: MorphSpeed.fast,
      );
      addTearDown(controller.dispose);

      expect(controller.isShowing, isFalse);
      controller.open();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.isShowing, isTrue);
      expect(controller.value, greaterThan(0.5));

      controller.close();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.isClosing, isTrue);
      expect(controller.value, closeTo(0.0, 0.05));

      controller.reset();
      expect(controller.value, 0.0);
      expect(controller.isShowing, isFalse);
      expect(controller.isClosing, isFalse);
    });
  });

  group('GlassMaterialize', () {
    testWidgets('uses LiquidGlassVisibility without wrapping glass in Opacity',
        (tester) async {
      await tester.pumpWidget(
        _harness(
          child: const GlassMaterialize(
            visible: true,
            child: SizedBox(width: 44, height: 44, child: Text('Chip')),
          ),
        ),
      );

      expect(find.byType(LiquidGlassVisibility), findsOneWidget);
      expect(find.byType(Opacity), findsNothing);
      expect(find.byType(AnimatedOpacity), findsNothing);

      await tester.pumpWidget(
        _harness(
          child: const GlassMaterialize(
            visible: false,
            maintainState: false,
            child: SizedBox(width: 44, height: 44, child: Text('Chip')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('Chip'), findsNothing);
    });

    testWidgets('collapses scale and blur under Reduce Motion', (tester) async {
      final controller = AnimationController(
        vsync: const TestVSync(),
        value: 0.4,
      );
      addTearDown(controller.dispose);

      double? observedSigma;
      double? observedOpacity;
      await tester.pumpWidget(
        _harness(
          disableAnimations: true,
          child: GlassMaterializeTransition(
            animation: controller,
            child: Builder(
              builder: (context) {
                final scope = GlassMaterializeContentScope.of(context);
                observedSigma = scope.sigma;
                observedOpacity = scope.opacity;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(observedSigma, 0.0);
      expect(observedOpacity, closeTo(0.4, 1e-6));
      final transform = tester.widget<Transform>(find.byType(Transform).first);
      expect(transform.transform.getMaxScaleOnAxis(), closeTo(1.0, 1e-6));
    });
  });

  group('GlassScrollEdgeEffect', () {
    testWidgets('renders zero blur/scrim at offset 0 and ramps on scroll',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _harness(
          child: GlassScrollEdgeEffect(
            fadeBottom: false,
            child: ListView.builder(
              controller: controller,
              itemCount: 40,
              itemBuilder: (_, index) => SizedBox(
                height: 60,
                child: Text('Row $index'),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(BackdropFilter), findsNothing);

      controller.jumpTo(40);
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsWidgets);

      controller.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });

  group('GlassContainer & GlassButton family', () {
    testWidgets('GlassContainer renders shader-free DecoratedBox in solid mode',
        (tester) async {
      await tester.pumpWidget(
        _harness(
          child: const InheritedGlassSurfaceStyle(
            surfaceStyle: GlassSurfaceStyle.solid,
            child: GlassContainer(
              width: 120,
              height: 44,
              child: Text('Solid Well'),
            ),
          ),
        ),
      );

      expect(find.byType(LiquidGlass), findsNothing);
      expect(find.byType(DecoratedBox), findsWidgets);
      expect(find.text('Solid Well'), findsOneWidget);
    });

    testWidgets('GlassContainer renders LiquidGlass inside GlassLayer',
        (tester) async {
      await tester.pumpWidget(
        _harness(
          child: const GlassLayer(
            fake: true,
            child: GlassContainer(
              width: 120,
              height: 44,
              child: Text('Glass Card'),
            ),
          ),
        ),
      );

      expect(find.byType(LiquidGlassLayer), findsOneWidget);
      expect(find.byType(LiquidGlass), findsOneWidget);
      expect(find.text('Glass Card'), findsOneWidget);
    });

    testWidgets('GlassButton, GlassButton.custom, GlassIconButton handle taps',
        (tester) async {
      var taps = 0;
      var customTaps = 0;
      var iconTaps = 0;

      await tester.pumpWidget(
        _harness(
          child: GlassLayer(
            fake: true,
            child: Column(
              children: [
                GlassButton(
                  label: 'Save',
                  onTap: () => taps++,
                ),
                GlassButton.custom(
                  style: GlassButtonStyle.prominent,
                  onTap: () => customTaps++,
                  child: const Text('Create Box'),
                ),
                GlassIconButton(
                  icon: const Icon(Icons.lock),
                  tooltip: 'Lock',
                  onPressed: () => iconTaps++,
                ),
              ],
            ),
          ),
        ),
      );

      await tester.tap(find.text('Save'));
      await tester.tap(find.text('Create Box'));
      await tester.tap(find.byIcon(Icons.lock));
      await tester.pumpAndSettle();

      expect(taps, 1);
      expect(customTaps, 1);
      expect(iconTaps, 1);
    });

    testWidgets('GlassButtonGroup.icons shares one glass capsule and dispatches taps',
        (tester) async {
      var shareCount = 0;
      var deleteCount = 0;

      await tester.pumpWidget(
        _harness(
          child: GlassLayer(
            fake: true,
            child: GlassButtonGroup.icons(
              items: [
                GlassButtonGroupItem(
                  icon: const Icon(Icons.share),
                  label: 'Share',
                  onPressed: () => shareCount++,
                ),
                GlassButtonGroupItem(
                  icon: const Icon(Icons.delete),
                  label: 'Delete',
                  isSelected: true,
                  onPressed: () => deleteCount++,
                ),
              ],
            ),
          ),
        ),
      );

      // Single glass container surface — never glass stacked on glass.
      expect(find.byType(LiquidGlass), findsOneWidget);
      await tester.tap(find.byIcon(Icons.share));
      await tester.tap(find.byIcon(Icons.delete));
      await tester.pumpAndSettle();

      expect(shareCount, 1);
      expect(deleteCount, 1);
    });
  });
}
