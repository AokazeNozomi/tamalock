import 'dart:async';
import 'dart:io';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/features/box_browser/box_browser_view.dart';
import 'package:tamalock/features/media_playback/audio_player/audio_playback_controller.dart';
import 'package:tamalock/features/media_playback/audio_player/audio_sleep_timer_controller.dart';
import 'package:tamalock/features/media_playback/media_playback_providers.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/vault_providers.dart';
import 'package:tamalock/features/workspace/desktop_shortcuts.dart';
import 'package:tamalock/features/workspace/workspace_controller.dart';
import 'package:tamalock/features/workspace/workspace_layouts.dart';
import 'package:tamalock/features/workspace/workspace_model.dart';
import 'package:tamalock/features/workspace/workspace_view.dart';
import 'package:tamalock/features/workspace/workspace_item_router.dart';
import 'package:tamalock/platform/tamalock_platform_bridge.dart';
import 'package:tamalock/app/app_router.dart';
import 'package:tamalock/app/app_shell.dart';
import 'package:tamalock/app/i18n/strings.g.dart';

import '../fakes/in_memory_preferences_service.dart';
import '../fakes/test_media_fixtures.dart';
import '../fakes/test_vault_harness.dart';

class _ThrowingEnvBridge extends TestVaultPlatformBridge {
  _ThrowingEnvBridge(super.rootDir, this.message);

  final String message;

  @override
  Future<PlatformVaultEnvironment> getEnvironment() async {
    throw StateError(message);
  }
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

  group('WorkspaceController & App Shell', () {
    test('switches boxes, settings destination, and locks all', () async {
      final env = createTestVaultEnv();
      final seeded = await seedTestVault(env);
      final sub = env.container.listen(workspaceControllerProvider, (_, _) {});
      addTearDown(sub.close);
      final ctrl = env.container.read(workspaceControllerProvider.notifier);

      final boxes = env.container.read(vaultBoxesProvider);
      expect(
        env.container
            .read(workspaceControllerProvider)
            .selectedBoxFrom(boxes)
            ?.isUnlocked,
        isTrue,
      );
      ctrl.openEmbeddedSettings();
      expect(
        env.container.read(workspaceControllerProvider).destination,
        WorkspaceDestination.settings,
      );
      ctrl.selectBox(seeded.primaryBox.id);
      expect(
        env.container.read(workspaceControllerProvider).destination,
        WorkspaceDestination.box,
      );
      expect(
        env.container.read(workspaceControllerProvider).selectedBoxId,
        seeded.primaryBox.id,
      );
      await ctrl.lockAllBoxes();
      expect(
        env.container
            .read(vaultBoxesProvider)
            .where((b) => b.isUnlocked)
            .length,
        0,
      );
    });

    testWidgets(
      'Empty vault renders First-Run Welcome and defaults prefs cleanly',
      (WidgetTester tester) async {
        final env = createTestVaultEnv();
        await tester.runAsync(env.initialize);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: const TamalockApp(autoInitialize: false),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Tamalock'), findsOneWidget);
        expect(find.text('Create Box'), findsOneWidget);
        expect(find.text('Open Existing…'), findsOneWidget);
        expect(
          (await tester.runAsync(() => env.prefsStore.load()))!
              .deleteOriginalsByDefault,
          isTrue,
        );
        expect(
          (await tester.runAsync(() => env.prefsStore.load()))!.lockOnFold,
          isTrue,
        );
      },
    );

    testWidgets(
      'Workspace adapts cleanly across all 5 canonical viewport sizes',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const sizes = <Size>[
          Size(402, 874),
          Size(466, 678),
          Size(626, 890),
          Size(890, 626),
          Size(1366, 1024),
        ];

        for (final size in sizes) {
          final env = createTestVaultEnv();
          final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
          env.container
              .read(workspaceControllerProvider.notifier)
              .selectBox(seeded.primaryBox.id);

          tester.view.physicalSize = size;
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: env.container,
              child: const TamalockApp(autoInitialize: false),
            ),
          );
          await tester.pumpAndSettle();

          if (size.width >= 840) {
            expect(find.text('Tamalock'), findsOneWidget);
          } else {
            expect(find.text(seeded.primaryBox.name), findsWidgets);
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
    );

    testWidgets(
      'Desktop Finder drag-and-drop shows GlassDropZone and encrypts files',
      (WidgetTester tester) async {
        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        env.container
            .read(workspaceControllerProvider.notifier)
            .selectBox(seeded.primaryBox.id);
        final droppedFile = env.writeTempFile(
          'Dropped_Chapter.cbz',
          buildMinimalTestZip({'01.png': kTestPng1x1}),
        );

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: const TamalockApp(autoInitialize: false),
          ),
        );
        await tester.pumpAndSettle();

        env.dropService.emitDragState(true);
        await tester.pumpAndSettle();
        expect(
          find.text('Drop to Encrypt in ${seeded.primaryBox.name}'),
          findsOneWidget,
        );

        env.dropService.emitDroppedFiles([
          StagedImportFile(
            path: droppedFile.path,
            name: 'Dropped_Chapter.cbz',
            kind: VaultItemKind.comic,
            mimeType: 'application/vnd.comicbook+zip',
          ),
        ]);
        await _waitForCondition(tester, () {
          return env.items.findItem(seeded.primaryBox.id, seeded.photo.id) !=
                  null &&
              env.container
                      .read(boxSummaryProvider(seeded.primaryBox.id))
                      ?.itemCount ==
                  7;
        });
        await tester.pumpAndSettle();

        expect(
          find.text('Drop to Encrypt in ${seeded.primaryBox.name}'),
          findsNothing,
        );
        final items = (await tester.runAsync(
          () => env.items.listItems(boxId: seeded.primaryBox.id),
        ))!;
        expect(items.any((i) => i.name == 'Dropped_Chapter.cbz'), isTrue);
        expect(find.text('Save to Tamalock'), findsNothing);
      },
    );

    testWidgets(
      'Locked-box direct drop opens Save to Tamalock sheet fallback',
      (WidgetTester tester) async {
        final env = createTestVaultEnv();
        await tester.runAsync(() async {
          await seedTestVault(env);
          await env.catalog.lockAllBoxes();
        });

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: const TamalockApp(autoInitialize: false),
          ),
        );
        await tester.pumpAndSettle();
        expect(env.dropService.hasActiveBrowserDropTarget, isFalse);

        env.dropService.emitDroppedFiles(const [
          StagedImportFile(
            path: '/mock/locked_drop.jpg',
            name: 'locked_drop.jpg',
            kind: VaultItemKind.photo,
            mimeType: 'image/jpeg',
          ),
        ]);
        await tester.pumpAndSettle();

        expect(find.text('Save to Tamalock'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Obscured WorkspaceView ignores direct drop and cleans up staged files',
      (WidgetTester tester) async {
        final (stageDir, stagedFile) = (await tester.runAsync(() async {
          final dir = await Directory.systemTemp.createTemp('tamalock_stage_');
          final file = File('${dir.path}/obscured_drop.png');
          await file.writeAsString('secret-plaintext');
          return (dir, file);
        }))!;
        addTearDown(() {
          if (stageDir.existsSync()) {
            stageDir.deleteSync(recursive: true);
          }
        });

        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        env.container
            .read(workspaceControllerProvider.notifier)
            .selectBox(seeded.primaryBox.id);

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: TranslationProvider(
              child: GlassTheme(
                data: const GlassThemeData(),
                child: MaterialApp(
                  navigatorKey: navKey,
                  home: const WorkspaceView(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(env.dropService.hasActiveBrowserDropTarget, isTrue);

        final beforeItems = (await tester.runAsync(
          () => env.items.listItems(boxId: seeded.primaryBox.id),
        ))!;

        navKey.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Pushed Viewer')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Pushed Viewer'), findsOneWidget);
        expect(env.dropService.hasActiveBrowserDropTarget, isFalse);

        env.dropService.emitDroppedFiles([
          StagedImportFile(
            path: stagedFile.path,
            name: 'obscured_drop.png',
            kind: VaultItemKind.photo,
            mimeType: 'image/png',
            deleteStagingFileAfterImport: true,
          ),
        ]);
        await _waitForCondition(tester, () => !stageDir.existsSync());
        await tester.pumpAndSettle();

        expect(find.text('Save to Tamalock'), findsNothing);
        final afterItems = (await tester.runAsync(
          () => env.items.listItems(boxId: seeded.primaryBox.id),
        ))!;
        expect(afterItems.length, beforeItems.length);
        expect(afterItems.any((i) => i.name == 'obscured_drop.png'), isFalse);
        expect(stagedFile.existsSync(), isFalse);
        expect(stageDir.existsSync(), isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'WorkspaceView shows AudioMiniPlayerBar during playback and removes it on box lock',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        env.container
            .read(workspaceControllerProvider.notifier)
            .selectBox(seeded.primaryBox.id);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: wrapRiverpodGlass(
              const WorkspaceView(),
              overrides: const [],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AudioMiniPlayerBar), findsNothing);

        await tester.runAsync(
          () => env.container
              .read(audioPlaybackControllerProvider.notifier)
              .playQueue(
                boxId: seeded.primaryBox.id,
                items: [seeded.audio],
                initialIndex: 0,
                autoPlay: false,
              ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AudioMiniPlayerBar), findsOneWidget);

        await tester.runAsync(() => env.catalog.lockBox(seeded.primaryBox.id));
        await tester.pumpAndSettle();
        expect(find.byType(AudioMiniPlayerBar), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      '1s sleep timer and 100ms audio position ticks update mini-player and sleep readout with 0 extra WorkspaceView or BoxBrowserView rebuilds',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        env.container
            .read(workspaceControllerProvider.notifier)
            .selectBox(seeded.primaryBox.id);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: wrapRiverpodGlass(
              Stack(
                fit: StackFit.expand,
                children: [
                  const WorkspaceView(),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: Consumer(
                      builder: (_, ref, _) {
                        final deadline = ref.watch(
                          audioSleepTimerControllerProvider,
                        );
                        return Text('sleep:${deadline != null}');
                      },
                    ),
                  ),
                ],
              ),
              overrides: const [],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(WorkspaceView), findsOneWidget);
        expect(find.byType(BoxBrowserView), findsOneWidget);

        final audioCtrl = env.container.read(
          audioPlaybackControllerProvider.notifier,
        );
        await tester.runAsync(
          () => audioCtrl.playQueue(
            boxId: seeded.primaryBox.id,
            items: [seeded.audio],
            initialIndex: 0,
            autoPlay: true,
          ),
        );
        audioCtrl.setSleepTimerMinutes(5);
        await tester.pump();
        expect(find.byType(AudioMiniPlayerBar), findsOneWidget);
        expect(find.text('sleep:true'), findsOneWidget);

        final progressBefore = tester
            .widget<AudioMiniPlayerBar>(find.byType(AudioMiniPlayerBar))
            .progress;
        final posBefore = audioCtrl.currentPositionSeconds;
        final sleepBefore = env.container.read(
          audioSleepTimerControllerProvider,
        )!;

        var workspaceRebuilds = 0;
        var boxBrowserRebuilds = 0;
        var miniPlayerRebuilds = 0;
        final prevRebuildCallback = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          prevRebuildCallback?.call(element, builtOnce);
          final w = element.widget;
          if (w is WorkspaceView) workspaceRebuilds++;
          if (w is BoxBrowserView) boxBrowserRebuilds++;
          if (w is WorkspaceAudioMiniPlayer) miniPlayerRebuilds++;
        };
        addTearDown(() => debugOnRebuildDirtyWidget = prevRebuildCallback);

        // Advance FakeAsync past 3s (zero per-second sleep timer rebuilds)
        // and let the real-Zone 100ms audio ticker advance position ticks.
        for (var i = 0; i < 3; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 250)),
        );
        await tester.pump();

        final sleepAfter = env.container.read(
          audioSleepTimerControllerProvider,
        )!;
        final posAfter = audioCtrl.currentPositionSeconds;
        final progressAfter = tester
            .widget<AudioMiniPlayerBar>(find.byType(AudioMiniPlayerBar))
            .progress;

        expect(sleepAfter, equals(sleepBefore));
        expect(find.text('sleep:true'), findsOneWidget);
        expect(posAfter, greaterThan(posBefore));
        expect(progressBefore, isNotNull);
        expect(progressAfter, isNotNull);
        expect(progressAfter!, greaterThan(progressBefore!));
        expect(workspaceRebuilds, 0);
        expect(boxBrowserRebuilds, 0);
        expect(miniPlayerRebuilds, 0);

        await tester.runAsync(() => env.catalog.lockBox(seeded.primaryBox.id));
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('New cross-platform GlassIcons paint cleanly', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              GlassIcon.fingerprint(size: 20),
              GlassIcon.windowsHello(size: 20),
              GlassIcon.folderSync(size: 20),
            ],
          ),
        ),
      );
      expect(find.byType(GlassIcon), findsNWidgets(3));
    });

    testWidgets(
      'showGlassTextPromptDialog opens, edits, and dismisses cleanly',
      (tester) async {
        String? result;
        await tester.pumpWidget(
          TranslationProvider(
            child: GlassTheme(
              data: const GlassThemeData(),
              child: MaterialApp(
                home: Builder(
                  builder: (ctx) => Scaffold(
                    body: Center(
                      child: TextButton(
                        onPressed: () async {
                          result = await showGlassTextPromptDialog(
                            context: ctx,
                            title: 'New Folder',
                            placeholder: 'Folder Name',
                            initialValue: 'Manga',
                            confirmLabel: 'Create',
                          );
                        },
                        child: const Text('Open Prompt'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Prompt'));
        await tester.pumpAndSettle();

        expect(find.text('New Folder'), findsOneWidget);
        await tester.enterText(find.byType(EditableText), 'Sci-Fi');
        await tester.pump();

        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();

        expect(result, 'Sci-Fi');
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('FoldContinuityObserver', () {
    testWidgets(
      'does NOT lock on 90-degree phone rotation (852x393 -> 393x852)',
      (tester) async {
        final env = createTestVaultEnv();
        await tester.runAsync(() => seedTestVault(env));

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: const MediaQuery(
              data: MediaQueryData(size: Size(852, 393)),
              child: FoldContinuityObserver(child: SizedBox.shrink()),
            ),
          ),
        );
        expect(env.container.read(hasAnyUnlockedBoxProvider), isTrue);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: const MediaQuery(
              data: MediaQueryData(size: Size(393, 852)),
              child: FoldContinuityObserver(child: SizedBox.shrink()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(env.container.read(hasAnyUnlockedBoxProvider), isTrue);
      },
    );

    testWidgets(
      'does NOT lock on desktop resize < 500px when supportsFoldPostures is false',
      (tester) async {
        final env = createTestVaultEnv(
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.touchID,
            isICloudAvailable: false,
            supportsFoldPostures: false,
          ),
        );
        await tester.runAsync(() => seedTestVault(env));

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: const MediaQuery(
              data: MediaQueryData(size: Size(1200, 800)),
              child: FoldContinuityObserver(child: SizedBox.shrink()),
            ),
          ),
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: const MediaQuery(
              data: MediaQueryData(size: Size(420, 800)),
              child: FoldContinuityObserver(child: SizedBox.shrink()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(env.container.read(hasAnyUnlockedBoxProvider), isTrue);
      },
    );

    testWidgets(
      'locks tall Android foldable covers (680x832 -> 344x832) on fold',
      (tester) async {
        final env = createTestVaultEnv();
        await tester.runAsync(() => seedTestVault(env));

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: const MediaQuery(
              data: MediaQueryData(size: Size(680, 832)),
              child: FoldContinuityObserver(child: SizedBox.shrink()),
            ),
          ),
        );
        expect(env.container.read(hasAnyUnlockedBoxProvider), isTrue);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: const MediaQuery(
              data: MediaQueryData(size: Size(344, 832)),
              child: FoldContinuityObserver(child: SizedBox.shrink()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(env.container.read(hasAnyUnlockedBoxProvider), isFalse);
      },
    );
  });

  group('BoxModalLockoutObserver & scoped modal/dialog helpers', () {
    testWidgets(
      'locking box removes ONLY scoped dialog routes and leaves unrelated dialogs open',
      (tester) async {
        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final boxId = seeded.primaryBox.id;
        final otherBoxId = seeded.secondaryBox.id;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: TranslationProvider(
              child: Consumer(
                builder: (_, ref, _) => MaterialApp(
                  navigatorObservers: [
                    ref.watch(boxModalLockoutObserverProvider),
                  ],
                  home: const Scaffold(body: Text('ROOT')),
                ),
              ),
            ),
          ),
        );

        final rootContext = tester.element(find.text('ROOT'));
        unawaited(
          showBoxScopedDialog<void>(
            context: rootContext,
            boxIds: {boxId},
            show: () => showDialog<void>(
              context: rootContext,
              barrierDismissible: false,
              builder: (_) => const AlertDialog(title: Text('PRIMARY_DIALOG')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        unawaited(
          showBoxScopedDialog<void>(
            context: rootContext,
            boxIds: {otherBoxId},
            show: () => showDialog<void>(
              context: rootContext,
              barrierDismissible: false,
              builder: (_) =>
                  const AlertDialog(title: Text('SECONDARY_DIALOG')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        showDialog<void>(
          context: rootContext,
          barrierDismissible: false,
          builder: (_) => const AlertDialog(title: Text('UNRELATED_DIALOG')),
        );
        await tester.pumpAndSettle();

        expect(find.text('PRIMARY_DIALOG'), findsOneWidget);
        expect(find.text('SECONDARY_DIALOG'), findsOneWidget);
        expect(find.text('UNRELATED_DIALOG'), findsOneWidget);

        await tester.runAsync(() => env.catalog.lockBox(boxId));
        await tester.pumpAndSettle();

        expect(find.text('PRIMARY_DIALOG'), findsNothing);
        expect(find.text('SECONDARY_DIALOG'), findsOneWidget);
        expect(find.text('UNRELATED_DIALOG'), findsOneWidget);
        expect(find.text('ROOT'), findsOneWidget);
      },
    );

    testWidgets(
      'showBoxScopedModal dismisses modal sheet synchronously on box lock',
      (tester) async {
        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final boxId = seeded.primaryBox.id;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: TamalockMaterialShell(
              home: const Scaffold(body: Text('ROOT')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final rootContext = tester.element(find.text('ROOT'));
        unawaited(
          showBoxScopedModal<void>(
            context: rootContext,
            boxIds: {boxId},
            builder: (_) => const Text('SCOPED_SHEET'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('SCOPED_SHEET'), findsOneWidget);

        await tester.runAsync(() => env.catalog.lockBox(boxId));
        await tester.pumpAndSettle();
        expect(find.text('SCOPED_SHEET'), findsNothing);
        expect(find.text('ROOT'), findsOneWidget);
      },
    );
  });

  group('TamalockDesktopShell keyboard shortcuts', () {
    testWidgets('routes Command shortcuts on macOS and gates Lock / Lock All', (
      tester,
    ) async {
      final calls = <String>[];
      Future<void> pumpShell({
        required bool canLockActiveBox,
        required bool hasUnlockedBoxes,
      }) async {
        await tester.pumpWidget(
          TranslationProvider(
            child: MaterialApp(
              home: TamalockDesktopShell(
                canLockActiveBox: canLockActiveBox,
                hasUnlockedBoxes: hasUnlockedBoxes,
                onNewBox: () => calls.add('new'),
                onOpenExisting: () => calls.add('open'),
                onLockActiveBox: () => calls.add('lock'),
                onLockAllBoxes: () => calls.add('lockAll'),
                onOpenSettings: () => calls.add('settings'),
                onToggleSidebar: () => calls.add('sidebar'),
                onFocusSearch: () => calls.add('search'),
                child: const Scaffold(body: Text('DESKTOP_BODY')),
              ),
            ),
          ),
        );
        await tester.pump();
      }

      await pumpShell(canLockActiveBox: true, hasUnlockedBoxes: true);
      expect(find.byType(PlatformMenuBar), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);

      expect(calls, ['lock', 'lockAll', 'search', 'sidebar']);

      calls.clear();
      await pumpShell(canLockActiveBox: false, hasUnlockedBoxes: false);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      expect(calls, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets(
      'uses Ctrl shortcuts without PlatformMenuBar on Windows/Linux',
      (tester) async {
        final calls = <String>[];
        await tester.pumpWidget(
          TranslationProvider(
            child: MaterialApp(
              home: TamalockDesktopShell(
                canLockActiveBox: true,
                hasUnlockedBoxes: true,
                onNewBox: () => calls.add('new'),
                onOpenExisting: () => calls.add('open'),
                onLockActiveBox: () => calls.add('lock'),
                onLockAllBoxes: () => calls.add('lockAll'),
                onOpenSettings: () => calls.add('settings'),
                onToggleSidebar: () => calls.add('sidebar'),
                onFocusSearch: () => calls.add('search'),
                child: const Scaffold(body: Text('WIN_BODY')),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(PlatformMenuBar), findsNothing);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        expect(calls, ['lock', 'search', 'sidebar']);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets(
      'renders initialization error state with Retry instead of welcome screen',
      (WidgetTester tester) async {
        final root = Directory.systemTemp.createTempSync('tamalock_init_err_');
        addTearDown(() {
          if (root.existsSync()) root.deleteSync(recursive: true);
        });
        final bridge = _ThrowingEnvBridge(root, 'Vault directory unreadable');

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              vaultStoreOverrideProvider.overrideWithValue(null),
              platformBridgeProvider.overrideWithValue(bridge),
              preferencesStoreProvider.overrideWithValue(
                InMemoryPreferencesService(),
              ),
              bindNativeDropChannelProvider.overrideWithValue(false),
              bindNativeShareTargetChannelProvider.overrideWithValue(false),
              renderCacheEvictorProvider.overrideWithValue(() {}),
              nativeMediaPlaybackEnabledProvider.overrideWithValue(false),
            ],
            child: const TamalockApp(autoInitialize: true),
          ),
        );
        await _waitForCondition(
          tester,
          () => find.text('Retry').evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Vault directory unreadable'),
          findsOneWidget,
        );
        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('Create Box'), findsNothing);
      },
    );

    testWidgets(
      'macOS PlatformMenuBar uses Tamalock label instead of Lock Box',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          TranslationProvider(
            child: MaterialApp(
              home: TamalockDesktopShell(
                canLockActiveBox: true,
                hasUnlockedBoxes: true,
                onNewBox: () {},
                onOpenExisting: () {},
                onLockActiveBox: () {},
                onLockAllBoxes: () {},
                onOpenSettings: () {},
                onToggleSidebar: () {},
                child: const Scaffold(body: Text('MAC_BODY')),
              ),
            ),
          ),
        );
        await tester.pump();
        final bar = tester.widget<PlatformMenuBar>(
          find.byType(PlatformMenuBar),
        );
        expect(bar.menus.first.label, 'Tamalock');
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    test(
      'WorkspaceController ignores catalog notifications after dispose',
      () async {
        final env = createTestVaultEnv();
        await seedTestVault(env);
        final container = env.container;
        final sub = container.listen(workspaceControllerProvider, (_, _) {});
        sub.close();
        container.dispose();
        expect(env.bridge.triggerVaultStateChanged, returnsNormally);
      },
    );

    testWidgets(
      'TamalockMaterialShell(home: ...) installs NavigatorWorkspaceNavigation',
      (tester) async {
        final env = createTestVaultEnv();
        WorkspaceNavigation? observedNav;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: TamalockMaterialShell(
              home: Builder(
                builder: (context) {
                  observedNav = WorkspaceNavigationScope.maybeOf(context);
                  return const Scaffold(body: Text('HOME'));
                },
              ),
            ),
          ),
        );
        await tester.pump();
        expect(observedNav, isA<NavigatorWorkspaceNavigation>());
      },
    );
  });
}
