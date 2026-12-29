import 'dart:async';
import 'dart:io';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/platform/desktop_drop_service.dart';
import 'package:tamalock/platform/vault_external_drag_exporter.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/domain/repositories/vault_repository.dart'
    show VaultRepositoryPlatformAdapter;
import 'package:tamalock/domain/use_cases/batch_import_use_case.dart';
import 'package:tamalock/domain/use_cases/move_and_organize_items_use_case.dart';
import 'package:tamalock/theme/app_theme.dart';
import 'package:tamalock/ui/features/box_browser/view_models/box_browser_view_model.dart';
import 'package:tamalock/ui/features/box_browser/views/box_browser_view.dart';
import 'package:tamalock/ui/features/box_browser/views/browser_drag_targets.dart';
import 'package:tamalock/ui/features/box_browser/views/browser_item_cards.dart';
import 'package:tamalock/ui/features/box_browser/views/browser_nested_folder_picker.dart';
import 'package:tamalock/ui/features/box_browser/views/browser_selection_dock.dart';
import 'package:tamalock/ui/features/box_browser/views/browser_top_bar.dart';
import 'package:tamalock/ui/features/workspace/views/workspace_view.dart';

import '../fakes/in_memory_preferences_service.dart';
import '../fakes/mock_vault_repository.dart';
import '../fakes/test_app_dependencies.dart';
import '../fakes/test_media_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget wrapApp(Widget child) => GlassTheme(
    data: const GlassThemeData(),
    child: MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(body: child),
    ),
  );

  VaultItem makeItem(String id, VaultItemKind kind, String name) => VaultItem(
    id: id,
    parentFolderId: null,
    kind: kind,
    name: name,
    mimeType: kind == VaultItemKind.folder ? 'inode/directory' : 'image/jpeg',
    sizeBytes: kind == VaultItemKind.folder ? 0 : 128,
    createdAt: DateTime(2026, 12, 1),
    hasThumbnail: false,
  );

  group('BoxBrowserViewModel', () {
    test(
      'navigates nested folders, multi-selects, and assigns collections',
      () async {
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batchImport = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batchImport.dispose);
        final moveUseCase = MoveAndOrganizeItemsUseCase(vaultRepository: repo);

        final vm = BoxBrowserViewModel(
          vaultRepository: repo,
          preferencesRepository: prefs,
          batchImportUseCase: batchImport,
          moveAndOrganizeUseCase: moveUseCase,
          boxId: 'box-manga',
        );
        addTearDown(vm.dispose);
        await vm.load();

        expect(vm.visibleItems, isNotEmpty);
        final folder = vm.visibleItems.firstWhere((i) => i.isFolder);
        vm.openFolder(folder);
        await vm.load();
        expect(vm.state.currentFolder?.id, folder.id);
        vm.popFolder();
        await vm.load();
        expect(vm.state.currentFolder, isNull);

        final media = vm.visibleItems.firstWhere((i) => !i.isFolder);
        vm.toggleSelection(media.id);
        expect(vm.state.isSelectionMode, isTrue);
        await vm.createCollection('Archive');
        final col = vm.state.collections.firstWhere((c) => c.name == 'Archive');
        await vm.toggleCollectionForSelected(col.id);
        expect(
          repo.collectionIdsForItem('box-manga', media.id),
          contains(col.id),
        );
        vm.clearSelection();
        expect(vm.state.isSelectionMode, isFalse);
      },
    );

    test(
      'caches visibleItems and refreshes when metadataRevision changes',
      () async {
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);
        final move = MoveAndOrganizeItemsUseCase(vaultRepository: repo);
        final vm = BoxBrowserViewModel(
          vaultRepository: repo,
          preferencesRepository: prefs,
          batchImportUseCase: batch,
          moveAndOrganizeUseCase: move,
          boxId: 'box-manga',
        );
        addTearDown(vm.dispose);

        await vm.load();
        final first = vm.visibleItems;
        final second = vm.visibleItems;
        expect(identical(first, second), isTrue);

        await repo.createFolder(boxId: 'box-manga', name: 'Synced Folder');
        await vm.load();
        expect(vm.visibleItems.any((i) => i.name == 'Synced Folder'), isTrue);
      },
    );
  });

  group('BoxBrowserView Layout, Filtering & Menus', () {
    testWidgets(
      'Folders always render as FannedFolderCard inside MinimalistMasonryGrid with top-chrome bleed',
      (tester) async {
        tester.view.physicalSize = const Size(900, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);

        await tester.pumpWidget(
          wrapApp(
            BoxBrowserView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              batchImportUseCase: batch,
              moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                vaultRepository: repo,
              ),
              boxId: 'box-manga',
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final grid = tester.widget<MinimalistMasonryGrid>(
          find.byType(MinimalistMasonryGrid),
        );
        expect(
          grid.padding.resolve(TextDirection.ltr).top,
          greaterThanOrEqualTo(68.0),
        );
        expect(find.byType(GlassScrollEdgeEffect), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(MinimalistMasonryGrid),
            matching: find.byType(FannedFolderCard),
          ),
          findsOneWidget,
        );

        for (var i = 0; i < 6; i++) {
          await repo.createFolder(boxId: 'box-manga', name: 'Folder $i');
        }
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byType(MinimalistMasonryGrid),
            matching: find.byType(FannedFolderCard),
          ),
          findsNWidgets(7),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Filter & Sort GlassMenu renders all 6 sort modes, 6 filter items, updates cover preview, and enables Manual reorder',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = MockVaultRepository(seeded: false)
          ..defaultThumbnailBytes = kTestPng1x1;
        addTearDown(repo.dispose);
        await repo.initialize();
        final box = await repo.createBox(
          name: 'Covers',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        final now = DateTime(2026, 12, 1);
        final folder = VaultItem(
          id: 'folder-album',
          parentFolderId: null,
          kind: VaultItemKind.folder,
          name: 'Album',
          mimeType: 'inode/directory',
          sizeBytes: 0,
          createdAt: now,
          hasThumbnail: false,
        );
        final oldestItem = VaultItem(
          id: 'item-oldest',
          parentFolderId: folder.id,
          kind: VaultItemKind.comic,
          name: 'Oldest.cbz',
          mimeType: 'application/vnd.comicbook+zip',
          sizeBytes: 1000,
          createdAt: now.subtract(const Duration(days: 5)),
          hasThumbnail: true,
        );
        final newestItem = VaultItem(
          id: 'item-newest',
          parentFolderId: folder.id,
          kind: VaultItemKind.comic,
          name: 'Newest.cbz',
          mimeType: 'application/vnd.comicbook+zip',
          sizeBytes: 500,
          createdAt: now,
          hasThumbnail: true,
        );
        repo.seedFolderWithPreviews(
          boxId: box.id,
          folder: folder,
          children: [oldestItem, newestItem],
        );

        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);

        await tester.pumpWidget(
          wrapApp(
            BoxBrowserView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              batchImportUseCase: batch,
              moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                vaultRepository: repo,
              ),
              boxId: box.id,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        BrowserMasonryTile folderTile() => tester.widget<BrowserMasonryTile>(
          find.byType(BrowserMasonryTile).first,
        );
        expect(folderTile().folderPreviewItemIds.first, equals(newestItem.id));

        await tester.tap(find.bySemanticsLabel('Filter & Sort'));
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byType(GlassMenuSectionHeader),
            matching: find.text('Sort'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(GlassMenuSectionHeader),
            matching: find.text('Filter'),
          ),
          findsOneWidget,
        );
        expect(find.byType(GlassMenuDivider), findsOneWidget);

        for (final mode in BrowserSortMode.values) {
          expect(
            find.descendant(
              of: find.byType(GlassMenuItem),
              matching: find.text(mode.label),
            ),
            findsOneWidget,
          );
        }
        for (final label in const [
          'All',
          'Photos',
          'Videos',
          'Audio',
          'Comics',
          'Files',
        ]) {
          expect(
            find.descendant(
              of: find.byType(GlassMenuItem),
              matching: find.text(label),
            ),
            findsOneWidget,
          );
        }

        await tester.tap(
          find.descendant(
            of: find.byType(GlassMenuItem),
            matching: find.text('Oldest'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(GlassMenuSectionHeader), findsNothing);
        expect(folderTile().folderPreviewItemIds.first, equals(oldestItem.id));

        expect(find.byType(BrowserDraggableTile), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Filter & Sort'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(GlassMenuItem),
            matching: find.text('Manual'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(BrowserDraggableTile), findsOneWidget);
        expect(find.byType(DragTarget<VaultDragPayload>), findsOneWidget);

        await tester.tap(
          find.byType(BrowserMasonryTile).first,
          buttons: kSecondaryButton,
        );
        await tester.pumpAndSettle();
        expect(find.text('Move to Front'), findsOneWidget);
        expect(find.text('Select'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Grouped action pill unmounts background glass while Filter & Sort menu is open and restores on dismiss',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);

        await tester.pumpWidget(
          wrapApp(
            BoxBrowserView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              batchImportUseCase: batch,
              moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                vaultRepository: repo,
              ),
              boxId: 'box-manga',
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final pillGlassFinder = find.byKey(
          const ValueKey('browser-action-pill-glass'),
        );
        expect(pillGlassFinder, findsOneWidget);
        final pillRect = tester.getRect(pillGlassFinder);

        await tester.tap(find.bySemanticsLabel('Filter & Sort'));
        await tester.pumpAndSettle();
        expect(pillGlassFinder, findsNothing);

        final platterFinder = find.ancestor(
          of: find.byType(GlassMenuSectionHeader).first,
          matching: find.byType(LiquidGlass),
        );
        expect(platterFinder, findsOneWidget);
        final platterRect = tester.getRect(platterFinder);
        expect(platterRect.right, closeTo(pillRect.right, 1.0));
        expect(platterRect.top, closeTo(pillRect.top - 4.0, 1.0));

        await tester.tapAt(const Offset(20, 40));
        await tester.pumpAndSettle();
        expect(find.byType(GlassMenuSectionHeader), findsNothing);
        expect(pillGlassFinder, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Empty Box with Photo Library and Camera shows mobile actions and Camera menu item',
      (tester) async {
        tester.view.physicalSize = const Size(900, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = MockVaultRepository(
          seeded: false,
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: true,
            supportsPhotoLibrary: true,
            supportsCamera: true,
          ),
        )..returnEmptyPickerResults = true;
        addTearDown(repo.dispose);
        await repo.initialize();
        final box = await repo.createBox(
          name: 'Empty Mobile',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);

        await tester.pumpWidget(
          wrapApp(
            BoxBrowserView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              batchImportUseCase: batch,
              moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                vaultRepository: repo,
              ),
              boxId: box.id,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Empty Box'), findsOneWidget);
        for (final label in const ['Photo Library', 'Camera', 'Files']) {
          expect(
            find.descendant(
              of: find.byType(GlassEmptyState),
              matching: find.text(label),
            ),
            findsOneWidget,
          );
        }

        await tester.tap(
          find.descendant(
            of: find.byType(GlassEmptyState),
            matching: find.text('Photo Library'),
          ),
        );
        await tester.pumpAndSettle();
        expect(repo.pickPhotosCalls, equals(1));

        await tester.tap(
          find.descendant(
            of: find.byType(GlassEmptyState),
            matching: find.text('Camera'),
          ),
        );
        await tester.pumpAndSettle();
        expect(repo.captureCameraCalls, equals(1));

        await tester.tap(
          find.descendant(
            of: find.byType(GlassEmptyState),
            matching: find.text('Files'),
          ),
        );
        await tester.pumpAndSettle();
        expect(repo.pickFilesCalls, equals(1));

        await tester.tap(find.bySemanticsLabel('Import or New Folder'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(GlassMenuItem),
            matching: find.text('Camera'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Empty Box on desktop shows Files and New Folder without Photo Library or Camera',
      (tester) async {
        tester.view.physicalSize = const Size(900, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = MockVaultRepository(
          seeded: false,
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.none,
            isICloudAvailable: false,
            supportsPhotoLibrary: false,
            supportsCamera: false,
          ),
        )..returnEmptyPickerResults = true;
        addTearDown(repo.dispose);
        await repo.initialize();
        final box = await repo.createBox(
          name: 'Empty Desktop',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);

        await tester.pumpWidget(
          wrapApp(
            BoxBrowserView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              batchImportUseCase: batch,
              moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                vaultRepository: repo,
              ),
              boxId: box.id,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Empty Box'), findsOneWidget);
        expect(find.text('Drop or paste files here'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(GlassEmptyState),
            matching: find.text('Files'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(GlassEmptyState),
            matching: find.text('New Folder'),
          ),
          findsOneWidget,
        );
        expect(find.text('Photo Library'), findsNothing);
        expect(find.text('Camera'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Wide workspace pins sidebar toggle button in place while sidebar hides and reopens',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final deps = createMockAppDependencies(seeded: true);
        addTearDown(deps.dispose);
        await deps.initialize();

        await tester.pumpWidget(wrapApp(WorkspaceView(dependencies: deps)));
        await tester.pumpAndSettle();

        final hideFinder = find.bySemanticsLabel('Hide Sidebar');
        expect(hideFinder, findsOneWidget);
        final openRect = tester.getRect(hideFinder);

        await tester.tap(hideFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        final showFinder = find.bySemanticsLabel('Show Sidebar');
        expect(showFinder, findsOneWidget);
        expect(tester.getRect(showFinder), equals(openRect));

        await tester.pumpAndSettle();
        expect(tester.getRect(showFinder), equals(openRect));

        await tester.tap(showFinder);
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Hide Sidebar'), findsOneWidget);
        expect(
          tester.getRect(find.bySemanticsLabel('Hide Sidebar')),
          equals(openRect),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Search icon morphs grouped pill into search bar with Close search button',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);

        await tester.pumpWidget(
          wrapApp(
            BoxBrowserView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              batchImportUseCase: batch,
              moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                vaultRepository: repo,
              ),
              boxId: 'box-manga',
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final initialTileCount = tester
            .widgetList(find.byType(BrowserMasonryTile))
            .length;
        expect(initialTileCount, greaterThan(1));

        final pillGlassFinder = find.byKey(
          const ValueKey('browser-action-pill-glass'),
        );
        expect(pillGlassFinder, findsOneWidget);
        expect(tester.getSize(pillGlassFinder).width, closeTo(116.0, 0.5));

        final topBarWidth = tester.getSize(find.byType(BoxBrowserView)).width;
        final expectedExpandedUpper = (topBarWidth * 0.42).clamp(210.0, 300.0);

        await tester.tap(find.bySemanticsLabel('Search'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));

        final midWidth = tester.getSize(pillGlassFinder).width;
        expect(midWidth, greaterThan(116.0));
        expect(midWidth, lessThan(expectedExpandedUpper));

        await tester.pumpAndSettle();
        final expandedWidth = tester.getSize(pillGlassFinder).width;
        expect(expandedWidth, greaterThan(midWidth));
        expect(find.bySemanticsLabel('Close search'), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
        final searchField = tester.widget<TextField>(find.byType(TextField));
        expect(searchField.autofocus, isTrue);
        expect(searchField.focusNode?.hasFocus, isTrue);

        await tester.enterText(find.byType(TextField), 'Shibuya');
        await tester.pumpAndSettle();
        expect(find.byType(BrowserMasonryTile), findsOneWidget);

        await tester.tap(find.bySemanticsLabel('Close search'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        final closingMidWidth = tester.getSize(pillGlassFinder).width;
        expect(closingMidWidth, lessThan(expandedWidth));
        expect(closingMidWidth, greaterThan(116.0));

        await tester.pumpAndSettle();
        expect(tester.getSize(pillGlassFinder).width, closeTo(116.0, 0.5));
        expect(find.bySemanticsLabel('Close search'), findsNothing);
        expect(find.byType(TextField), findsNothing);
        expect(
          tester.widgetList(find.byType(BrowserMasonryTile)).length,
          equals(initialTileCount),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Press-and-hold on Filter & Sort opens menu and drag-to-select activates Oldest',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = MockVaultRepository(seeded: false)
          ..defaultThumbnailBytes = kTestPng1x1;
        addTearDown(repo.dispose);
        await repo.initialize();
        final box = await repo.createBox(
          name: 'Hold Covers',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        final now = DateTime(2026, 12, 1);
        final folder = VaultItem(
          id: 'folder-hold-album',
          parentFolderId: null,
          kind: VaultItemKind.folder,
          name: 'Album',
          mimeType: 'inode/directory',
          sizeBytes: 0,
          createdAt: now,
          hasThumbnail: false,
        );
        final oldestItem = VaultItem(
          id: 'item-hold-oldest',
          parentFolderId: folder.id,
          kind: VaultItemKind.comic,
          name: 'Oldest.cbz',
          mimeType: 'application/vnd.comicbook+zip',
          sizeBytes: 1000,
          createdAt: now.subtract(const Duration(days: 5)),
          hasThumbnail: true,
        );
        final newestItem = VaultItem(
          id: 'item-hold-newest',
          parentFolderId: folder.id,
          kind: VaultItemKind.comic,
          name: 'Newest.cbz',
          mimeType: 'application/vnd.comicbook+zip',
          sizeBytes: 500,
          createdAt: now,
          hasThumbnail: true,
        );
        repo.seedFolderWithPreviews(
          boxId: box.id,
          folder: folder,
          children: [oldestItem, newestItem],
        );

        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);

        await tester.pumpWidget(
          wrapApp(
            BoxBrowserView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              batchImportUseCase: batch,
              moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                vaultRepository: repo,
              ),
              boxId: box.id,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        BrowserMasonryTile folderTile() => tester.widget<BrowserMasonryTile>(
          find.byType(BrowserMasonryTile).first,
        );
        expect(folderTile().folderPreviewItemIds.first, equals(newestItem.id));

        final pillGlassFinder = find.byKey(
          const ValueKey('browser-action-pill-glass'),
        );
        expect(pillGlassFinder, findsOneWidget);

        final gesture = await tester.startGesture(
          tester.getCenter(find.bySemanticsLabel('Filter & Sort')),
        );
        await tester.pump(const Duration(milliseconds: 220));
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byType(GlassMenuSectionHeader),
            matching: find.text('Sort'),
          ),
          findsOneWidget,
        );
        expect(pillGlassFinder, findsNothing);

        final oldestCenter = tester.getCenter(
          find.descendant(
            of: find.byType(GlassMenuItem),
            matching: find.text('Oldest'),
          ),
        );
        await gesture.moveTo(oldestCenter);
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();

        expect(find.byType(GlassMenuSectionHeader), findsNothing);
        expect(pillGlassFinder, findsOneWidget);
        expect(folderTile().folderPreviewItemIds.first, equals(oldestItem.id));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'BrowserSelectionDock unmounts background glass and morphs whole dock when Move or Collections opens',
      (tester) async {
        tester.view.physicalSize = const Size(900, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          wrapApp(
            Stack(
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 24,
                  child: Center(
                    child: BrowserSelectionDock(
                      selectedCount: 2,
                      folderTree: const [
                        VaultFolderNode(
                          id: 'folder-1',
                          name: 'Trips',
                          itemCount: 3,
                        ),
                      ],
                      collections: const [
                        VaultCollection(
                          id: 'col-1',
                          name: 'Favorites',
                          itemCount: 2,
                        ),
                      ],
                      selectedCollectionIds: const {'col-1'},
                      onMoveToFolder: (_) {},
                      onCreateFolder: () {},
                      onToggleCollection: (_) {},
                      onCreateCollection: () {},
                      onExport: () {},
                      onDelete: () {},
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        final dockGlassFinder = find.byKey(
          const ValueKey('selection-dock-glass'),
        );
        expect(dockGlassFinder, findsOneWidget);
        final dockRect = tester.getRect(dockGlassFinder);

        await tester.tap(find.bySemanticsLabel('Move selected items'));
        await tester.pumpAndSettle();
        expect(dockGlassFinder, findsNothing);
        expect(find.byType(BrowserNestedFolderPicker), findsOneWidget);
        expect(find.text('Move 2 Items'), findsOneWidget);

        final movePlatter = find.ancestor(
          of: find.byType(BrowserNestedFolderPicker),
          matching: find.byType(LiquidGlass),
        );
        expect(movePlatter, findsOneWidget);
        expect(
          tester.getRect(movePlatter).center.dx,
          closeTo(dockRect.center.dx, 1.0),
        );

        await tester.tapAt(const Offset(20, 40));
        await tester.pumpAndSettle();
        expect(find.byType(BrowserNestedFolderPicker), findsNothing);
        expect(dockGlassFinder, findsOneWidget);

        await tester.tap(find.bySemanticsLabel('Assign collections'));
        await tester.pumpAndSettle();
        expect(dockGlassFinder, findsNothing);
        expect(
          find.byType(BrowserCollectionsMultiSelectPopover),
          findsOneWidget,
        );
        expect(find.text('Favorites'), findsOneWidget);

        final colPlatter = find.ancestor(
          of: find.byType(BrowserCollectionsMultiSelectPopover),
          matching: find.byType(LiquidGlass),
        );
        expect(colPlatter, findsOneWidget);
        expect(
          tester.getRect(colPlatter).center.dx,
          closeTo(dockRect.center.dx, 1.0),
        );

        await tester.tapAt(const Offset(20, 40));
        await tester.pumpAndSettle();
        expect(find.byType(BrowserCollectionsMultiSelectPopover), findsNothing);
        expect(dockGlassFinder, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'BrowserTopBar inline collections do not throw across widths 540..660',
      (tester) async {
        final collections = [
          const VaultCollection(id: 'c1', name: 'Favorites', itemCount: 2),
          const VaultCollection(id: 'c2', name: 'Reading List', itemCount: 4),
          const VaultCollection(id: 'c3', name: 'Soundtracks', itemCount: 3),
          const VaultCollection(id: 'c4', name: 'Wallpapers', itemCount: 6),
          const VaultCollection(id: 'c5', name: 'Archives', itemCount: 1),
        ];
        final state = BoxBrowserState(collections: collections);

        for (final searchExpanded in [false, true]) {
          for (final width in [
            540.0,
            560.0,
            580.0,
            600.0,
            620.0,
            640.0,
            660.0,
          ]) {
            await tester.pumpWidget(
              wrapApp(
                Center(
                  child: SizedBox(
                    width: width,
                    height: 60,
                    child: BrowserTopBar(
                      state: state.copyWith(searchExpanded: searchExpanded),
                      boxId: 'box-1',
                      showSidebarButton: true,
                      onShowSidebar: () {},
                      onPopFolder: () {},
                      onPopToFolderDepth: (_) {},
                      onDropItemsToFolder: (_, _) {},
                      onDropItemsToCollection: (_, _) {},
                      onSelectCollection: (_) {},
                      onCreateCollection: () {},
                      onSortChanged: (_) {},
                      onTypeFilterChanged: (_) {},
                      onSearchExpandedChanged: (_) {},
                      onSearchChanged: (_) {},
                      onOpenBoxSettings: () {},
                      onLockBox: () {},
                      onImportPhotos: () {},
                      onImportFiles: () {},
                      onCreateFolder: () {},
                      onClearSelection: () {},
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
            expect(
              tester.takeException(),
              isNull,
              reason: 'width=$width searchExpanded=$searchExpanded',
            );
          }
        }
      },
    );

    testWidgets(
      'BoxBrowserView renders GlassScrollEdgeEffect and draggable tiles',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);

        await tester.pumpWidget(
          wrapApp(
            BoxBrowserView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              batchImportUseCase: batch,
              moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                vaultRepository: repo,
              ),
              boxId: 'box-manga',
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(GlassScrollEdgeEffect), findsOneWidget);
        expect(find.byType(BrowserDraggableTile), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('BrowserDraggableTile cross-platform external drag triggers', () {
    for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
      testWidgets('fires onExternalDragStarted at window edge on $platform', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          tester.view.physicalSize = const Size(800, 600);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final item = makeItem('item-1', VaultItemKind.photo, 'cover.jpg');
          final calls = <(VaultDragPayload, Offset)>[];
          await tester.pumpWidget(
            wrapApp(
              Center(
                child: SizedBox(
                  width: 120,
                  height: 120,
                  child: BrowserDraggableTile(
                    boxId: 'box-a',
                    item: item,
                    payload: const VaultDragPayload(
                      boxId: 'box-a',
                      itemIds: ['item-1'],
                    ),
                    borderRadius: 12,
                    enableManualReorder: false,
                    sameKindIds: const {'item-1'},
                    externalHovered: false,
                    onMoveIntoFolder: (_, _) {},
                    onSpringLoadFolder: (_) {},
                    onReorderItem: (_, _) {},
                    onExternalDragStarted: (p, pos) => calls.add((p, pos)),
                    child: const ColoredBox(color: Colors.blue),
                  ),
                ),
              ),
            ),
          );

          final gesture = await tester.startGesture(
            tester.getCenter(find.byType(BrowserDraggableTile)),
          );
          await tester.pump(const Duration(milliseconds: 20));
          await gesture.moveTo(const Offset(4, 300));
          await tester.pump(const Duration(milliseconds: 20));
          await gesture.up();
          await tester.pump();

          expect(calls, hasLength(1));
          expect(calls.single.$1.itemIds, ['item-1']);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }

    testWidgets(
      'fires onExternalDragStarted on Android LongPressDraggable edge drag',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          tester.view.physicalSize = const Size(800, 600);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final item = makeItem('item-a', VaultItemKind.photo, 'page.png');
          final calls = <(VaultDragPayload, Offset)>[];
          await tester.pumpWidget(
            wrapApp(
              Center(
                child: SizedBox(
                  width: 120,
                  height: 120,
                  child: BrowserDraggableTile(
                    boxId: 'box-a',
                    item: item,
                    payload: const VaultDragPayload(
                      boxId: 'box-a',
                      itemIds: ['item-a'],
                    ),
                    borderRadius: 12,
                    enableManualReorder: false,
                    sameKindIds: const {'item-a'},
                    externalHovered: false,
                    onMoveIntoFolder: (_, _) {},
                    onSpringLoadFolder: (_) {},
                    onReorderItem: (_, _) {},
                    onExternalDragStarted: (p, pos) => calls.add((p, pos)),
                    child: const ColoredBox(color: Colors.green),
                  ),
                ),
              ),
            ),
          );

          final gesture = await tester.startGesture(
            tester.getCenter(find.byType(BrowserDraggableTile)),
          );
          await tester.pump(const Duration(milliseconds: 600));
          await gesture.moveTo(const Offset(8, 300));
          await tester.pump(const Duration(milliseconds: 20));
          await gesture.up();
          await tester.pump();

          expect(calls, hasLength(1));
          expect(calls.single.$1.itemIds, ['item-a']);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'stationary long-press on Android triggers onStationaryLongPress without external drag',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          tester.view.physicalSize = const Size(800, 600);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final item = makeItem('item-s', VaultItemKind.photo, 'still.png');
          var externalDrags = 0;
          var stationaryToggles = 0;
          await tester.pumpWidget(
            wrapApp(
              Center(
                child: SizedBox(
                  width: 120,
                  height: 120,
                  child: BrowserDraggableTile(
                    boxId: 'box-a',
                    item: item,
                    payload: const VaultDragPayload(
                      boxId: 'box-a',
                      itemIds: ['item-s'],
                    ),
                    borderRadius: 12,
                    enableManualReorder: false,
                    sameKindIds: const {'item-s'},
                    externalHovered: false,
                    onMoveIntoFolder: (_, _) {},
                    onSpringLoadFolder: (_) {},
                    onReorderItem: (_, _) {},
                    onExternalDragStarted: (_, _) => externalDrags++,
                    onStationaryLongPress: () => stationaryToggles++,
                    child: const ColoredBox(color: Colors.purple),
                  ),
                ),
              ),
            ),
          );

          final gesture = await tester.startGesture(
            tester.getCenter(find.byType(BrowserDraggableTile)),
          );
          await tester.pump(const Duration(milliseconds: 600));
          await gesture.up();
          await tester.pump();

          expect(externalDrags, 0);
          expect(stationaryToggles, 1);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  });

  group('BoxBrowserView external drag initiation', () {
    Future<List<Map<String, dynamic>>> runDragOnPlatform({
      required WidgetTester tester,
      required TargetPlatform platform,
      required bool targetFolder,
    }) async {
      debugDefaultTargetPlatformOverride = platform;
      final startedCalls = <Map<String, dynamic>>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel(
        'com.aokazenozomi.tamalock/desktop_drop_box_1',
      );
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'startExternalDrag') {
          startedCalls.add(
            Map<String, dynamic>.from(call.arguments as Map<dynamic, dynamic>),
          );
          return true;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      try {
        tester.view.physicalSize = const Size(1024, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);
        final dropService = DesktopDropService(
          channel: channel,
          bindChannel: true,
        );
        final dragAdapter = VaultRepositoryPlatformAdapter(repo);
      addTearDown(dragAdapter.dispose);
      final exporter = VaultExternalDragExporter(source: dragAdapter);
        addTearDown(dropService.dispose);
        addTearDown(exporter.dispose);

        await tester.pumpWidget(
          wrapApp(
            BoxBrowserView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              batchImportUseCase: batch,
              moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                vaultRepository: repo,
              ),
              desktopDropService: dropService,
              externalDragExporter: exporter,
              boxId: 'box-manga',
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final tiles = tester.widgetList<BrowserDraggableTile>(
          find.byType(BrowserDraggableTile),
        );
        final targetTile = tiles.firstWhere(
          (t) => targetFolder ? t.item.isFolder : !t.item.isFolder,
        );
        final gesture = await tester.startGesture(
          tester.getCenter(find.byWidget(targetTile)),
        );
        if (platform == TargetPlatform.android) {
          await tester.pump(const Duration(milliseconds: 600));
        } else {
          await tester.pump(const Duration(milliseconds: 20));
        }
        await gesture.moveBy(const Offset(-30, 0));
        await tester.pump(const Duration(milliseconds: 20));
        await gesture.moveTo(const Offset(4, 300));
        await tester.pump(const Duration(milliseconds: 40));
        await gesture.up();
        await tester.pumpAndSettle();

        await tester.pumpWidget(const SizedBox.shrink());
        return startedCalls;
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }

    testWidgets('starts external drag on Windows and Linux', (tester) async {
      final winCalls = await runDragOnPlatform(
        tester: tester,
        platform: TargetPlatform.windows,
        targetFolder: false,
      );
      expect(winCalls, hasLength(1));
      expect((winCalls.single['items'] as List).isNotEmpty, isTrue);

      final linuxCalls = await runDragOnPlatform(
        tester: tester,
        platform: TargetPlatform.linux,
        targetFolder: false,
      );
      expect(linuxCalls, hasLength(1));
      expect((linuxCalls.single['items'] as List).isNotEmpty, isTrue);
    });

    testWidgets('starts external drag for files on Android and skips folders', (
      tester,
    ) async {
      final fileCalls = await runDragOnPlatform(
        tester: tester,
        platform: TargetPlatform.android,
        targetFolder: false,
      );
      expect(fileCalls, hasLength(1));
      expect((fileCalls.single['items'] as List).isNotEmpty, isTrue);

      final folderCalls = await runDragOnPlatform(
        tester: tester,
        platform: TargetPlatform.android,
        targetFolder: true,
      );
      expect(folderCalls, isEmpty);
    });
  });

  group('Folder Navigation Transitions', () {
    test(
      'tracks directional folderTransitionDirection on push and pop',
      () async {
        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);
        final move = MoveAndOrganizeItemsUseCase(vaultRepository: repo);
        final vm = BoxBrowserViewModel(
          vaultRepository: repo,
          preferencesRepository: prefs,
          batchImportUseCase: batch,
          moveAndOrganizeUseCase: move,
          boxId: 'box-manga',
        );
        addTearDown(vm.dispose);
        await vm.load();

        expect(vm.state.folderTransitionDirection, 0);
        final folder = vm.visibleItems.firstWhere((i) => i.isFolder);
        vm.openFolder(folder);
        expect(vm.state.folderTransitionDirection, 1);
        await vm.load();

        vm.popFolder();
        expect(vm.state.folderTransitionDirection, -1);
        await vm.load();

        vm.openFolder(folder);
        expect(vm.state.folderTransitionDirection, 1);
        await vm.load();

        vm.popToFolderDepth(0);
        expect(vm.state.folderTransitionDirection, -1);
        await vm.load();
      },
    );

    testWidgets(
      'BoxBrowserView slides folders cleanly with AnimatedSwitcher and handles rapid open/pop',
      (tester) async {
        final deps = createMockAppDependencies(seeded: true);
        await deps.initialize();
        addTearDown(deps.dispose);

        await tester.pumpWidget(
          wrapApp(
            BoxBrowserView(
              vaultRepository: deps.vaultRepository,
              preferencesRepository: deps.preferencesRepository,
              batchImportUseCase: deps.batchImportUseCase,
              moveAndOrganizeUseCase: deps.moveAndOrganizeItemsUseCase,
              boxId: 'box-manga',
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final folderTile = tester
            .widgetList<BrowserMasonryTile>(find.byType(BrowserMasonryTile))
            .firstWhere((t) => t.item.isFolder);
        await tester.tap(find.byWidget(folderTile));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is AnimatedSwitcher &&
                w.duration == const Duration(milliseconds: 280),
          ),
          findsOneWidget,
        );
        expect(find.byType(SlideTransition), findsWidgets);

        await tester.tap(find.bySemanticsLabel('Back'));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.pumpAndSettle();

        expect(find.bySemanticsLabel('Back'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Duplicate Import Feedback', () {
    testWidgets(
      're-importing an already-present photo shows duplicate SnackBar notices',
      (tester) async {
        tester.view.physicalSize = const Size(900, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final tmp = Directory.systemTemp.createTempSync('tamalock_ui_dup_');
        addTearDown(() {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        });
        final photoBytes = <int>[10, 20, 30, 40, 50];
        final otherBytes = <int>[60, 70, 80, 90, 100];
        final initialFile = File('${tmp.path}/initial.jpg')
          ..writeAsBytesSync(photoBytes);
        final dupOnlyFile = File('${tmp.path}/dup_only.jpg')
          ..writeAsBytesSync(photoBytes);
        final dupMixedFile = File('${tmp.path}/dup_mixed.jpg')
          ..writeAsBytesSync(photoBytes);
        final newMixedFile = File('${tmp.path}/new_mixed.jpg')
          ..writeAsBytesSync(otherBytes);

        final repo = MockVaultRepository(
          seeded: false,
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: true,
            supportsPhotoLibrary: true,
            supportsCamera: false,
          ),
        );
        addTearDown(repo.dispose);
        await repo.initialize();
        final box = await repo.createBox(
          name: 'Dup UI',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        await repo.importStagedFileDetailed(
          boxId: box.id,
          file: StagedImportFile(
            path: initialFile.path,
            name: 'initial.jpg',
            kind: VaultItemKind.photo,
            mimeType: 'image/jpeg',
          ),
        );

        var pickRound = 0;
        repo.onPickPhotos = (_) async {
          pickRound++;
          if (pickRound == 1) {
            return [
              StagedImportFile(
                path: dupOnlyFile.path,
                name: 'dup_only.jpg',
                kind: VaultItemKind.photo,
                mimeType: 'image/jpeg',
                deleteStagingFileAfterImport: true,
              ),
            ];
          }
          return [
            StagedImportFile(
              path: newMixedFile.path,
              name: 'new_mixed.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
              deleteStagingFileAfterImport: true,
            ),
            StagedImportFile(
              path: dupMixedFile.path,
              name: 'dup_mixed.jpg',
              kind: VaultItemKind.photo,
              mimeType: 'image/jpeg',
              deleteStagingFileAfterImport: true,
            ),
          ];
        };

        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);

        await tester.pumpWidget(
          wrapApp(
            BoxBrowserView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              batchImportUseCase: batch,
              moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                vaultRepository: repo,
              ),
              boxId: box.id,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.bySemanticsLabel('Import or New Folder'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(GlassMenuItem),
            matching: find.text('Photo Library'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Already in this box.'), findsOneWidget);

        await tester.tap(find.bySemanticsLabel('Import or New Folder'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(GlassMenuItem),
            matching: find.text('Photo Library'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Imported 1 · 1 duplicate skipped.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'suppresses duplicate SnackBar if box changes or locks before import finishes',
      (tester) async {
        tester.view.physicalSize = const Size(900, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final tmp = Directory.systemTemp.createTempSync(
          'tamalock_ui_dup_race_',
        );
        addTearDown(() {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        });
        final photoBytes = <int>[11, 22, 33, 44, 55];
        final seedFile = File('${tmp.path}/seed.jpg')
          ..writeAsBytesSync(photoBytes);
        final dupFile1 = File('${tmp.path}/dup1.jpg')
          ..writeAsBytesSync(photoBytes);
        final dupFile2 = File('${tmp.path}/dup2.jpg')
          ..writeAsBytesSync(photoBytes);

        final repo = MockVaultRepository(
          seeded: true,
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: true,
            supportsPhotoLibrary: true,
            supportsCamera: false,
          ),
        );
        addTearDown(repo.dispose);
        await repo.initialize();
        final otherBox = await repo.createBox(
          name: 'Other Unlocked',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        await repo.importStagedFileDetailed(
          boxId: 'box-manga',
          file: StagedImportFile(
            path: seedFile.path,
            name: 'seed.jpg',
            kind: VaultItemKind.photo,
            mimeType: 'image/jpeg',
          ),
        );

        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);

        // Case (a): switch to another unlocked box before import completes.
        final pickCompleterA = Completer<List<StagedImportFile>>();
        repo.onPickPhotos = (_) => pickCompleterA.future;

        Widget buildForBox(String boxId) => wrapApp(
          BoxBrowserView(
            vaultRepository: repo,
            preferencesRepository: prefs,
            batchImportUseCase: batch,
            moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
              vaultRepository: repo,
            ),
            boxId: boxId,
            onOpenItem: (_, _) {},
            onOpenBoxSettings: () {},
            onLockBox: () {},
          ),
        );

        await tester.pumpWidget(buildForBox('box-manga'));
        await tester.pumpAndSettle();

        await tester.tap(find.bySemanticsLabel('Import or New Folder'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(GlassMenuItem),
            matching: find.text('Photo Library'),
          ),
        );
        await tester.pump();

        // Switch widget to otherBox before resolving.
        await tester.pumpWidget(buildForBox(otherBox.id));
        await tester.pumpAndSettle();

        pickCompleterA.complete([
          StagedImportFile(
            path: dupFile1.path,
            name: 'dup1.jpg',
            kind: VaultItemKind.photo,
            mimeType: 'image/jpeg',
          ),
        ]);
        await tester.pumpAndSettle();
        expect(find.text('Already in this box.'), findsNothing);

        // Case (b): lock box-manga before import completes.
        final pickCompleterB = Completer<List<StagedImportFile>>();
        repo.onPickPhotos = (_) => pickCompleterB.future;

        await tester.pumpWidget(buildForBox('box-manga'));
        await tester.pumpAndSettle();

        await tester.tap(find.bySemanticsLabel('Import or New Folder'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(GlassMenuItem),
            matching: find.text('Photo Library'),
          ),
        );
        await tester.pump();

        await repo.lockBox('box-manga');
        await tester.pump();

        pickCompleterB.complete([
          StagedImportFile(
            path: dupFile2.path,
            name: 'dup2.jpg',
            kind: VaultItemKind.photo,
            mimeType: 'image/jpeg',
          ),
        ]);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Already in this box.'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Drag-to-subfolder & Clipboard Paste', () {
    testWidgets(
      'iOS long-press drag lifts a bounded centered card and moves photo into subfolder',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        try {
          tester.view.physicalSize = const Size(1024, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final repo = MockVaultRepository(seeded: true);
          addTearDown(repo.dispose);
          await repo.initialize();
          final prefs = PreferencesRepository(
            store: InMemoryPreferencesService(),
          );
          addTearDown(prefs.dispose);
          await prefs.load();
          final batch = BatchImportUseCase(vaultRepository: repo);
          addTearDown(batch.dispose);

          await tester.pumpWidget(
            wrapApp(
              BoxBrowserView(
                vaultRepository: repo,
                preferencesRepository: prefs,
                batchImportUseCase: batch,
                moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                  vaultRepository: repo,
                ),
                boxId: 'box-manga',
                onOpenItem: (_, _) {},
                onOpenBoxSettings: () {},
                onLockBox: () {},
              ),
            ),
          );
          await tester.pumpAndSettle();

          final tiles = tester
              .widgetList<BrowserDraggableTile>(
                find.byType(BrowserDraggableTile),
              )
              .toList();
          final photoTile = tiles.firstWhere(
            (t) => t.item.id == 'item-photo-1',
          );
          final folderTile = tiles.firstWhere((t) => t.item.isFolder);

          final photoCenter = tester.getCenter(find.byWidget(photoTile));
          final folderCenter = tester.getCenter(find.byWidget(folderTile));

          final gesture = await tester.startGesture(photoCenter);
          await tester.pump(const Duration(milliseconds: 600));
          await gesture.moveTo(
            Offset(
              (photoCenter.dx + folderCenter.dx) / 2,
              (photoCenter.dy + folderCenter.dy) / 2,
            ),
          );
          await tester.pump();

          final feedbackFinder = find.descendant(
            of: find.byType(FractionalTranslation),
            matching: find.byType(Transform),
          );
          expect(feedbackFinder, findsWidgets);
          final feedbackSize = tester.getSize(feedbackFinder.first);
          expect(feedbackSize.width, greaterThan(20));
          expect(feedbackSize.height, greaterThan(20));
          expect(feedbackSize.width, lessThan(1024 / 2));
          expect(feedbackSize.height, lessThan(800 / 2));

          await gesture.moveTo(folderCenter);
          await tester.pump(const Duration(milliseconds: 40));
          await gesture.up();
          await tester.pumpAndSettle();

          final rootItems = await repo.listItems(boxId: 'box-manga');
          final folderItems = await repo.listItems(
            boxId: 'box-manga',
            parentFolderId: folderTile.item.id,
          );
          expect(rootItems.any((i) => i.id == 'item-photo-1'), isFalse);
          expect(folderItems.any((i) => i.id == 'item-photo-1'), isTrue);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets('macOS click-drag moves photo into subfolder', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        tester.view.physicalSize = const Size(1024, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);

        await tester.pumpWidget(
          wrapApp(
            BoxBrowserView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              batchImportUseCase: batch,
              moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                vaultRepository: repo,
              ),
              boxId: 'box-manga',
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final tiles = tester
            .widgetList<BrowserDraggableTile>(find.byType(BrowserDraggableTile))
            .toList();
        final photoTile = tiles.firstWhere((t) => t.item.id == 'item-photo-1');
        final folderTile = tiles.firstWhere((t) => t.item.isFolder);

        final photoCenter = tester.getCenter(find.byWidget(photoTile));
        final folderCenter = tester.getCenter(find.byWidget(folderTile));

        final gesture = await tester.startGesture(photoCenter);
        await tester.pump(const Duration(milliseconds: 20));
        await gesture.moveTo(folderCenter);
        await tester.pump(const Duration(milliseconds: 40));
        await gesture.up();
        await tester.pumpAndSettle();

        final rootItems = await repo.listItems(boxId: 'box-manga');
        final folderItems = await repo.listItems(
          boxId: 'box-manga',
          parentFolderId: folderTile.item.id,
        );
        expect(rootItems.any((i) => i.id == 'item-photo-1'), isFalse);
        expect(folderItems.any((i) => i.id == 'item-photo-1'), isTrue);
        expect(tester.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets(
      'Import menu Paste imports clipboard image, detects duplicate, and handles empty clipboard',
      (tester) async {
        tester.view.physicalSize = const Size(900, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final tmp = Directory.systemTemp.createTempSync('tamalock_paste_');
        addTearDown(() {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        });
        final clipBytes = <int>[1, 2, 3, 4, 5, 6, 7];
        final clipFile1 = File('${tmp.path}/clip1.png')
          ..writeAsBytesSync(clipBytes);
        final clipFile2 = File('${tmp.path}/clip2.png')
          ..writeAsBytesSync(clipBytes);

        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        var round = 0;
        repo.onReadClipboard = () async {
          round++;
          if (round == 1) {
            return [
              StagedImportFile(
                path: clipFile1.path,
                name: 'Pasted_1.png',
                kind: VaultItemKind.photo,
                mimeType: 'image/png',
                deleteStagingFileAfterImport: true,
              ),
            ];
          }
          if (round == 2) {
            return [
              StagedImportFile(
                path: clipFile2.path,
                name: 'Pasted_2.png',
                kind: VaultItemKind.photo,
                mimeType: 'image/png',
                deleteStagingFileAfterImport: true,
              ),
            ];
          }
          return const [];
        };

        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);

        await tester.pumpWidget(
          wrapApp(
            BoxBrowserView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              batchImportUseCase: batch,
              moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                vaultRepository: repo,
              ),
              boxId: 'box-manga',
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        Future<void> tapPasteMenuItem() async {
          await tester.tap(find.bySemanticsLabel('Import or New Folder'));
          await tester.pumpAndSettle();
          await tester.tap(
            find.descendant(
              of: find.byType(GlassMenuItem),
              matching: find.text('Paste'),
            ),
          );
          await tester.pumpAndSettle();
        }

        // First paste imports the image.
        await tapPasteMenuItem();
        expect(repo.readClipboardCalls, 1);
        var items = await repo.listItems(boxId: 'box-manga');
        expect(items.any((i) => i.name == 'Pasted_1.png'), isTrue);

        // Second paste of identical bytes reports duplicate.
        await tapPasteMenuItem();
        expect(repo.readClipboardCalls, 2);
        expect(find.text('Already in this box.'), findsOneWidget);

        // Third paste with empty clipboard shows notice.
        await tapPasteMenuItem();
        expect(repo.readClipboardCalls, 3);
        expect(find.text('No image or file on clipboard.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Cmd+V pastes on macOS when browsing and is ignored while search is expanded',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        repo.onReadClipboard = () async => const [
          StagedImportFile(
            path: '/mock/cmd_v.png',
            name: 'CmdV.png',
            kind: VaultItemKind.photo,
            mimeType: 'image/png',
          ),
        ];
        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);

        await tester.pumpWidget(
          wrapApp(
            BoxBrowserView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              batchImportUseCase: batch,
              moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                vaultRepository: repo,
              ),
              boxId: 'box-manga',
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pumpAndSettle();

        expect(repo.readClipboardCalls, 1);
        final items = await repo.listItems(boxId: 'box-manga');
        expect(items.any((i) => i.name == 'CmdV.png'), isTrue);

        // Expand search and verify Cmd+V does not trigger vault paste.
        await tester.tap(find.bySemanticsLabel('Search'));
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pumpAndSettle();

        expect(repo.readClipboardCalls, 1);
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets(
      'Ctrl+V pastes on Linux when browsing and is ignored while search is expanded',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        repo.onReadClipboard = () async => const [
          StagedImportFile(
            path: '/mock/ctrl_v.png',
            name: 'CtrlV.png',
            kind: VaultItemKind.photo,
            mimeType: 'image/png',
          ),
        ];
        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);

        await tester.pumpWidget(
          wrapApp(
            BoxBrowserView(
              vaultRepository: repo,
              preferencesRepository: prefs,
              batchImportUseCase: batch,
              moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                vaultRepository: repo,
              ),
              boxId: 'box-manga',
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        expect(repo.readClipboardCalls, 1);
        final items = await repo.listItems(boxId: 'box-manga');
        expect(items.any((i) => i.name == 'CtrlV.png'), isTrue);

        // Expand search and verify Ctrl+V does not trigger vault paste.
        await tester.tap(find.bySemanticsLabel('Search'));
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        expect(repo.readClipboardCalls, 1);
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets(
      'unregisters browser drop target and ignores drops when obscured by a pushed route',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = MockVaultRepository(seeded: true);
        addTearDown(repo.dispose);
        await repo.initialize();
        final prefs = PreferencesRepository(
          store: InMemoryPreferencesService(),
        );
        addTearDown(prefs.dispose);
        await prefs.load();
        final batch = BatchImportUseCase(vaultRepository: repo);
        addTearDown(batch.dispose);
        final dropService = DesktopDropService(bindChannel: false);
        addTearDown(dropService.dispose);

        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          GlassTheme(
            data: const GlassThemeData(),
            child: MaterialApp(
              navigatorKey: navKey,
              theme: AppTheme.darkTheme(),
              home: Scaffold(
                body: BoxBrowserView(
                  vaultRepository: repo,
                  preferencesRepository: prefs,
                  batchImportUseCase: batch,
                  moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
                    vaultRepository: repo,
                  ),
                  desktopDropService: dropService,
                  boxId: 'box-manga',
                  onOpenItem: (_, _) {},
                  onOpenBoxSettings: () {},
                  onLockBox: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(dropService.hasActiveBrowserDropTarget, isTrue);

        final folderFinder = find.byWidgetPredicate(
          (w) => w is BrowserDraggableTile && w.item.isFolder,
        );
        final folderCenter = tester.getCenter(folderFinder.first);

        // Push an obscuring route on top of BoxBrowserView.
        navKey.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Obscuring Route')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Obscuring Route'), findsOneWidget);
        expect(dropService.hasActiveBrowserDropTarget, isFalse);

        final beforeCount = (await repo.listItems(boxId: 'box-manga')).length;
        dropService.emitDroppedFiles(const [
          StagedImportFile(
            path: '/mock/obscured_drop.png',
            name: 'ObscuredDrop.png',
            kind: VaultItemKind.photo,
            mimeType: 'image/png',
          ),
        ], position: folderCenter);
        await tester.pumpAndSettle();

        final afterCount = (await repo.listItems(boxId: 'box-manga')).length;
        expect(afterCount, beforeCount);
        final inFolder = await repo.listItems(
          boxId: 'box-manga',
          parentFolderId: 'folder-trips',
        );
        expect(inFolder.any((i) => i.name == 'ObscuredDrop.png'), isFalse);

        // Popping the route re-registers BoxBrowserView as the active drop target.
        navKey.currentState!.pop();
        await tester.pumpAndSettle();
        expect(dropService.hasActiveBrowserDropTarget, isTrue);
      },
    );

    testWidgets('renders load error state with Retry instead of Empty Box', (
      WidgetTester tester,
    ) async {
      final repo = MockVaultRepository(seeded: true);
      addTearDown(repo.dispose);
      await repo.initialize();
      repo.onListItems = (_, _) async =>
          throw StateError('Corrupt folder index');
      final prefs = PreferencesRepository(store: InMemoryPreferencesService());
      addTearDown(prefs.dispose);
      await prefs.load();
      final batch = BatchImportUseCase(vaultRepository: repo);
      addTearDown(batch.dispose);

      await tester.pumpWidget(
        wrapApp(
          BoxBrowserView(
            vaultRepository: repo,
            preferencesRepository: prefs,
            batchImportUseCase: batch,
            moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
              vaultRepository: repo,
            ),
            boxId: 'box-manga',
            onOpenItem: (_, _) {},
            onOpenBoxSettings: () {},
            onLockBox: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Corrupt folder index'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      repo.onListItems = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Corrupt folder index'), findsNothing);
    });

    testWidgets('cancels external drag session if loadThumbnail throws', (
      WidgetTester tester,
    ) async {
      final repo = MockVaultRepository(seeded: true);
      addTearDown(repo.dispose);
      await repo.initialize();
      repo.onLoadThumbnail = (_, _) async =>
          throw StateError('Thumbnail decrypt failed');
      final prefs = PreferencesRepository(store: InMemoryPreferencesService());
      addTearDown(prefs.dispose);
      await prefs.load();
      final batch = BatchImportUseCase(vaultRepository: repo);
      addTearDown(batch.dispose);
      final dropService = DesktopDropService();
      addTearDown(dropService.dispose);
      final dragAdapter = VaultRepositoryPlatformAdapter(repo);
      addTearDown(dragAdapter.dispose);
      final exporter = VaultExternalDragExporter(source: dragAdapter);
      addTearDown(exporter.dispose);

      await tester.pumpWidget(
        wrapApp(
          BoxBrowserView(
            vaultRepository: repo,
            preferencesRepository: prefs,
            batchImportUseCase: batch,
            moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
              vaultRepository: repo,
            ),
            boxId: 'box-manga',
            onOpenItem: (_, _) {},
            onOpenBoxSettings: () {},
            onLockBox: () {},
            desktopDropService: dropService,
            externalDragExporter: exporter,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final draggable = tester.widget<BrowserDraggableTile>(
        find.byType(BrowserDraggableTile).first,
      );
      await tester.runAsync(() async {
        try {
          draggable.onExternalDragStarted?.call(
            draggable.payload,
            const Offset(50, 50),
          );
          await Future<void>.delayed(const Duration(milliseconds: 30));
        } catch (_) {}
      });
      expect(exporter.activeSessionCount, 0);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  });
}
