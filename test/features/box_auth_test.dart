import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/features/box_auth/create_box_controller.dart';
import 'package:tamalock/features/box_auth/create_box_sheet.dart';
import 'package:tamalock/features/box_auth/unlock_box_controller.dart';
import 'package:tamalock/features/box_auth/unlock_box_sheet.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/platform/desktop_drop_service.dart';
import 'package:tamalock/platform/share_target_service.dart';
import 'package:tamalock/platform/tamalock_platform_bridge.dart';

import '../fakes/in_memory_preferences_service.dart';
import '../fakes/test_vault_harness.dart';

/// Builds a real-store [TestVaultEnv] wired to [PlatformBiometricPqSeedStore]
/// so biometric enrollment/unlock faults flow through [TestVaultPlatformBridge].
TestVaultEnv _createBioTestEnv({
  bool withICloud = false,
  VaultCapabilities? capabilities,
}) {
  final root = Directory.systemTemp.createTempSync('tamalock_box_auth_bio_');
  addTearDown(() {
    if (root.existsSync()) {
      root.deleteSync(recursive: true);
    }
  });
  final bridge = TestVaultPlatformBridge(
    root,
    deviceId: 'test-device-01',
    isICloudAvailable: withICloud,
  );
  final store = TamalockBundleStore(
    localRootDir: Directory('${root.path}/local'),
    iCloudRootDir: withICloud ? Directory('${root.path}/icloud') : null,
    deviceId: 'test-device-01',
    defaultArgon2Params: Argon2idParams.testing,
    biometricStore: PlatformBiometricPqSeedStore(bridge),
  );
  final prefsStore = InMemoryPreferencesService();
  final dropService = DesktopDropService(bindChannel: false);
  final shareService = ShareTargetService(bindChannel: false);
  addTearDown(dropService.dispose);
  addTearDown(shareService.dispose);
  return TestVaultEnv(
    root: root,
    store: store,
    bridge: bridge,
    prefsStore: prefsStore,
    dropService: dropService,
    shareService: shareService,
    capabilities:
        capabilities ??
        VaultCapabilities(
          biometryKind: BiometryKind.faceID,
          isICloudAvailable: withICloud,
          cloudSyncKind: withICloud ? CloudSyncKind.icloud : CloudSyncKind.none,
          supportsPhotoLibrary: true,
          supportsCamera: true,
        ),
    evictedCount: ValueNotifier<int>(0),
    extraOverrides: const [],
  );
}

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
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Box Auth ViewModels', () {
    test('CreateBoxController validates and creates a new PQ v2 box', () async {
      final env = createTestVaultEnv();
      await env.initialize();
      final sub = env.container.listen(createBoxControllerProvider, (_, _) {});
      addTearDown(sub.close);
      final ctrl = env.container.read(createBoxControllerProvider.notifier);

      expect(await ctrl.submit(name: '', password: ''), isNull);
      expect(
        env.container.read(createBoxControllerProvider).errorMessage,
        isNotNull,
      );

      final created = await ctrl.submit(name: 'Travel', password: 'secret');
      expect(created, isNotNull);
      expect(created!.name, 'Travel');
      expect(created.isUnlocked, isTrue);
    });

    test(
      'UnlockBoxController rejects wrong password and unlocks with correct one',
      () async {
        final env = createTestVaultEnv();
        final seeded = await seedTestVault(env);
        final locked = seeded.lockedBox;
        final sub = env.container.listen(
          unlockBoxControllerProvider(locked.id),
          (_, _) {},
        );
        addTearDown(sub.close);
        final ctrl = env.container.read(
          unlockBoxControllerProvider(locked.id).notifier,
        );

        expect(await ctrl.unlockWithPassword('wrong-pw'), isNull);
        expect(
          env.container
              .read(unlockBoxControllerProvider(locked.id))
              .errorMessage,
          isNotNull,
        );

        final unlocked = await ctrl.unlockWithPassword('pw');
        expect(unlocked, isNotNull);
        expect(unlocked!.isUnlocked, isTrue);
      },
    );

    test('UnlockBoxController returns unlocked BoxSummary even when biometric enrollment throws', () async {
      final env = _createBioTestEnv(
        capabilities: const VaultCapabilities(
          biometryKind: BiometryKind.faceID,
          isICloudAvailable: false,
        ),
      );
      var enrollCalls = 0;
      env.bridge.onCreateBiometricSeed96 = (_) async {
        enrollCalls++;
        throw StateError('Biometric hardware enrollment failed');
      };
      await env.initialize();
      final box = await env.catalog.createBox(
        name: 'Password Box',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'correct-password',
      );
      await env.catalog.lockBox(box.id);

      final sub = env.container.listen(
        unlockBoxControllerProvider(box.id),
        (_, _) {},
      );
      addTearDown(sub.close);
      final ctrl = env.container.read(
        unlockBoxControllerProvider(box.id).notifier,
      );

      expect(ctrl.canEnrollBiometricOnUnlock, isTrue);
      ctrl.toggleEnrollBiometric();
      expect(
        env.container
            .read(unlockBoxControllerProvider(box.id))
            .enableBiometricOnUnlock,
        isTrue,
      );

      final result = await ctrl.unlockWithPassword('correct-password');
      expect(enrollCalls, 1);
      expect(result, isNotNull);
      expect(result!.id, box.id);
      expect(result.isUnlocked, isTrue);
    });
  });

  group('Create & Unlock Box Sheets', () {
    testWidgets(
      'showCreateBoxSheet uses GlassPasswordField with 38x38 Face ID button and hides local-only storage picker',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final env = createTestVaultEnv(
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: false,
            cloudSyncKind: CloudSyncKind.none,
          ),
        );
        await tester.runAsync(env.initialize);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: wrapRiverpodGlass(
              Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () => showCreateBoxSheet(context: context),
                      child: const Text('Open Create'),
                    ),
                  ),
                ),
              ),
              overrides: const [],
            ),
          ),
        );
        await tester.tap(find.text('Open Create'));
        await tester.pumpAndSettle();

        expect(find.byType(GlassPicker), findsNothing);
        expect(find.text('On This iPad'), findsNothing);

        EditableText passwordField() => tester.widget<EditableText>(
          find.descendant(
            of: find.byType(GlassPasswordField),
            matching: find.byType(EditableText),
          ),
        );
        expect(passwordField().obscureText, isTrue);
        await tester.tap(find.bySemanticsLabel('Show password'));
        await tester.pumpAndSettle();
        expect(passwordField().obscureText, isFalse);

        final faceIdFinder = find.ancestor(
          of: find.bySemanticsLabel('Face ID'),
          matching: find.byType(GlassIconButton),
        );
        expect(tester.getSize(faceIdFinder), equals(const Size(38, 38)));
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );

    testWidgets(
      'showCreateBoxSheet shows storage picker menu when hasSyncedStorage is true',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final env = createTestVaultEnv(
          withICloud: true,
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: true,
            cloudSyncKind: CloudSyncKind.icloud,
          ),
        );
        await tester.runAsync(env.initialize);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: wrapRiverpodGlass(
              Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () => showCreateBoxSheet(context: context),
                      child: const Text('Open Create Synced'),
                    ),
                  ),
                ),
              ),
              overrides: const [],
            ),
          ),
        );
        await tester.tap(find.text('Open Create Synced'));
        await tester.pumpAndSettle();

        final menuFinder = find.byType(GlassMenu);
        expect(menuFinder, findsOneWidget);
        expect(
          tester.widget<GlassMenu>(menuFinder).menuBorderRadius,
          equals(30),
        );
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );

    testWidgets(
      'showUnlockBoxSheet uses GlassPasswordField toggle and exact 38x38 Face ID button',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final env = _createBioTestEnv(
          withICloud: true,
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: true,
            cloudSyncKind: CloudSyncKind.icloud,
          ),
        );
        final locked = (await tester.runAsync(() async {
          await env.initialize();
          final box = await env.catalog.createBox(
            name: 'Locked Vault',
            unlockPolicy: UnlockPolicy.biometricOrPassword,
            password: 'pw',
          );
          await env.catalog.lockBox(box.id);
          return env.container.read(boxSummaryProvider(box.id))!;
        }))!;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: wrapRiverpodGlass(
              Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () =>
                          showUnlockBoxSheet(context: context, box: locked),
                      child: const Text('Open Unlock'),
                    ),
                  ),
                ),
              ),
              overrides: const [],
            ),
          ),
        );
        await tester.tap(find.text('Open Unlock'));
        await tester.pumpAndSettle();

        EditableText passwordField() => tester.widget<EditableText>(
          find.descendant(
            of: find.byType(GlassPasswordField),
            matching: find.byType(EditableText),
          ),
        );
        expect(passwordField().obscureText, isTrue);
        await tester.tap(find.bySemanticsLabel('Show password'));
        await tester.pumpAndSettle();
        expect(passwordField().obscureText, isFalse);

        final faceIdFinder = find.ancestor(
          of: find.bySemanticsLabel('Face ID'),
          matching: find.byType(GlassIconButton),
        );
        expect(tester.getSize(faceIdFinder), equals(const Size(38, 38)));
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );

    testWidgets(
      'LockedBoxGateView auto-triggers biometric unlock when enabled and falls back cleanly on cancel',
      (tester) async {
        final env = _createBioTestEnv(
          withICloud: true,
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: true,
            cloudSyncKind: CloudSyncKind.icloud,
          ),
        );
        final locked = (await tester.runAsync(() async {
          await env.initialize();
          final box = await env.catalog.createBox(
            name: 'Bio Vault',
            unlockPolicy: UnlockPolicy.biometricOrPassword,
            password: 'pw',
          );
          await env.catalog.lockBox(box.id);
          return env.container.read(boxSummaryProvider(box.id))!;
        }))!;

        final bioCalls = <bool>[];
        BoxSummary? unlockedBox;
        env.bridge.onFetchBiometricSeed96 = (account, reason) async {
          bioCalls.add(true);
          return Uint8List.fromList(List<int>.generate(96, (i) => i ^ 0x5A));
        };

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: wrapRiverpodGlass(
              Scaffold(
                body: LockedBoxGateView(
                  box: locked,
                  onUnlocked: (b) => unlockedBox = b,
                ),
              ),
              overrides: const [],
            ),
          ),
        );
        await tester.tap(find.text('View Contents'));
        await _waitForCondition(tester, () => unlockedBox != null);
        await tester.pumpAndSettle();

        expect(bioCalls, [true]);
        expect(unlockedBox?.id, locked.id);
        expect(find.byType(GlassPasswordField), findsNothing);

        // When biometric fails/cancels, fall back to the unlock sheet.
        await tester.runAsync(() => env.catalog.lockBox(locked.id));
        await tester.pumpAndSettle();
        unlockedBox = null;
        bioCalls.clear();
        env.bridge.onFetchBiometricSeed96 = (account, reason) async {
          bioCalls.add(true);
          throw StateError('Cancelled');
        };

        await tester.tap(find.text('View Contents'));
        await _waitForCondition(
          tester,
          () => find.byType(GlassPasswordField).evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();

        expect(bioCalls, [true]);
        expect(unlockedBox, isNull);
        expect(find.byType(GlassPasswordField), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'LockedBoxGateView skips biometric prompt for passwordOnly boxes',
      (tester) async {
        final env = _createBioTestEnv(
          withICloud: true,
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: true,
            cloudSyncKind: CloudSyncKind.icloud,
          ),
        );
        final locked = (await tester.runAsync(() async {
          await env.initialize();
          final box = await env.catalog.createBox(
            name: 'Password Vault',
            unlockPolicy: UnlockPolicy.passwordOnly,
            password: 'pw',
          );
          await env.catalog.lockBox(box.id);
          return env.container.read(boxSummaryProvider(box.id))!;
        }))!;

        var unlockCalls = 0;
        env.bridge.onFetchBiometricSeed96 = (account, reason) async {
          unlockCalls++;
          return Uint8List.fromList(List<int>.generate(96, (i) => i ^ 0x5A));
        };

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: wrapRiverpodGlass(
              Scaffold(
                body: LockedBoxGateView(box: locked, onUnlocked: (_) {}),
              ),
              overrides: const [],
            ),
          ),
        );
        await tester.tap(find.text('View Contents'));
        await tester.pumpAndSettle();

        expect(unlockCalls, 0);
        expect(find.byType(GlassPasswordField), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
