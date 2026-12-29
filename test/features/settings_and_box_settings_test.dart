import 'dart:async';
import 'dart:ui' as ui;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/core/models/app_preferences.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/theme/app_theme.dart';
import 'package:tamalock/ui/core/tamalock_shell.dart';
import 'package:tamalock/ui/features/box_settings/view_models/box_settings_view_model.dart';
import 'package:tamalock/ui/features/box_settings/views/box_settings_view.dart';
import 'package:tamalock/ui/features/settings/view_models/settings_view_model.dart';
import 'package:tamalock/ui/features/settings/views/settings_view.dart';
import 'package:tamalock/ui/features/workspace/views/workspace_view.dart';

import '../fakes/in_memory_preferences_service.dart';
import '../fakes/mock_vault_repository.dart';
import '../fakes/test_app_dependencies.dart';

void main() {
  group('SettingsViewModel & BoxSettingsViewModel', () {
    test('mutate preferences and box policies cleanly', () async {
      final repo = MockVaultRepository(seeded: true);
      addTearDown(repo.dispose);
      await repo.initialize();
      final prefs = PreferencesRepository(
        service: InMemoryPreferencesService(),
      );
      addTearDown(prefs.dispose);
      await prefs.load();

      final settingsVm = SettingsViewModel(
        preferencesRepository: prefs,
        vaultRepository: repo,
      );
      addTearDown(settingsVm.dispose);
      await settingsVm.setThemeMode(ThemeMode.light);
      await settingsVm.setLockOnFold(false);
      expect(settingsVm.preferences.themeMode, AppThemeMode.light);
      expect(settingsVm.preferences.lockOnFold, isFalse);

      final boxVm = BoxSettingsViewModel(
        vaultRepository: repo,
        initialBox: repo.boxes.first,
      );
      addTearDown(boxVm.dispose);
      expect(await boxVm.renameBox('Renamed Vault'), isTrue);
      expect(boxVm.state.box.name, 'Renamed Vault');
      expect(
        await boxVm.changePassword(
          currentPassword: 'demo123',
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
      final deps = createMockAppDependencies(seeded: true);
      await deps.initialize();
      addTearDown(deps.dispose);

      tester.view.physicalSize = const Size(430, 1400);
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

    testWidgets(
      'Book-Pose Workspace & Box Settings render cleanly without overflow',
      (WidgetTester tester) async {
        final deps = createMockAppDependencies(seeded: true);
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
      },
    );

    testWidgets('gates platform capabilities cleanly for Windows/Desktop', (
      tester,
    ) async {
      final vaultRepo = MockVaultRepository(
        seeded: true,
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
      final deps = createMockAppDependencies(vaultRepository: vaultRepo);
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        TamalockMaterialShell(
          dependencies: deps,
          home: SettingsView(
            preferencesRepository: deps.preferencesRepository,
            vaultRepository: vaultRepo,
          ),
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
        final deps = createMockAppDependencies(seeded: true);
        await deps.initialize();
        addTearDown(deps.dispose);

        GlassOpticalProfile? observedProfile;

        await tester.pumpWidget(
          TamalockMaterialShell(
            dependencies: deps,
            home: Builder(
              builder: (context) {
                observedProfile = GlassTheme.of(context).profile;
                return SettingsView(
                  preferencesRepository: deps.preferencesRepository,
                  vaultRepository: deps.vaultRepository,
                );
              },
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
          deps.preferencesRepository.preferences.glassOpticalProfile,
          AppGlassProfile.clear,
        );
        expect(observedProfile, GlassOpticalProfile.clear);

        await tester.tap(find.text('Regular'));
        await tester.pumpAndSettle();
        expect(
          deps.preferencesRepository.preferences.glassOpticalProfile,
          AppGlassProfile.regular,
        );
        expect(observedProfile, GlassOpticalProfile.regular);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'BoxSettingsView Back pops route, Export shows busy indicator and ignores duplicate taps, and Delete pops on confirm',
      (tester) async {
        final repo = MockVaultRepository(seeded: true);
        await repo.initialize();
        final box = repo.boxes.first;

        var exportCalls = 0;
        final exportGate = Completer<bool>();
        repo.onExportBoxArchive = (boxId, boxName) {
          exportCalls++;
          return exportGate.future;
        };

        final deps = createMockAppDependencies(vaultRepository: repo);
        addTearDown(deps.dispose);

        await tester.pumpWidget(
          TamalockMaterialShell(
            dependencies: deps,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) =>
                            BoxSettingsView(vaultRepository: repo, box: box),
                      ),
                    ),
                    child: const Text('Open Box Settings'),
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
        await tester.pump();
        expect(exportCalls, 1);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        await tester.tap(find.text('Export Box'));
        await tester.pump();
        expect(exportCalls, 1);
        exportGate.complete(true);
        await tester.pumpAndSettle();
        expect(find.byType(CircularProgressIndicator), findsNothing);

        // Delete Box confirms and pops back.
        await tester.tap(find.text('Delete Box'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(GlassButton, 'Delete Box'));
        await tester.pumpAndSettle();
        expect(find.text('Open Box Settings'), findsOneWidget);
        expect(repo.findBox(box.id), isNull);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'BoxSettingsView auto-pops when box is deleted externally and Settings About shows 0.5.3',
      (WidgetTester tester) async {
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final prefs = PreferencesRepository(
          service: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final box = repo.boxes.first;

        await tester.pumpWidget(
          GlassTheme(
            data: const GlassThemeData(),
            child: MaterialApp(
              theme: AppTheme.darkTheme(),
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => Navigator.of(ctx).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            BoxSettingsView(vaultRepository: repo, box: box),
                      ),
                    ),
                    child: const Text('Launch BoxSettings'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Launch BoxSettings'));
        await tester.pumpAndSettle();
        expect(find.text('Delete Box'), findsOneWidget);

        await repo.deleteBox(box.id);
        await tester.pumpAndSettle();
        expect(find.text('Launch BoxSettings'), findsOneWidget);

        await tester.pumpWidget(
          GlassTheme(
            data: const GlassThemeData(),
            child: MaterialApp(
              theme: AppTheme.darkTheme(),
              home: SettingsView(
                preferencesRepository: prefs,
                vaultRepository: repo,
              ),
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
      'SettingsViewModel ignores preference notifications after dispose',
      () async {
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final prefs = PreferencesRepository(
          service: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final vm = SettingsViewModel(
          preferencesRepository: prefs,
          vaultRepository: repo,
        );
        vm.dispose();
        await expectLater(prefs.setThemeMode(ThemeMode.light), completes);
      },
    );
  });
}
