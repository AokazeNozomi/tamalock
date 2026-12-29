import 'dart:io';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/domain/use_cases/batch_import_use_case.dart';
import 'package:tamalock/domain/use_cases/lock_vault_use_case.dart';
import 'package:tamalock/main.dart';
import 'package:tamalock/theme/app_theme.dart';
import 'package:tamalock/ui/core/fold_continuity_observer.dart';
import 'package:tamalock/ui/core/vault_lockout_guard.dart';
import 'package:tamalock/ui/features/workspace/view_models/workspace_view_model.dart';
import 'package:tamalock/ui/features/workspace/views/desktop_shortcuts.dart';
import 'package:tamalock/ui/features/workspace/views/workspace_view.dart';

import '../fakes/in_memory_preferences_service.dart';
import '../fakes/mock_vault_repository.dart';
import '../fakes/test_app_dependencies.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget wrapGlass(Widget child) => GlassTheme(
    data: const GlassThemeData(),
    child: MaterialApp(theme: AppTheme.darkTheme(), home: child),
  );

  group('WorkspaceViewModel & App Shell', () {
    test('switches boxes, settings destination, and locks all', () async {
      final repo = MockVaultRepository(seeded: true);
      addTearDown(repo.dispose);
      await repo.initialize();
      final batchImport = BatchImportUseCase(vaultRepository: repo);
      addTearDown(batchImport.dispose);
      final lockUseCase = LockVaultUseCase(
        vaultRepository: repo,
        batchImport: batchImport,
      );
      final vm = WorkspaceViewModel(
        vaultRepository: repo,
        lockVaultUseCase: lockUseCase,
      );
      addTearDown(vm.dispose);

      expect(vm.state.selectedBox?.id, 'box-manga');
      vm.openEmbeddedSettings();
      expect(vm.state.destination, WorkspaceDestination.settings);
      vm.selectBox(repo.boxes.first.id);
      expect(vm.state.destination, WorkspaceDestination.box);
      await vm.lockAllBoxes();
      expect(vm.state.unlockedCount, 0);
    });

    testWidgets(
      'Empty vault renders First-Run Welcome and defaults prefs cleanly',
      (WidgetTester tester) async {
        final deps = createMockAppDependencies(seeded: false);
        addTearDown(deps.dispose);

        await tester.pumpWidget(TamalockApp(dependencies: deps));
        await tester.pumpAndSettle();

        expect(find.text('Tamalock'), findsOneWidget);
        expect(find.text('Create Box'), findsOneWidget);
        expect(find.text('Open Existing…'), findsOneWidget);
        expect(
          deps.preferencesRepository.preferences.deleteOriginalsByDefault,
          isTrue,
        );
        expect(deps.preferencesRepository.preferences.lockOnFold, isTrue);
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
          final deps = createMockAppDependencies(seeded: true);
          addTearDown(deps.dispose);
          await deps.initialize();

          tester.view.physicalSize = size;
          await tester.pumpWidget(TamalockApp(dependencies: deps));
          await tester.pumpAndSettle();

          if (size.width >= 840) {
            expect(find.text('Tamalock'), findsOneWidget);
          } else {
            expect(find.text('Manga Library'), findsWidgets);
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
    );

    testWidgets(
      'Desktop Finder drag-and-drop shows GlassDropZone and encrypts files',
      (WidgetTester tester) async {
        final deps = createMockAppDependencies(seeded: true);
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

        deps.desktopDropService.emitDragState(true);
        await tester.pumpAndSettle();
        expect(find.text('Drop to Encrypt in Manga Library'), findsOneWidget);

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
        expect(find.text('Save to Tamalock'), findsNothing);
      },
    );

    testWidgets(
      'Locked-box direct drop opens Save to Tamalock sheet fallback',
      (WidgetTester tester) async {
        final deps = createMockAppDependencies(seeded: true);
        await deps.initialize();
        addTearDown(deps.dispose);
        await deps.lockVaultUseCase.lockBox('box-manga');

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(TamalockApp(dependencies: deps));
        await tester.pumpAndSettle();
        expect(deps.desktopDropService.hasActiveBrowserDropTarget, isFalse);

        deps.desktopDropService.emitDroppedFiles(const [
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
        addTearDown(() async {
          if (stageDir.existsSync()) {
            stageDir.deleteSync(recursive: true);
          }
        });

        final deps = createMockAppDependencies(seeded: true);
        await deps.initialize();
        addTearDown(deps.dispose);

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          GlassTheme(
            data: const GlassThemeData(),
            child: MaterialApp(
              navigatorKey: navKey,
              theme: AppTheme.darkTheme(),
              home: WorkspaceView(dependencies: deps),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(deps.desktopDropService.hasActiveBrowserDropTarget, isTrue);

        final beforeItems = await deps.vaultRepository.listItems(
          boxId: 'box-manga',
        );

        navKey.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Pushed Viewer')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Pushed Viewer'), findsOneWidget);
        expect(deps.desktopDropService.hasActiveBrowserDropTarget, isFalse);

        deps.desktopDropService.emitDroppedFiles([
          StagedImportFile(
            path: stagedFile.path,
            name: 'obscured_drop.png',
            kind: VaultItemKind.photo,
            mimeType: 'image/png',
            deleteStagingFileAfterImport: true,
          ),
        ]);
        for (var i = 0; i < 40 && stageDir.existsSync(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(find.text('Save to Tamalock'), findsNothing);
        final afterItems = await deps.vaultRepository.listItems(
          boxId: 'box-manga',
        );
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

        final deps = createMockAppDependencies(seeded: true);
        await deps.initialize();
        addTearDown(deps.dispose);

        await tester.pumpWidget(wrapGlass(WorkspaceView(dependencies: deps)));
        await tester.pumpAndSettle();
        expect(find.byType(AudioMiniPlayerBar), findsNothing);

        final audio = (await deps.vaultRepository.listItems(boxId: 'box-manga'))
            .firstWhere((i) => i.isAudio);
        await deps.audioPlaybackController.playQueue(
          boxId: 'box-manga',
          items: [audio],
          initialIndex: 0,
          autoPlay: false,
        );
        await tester.pumpAndSettle();
        expect(find.byType(AudioMiniPlayerBar), findsOneWidget);

        await deps.lockVaultUseCase.lockBox('box-manga');
        await tester.pumpAndSettle();
        expect(find.byType(AudioMiniPlayerBar), findsNothing);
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
          GlassTheme(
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
        final vaultRepo = MockVaultRepository(seeded: true);
        addTearDown(vaultRepo.dispose);
        final prefsRepo = PreferencesRepository(
          service: InMemoryPreferencesService(),
        );
        addTearDown(prefsRepo.dispose);
        final batchImport = BatchImportUseCase(vaultRepository: vaultRepo);
        addTearDown(batchImport.dispose);
        final lockUseCase = LockVaultUseCase(
          vaultRepository: vaultRepo,
          batchImport: batchImport,
        );

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(852, 393)),
            child: FoldContinuityObserver(
              vaultRepository: vaultRepo,
              preferencesRepository: prefsRepo,
              lockVaultUseCase: lockUseCase,
              child: const SizedBox.shrink(),
            ),
          ),
        );
        expect(vaultRepo.hasAnyUnlockedBox, isTrue);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(393, 852)),
            child: FoldContinuityObserver(
              vaultRepository: vaultRepo,
              preferencesRepository: prefsRepo,
              lockVaultUseCase: lockUseCase,
              child: const SizedBox.shrink(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(vaultRepo.hasAnyUnlockedBox, isTrue);
      },
    );

    testWidgets(
      'does NOT lock on desktop resize < 500px when supportsFoldPostures is false',
      (tester) async {
        final vaultRepo = MockVaultRepository(
          seeded: true,
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.touchID,
            isICloudAvailable: false,
            supportsFoldPostures: false,
          ),
        );
        addTearDown(vaultRepo.dispose);
        final prefsRepo = PreferencesRepository(
          service: InMemoryPreferencesService(),
        );
        addTearDown(prefsRepo.dispose);
        final batchImport = BatchImportUseCase(vaultRepository: vaultRepo);
        addTearDown(batchImport.dispose);
        final lockUseCase = LockVaultUseCase(
          vaultRepository: vaultRepo,
          batchImport: batchImport,
        );

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(1200, 800)),
            child: FoldContinuityObserver(
              vaultRepository: vaultRepo,
              preferencesRepository: prefsRepo,
              lockVaultUseCase: lockUseCase,
              child: const SizedBox.shrink(),
            ),
          ),
        );
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(420, 800)),
            child: FoldContinuityObserver(
              vaultRepository: vaultRepo,
              preferencesRepository: prefsRepo,
              lockVaultUseCase: lockUseCase,
              child: const SizedBox.shrink(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(vaultRepo.hasAnyUnlockedBox, isTrue);
      },
    );

    testWidgets(
      'locks tall Android foldable covers (680x832 -> 344x832) on fold',
      (tester) async {
        final vaultRepo = MockVaultRepository(seeded: true);
        addTearDown(vaultRepo.dispose);
        final prefsRepo = PreferencesRepository(
          service: InMemoryPreferencesService(),
        );
        addTearDown(prefsRepo.dispose);
        final batchImport = BatchImportUseCase(vaultRepository: vaultRepo);
        addTearDown(batchImport.dispose);
        final lockUseCase = LockVaultUseCase(
          vaultRepository: vaultRepo,
          batchImport: batchImport,
        );

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(680, 832)),
            child: FoldContinuityObserver(
              vaultRepository: vaultRepo,
              preferencesRepository: prefsRepo,
              lockVaultUseCase: lockUseCase,
              child: const SizedBox.shrink(),
            ),
          ),
        );
        expect(vaultRepo.hasAnyUnlockedBox, isTrue);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(344, 832)),
            child: FoldContinuityObserver(
              vaultRepository: vaultRepo,
              preferencesRepository: prefsRepo,
              lockVaultUseCase: lockUseCase,
              child: const SizedBox.shrink(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(vaultRepo.hasAnyUnlockedBox, isFalse);
      },
    );
  });

  group('VaultLockoutGuard & BoxDialogLockoutGuard', () {
    testWidgets(
      'locking box pops both open modal dialog and guarded viewer route',
      (tester) async {
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        const boxId = 'box-manga';

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => VaultLockoutGuard(
                          vaultRepository: repo,
                          boxId: boxId,
                          child: const Scaffold(body: Text('VIEWER')),
                        ),
                      ),
                    );
                  },
                  child: const Text('OPEN_VIEWER'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OPEN_VIEWER'));
        await tester.pumpAndSettle();
        expect(find.text('VIEWER'), findsOneWidget);

        final viewerContext = tester.element(find.text('VIEWER'));
        showDialog<void>(
          context: viewerContext,
          builder: (_) => const AlertDialog(title: Text('VIEWER_DIALOG')),
        );
        await tester.pumpAndSettle();
        expect(find.text('VIEWER_DIALOG'), findsOneWidget);

        await repo.lockBox(boxId);
        await tester.pumpAndSettle();

        expect(find.text('VIEWER_DIALOG'), findsNothing);
        expect(find.text('VIEWER'), findsNothing);
        expect(find.text('OPEN_VIEWER'), findsOneWidget);
      },
    );

    testWidgets('VaultLockoutGuard(enabled: false) does NOT pop on lock', (
      tester,
    ) async {
      final repo = MockVaultRepository(seeded: true);
      addTearDown(repo.dispose);
      await repo.initialize();
      const boxId = 'box-manga';

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => VaultLockoutGuard(
                        vaultRepository: repo,
                        boxId: boxId,
                        enabled: false,
                        child: const Scaffold(body: Text('UNGUARDED')),
                      ),
                    ),
                  );
                },
                child: const Text('OPEN'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OPEN'));
      await tester.pumpAndSettle();
      expect(find.text('UNGUARDED'), findsOneWidget);

      await repo.lockBox(boxId);
      await tester.pumpAndSettle();
      expect(find.text('UNGUARDED'), findsOneWidget);
    });

    testWidgets(
      'BoxDialogLockoutGuard removes ONLY its own dialog route on lock',
      (tester) async {
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        const boxId = 'box-manga';

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: Text('ROOT'))),
        );

        final rootContext = tester.element(find.text('ROOT'));
        showDialog<void>(
          context: rootContext,
          barrierDismissible: false,
          builder: (_) => BoxDialogLockoutGuard(
            vaultRepository: repo,
            boxId: boxId,
            child: const AlertDialog(title: Text('BOX_DIALOG')),
          ),
        );
        await tester.pumpAndSettle();

        showDialog<void>(
          context: rootContext,
          barrierDismissible: false,
          builder: (_) => const AlertDialog(title: Text('UNRELATED_DIALOG')),
        );
        await tester.pumpAndSettle();
        expect(find.text('BOX_DIALOG'), findsOneWidget);
        expect(find.text('UNRELATED_DIALOG'), findsOneWidget);

        await repo.lockBox(boxId);
        await tester.pumpAndSettle();

        expect(find.text('BOX_DIALOG'), findsNothing);
        expect(find.text('UNRELATED_DIALOG'), findsOneWidget);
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
          MaterialApp(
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
          MaterialApp(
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
        final deps = createMockAppDependencies(seeded: false);
        addTearDown(deps.dispose);
        final repo = deps.vaultRepository as MockVaultRepository;
        repo.lastErrorOverride = 'Vault directory unreadable';

        await tester.pumpWidget(TamalockApp(dependencies: deps));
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
          MaterialApp(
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
      'WorkspaceViewModel ignores repository notifications after dispose',
      () async {
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);
        final vm = WorkspaceViewModel(
          vaultRepository: repo,
          lockVaultUseCase: LockVaultUseCase(
            vaultRepository: repo,
            batchImport: batch,
          ),
        );
        vm.dispose();
        expect(() => repo.notifyListenersForTesting(), returnsNormally);
      },
    );
  });
}
