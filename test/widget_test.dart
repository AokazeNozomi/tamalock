import 'dart:ui' as ui;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tamalock/data/services/apple_platform_bridge.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/main.dart';
import 'package:tamalock/theme/app_theme.dart';
import 'package:tamalock/ui/core/app_dependencies.dart';
import 'package:tamalock/ui/features/box_settings/views/box_settings_view.dart';
import 'package:tamalock/ui/features/settings/views/settings_view.dart';
import 'package:tamalock/ui/features/workspace/views/workspace_view.dart';

void main() {
  testWidgets('Empty vault renders First-Run Welcome and defaults prefs cleanly', (
    WidgetTester tester,
  ) async {
    final deps = AppDependencies.mock(seeded: false);
    addTearDown(deps.dispose);

    await tester.pumpWidget(TamalockApp(dependencies: deps));
    await tester.pumpAndSettle();

    expect(find.text('Tamalock'), findsOneWidget);
    expect(find.text('Create Box'), findsOneWidget);
    expect(find.text('Open Existing…'), findsOneWidget);
    expect(deps.preferencesRepository.preferences.deleteOriginalsByDefault, isTrue);
    expect(deps.preferencesRepository.preferences.lockOnFold, isTrue);
  });

  testWidgets('Workspace adapts cleanly across all 5 canonical viewport sizes', (
    WidgetTester tester,
  ) async {
    const sizes = <Size>[
      Size(402, 874), // iPhone 17 Pro
      Size(466, 678), // iPhone Duo Folded Cover
      Size(626, 890), // iPhone Duo Unfolded Portrait
      Size(890, 626), // iPhone Duo Unfolded Landscape
      Size(1366, 1024), // iPad Pro 13-inch / Desktop
    ];

    for (final size in sizes) {
      final deps = AppDependencies.mock(seeded: true);
      await deps.initialize();

      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(TamalockApp(dependencies: deps));
      await tester.pumpAndSettle();

      final expectSidebar = size.width >= 840;
      if (expectSidebar) {
        expect(find.text('Tamalock'), findsOneWidget);
      } else {
        // Direct 3B bottom dock shows active box name on dock capsule
        expect(find.text('Manga Library'), findsWidgets);
      }
      expect(tester.takeException(), isNull);
      deps.dispose();
    }

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });

  testWidgets('Settings Option A renders Light & Dark and Tabletop/Book Pose splits', (
    WidgetTester tester,
  ) async {
    final deps = AppDependencies.mock(seeded: true);
    await deps.initialize();
    addTearDown(deps.dispose);

    // 1. Light Mode compact (taller viewport so General, Security & About fit)
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await deps.preferencesRepository.setThemeMode(ThemeMode.light);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        darkTheme: AppTheme.darkTheme(),
        themeMode: ThemeMode.light,
        home: SettingsView(
          preferencesRepository: deps.preferencesRepository,
          vaultRepository: deps.vaultRepository,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('GENERAL'), findsOneWidget);
    expect(find.text('SECURITY'), findsOneWidget);
    expect(find.text('ABOUT'), findsOneWidget);
    expect(find.text('Post-Quantum v2'), findsOneWidget);

    // 2. Tabletop horizontal half-fold split
    const tabletopPosture = FoldPostureGeometry(
      posture: FoldPosture.tabletop,
      hingeBounds: ui.Rect.fromLTWH(0, 420, 626, 16),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: SettingsView(
          preferencesRepository: deps.preferencesRepository,
          vaultRepository: deps.vaultRepository,
          postureOverride: tabletopPosture,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('GENERAL'), findsOneWidget);
    await tester.tap(find.text('Security'));
    await tester.pumpAndSettle();
    expect(find.text('SECURITY'), findsOneWidget);
    expect(find.text('Post-Quantum v2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Book-Pose Workspace & Box Settings render cleanly without overflow', (
    WidgetTester tester,
  ) async {
    final deps = AppDependencies.mock(seeded: true);
    await deps.initialize();
    addTearDown(deps.dispose);

    tester.view.physicalSize = const Size(890, 626);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const bookPosture = FoldPostureGeometry(
      posture: FoldPosture.bookHalfOpened,
      hingeBounds: ui.Rect.fromLTWH(437, 0, 16, 626),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: WorkspaceView(
          dependencies: deps,
          postureOverride: bookPosture,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tamalock'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Box Settings view
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: BoxSettingsView(
          vaultRepository: deps.vaultRepository,
          box: deps.vaultRepository.boxes.first,
          postureOverride: bookPosture,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Change Password'), findsOneWidget);
    expect(find.text('Post-Quantum'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Desktop Finder drag-and-drop shows GlassDropZone and encrypts files', (
    WidgetTester tester,
  ) async {
    final deps = AppDependencies.mock(seeded: true);
    await deps.initialize();
    addTearDown(deps.dispose);

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(TamalockApp(dependencies: deps));
    await tester.pumpAndSettle();

    // Drag hover activates GlassDropZone overlay
    deps.desktopDropService.emitDragState(true);
    await tester.pumpAndSettle();
    expect(find.text('Drop to Encrypt in Manga Library'), findsOneWidget);

    // Dropping files hides overlay and encrypts them into active box
    deps.desktopDropService.emitDroppedFiles(const [
      StagedImportFile(
        path: '/mock/dropped_chapter.cbz',
        name: 'Dropped_Chapter.cbz',
        kind: VaultItemKind.comic,
        mimeType: 'application/vnd.comicbook+zip',
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Drop to Encrypt in Manga Library'), findsNothing);
    final items = await deps.vaultRepository.listItems(boxId: 'box-manga');
    expect(items.any((i) => i.name == 'Dropped_Chapter.cbz'), isTrue);
  });
}
