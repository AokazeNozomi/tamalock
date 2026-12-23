import 'package:flutter/services.dart';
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

    testWidgets(
      'inPlaceMorph anchors over trigger corner with section header and leading checkmark',
      (tester) async {
        await tester.pumpWidget(
          _wrapApp(
            Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 40, top: 80),
                child: GlassMenu(
                  inPlaceMorph: true,
                  menuAlignment: GlassMenuAlignment.bottomLeft,
                  menuWidth: 220,
                  menuSemanticLabel: 'In-Place Sort Menu',
                  triggerBuilder: (_, toggle) => GlassButton(
                    label: 'Sort',
                    height: 44,
                    onTap: toggle,
                  ),
                  items: [
                    const GlassMenuSectionHeader(title: 'Sort By'),
                    GlassMenuItem(
                      title: 'Date Added',
                      isSelected: true,
                      onTap: () {},
                    ),
                    GlassMenuItem(
                      title: 'Title',
                      onTap: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final triggerRect = tester.getRect(find.byType(GlassButton));
        await tester.tap(find.text('Sort'));
        await tester.pumpAndSettle();

        final menuRect = tester.getRect(
          find.bySemanticsLabel('In-Place Sort Menu'),
        );
        expect(menuRect.left, closeTo(triggerRect.left, 0.5));
        expect(menuRect.top, closeTo(triggerRect.top - 4.0, 0.5));

        expect(find.text('Sort By'), findsOneWidget);
        final checkRect = tester.getRect(find.byIcon(Icons.check_rounded));
        final selectedTitleRect = tester.getRect(find.text('Date Added'));
        expect(checkRect.center.dx, lessThan(selectedTitleRect.left));

        final selectedContainer = tester.widget<AnimatedContainer>(
          find
              .ancestor(
                of: find.text('Date Added'),
                matching: find.byType(AnimatedContainer),
              )
              .first,
        );
        final shapeDec = selectedContainer.decoration! as ShapeDecoration;
        expect(shapeDec.color, Colors.transparent);
      },
    );

    testWidgets(
      'press-and-hold opens menu, dragging highlights item 2, release activates and closes',
      (tester) async {
        final activated = <int>[];
        await tester.pumpWidget(
          _wrapApp(
            Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 40, top: 80),
                child: GlassMenu(
                  menuWidth: 220,
                  menuAlignment: GlassMenuAlignment.bottomLeft,
                  triggerBuilder: (_, toggle) => GlassButton(
                    label: 'Actions',
                    height: 44,
                    onTap: toggle,
                  ),
                  items: [
                    GlassMenuItem(
                      title: 'First Item',
                      onTap: () => activated.add(1),
                    ),
                    GlassMenuItem(
                      title: 'Second Item',
                      onTap: () => activated.add(2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final triggerCenter = tester.getCenter(find.text('Actions'));
        final gesture = await tester.startGesture(triggerCenter);
        await tester.pump(const Duration(milliseconds: 220));
        await tester.pumpAndSettle();

        expect(find.text('First Item'), findsOneWidget);
        expect(find.text('Second Item'), findsOneWidget);

        final item2Center = tester.getCenter(find.text('Second Item'));
        await gesture.moveTo(item2Center);
        await tester.pumpAndSettle();

        final item2Container = tester.widget<AnimatedContainer>(
          find
              .ancestor(
                of: find.text('Second Item'),
                matching: find.byType(AnimatedContainer),
              )
              .first,
        );
        final highlightDec = item2Container.decoration! as ShapeDecoration;
        expect(highlightDec.color, const Color(0x26FFFFFF));

        await gesture.up();
        await tester.pumpAndSettle();

        expect(activated, [2]);
        expect(find.text('Second Item'), findsNothing);
      },
    );

    testWidgets(
      'press-and-drag beyond 12pt opens immediately and release on item activates it',
      (tester) async {
        final activated = <int>[];
        await tester.pumpWidget(
          _wrapApp(
            Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 40, top: 80),
                child: GlassMenu(
                  menuWidth: 220,
                  menuAlignment: GlassMenuAlignment.bottomLeft,
                  triggerBuilder: (_, toggle) => GlassButton(
                    label: 'Quick Menu',
                    height: 44,
                    onTap: toggle,
                  ),
                  items: [
                    GlassMenuItem(
                      title: 'Alpha',
                      onTap: () => activated.add(1),
                    ),
                    GlassMenuItem(
                      title: 'Beta',
                      onTap: () => activated.add(2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final triggerCenter = tester.getCenter(find.text('Quick Menu'));
        final gesture = await tester.startGesture(triggerCenter);
        await gesture.moveBy(const Offset(0, 16));
        await tester.pump();
        await tester.pumpAndSettle();

        expect(find.text('Alpha'), findsOneWidget);
        expect(find.text('Beta'), findsOneWidget);

        await gesture.moveTo(tester.getCenter(find.text('Beta')));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();

        expect(activated, [2]);
        expect(find.text('Beta'), findsNothing);
      },
    );

    testWidgets(
      'press-and-hold and releasing on trigger without dragging keeps menu open',
      (tester) async {
        final activated = <int>[];
        await tester.pumpWidget(
          _wrapApp(
            Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 40, top: 80),
                child: GlassMenu(
                  menuWidth: 220,
                  menuAlignment: GlassMenuAlignment.bottomLeft,
                  triggerBuilder: (_, toggle) => GlassButton(
                    label: 'Hold Menu',
                    height: 44,
                    onTap: toggle,
                  ),
                  items: [
                    GlassMenuItem(
                      title: 'Option One',
                      onTap: () => activated.add(1),
                    ),
                    GlassMenuItem(
                      title: 'Option Two',
                      onTap: () => activated.add(2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final triggerCenter = tester.getCenter(find.text('Hold Menu'));
        final gesture = await tester.startGesture(triggerCenter);
        await tester.pump(const Duration(milliseconds: 220));
        await tester.pumpAndSettle();

        expect(find.text('Option One'), findsOneWidget);

        await gesture.up();
        await tester.pumpAndSettle();

        expect(activated, isEmpty);
        expect(find.text('Option One'), findsOneWidget);
        expect(find.text('Option Two'), findsOneWidget);
      },
    );

    testWidgets(
      'press-and-hold then dragging outside menu and releasing dismisses without activation',
      (tester) async {
        final activated = <int>[];
        await tester.pumpWidget(
          _wrapApp(
            Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 40, top: 80),
                child: GlassMenu(
                  menuWidth: 220,
                  menuAlignment: GlassMenuAlignment.bottomLeft,
                  triggerBuilder: (_, toggle) => GlassButton(
                    label: 'Dismiss Menu',
                    height: 44,
                    onTap: toggle,
                  ),
                  items: [
                    GlassMenuItem(
                      title: 'Stay Hidden 1',
                      onTap: () => activated.add(1),
                    ),
                    GlassMenuItem(
                      title: 'Stay Hidden 2',
                      onTap: () => activated.add(2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final triggerCenter = tester.getCenter(find.text('Dismiss Menu'));
        final gesture = await tester.startGesture(triggerCenter);
        await tester.pump(const Duration(milliseconds: 220));
        await tester.pumpAndSettle();

        expect(find.text('Stay Hidden 1'), findsOneWidget);

        await gesture.moveTo(const Offset(600, 600));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();

        expect(activated, isEmpty);
        expect(find.text('Stay Hidden 1'), findsNothing);
      },
    );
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
                  inPlaceMorph: false,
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

    testWidgets('GlassSearchBar supports cancelAsIcon and Escape shortcut',
        (tester) async {
      final controller = TextEditingController();
      var canceled = 0;
      await tester.pumpWidget(
        _wrapApp(
          SizedBox(
            width: 320,
            child: GlassSearchBar(
              controller: controller,
              showsCancelButton: true,
              cancelAsIcon: true,
              onCancel: () => canceled++,
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'vault');
      await tester.pumpAndSettle();
      expect(find.text('Cancel'), findsNothing);
      expect(find.bySemanticsLabel('Close search'), findsOneWidget);
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.text, isEmpty);
      expect(canceled, 1);

      await tester.enterText(find.byType(TextField), 'again');
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Close search'));
      await tester.pumpAndSettle();
      expect(controller.text, isEmpty);
      expect(canceled, 2);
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

    testWidgets(
      'GlassTextField disables inherited filled theme and preserves 38x38 suffixIcon',
      (tester) async {
        const suffixKey = Key('biometric-suffix');
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(800, 900),
              highContrast: true,
            ),
            child: MaterialApp(
              theme: ThemeData(
                brightness: Brightness.dark,
                inputDecorationTheme: const InputDecorationTheme(
                  filled: true,
                  fillColor: Colors.red,
                ),
              ),
              home: GlassTheme(
                data: const GlassThemeData(profile: GlassOpticalProfile.clear),
                child: const Scaffold(
                  body: Center(
                    child: InheritedGlassSurfaceStyle(
                      surfaceStyle: GlassSurfaceStyle.solid,
                      child: SizedBox(
                        width: 300,
                        child: GlassTextField(
                          height: 52,
                          padding: EdgeInsets.fromLTRB(18, 12, 7, 12),
                          placeholder: 'Name',
                          suffixIcon: SizedBox(
                            key: suffixKey,
                            width: 38,
                            height: 38,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.decoration?.filled, isFalse);
        expect(field.decoration?.fillColor, Colors.transparent);
        expect(field.decoration?.enabledBorder, InputBorder.none);
        expect(field.decoration?.focusedBorder, InputBorder.none);
        expect(field.decoration?.disabledBorder, InputBorder.none);
        expect(field.decoration?.errorBorder, InputBorder.none);

        final suffixSize = tester.getSize(find.byKey(suffixKey));
        expect(suffixSize, const Size(38, 38));
      },
    );

    testWidgets(
      'GlassPasswordField toggles visibility and keeps extraTrailing 38x38',
      (tester) async {
        const bioKey = Key('bio-btn');
        var bioTapped = false;
        await tester.pumpWidget(
          _wrapApp(
            InheritedGlassSurfaceStyle(
              surfaceStyle: GlassSurfaceStyle.solid,
              child: SizedBox(
                width: 320,
                child: GlassPasswordField(
                  height: 52,
                  placeholder: 'Master Password',
                  extraTrailing: GestureDetector(
                    key: bioKey,
                    onTap: () => bioTapped = true,
                    child: const SizedBox(
                      width: 38,
                      height: 38,
                      child: Icon(Icons.face_rounded),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        TextField field() => tester.widget<TextField>(find.byType(TextField));
        expect(field().obscureText, isTrue);
        expect(tester.getSize(find.byKey(bioKey)), const Size(38, 38));

        await tester.tap(find.byIcon(Icons.visibility_outlined));
        await tester.pumpAndSettle();
        expect(field().obscureText, isFalse);

        await tester.tap(find.byKey(bioKey));
        await tester.pumpAndSettle();
        expect(bioTapped, isTrue);
        expect(field().obscureText, isFalse);
      },
    );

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

    testWidgets(
      'GlassMenu inPlaceMorph unmounts inline GlassIconButton and continuously morphs from orb to menu',
      (tester) async {
        await tester.pumpWidget(
          _wrapApp(
            Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.only(top: 24, right: 24),
                child: GlassMenu(
                  inPlaceMorph: true,
                  menuWidth: 236,
                  menuAlignment: GlassMenuAlignment.bottomRight,
                  semanticLabel: 'Morph Menu',
                  triggerBuilder: (_, toggle) => GlassIconButton(
                    size: 44,
                    semanticLabel: 'Morph Trigger',
                    icon: const Icon(Icons.filter_list_rounded),
                    onPressed: toggle,
                  ),
                  items: [
                    GlassMenuItem(title: 'Newest', isSelected: true, onTap: () {}),
                    GlassMenuItem(title: 'Oldest', onTap: () {}),
                  ],
                ),
              ),
            ),
            highContrast: false,
          ),
        );

        expect(find.byType(GlassIconButton), findsOneWidget);
        final triggerRect = tester.getRect(find.byType(GlassIconButton));
        expect(triggerRect.size, const Size(44, 44));

        // Tap trigger to start the in-place single-body morph
        await tester.tap(find.byType(GlassIconButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 55));

        // Inline GlassIconButton MUST be unmounted (not Opacity(0)) so its
        // LiquidGlass.grouped shape is completely unregistered while open.
        expect(find.byType(GlassIconButton), findsNothing);

        // Mid-morph: single morphing glass surface is strictly between 44 and 236
        final morphingRect = tester.getRect(find.byType(LiquidGlass).first);
        expect(morphingRect.width, greaterThan(triggerRect.width));
        expect(morphingRect.width, lessThan(236.0));
        // Originating right edge stays pinned during expansion
        expect(morphingRect.right, closeTo(triggerRect.right, 1.5));

        await tester.pumpAndSettle();
        expect(find.byType(GlassIconButton), findsNothing);
        final settledRect = tester.getRect(find.byType(LiquidGlass).first);
        expect(settledRect.width, closeTo(236.0, 1.0));
        expect(settledRect.right, closeTo(triggerRect.right, 1.5));

        // Dismissing restores the inline GlassIconButton seamlessly
        await tester.tap(find.text('Oldest'));
        await tester.pumpAndSettle();
        expect(find.byType(GlassIconButton), findsOneWidget);
      },
    );

    testWidgets(
      'GlassMenu inPlaceMorph with morphSourceKey expands from enclosing pill and reports overlay activity',
      (tester) async {
        final pillKey = GlobalKey();
        final activeEvents = <bool>[];
        var overlayActive = false;

        await tester.pumpWidget(
          _wrapApp(
            StatefulBuilder(
              builder: (context, setState) {
                final row = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 36,
                      height: 36,
                      child: Icon(Icons.search_rounded),
                    ),
                    const SizedBox(width: 8),
                    GlassMenu(
                      inPlaceMorph: true,
                      morphSourceKey: pillKey,
                      menuWidth: 236,
                      menuAlignment: GlassMenuAlignment.bottomRight,
                      semanticLabel: 'Pill Morph Menu',
                      onOverlayActiveChanged: (active) {
                        activeEvents.add(active);
                        setState(() => overlayActive = active);
                      },
                      morphPlaceholderBuilder: (_) => const Center(
                        child: Icon(Icons.more_horiz_rounded),
                      ),
                      triggerBuilder: (_, toggle) => GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: toggle,
                        child: const SizedBox(
                          width: 36,
                          height: 36,
                          child: Icon(Icons.more_horiz_rounded),
                        ),
                      ),
                      items: [
                        GlassMenuItem(
                          title: 'Newest',
                          isSelected: true,
                          onTap: () {},
                        ),
                        GlassMenuItem(title: 'Oldest', onTap: () {}),
                      ],
                    ),
                  ],
                );

                return Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 24, right: 24),
                    child: SizedBox(
                      key: pillKey,
                      width: 116,
                      height: 44,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (!overlayActive)
                            const Positioned.fill(
                              child: GlassContainer(child: SizedBox.expand()),
                            ),
                          IgnorePointer(
                            ignoring: overlayActive,
                            child: Opacity(
                              opacity: overlayActive ? 0 : 1,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                ),
                                child: row,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            highContrast: false,
          ),
        );

        final pillRect = tester.getRect(find.byKey(pillKey));
        expect(pillRect.size, const Size(116, 44));
        expect(activeEvents, isEmpty);

        // Open menu from the trailing icon inside the grouped pill.
        await tester.tap(find.byIcon(Icons.more_horiz_rounded));
        await tester.pump();
        expect(activeEvents, [true]);

        // Advance to mid-morph (55ms): surface expands from 116 toward 236
        // with the pill's right edge pinned.
        await tester.pump(const Duration(milliseconds: 55));
        final morphingRect = tester.getRect(find.byType(LiquidGlass).first);
        expect(morphingRect.width, greaterThan(116.0));
        expect(morphingRect.width, lessThan(236.0));
        expect(morphingRect.right, closeTo(pillRect.right, 1.5));

        await tester.pumpAndSettle();
        final settledRect = tester.getRect(find.byType(LiquidGlass).first);
        expect(settledRect.width, closeTo(236.0, 1.0));
        expect(settledRect.right, closeTo(pillRect.right, 1.5));
        expect(activeEvents, [true]);

        // Dismiss via menu item and verify callback fires after settle.
        await tester.tap(find.text('Oldest'));
        await tester.pumpAndSettle();
        expect(activeEvents, [true, false]);
      },
    );

    testWidgets(
      'GlassPopover inPlaceMorph unmounts inline GlassIconButton while open',
      (tester) async {
        await tester.pumpWidget(
          _wrapApp(
            Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.only(top: 24, right: 24),
                child: GlassPopover(
                  popoverWidth: 240,
                  popoverHeight: 160,
                  alignment: GlassMenuAlignment.bottomRight,
                  semanticLabel: 'Standalone Morph Popover',
                  triggerBuilder: (_, toggle) => GlassIconButton(
                    size: 44,
                    semanticLabel: 'Popover Trigger',
                    icon: const Icon(Icons.tune_rounded),
                    onPressed: toggle,
                  ),
                  contentBuilder: (_, close) => Padding(
                    padding: const EdgeInsets.all(16),
                    child: GlassButton(label: 'Close Popover', onTap: close),
                  ),
                ),
              ),
            ),
            highContrast: false,
          ),
        );

        expect(find.byType(GlassIconButton), findsOneWidget);
        final triggerRect = tester.getRect(find.byType(GlassIconButton));
        expect(triggerRect.size, const Size(44, 44));

        await tester.tap(find.byType(GlassIconButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 55));

        expect(find.byType(GlassIconButton), findsNothing);

        final morphingRect = tester.getRect(find.byType(LiquidGlass).first);
        expect(morphingRect.width, greaterThan(triggerRect.width));
        expect(morphingRect.width, lessThan(240.0));
        expect(morphingRect.right, closeTo(triggerRect.right, 1.5));

        await tester.pumpAndSettle();
        expect(find.byType(GlassIconButton), findsNothing);
        final settledRect = tester.getRect(find.byType(LiquidGlass).first);
        expect(settledRect.width, closeTo(240.0, 1.0));
        expect(settledRect.right, closeTo(triggerRect.right, 1.5));

        await tester.tap(find.text('Close Popover'));
        await tester.pumpAndSettle();
        expect(find.byType(GlassIconButton), findsOneWidget);
      },
    );

    testWidgets(
      'GlassPopover inPlaceMorph with morphSourceKey expands from enclosing pill and reports overlay activity',
      (tester) async {
        final pillKey = GlobalKey();
        final activeEvents = <bool>[];
        var overlayActive = false;

        await tester.pumpWidget(
          _wrapApp(
            StatefulBuilder(
              builder: (context, setState) {
                final row = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 36,
                      height: 36,
                      child: Icon(Icons.subtitles_rounded),
                    ),
                    const SizedBox(width: 8),
                    GlassPopover(
                      inPlaceMorph: true,
                      morphSourceKey: pillKey,
                      popoverWidth: 236,
                      popoverHeight: 160,
                      alignment: GlassMenuAlignment.bottomRight,
                      semanticLabel: 'Pill Morph Popover',
                      onOverlayActiveChanged: (active) {
                        activeEvents.add(active);
                        setState(() => overlayActive = active);
                      },
                      morphPlaceholderBuilder: (_) => const Center(
                        child: Icon(Icons.volume_up_rounded),
                      ),
                      triggerBuilder: (_, toggle) => GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: toggle,
                        child: const SizedBox(
                          width: 36,
                          height: 36,
                          child: Icon(Icons.volume_up_rounded),
                        ),
                      ),
                      contentBuilder: (_, close) => Padding(
                        padding: const EdgeInsets.all(16),
                        child: GlassButton(label: 'Done', onTap: close),
                      ),
                    ),
                  ],
                );

                return Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 24, right: 24),
                    child: SizedBox(
                      key: pillKey,
                      width: 116,
                      height: 44,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (!overlayActive)
                            const Positioned.fill(
                              child: GlassContainer(child: SizedBox.expand()),
                            ),
                          IgnorePointer(
                            ignoring: overlayActive,
                            child: Opacity(
                              opacity: overlayActive ? 0 : 1,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                ),
                                child: row,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            highContrast: false,
          ),
        );

        final pillRect = tester.getRect(find.byKey(pillKey));
        expect(pillRect.size, const Size(116, 44));
        expect(activeEvents, isEmpty);

        await tester.tap(find.byIcon(Icons.volume_up_rounded));
        await tester.pump();
        expect(activeEvents, [true]);

        await tester.pump(const Duration(milliseconds: 55));
        final morphingRect = tester.getRect(find.byType(LiquidGlass).first);
        expect(morphingRect.width, greaterThan(116.0));
        expect(morphingRect.width, lessThan(236.0));
        expect(morphingRect.right, closeTo(pillRect.right, 1.5));

        await tester.pumpAndSettle();
        final settledRect = tester.getRect(find.byType(LiquidGlass).first);
        expect(settledRect.width, closeTo(236.0, 1.0));
        expect(settledRect.right, closeTo(pillRect.right, 1.5));
        expect(activeEvents, [true]);

        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        expect(activeEvents, [true, false]);
      },
    );
  });
}
