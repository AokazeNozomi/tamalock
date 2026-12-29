import 'dart:async';
import 'dart:ui' as ui;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/models/app_preferences.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/features/box_settings/box_settings_controller.dart';
import 'package:tamalock/features/box_settings/box_settings_view.dart';
import 'package:tamalock/features/settings/preferences_controller.dart';
import 'package:tamalock/features/settings/settings_controller.dart';
import 'package:tamalock/features/settings/settings_view.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/workspace/workspace_view.dart';
import 'package:tamalock/app/app_shell.dart';

import '../fakes/test_vault_harness.dart';

Future<void> _waitForCondition(
  WidgetTester tester,
  bool Function() predicate, {
  int maxSteps = 100,
}) async {
  for (var i = 0; i < maxSteps && !predicate(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
}

void main() {
  group('SettingsController & BoxSettingsController', () {
    test('mutate preferences and box policies cleanly', () async {
      final env = createTestVaultEnv();
      final seeded = await seedTestVault(env);

      final settingsSub = env.container.listen(
        settingsControllerProvider,
        (_, _) {},
      );
      addTearDown(settingsSub.close);
      final settingsCtrl = env.container.read(
        settingsControllerProvider.notifier,
      );
      await settingsCtrl.setThemeMode(ThemeMode.light);
      await settingsCtrl.setLockOnFold(false);
      final prefs = env.container.read(preferencesControllerProvider);
      expect(prefs.themeMode, AppThemeMode.light);
      expect(prefs.lockOnFold, isFalse);

      final boxId = seeded.primaryBox.id;
      final boxSub = env.container.listen(
        boxSettingsControllerProvider(boxId),
        (_, _) {},
      );
      addTearDown(boxSub.close);
      final boxCtrl = env.container.read(
        boxSettingsControllerProvider(boxId).notifier,
      );
      expect(await boxCtrl.renameBox('Renamed Vault'), isTrue);
      expect(
        env.container.read(boxSettingsControllerProvider(boxId)).box?.name,
        'Renamed Vault',
      );
      expect(
        await boxCtrl.changePassword(
          currentPassword: 'pw',
          newPassword: 'next-password',
          confirmPassword: 'next-password',
        ),
        isNull,
      );
    });
  });

  group('Settings & Box Settings Views', () {
    testWidgets('renders Light & Dark and Tabletop split layouts', (
      WidgetTester tester,
    ) async {
      final env = createTestVaultEnv();
      await tester.runAsync(() => seedTestVault(env));

      tester.view.physicalSize = const Size(430, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.runAsync(() => env.prefs.setThemeMode(ThemeMode.light));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: env.container,
          child: wrapRiverpodGlass(
            const SettingsView(),
            overrides: const [],
            themeMode: ThemeMode.light,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('GENERAL'), findsOneWidget);
      expect(find.text('SECURITY'), findsOneWidget);
      expect(find.text('ABOUT'), findsOneWidget);
      expect(find.text('Post-Quantum v2'), findsOneWidget);

      const tabletopPosture = FoldPostureGeometry(
        posture: FoldPosture.tabletop,
        hingeBounds: ui.Rect.fromLTWH(0, 420, 626, 16),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: env.container,
          child: wrapRiverpodGlass(
            const SettingsView(postureOverride: tabletopPosture),
            overrides: const [],
            themeMode: ThemeMode.dark,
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

    testWidgets(
      'Book-Pose Workspace & Box Settings render cleanly without overflow',
      (WidgetTester tester) async {
        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;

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
          UncontrolledProviderScope(
            container: env.container,
            child: wrapRiverpodGlass(
              const WorkspaceView(postureOverride: bookPosture),
              overrides: const [],
              themeMode: ThemeMode.dark,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Tamalock'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: wrapRiverpodGlass(
              BoxSettingsView(
                box: seeded.primaryBox,
                postureOverride: bookPosture,
              ),
              overrides: const [],
              themeMode: ThemeMode.dark,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Change Password'), findsOneWidget);
        expect(find.text('Post-Quantum'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('gates platform capabilities cleanly for Windows/Desktop', (
      tester,
    ) async {
      final env = createTestVaultEnv(
        capabilities: const VaultCapabilities(
          biometryKind: BiometryKind.windowsHello,
          isICloudAvailable: false,
          cloudSyncKind: CloudSyncKind.none,
          supportsSyncedFolderConfig: true,
          supportsPhotoLibrary: false,
          supportsDeletePhotoOriginals: false,
          supportsFoldPostures: false,
          supportsScreenCaptureBlock: true,
        ),
      );
      await tester.runAsync(() => seedTestVault(env));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: env.container,
          child: const TamalockMaterialShell(home: SettingsView()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Synced Folder'), findsOneWidget);
      expect(find.text('Block Screenshots & Capture'), findsOneWidget);
      expect(find.text('Windows Hello · Hybrid PQ'), findsOneWidget);
      expect(find.text('iCloud'), findsNothing);
      expect(find.text('Delete Originals After Import'), findsNothing);
      expect(find.text('Lock on Fold'), findsNothing);
    });

    testWidgets(
      'Toggling Glass Style in Settings updates GlassTheme.of(context).profile live',
      (WidgetTester tester) async {
        final env = createTestVaultEnv();
        await tester.runAsync(() => seedTestVault(env));

        GlassOpticalProfile? observedProfile;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: TamalockMaterialShell(
              home: Builder(
                builder: (context) {
                  observedProfile = GlassTheme.of(context).profile;
                  return const SettingsView();
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Glass Style'), findsOneWidget);
        expect(find.text('Clear'), findsOneWidget);
        expect(find.text('Regular'), findsOneWidget);
        expect(observedProfile, GlassOpticalProfile.regular);

        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();
        expect(
          env.container.read(preferencesControllerProvider).glassOpticalProfile,
          AppGlassProfile.clear,
        );
        expect(observedProfile, GlassOpticalProfile.clear);

        await tester.tap(find.text('Regular'));
        await tester.pumpAndSettle();
        expect(
          env.container.read(preferencesControllerProvider).glassOpticalProfile,
          AppGlassProfile.regular,
        );
        expect(observedProfile, GlassOpticalProfile.regular);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'BoxSettingsView Back pops route, Export shows busy indicator and ignores duplicate taps, and Delete pops on confirm',
      (tester) async {
        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final box = seeded.primaryBox;

        var exportCalls = 0;
        final exportGate = Completer<bool>();
        env.bridge.onExportBundle =
            ({
              required String sourcePath,
              required String suggestedName,
              String? authorizedSyncedRoot,
            }) {
              exportCalls++;
              return exportGate.future;
            };

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: TamalockMaterialShell(
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).push<bool>(
                        MaterialPageRoute(
                          builder: (_) => BoxSettingsView(box: box),
                        ),
                      ),
                      child: const Text('Open Box Settings'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Back button pops cleanly.
        await tester.tap(find.text('Open Box Settings'));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Back'));
        await tester.pumpAndSettle();
        expect(find.text('Open Box Settings'), findsOneWidget);

        // Export Box shows busy spinner and prevents duplicate taps.
        await tester.tap(find.text('Open Box Settings'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Export Box'));
        await _waitForCondition(tester, () => exportCalls == 1);
        await tester.pump();
        expect(exportCalls, 1);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        await tester.tap(find.text('Export Box'));
        await tester.pump();
        expect(exportCalls, 1);
        exportGate.complete(true);
        await _waitForCondition(
          tester,
          () => find.byType(CircularProgressIndicator).evaluate().isEmpty,
        );
        await tester.pumpAndSettle();
        expect(find.byType(CircularProgressIndicator), findsNothing);

        // Delete Box confirms and pops back.
        await tester.tap(find.text('Delete Box'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(GlassButton, 'Delete Box'));
        await _waitForCondition(
          tester,
          () => env.container.read(boxSummaryProvider(box.id)) == null,
        );
        await tester.pumpAndSettle();
        expect(find.text('Open Box Settings'), findsOneWidget);
        expect(env.container.read(boxSummaryProvider(box.id)), isNull);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'BoxSettingsView auto-pops when box is deleted externally and Settings About shows 0.5.3',
      (WidgetTester tester) async {
        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final box = seeded.primaryBox;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: wrapRiverpodGlass(
              Builder(
                builder: (ctx) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => Navigator.of(ctx).push(
                      MaterialPageRoute<void>(
                        builder: (_) => BoxSettingsView(box: box),
                      ),
                    ),
                    child: const Text('Launch BoxSettings'),
                  ),
                ),
              ),
              overrides: const [],
              themeMode: ThemeMode.dark,
            ),
          ),
        );
        await tester.tap(find.text('Launch BoxSettings'));
        await tester.pumpAndSettle();
        expect(find.text('Delete Box'), findsOneWidget);

        await tester.runAsync(() => env.catalog.deleteBox(box.id));
        await tester.pumpAndSettle();
        expect(find.text('Launch BoxSettings'), findsOneWidget);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: wrapRiverpodGlass(
              const SettingsView(),
              overrides: const [],
              themeMode: ThemeMode.dark,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Tamalock 0.5.3'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Tamalock 0.5.3'), findsOneWidget);
        expect(find.text('Tamalock 2.0'), findsNothing);
      },
    );

    test(
      'SettingsController ignores preference notifications after dispose',
      () async {
        final env = createTestVaultEnv();
        await seedTestVault(env);
        final sub = env.container.listen(settingsControllerProvider, (_, _) {});
        sub.close();
        await Future<void>.delayed(Duration.zero);
        await expectLater(env.prefs.setThemeMode(ThemeMode.light), completes);
      },
    );

    testWidgets(
      'Single-pane SettingsView mutates Appearance, Glass Style, and Lock Screen Media in a fresh ProviderScope after disposal microtasks',
      (WidgetTester tester) async {
        final env = createTestVaultEnv();

        tester.view.physicalSize = const Size(430, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: env.overrides,
            child: const TamalockMaterialShell(home: SettingsView()),
          ),
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 50));

        final scopeContainer = tester.container(of: find.byType(SettingsView));

        await tester.tap(find.text('Light'));
        await tester.pumpAndSettle();
        expect(
          scopeContainer.read(preferencesControllerProvider).themeMode,
          AppThemeMode.light,
        );
        expect(
          (await tester.runAsync(() => env.prefsStore.load()))!.themeMode,
          AppThemeMode.light,
        );
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();
        expect(
          scopeContainer
              .read(preferencesControllerProvider)
              .glassOpticalProfile,
          AppGlassProfile.clear,
        );
        expect(tester.takeException(), isNull);

        final lockScreenMediaFinder = find.text(
          'Show Media Info on Lock Screen',
        );
        await tester.scrollUntilVisible(
          lockScreenMediaFinder,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(lockScreenMediaFinder);
        await tester.pumpAndSettle();
        expect(
          scopeContainer
              .read(preferencesControllerProvider)
              .showMediaInfoOnLockScreen,
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'BoxSettingsController handles external deletion while busy and disables Delete Box',
      (WidgetTester tester) async {
        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final box = seeded.primaryBox;
        var exportCalls = 0;
        final exportGate = Completer<bool>();
        env.bridge.onExportBundle =
            ({
              required String sourcePath,
              required String suggestedName,
              String? authorizedSyncedRoot,
            }) {
              exportCalls++;
              return exportGate.future;
            };

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: TamalockMaterialShell(home: BoxSettingsView(box: box)),
          ),
        );
        await tester.pumpAndSettle();

        final ctrl = env.container.read(
          boxSettingsControllerProvider(box.id).notifier,
        );
        final exportFuture = ctrl.exportBox();
        await _waitForCondition(tester, () => exportCalls == 1);
        await tester.pump();
        expect(
          env.container.read(boxSettingsControllerProvider(box.id)).isBusy,
          isTrue,
        );
        final deleteTile = tester.widget<GlassListTile>(
          find.widgetWithText(GlassListTile, 'Delete Box'),
        );
        expect(deleteTile.enabled, isFalse);

        // External deletion while export is in flight must still flip boxDeleted.
        await tester.runAsync(() => env.catalog.deleteBox(box.id));
        await tester.pump();
        expect(
          env.container.read(boxSettingsControllerProvider(box.id)).boxDeleted,
          isTrue,
        );
        exportGate.complete(false);
        await tester.runAsync(() => exportFuture);
        await _waitForCondition(
          tester,
          () =>
              !env.container.read(boxSettingsControllerProvider(box.id)).isBusy,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
