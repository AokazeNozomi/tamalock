import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/app/app_router.dart';
import 'package:tamalock/app/app_shell.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/features/box_browser/browser_item_actions.dart';
import 'package:tamalock/features/box_settings/box_settings_view.dart';
import 'package:tamalock/features/box_settings/change_password_sheet.dart';
import 'package:tamalock/features/manga_reader/native_page_context_menu.dart';
import 'package:tamalock/features/media_gallery/media_gallery_view.dart';
import 'package:tamalock/features/vault/media_viewer_backdrop.dart';
import 'package:tamalock/features/photo_viewer/photo_viewer_view.dart';
import 'package:tamalock/features/settings/settings_view.dart';
import 'package:tamalock/features/workspace/desktop_shortcuts.dart';
import 'package:tamalock/features/workspace/vault_sidebar.dart';
import 'package:tamalock/features/workspace/workspace_controller.dart';
import 'package:tamalock/features/workspace/workspace_model.dart';

import '../fakes/test_vault_harness.dart';

Future<void> _pumpRouterApp(
  WidgetTester tester,
  TestVaultEnv env, {
  Size size = const Size(1200, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: env.container,
      child: const TamalockMaterialShell(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpRouterFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump(const Duration(milliseconds: 250));
}

Future<void> _sendSettingsShortcut(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.comma);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppRouter & BoxUnlockedGuard', () {
    testWidgets(
      'guard blocks viewer routes for locked box, allows when unlocked, and always allows BoxSettingsRoute',
      (tester) async {
        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        await _pumpRouterApp(tester, env);
        final router = env.container.read(appRouterProvider);

        // Locked box viewer push is blocked by entry guard.
        unawaited(
          router.push(
            PhotoViewerRoute(
              boxId: seeded.lockedBox.id,
              photos: [seeded.photo],
              initialIndex: 0,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(router.stack.map((r) => r.name), [WorkspaceRoute.name]);

        // Locked box settings stays accessible for export/delete.
        unawaited(router.push(BoxSettingsRoute(box: seeded.lockedBox)));
        await tester.pumpAndSettle();
        expect(router.stack.map((r) => r.name), [
          WorkspaceRoute.name,
          BoxSettingsRoute.name,
        ]);
        router.pop();
        await tester.pumpAndSettle();

        // Unlocked box viewer push succeeds.
        unawaited(
          router.push(
            PhotoViewerRoute(
              boxId: seeded.primaryBox.id,
              photos: [seeded.photo],
              initialIndex: 0,
            ),
          ),
        );
        await _pumpRouterFrames(tester);
        expect(router.stack.map((r) => r.name), [
          WorkspaceRoute.name,
          PhotoViewerRoute.name,
        ]);
      },
    );

    testWidgets(
      'RouterLockoutEffect removes ONLY routes for the locked box and preserves routes above it',
      (tester) async {
        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final secondaryDoc = (await tester.runAsync(
          () => env.importUtf8(
            boxId: seeded.secondaryBox.id,
            name: 'other.md',
            text: 'secondary box file',
          ),
        ))!;
        // Case 1 (narrow viewport so SettingsRoute stays pushed instead of
        // promoting into wide embedded Settings):
        // [Workspace, PhotoViewer(boxA), Settings] -> lock boxA keeps Settings.
        await _pumpRouterApp(tester, env, size: const Size(420, 800));
        final router = env.container.read(appRouterProvider);

        unawaited(
          router.push(
            PhotoViewerRoute(
              boxId: seeded.primaryBox.id,
              photos: [seeded.photo],
              initialIndex: 0,
            ),
          ),
        );
        await _pumpRouterFrames(tester);
        unawaited(router.push(SettingsRoute()));
        await _pumpRouterFrames(tester);
        expect(router.stack.map((r) => r.name), [
          WorkspaceRoute.name,
          PhotoViewerRoute.name,
          SettingsRoute.name,
        ]);

        await tester.runAsync(() => env.catalog.lockBox(seeded.primaryBox.id));
        await _pumpRouterFrames(tester);
        expect(router.stack.map((r) => r.name), [
          WorkspaceRoute.name,
          SettingsRoute.name,
        ]);

        // Reset to root, re-unlock boxA.
        router.pop();
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => env.catalog.unlockBox(
            boxId: seeded.primaryBox.id,
            password: 'pw',
          ),
        );
        await tester.pumpAndSettle();

        // Case 2: [Workspace, PhotoViewer(boxA), FileViewer(boxB)] -> lock boxA keeps FileViewer(boxB).
        unawaited(
          router.push(
            PhotoViewerRoute(
              boxId: seeded.primaryBox.id,
              photos: [seeded.photo],
              initialIndex: 0,
            ),
          ),
        );
        await _pumpRouterFrames(tester);
        unawaited(
          router.push(
            FileViewerRoute(boxId: seeded.secondaryBox.id, item: secondaryDoc),
          ),
        );
        await _pumpRouterFrames(tester);
        expect(router.stack.map((r) => r.name), [
          WorkspaceRoute.name,
          PhotoViewerRoute.name,
          FileViewerRoute.name,
        ]);

        await tester.runAsync(() => env.catalog.lockBox(seeded.primaryBox.id));
        await _pumpRouterFrames(tester);
        expect(router.stack.map((r) => r.name), [
          WorkspaceRoute.name,
          FileViewerRoute.name,
        ]);
      },
    );
  });

  group('BoxModalLockoutObserver guards all 5 previously unguarded modals', () {
    testWidgets('closes showChangePasswordSheet on box lock', (tester) async {
      final env = createTestVaultEnv();
      final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: env.container,
          child: const TamalockMaterialShell(
            home: Scaffold(body: Text('ROOT')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final ctx = tester.element(find.text('ROOT'));
      unawaited(
        showChangePasswordSheet(
          context: ctx,
          boxId: seeded.primaryBox.id,
          onSubmit: ({
            required currentPassword,
            required newPassword,
            required confirmPassword,
          }) async => null,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Change Password'), findsOneWidget);

      await tester.runAsync(() => env.catalog.lockBox(seeded.primaryBox.id));
      await tester.pumpAndSettle();
      expect(find.text('Change Password'), findsNothing);
    });

    testWidgets(
      'closes BoxSettingsView Delete Box dialog on lock, yet allows Delete confirmation on an already-locked box',
      (tester) async {
        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;

        // Part A: unlocked box -> open Delete dialog -> lock closes dialog.
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: TamalockMaterialShell(
              home: BoxSettingsView(box: seeded.primaryBox),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Delete Box'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Delete Box'));
        await tester.pumpAndSettle();
        expect(
          find.text('Delete "${seeded.primaryBox.name}"?'),
          findsOneWidget,
        );

        await tester.runAsync(() => env.catalog.lockBox(seeded.primaryBox.id));
        await tester.pumpAndSettle();
        expect(find.text('Delete "${seeded.primaryBox.name}"?'), findsNothing);

        // Part B: already-locked box -> Delete dialog stays open until tapped.
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: TamalockMaterialShell(
              home: BoxSettingsView(box: seeded.lockedBox),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Delete Box'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Delete Box'));
        await tester.pumpAndSettle();
        expect(find.text('Delete "${seeded.lockedBox.name}"?'), findsOneWidget);
      },
    );

    testWidgets(
      'closes WorkspaceView cross-box Move dialog when EITHER source or target box locks',
      (tester) async {
        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        await _pumpRouterApp(tester, env);

        final sidebar = tester.widget<VaultSidebar>(find.byType(VaultSidebar));
        final payload = VaultDragPayload(
          boxId: seeded.primaryBox.id,
          itemIds: [seeded.photo.id],
        );

        // Lock source box closes Move confirmation.
        sidebar.actions.onDropItemsToBox(payload, seeded.secondaryBox, true);
        await tester.pumpAndSettle();
        expect(
          find.text('Move to "${seeded.secondaryBox.name}"?'),
          findsOneWidget,
        );
        await tester.runAsync(() => env.catalog.lockBox(seeded.primaryBox.id));
        await tester.pumpAndSettle();
        expect(
          find.text('Move to "${seeded.secondaryBox.name}"?'),
          findsNothing,
        );

        // Re-unlock source box; lock target box also closes Move confirmation.
        await tester.runAsync(
          () => env.catalog.unlockBox(
            boxId: seeded.primaryBox.id,
            password: 'pw',
          ),
        );
        await tester.pumpAndSettle();
        sidebar.actions.onDropItemsToBox(payload, seeded.secondaryBox, true);
        await tester.pumpAndSettle();
        expect(
          find.text('Move to "${seeded.secondaryBox.name}"?'),
          findsOneWidget,
        );
        await tester.runAsync(
          () => env.catalog.lockBox(seeded.secondaryBox.id),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Move to "${seeded.secondaryBox.name}"?'),
          findsNothing,
        );
      },
    );

    testWidgets('closes BrowserItemActions.showItemContextMenu on box lock', (
      tester,
    ) async {
      final env = createTestVaultEnv();
      final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: env.container,
          child: TamalockMaterialShell(
            home: Consumer(
              builder: (ctx, ref, _) => Scaffold(
                body: ElevatedButton(
                  onPressed: () {
                    unawaited(
                      BrowserItemActions.showItemContextMenu(
                        ctx,
                        ref,
                        boxId: seeded.primaryBox.id,
                        item: seeded.photo,
                        siblings: [seeded.photo],
                        globalPosition: const Offset(200, 200),
                        onOpenItem: (_, _) {},
                      ),
                    );
                  },
                  child: const Text('OPEN_MENU'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('OPEN_MENU'));
      await tester.pumpAndSettle();
      expect(find.text('Rename…'), findsOneWidget);

      await tester.runAsync(() => env.catalog.lockBox(seeded.primaryBox.id));
      await tester.pumpAndSettle();
      expect(find.text('Rename…'), findsNothing);
    });

    testWidgets(
      'closes buildNativeMangaPageContextMenu context menu on box lock',
      (tester) async {
        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final registry = NativePageContextMenuRegistry();
        addTearDown(registry.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: TamalockMaterialShell(
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => buildNativeMangaPageContextMenu(
                    ctx,
                    0,
                    [
                      PageContextAction(
                        label: 'Export Page',
                        onSelected: () {},
                      ),
                    ],
                    const SizedBox(
                      key: Key('manga-page-target'),
                      width: 240,
                      height: 320,
                      child: ColoredBox(color: Colors.grey),
                    ),
                    boxId: seeded.primaryBox.id,
                    registry: registry,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('manga-page-target')),
          buttons: kSecondaryButton,
        );
        await tester.pumpAndSettle();
        expect(find.text('Export Page'), findsOneWidget);

        await tester.runAsync(() => env.catalog.lockBox(seeded.primaryBox.id));
        await tester.pumpAndSettle();
        expect(find.text('Export Page'), findsNothing);
      },
    );
  });

  group('CustomRoute translucent Hero viewer backdrop', () {
    testWidgets(
      'PhotoViewerRoute & MediaGalleryRoute mount MediaViewerRouteBackdrop with zero Opacity/FadeTransition',
      (tester) async {
        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final extraVideo = (await tester.runAsync(
          () => env.importBytes(
            boxId: seeded.primaryBox.id,
            name: 'second.mp4',
            bytes: List<int>.filled(96, 19),
            kind: VaultItemKind.video,
            mimeType: 'video/mp4',
            durationSeconds: 45,
          ),
        ))!;
        await _pumpRouterApp(tester, env);
        final router = env.container.read(appRouterProvider);

        unawaited(
          router.push(
            PhotoViewerRoute(
              boxId: seeded.primaryBox.id,
              photos: [seeded.photo],
              initialIndex: 0,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byType(MediaViewerRouteBackdrop), findsOneWidget);
        expect(
          find.ancestor(
            of: find.byType(PhotoViewerView),
            matching: find.byType(FadeTransition),
          ),
          findsNothing,
        );
        expect(
          find.ancestor(
            of: find.byType(PhotoViewerView),
            matching: find.byType(Opacity),
          ),
          findsNothing,
        );

        await _pumpRouterFrames(tester);
        final scope = MediaViewerBackdropScope.maybeOf(
          tester.element(find.byType(PhotoViewerView)),
        );
        expect(scope, isNotNull);
        expect(scope!.dismissAlpha.value, 1.0);
        scope.dismissAlpha.value = 0.5;
        await tester.pump();
        expect(scope.dismissAlpha.value, 0.5);

        router.pop();
        await _pumpRouterFrames(tester);

        unawaited(
          router.push(
            MediaGalleryRoute(
              boxId: seeded.primaryBox.id,
              items: [seeded.photo, extraVideo],
              initialIndex: 0,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(MediaViewerRouteBackdrop), findsOneWidget);
        expect(
          find.ancestor(
            of: find.byType(MediaGalleryView),
            matching: find.byType(FadeTransition),
          ),
          findsNothing,
        );
      },
    );
  });

  group('Unified responsive Workspace <-> Settings', () {
    testWidgets(
      'wide Cmd+, opens embedded Settings idempotently and resize narrow shows full-screen Settings with Back',
      (tester) async {
        final env = createTestVaultEnv(
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: false,
            supportsFoldPostures: false,
          ),
        );
        await tester.runAsync(() => seedTestVault(env));
        await _pumpRouterApp(tester, env, size: const Size(1200, 800));
        final router = env.container.read(appRouterProvider);

        await _sendSettingsShortcut(tester);
        expect(
          env.container.read(workspaceControllerProvider).destination,
          WorkspaceDestination.settings,
        );
        expect(router.stack.map((r) => r.name), [WorkspaceRoute.name]);

        // Second Cmd+, stays embedded and pushes nothing.
        await _sendSettingsShortcut(tester);
        expect(router.stack.map((r) => r.name), [WorkspaceRoute.name]);

        // Resize narrow -> full-screen SettingsView with Back returning to active box.
        tester.view.physicalSize = const Size(420, 800);
        await tester.pumpAndSettle();
        expect(find.byType(SettingsView), findsOneWidget);
        expect(
          tester.widget<SettingsView>(find.byType(SettingsView)).embedded,
          isFalse,
        );
        expect(find.bySemanticsLabel('Back'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Back'));
        await tester.pumpAndSettle();
        expect(
          env.container.read(workspaceControllerProvider).destination,
          WorkspaceDestination.box,
        );
        expect(find.byType(SettingsView), findsNothing);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets(
      'narrow Cmd+, pushes SettingsRoute once idempotently and resize wide promotes to embedded Settings',
      (tester) async {
        final env = createTestVaultEnv(
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: false,
            supportsFoldPostures: false,
          ),
        );
        await tester.runAsync(() => seedTestVault(env));
        await _pumpRouterApp(tester, env, size: const Size(420, 800));
        final router = env.container.read(appRouterProvider);

        await _sendSettingsShortcut(tester);
        expect(
          router.stack.where((r) => r.name == SettingsRoute.name).length,
          1,
        );

        // Second Cmd+, does NOT push a duplicate SettingsRoute.
        await _sendSettingsShortcut(tester);
        expect(
          router.stack.where((r) => r.name == SettingsRoute.name).length,
          1,
        );

        // Resize wide -> promotes to embedded Settings and removes SettingsRoute.
        tester.view.physicalSize = const Size(1200, 800);
        await tester.pumpAndSettle();
        expect(
          env.container.read(workspaceControllerProvider).destination,
          WorkspaceDestination.settings,
        );
        expect(
          router.stack.where((r) => r.name == SettingsRoute.name).length,
          0,
        );
        expect(find.byType(VaultSidebar), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets(
      'narrow onOpenSettings is idempotent when WorkspaceView already shows full-screen Settings after wide resize',
      (tester) async {
        final env = createTestVaultEnv(
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: false,
            supportsFoldPostures: false,
          ),
        );
        await tester.runAsync(() => seedTestVault(env));
        await _pumpRouterApp(tester, env, size: const Size(1200, 800));
        final router = env.container.read(appRouterProvider);

        await _sendSettingsShortcut(tester);
        expect(
          env.container.read(workspaceControllerProvider).destination,
          WorkspaceDestination.settings,
        );
        tester.view.physicalSize = const Size(420, 800);
        await tester.pumpAndSettle();
        expect(find.byType(SettingsView), findsOneWidget);

        // Fire shortcut via PlatformMenuBar / top-level onOpenSettings path.
        final shell = tester.widget<TamalockDesktopShell>(
          find.byType(TamalockDesktopShell),
        );
        shell.onOpenSettings();
        await tester.pumpAndSettle();

        expect(router.stack.map((r) => r.name), [WorkspaceRoute.name]);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  });
}
