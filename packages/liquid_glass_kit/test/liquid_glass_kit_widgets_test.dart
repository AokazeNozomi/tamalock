import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_kit/liquid_glass_kit.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrapApp(
  Widget child, {
  Brightness brightness = Brightness.dark,
  bool highContrast = true,
  bool disableAnimations = false,
}) {
  return MediaQuery(
    data: MediaQueryData(
      size: const Size(800, 900),
      highContrast: highContrast,
      disableAnimations: disableAnimations,
    ),
    child: MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: GlassTheme(
        data: const GlassThemeData(profile: GlassOpticalProfile.clear),
        child: Scaffold(
          body: Center(child: child),
        ),
      ),
    ),
  );
}

void main() {
  group('GlassSegmentedControl', () {
    testWidgets('selects segments on tap and pan drag', (tester) async {
      var selected = 0;
      await tester.pumpWidget(
        _wrapApp(
          StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 300,
              child: GlassSegmentedControl(
                segments: const [
                  GlassSegment(label: 'All'),
                  GlassSegment(label: 'Photos'),
                  GlassSegment(label: 'Video'),
                ],
                selectedIndex: selected,
                onSegmentSelected: (i) => setState(() => selected = i),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Photos'));
      await tester.pumpAndSettle();
      expect(selected, 1);

      await tester.drag(find.byType(GlassSegmentedControl), const Offset(140, 0));
      await tester.pumpAndSettle();
      expect(selected, 2);
    });

    testWidgets('renders cleanly in solid surface mode', (tester) async {
      await tester.pumpWidget(
        _wrapApp(
          InheritedGlassSurfaceStyle(
            surfaceStyle: GlassSurfaceStyle.solid,
            child: SizedBox(
              width: 240,
              child: GlassSegmentedControl(
                segments: const [
                  GlassSegment(label: 'Day'),
                  GlassSegment(label: 'Night'),
                ],
                selectedIndex: 0,
                onSegmentSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(find.byType(GlassContainer), findsNothing);
      expect(find.text('Night'), findsOneWidget);
    });
  });

  group('GlassSwitch', () {
    testWidgets('toggles on tap and horizontal drag', (tester) async {
      var value = false;
      await tester.pumpWidget(
        _wrapApp(
          StatefulBuilder(
            builder: (context, setState) => GlassSwitch(
              value: value,
              onChanged: (next) => setState(() => value = next),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(GlassSwitch));
      await tester.pumpAndSettle();
      expect(value, isTrue);

      await tester.drag(find.byType(GlassSwitch), const Offset(-45, 0));
      await tester.pumpAndSettle();
      expect(value, isFalse);
    });
  });

  group('GlassSlider', () {
    testWidgets('updates value on drag', (tester) async {
      var value = 0.2;
      await tester.pumpWidget(
        _wrapApp(
          StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 260,
              child: GlassSlider(
                value: value,
                onChanged: (next) => setState(() => value = next),
              ),
            ),
          ),
        ),
      );

      await tester.drag(find.byType(GlassSlider), const Offset(120, 0));
      await tester.pumpAndSettle();
      expect(value, greaterThan(0.5));
    });
  });

  group('GlassMenu', () {
    testWidgets('opens, runs item callback and auto-closes', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrapApp(
          GlassMenu(
            triggerBuilder: (_, toggle) => GlassButton(
              label: 'Open Menu',
              onTap: toggle,
            ),
            items: [
              GlassMenuItem(
                title: 'New Folder',
                onTap: () => tapped = true,
              ),
              const GlassMenuDivider(),
              const GlassMenuItem(title: 'Delete', isDestructive: true),
            ],
          ),
        ),
      );

      await tester.tap(find.text('Open Menu'));
      await tester.pumpAndSettle();
      expect(find.text('New Folder'), findsOneWidget);

      await tester.tap(find.text('New Folder'));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
      expect(find.text('New Folder'), findsNothing);
    });

    testWidgets('dismisses on outside barrier tap', (tester) async {
      final controller = GlassMenuController();
      await tester.pumpWidget(
        _wrapApp(
          GlassMenu(
            controller: controller,
            trigger: const SizedBox(width: 80, height: 40, child: Text('Menu')),
            items: [GlassMenuItem(title: 'Option', onTap: () {})],
          ),
        ),
      );

      controller.open();
      await tester.pumpAndSettle();
      expect(find.text('Option'), findsOneWidget);

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Option'), findsNothing);
    });
  });

  group('GlassPopover', () {
    testWidgets('opens custom content and closes programmatically', (tester) async {
      late VoidCallback closeFn;
      await tester.pumpWidget(
        _wrapApp(
          GlassPopover(
            popoverWidth: 240,
            popoverHeight: 160,
            triggerBuilder: (_, toggle) => GlassButton(
              label: 'Popover',
              onTap: toggle,
            ),
            contentBuilder: (ctx, close) {
              closeFn = close;
              final style = InheritedGlassSurfaceStyle.of(ctx);
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Style: ${style.name}'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Popover'));
      await tester.pumpAndSettle();
      expect(find.text('Style: solid'), findsOneWidget);

      closeFn();
      await tester.pumpAndSettle();
      expect(find.text('Style: solid'), findsNothing);
    });

    testWidgets(
      'shrinks to fit short content when popoverHeight is null and dismisses on outside tap',
      (tester) async {
        await tester.pumpWidget(
          _wrapApp(
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: GlassPopover(
                  popoverWidth: 260,
                  alignment: GlassMenuAlignment.topCenter,
                  semanticLabel: 'Short Popover',
                  triggerBuilder: (_, toggle) => GlassButton(
                    label: 'Open Short',
                    onTap: toggle,
                  ),
                  contentBuilder: (_, _) => const SizedBox(
                    height: 120,
                    child: Center(child: Text('Compact Content')),
                  ),
                ),
              ),
            ),
          ),
        );

        final triggerRect = tester.getRect(find.text('Open Short'));
        await tester.tap(find.text('Open Short'));
        await tester.pumpAndSettle();

        expect(find.text('Compact Content'), findsOneWidget);
        final platterRect = tester.getRect(
          find.bySemanticsLabel('Short Popover'),
        );
        expect(platterRect.height, lessThan(180));
        expect(platterRect.height, greaterThanOrEqualTo(118));
        expect(platterRect.bottom, lessThan(triggerRect.top + 8));

        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        expect(find.text('Compact Content'), findsNothing);
      },
    );
  });

  group('GlassContextMenu', () {
    testWidgets('long press opens actions and invokes selection', (tester) async {
      var acted = false;
      await tester.pumpWidget(
        _wrapApp(
          GlassContextMenu(
            actions: [
              GlassContextMenuAction(
                child: const Text('Rename'),
                onPressed: () => acted = true,
              ),
            ],
            child: const SizedBox(
              width: 160,
              height: 44,
              child: Center(child: Text('Vault Item')),
            ),
          ),
        ),
      );

      await tester.longPress(find.text('Vault Item'));
      await tester.pumpAndSettle();
      expect(find.text('Rename'), findsOneWidget);

      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      expect(acted, isTrue);
    });
  });

  group('GlassModalSheet', () {
    testWidgets('forces solid inherited surface style and dismisses by drag',
        (tester) async {
      GlassSurfaceStyle? captured;
      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => GlassButton(
              label: 'Show Sheet',
              onTap: () => GlassModalSheet.show<void>(
                context: context,
                builder: (sheetCtx) {
                  captured = InheritedGlassSurfaceStyle.of(sheetCtx);
                  return const SizedBox(
                    height: 180,
                    child: Center(child: Text('Sheet Body')),
                  );
                },
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Show Sheet'));
      await tester.pumpAndSettle();
      expect(find.text('Sheet Body'), findsOneWidget);
      expect(captured, GlassSurfaceStyle.solid);

      await tester.drag(find.text('Sheet Body'), const Offset(0, 180));
      await tester.pumpAndSettle();
      expect(find.text('Sheet Body'), findsNothing);
    });
  });

  group('GlassDialog & showGlassConfirmationDialog', () {
    testWidgets('shows GlassDialog and returns action result', (tester) async {
      bool? result;
      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => GlassButton(
              label: 'Open Dialog',
              onTap: () async {
                result = await GlassDialog.show<bool>(
                  context: context,
                  title: 'Lock Box?',
                  message: 'Keys will be cleared from memory.',
                  actions: [
                    GlassDialogAction(
                      label: 'Cancel',
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                    GlassDialogAction(
                      label: 'Lock',
                      isPrimary: true,
                      onPressed: () => Navigator.of(context).pop(true),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Dialog'));
      await tester.pumpAndSettle();
      expect(find.text('Lock Box?'), findsOneWidget);

      await tester.tap(find.text('Lock'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    testWidgets('shows centered confirmation dialog and triggers action',
        (tester) async {
      var confirmed = false;
      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => GlassButton(
              label: 'Confirm',
              onTap: () => showGlassConfirmationDialog(
                context: context,
                title: 'Delete Item',
                actions: [
                  GlassConfirmationDialogAction(
                    label: 'Delete',
                    isDestructive: true,
                    onPressed: () => confirmed = true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(confirmed, isTrue);
    });

    testWidgets('shows morphed confirmation menu from morphFromRect',
        (tester) async {
      var exported = false;
      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => GlassButton(
              label: 'Morph Confirm',
              onTap: () => showGlassConfirmationDialog(
                context: context,
                morphFromRect: const Rect.fromLTWH(200, 200, 12, 12),
                actions: [
                  GlassConfirmationDialogAction(
                    label: 'Export',
                    onPressed: () => exported = true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Morph Confirm'));
      await tester.pumpAndSettle();
      expect(find.text('Export'), findsOneWidget);

      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      expect(exported, isTrue);
    });
  });

  group('Inputs & Grouped Sections', () {
    testWidgets('GlassSearchBar shows clear button and cancels', (tester) async {
      final controller = TextEditingController();
      var canceled = false;
      await tester.pumpWidget(
        _wrapApp(
          SizedBox(
            width: 320,
            child: GlassSearchBar(
              controller: controller,
              showsCancelButton: true,
              onCancel: () => canceled = true,
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'manga');
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.cancel_rounded), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(controller.text, isEmpty);
      expect(canceled, isTrue);
    });

    testWidgets('GlassPasswordField toggles obscureText and GlassPicker renders',
        (tester) async {
      var pickerTapped = false;
      await tester.pumpWidget(
        _wrapApp(
          SizedBox(
            width: 280,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const GlassPasswordField(placeholder: 'Passphrase'),
                const SizedBox(height: 12),
                GlassPicker(
                  value: 'iCloud',
                  onTap: () => pickerTapped = true,
                ),
              ],
            ),
          ),
        ),
      );

      TextField field() => tester.widget<TextField>(find.byType(TextField));
      expect(field().obscureText, isTrue);

      await tester.tap(find.byIcon(Icons.visibility_outlined));
      await tester.pumpAndSettle();
      expect(field().obscureText, isFalse);

      await tester.tap(find.text('iCloud'));
      await tester.pumpAndSettle();
      expect(pickerTapped, isTrue);
    });

    testWidgets('GlassGroupedSection forces solid well for GlassListTile',
        (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrapApp(
          SizedBox(
            width: 340,
            child: GlassGroupedSection(
              header: const Text('SECURITY'),
              footer: const Text('Zero plaintext.'),
              children: [
                GlassListTile(
                  title: const Text('Auto-Lock'),
                  subtitle: const Text('On background'),
                  onTap: () => tapped = true,
                ),
                const GlassListTile(
                  title: Text('Encryption'),
                  trailing: Text('ML-KEM-1024'),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('SECURITY'), findsOneWidget);
      expect(find.text('Zero plaintext.'), findsOneWidget);
      expect(find.byType(GlassContainer), findsNothing);

      await tester.tap(find.text('Auto-Lock'));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
    });
  });

  group('GlassMaterializeContentScope inside GlassContainer', () {
    testWidgets('applies blur and opacity only to inner content, never glass',
        (tester) async {
      await tester.pumpWidget(
        _wrapApp(
          const GlassMaterializeContentScope(
            contentOpacity: 0.5,
            contentSigma: 3.0,
            child: GlassContainer(
              surfaceStyle: GlassSurfaceStyle.glass,
              child: Text('Hello Glass'),
            ),
          ),
          highContrast: false,
        ),
      );

      expect(find.byType(ImageFiltered), findsOneWidget);
      final contentOpacity = tester.widget<Opacity>(
        find
            .ancestor(
              of: find.text('Hello Glass'),
              matching: find.byType(Opacity),
            )
            .first,
      );
      expect(contentOpacity.opacity, 0.5);
      final outerOpacities = find.ancestor(
        of: find.byType(LiquidGlass),
        matching: find.byType(Opacity),
      );
      expect(outerOpacities, findsNothing);
    });

    testWidgets(
      'GlassPopover parent setState inside onOpen does not throw markNeedsBuild',
      (tester) async {
        var openCount = 0;
        await tester.pumpWidget(
          _wrapApp(
            StatefulBuilder(
              builder: (context, setState) => GlassPopover(
                onOpen: () => setState(() => openCount++),
                onClose: () => setState(() {}),
                triggerBuilder: (_, toggle) => GlassButton(
                  label: 'Toggle Host',
                  onTap: toggle,
                ),
                contentBuilder: (_, close) => Padding(
                  padding: const EdgeInsets.all(16),
                  child: GlassButton(label: 'Dismiss Host', onTap: close),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Toggle Host'));
        await tester.pumpAndSettle();
        expect(openCount, 1);
        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.text('Dismiss Host'), findsOneWidget);

        await tester.tap(find.text('Dismiss Host'));
        await tester.pumpAndSettle();
        expect(find.text('Dismiss Host'), findsNothing);
      },
    );
  });
}
