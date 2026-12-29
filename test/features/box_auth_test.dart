import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/theme/app_theme.dart';
import 'package:tamalock/ui/features/box_auth/view_models/create_box_view_model.dart';
import 'package:tamalock/ui/features/box_auth/view_models/unlock_box_view_model.dart';
import 'package:tamalock/ui/features/box_auth/views/create_box_sheet.dart';
import 'package:tamalock/ui/features/box_auth/views/unlock_box_sheet.dart';

import '../fakes/mock_vault_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget wrapApp(Widget child) => GlassTheme(
    data: const GlassThemeData(),
    child: MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(body: child),
    ),
  );

  group('Box Auth ViewModels', () {
    test('CreateBoxViewModel validates and creates a new PQ v2 box', () async {
      final repo = MockVaultRepository(seeded: false);
      addTearDown(repo.dispose);
      await repo.initialize();
      final vm = CreateBoxViewModel(vaultRepository: repo);
      addTearDown(vm.dispose);

      expect(await vm.submit(name: '', password: ''), isNull);
      expect(vm.state.errorMessage, isNotNull);

      final created = await vm.submit(name: 'Travel', password: 'secret');
      expect(created, isNotNull);
      expect(created!.name, 'Travel');
      expect(created.isUnlocked, isTrue);
    });

    test(
      'UnlockBoxViewModel rejects wrong password and unlocks with correct one',
      () async {
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final locked = repo.boxes.firstWhere((b) => !b.isUnlocked);
        final vm = UnlockBoxViewModel(vaultRepository: repo, box: locked);
        addTearDown(vm.dispose);

        expect(await vm.unlockWithPassword('wrong-pw'), isNull);
        expect(vm.state.errorMessage, isNotNull);

        final unlocked = await vm.unlockWithPassword('demo123');
        expect(unlocked, isNotNull);
        expect(unlocked!.isUnlocked, isTrue);
      },
    );

    test('UnlockBoxViewModel returns unlocked BoxSummary even when biometric enrollment throws', () async {
      final repo = MockVaultRepository(
        seeded: true,
        capabilities: const VaultCapabilities(
          biometryKind: BiometryKind.faceID,
          isICloudAvailable: false,
        ),
      );
      repo.onUnlockBox = (boxId, password, useBiometric) async =>
          repo.findBox(boxId)!.copyWith(isUnlocked: true);
      repo.onSetBiometricEnabled = (boxId, enabled) async {
        throw StateError('Biometric hardware enrollment failed');
      };
      addTearDown(repo.dispose);
      await repo.initialize();

      final box = repo.boxes.firstWhere(
        (b) => !b.unlockPolicy.usesBiometric,
        orElse: () => repo.boxes.first.copyWith(
          unlockPolicy: UnlockPolicy.passwordOnly,
          isUnlocked: false,
        ),
      );
      final vm = UnlockBoxViewModel(vaultRepository: repo, box: box);
      addTearDown(vm.dispose);

      expect(vm.canEnrollBiometricOnUnlock, isTrue);
      vm.toggleEnrollBiometric();
      expect(vm.state.enableBiometricOnUnlock, isTrue);

      final result = await vm.unlockWithPassword('correct-password');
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

        final localRepo = MockVaultRepository(
          seeded: false,
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: false,
            cloudSyncKind: CloudSyncKind.none,
          ),
        );
        addTearDown(localRepo.dispose);
        await localRepo.initialize();

        await tester.pumpWidget(
          wrapApp(
            Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => showCreateBoxSheet(
                    context: context,
                    vaultRepository: localRepo,
                  ),
                  child: const Text('Open Create'),
                ),
              ),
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

        final syncedRepo = MockVaultRepository(
          seeded: false,
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: true,
            cloudSyncKind: CloudSyncKind.icloud,
          ),
        );
        addTearDown(syncedRepo.dispose);
        await syncedRepo.initialize();

        await tester.pumpWidget(
          wrapApp(
            Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => showCreateBoxSheet(
                    context: context,
                    vaultRepository: syncedRepo,
                  ),
                  child: const Text('Open Create Synced'),
                ),
              ),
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

        final repo = MockVaultRepository(
          seeded: false,
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: true,
            cloudSyncKind: CloudSyncKind.icloud,
          ),
        );
        addTearDown(repo.dispose);
        await repo.initialize();
        final box = await repo.createBox(
          name: 'Locked Vault',
          unlockPolicy: UnlockPolicy.biometricOrPassword,
          password: 'pw',
        );
        await repo.lockBox(box.id);
        final locked = repo.boxes.singleWhere((b) => b.id == box.id);

        await tester.pumpWidget(
          wrapApp(
            Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => showUnlockBoxSheet(
                    context: context,
                    vaultRepository: repo,
                    box: locked,
                  ),
                  child: const Text('Open Unlock'),
                ),
              ),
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
        final repo = MockVaultRepository(
          seeded: false,
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: true,
            cloudSyncKind: CloudSyncKind.icloud,
          ),
        );
        addTearDown(repo.dispose);
        await repo.initialize();
        final box = await repo.createBox(
          name: 'Bio Vault',
          unlockPolicy: UnlockPolicy.biometricOrPassword,
          password: 'pw',
        );
        await repo.lockBox(box.id);
        final locked = repo.boxes.singleWhere((b) => b.id == box.id);

        final bioCalls = <bool>[];
        BoxSummary? unlockedBox;
        repo.onUnlockBox = (boxId, password, useBiometric) async {
          bioCalls.add(useBiometric);
          return locked.copyWith(isUnlocked: true);
        };

        await tester.pumpWidget(
          wrapApp(
            LockedBoxGateView(
              vaultRepository: repo,
              box: locked,
              onUnlocked: (b) => unlockedBox = b,
            ),
          ),
        );
        await tester.tap(find.text('View Contents'));
        await tester.pumpAndSettle();

        expect(bioCalls, [true]);
        expect(unlockedBox?.id, locked.id);
        expect(find.byType(GlassPasswordField), findsNothing);

        // When biometric fails/cancels, fall back to the unlock sheet.
        unlockedBox = null;
        bioCalls.clear();
        repo.onUnlockBox = (boxId, password, useBiometric) async {
          bioCalls.add(useBiometric);
          throw StateError('Cancelled');
        };

        await tester.tap(find.text('View Contents'));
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
        final repo = MockVaultRepository(
          seeded: false,
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: true,
            cloudSyncKind: CloudSyncKind.icloud,
          ),
        );
        addTearDown(repo.dispose);
        await repo.initialize();
        final box = await repo.createBox(
          name: 'Password Vault',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        await repo.lockBox(box.id);
        final locked = repo.boxes.singleWhere((b) => b.id == box.id);

        var unlockCalls = 0;
        repo.onUnlockBox = (boxId, password, useBiometric) async {
          unlockCalls++;
          return locked.copyWith(isUnlocked: true);
        };

        await tester.pumpWidget(
          wrapApp(
            LockedBoxGateView(
              vaultRepository: repo,
              box: locked,
              onUnlocked: (_) {},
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
