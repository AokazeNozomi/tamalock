import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tamalock/data/repositories/mock_vault_repository.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/data/services/apple_platform_bridge.dart';
import 'package:tamalock/data/services/preferences_service.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/domain/use_cases/batch_import_use_case.dart';
import 'package:tamalock/domain/use_cases/move_and_organize_items_use_case.dart';
import 'package:tamalock/theme/app_theme.dart';
import 'package:tamalock/ui/core/app_dependencies.dart';
import 'package:tamalock/ui/features/box_auth/views/create_box_sheet.dart';
import 'package:tamalock/ui/features/box_auth/views/unlock_box_sheet.dart';
import 'package:tamalock/ui/features/box_browser/views/box_browser_view.dart';
import 'package:tamalock/ui/features/box_browser/views/browser_drag_targets.dart';
import 'package:tamalock/ui/features/box_browser/views/browser_item_cards.dart';
import 'package:tamalock/ui/features/box_browser/views/browser_nested_folder_picker.dart';
import 'package:tamalock/ui/features/box_browser/views/browser_selection_dock.dart';
import 'package:tamalock/ui/features/workspace/views/workspace_view.dart';

final _testPng = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53,
  0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41,
  0x54, 0x08, 0xD7, 0x63, 0xF8, 0xCF, 0xC0, 0x00,
  0x00, 0x03, 0x01, 0x01, 0x00, 0x18, 0xDD, 0x8D,
  0xB0, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
  0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _PreviewMockVaultRepository extends MockVaultRepository {
  _PreviewMockVaultRepository() : super(seeded: false);

  final Map<String, List<VaultItem>> _extraItems = {};

  void seedFolderWithPreviews({
    required String boxId,
    required VaultItem folder,
    required List<VaultItem> children,
  }) {
    _extraItems[boxId] = [folder, ...children];
  }

  @override
  Future<List<VaultItem>> listItems({
    required String boxId,
    String? parentFolderId,
  }) async {
    final extra = _extraItems[boxId];
    if (extra != null) {
      return extra.where((i) => i.parentFolderId == parentFolderId).toList();
    }
    return super.listItems(boxId: boxId, parentFolderId: parentFolderId);
  }

  @override
  Future<List<VaultFolderNode>> listFolderTree(
    String boxId, {
    BrowserSortMode sortMode = BrowserSortMode.newest,
  }) async {
    final extra = _extraItems[boxId];
    if (extra == null) return super.listFolderTree(boxId, sortMode: sortMode);

    final folders = extra.where((i) => i.isFolder).toList();
    final manualRoot = sortMode == BrowserSortMode.manual
        ? manualOrderForFolder(boxId, null)
        : const <String>[];
    final sortedFolders = sortVaultItems(
      folders,
      sortMode: sortMode,
      manualOrder: manualRoot,
      foldersFirst: false,
    );

    return [
      for (final f in sortedFolders)
        VaultFolderNode(
          id: f.id,
          name: f.name,
          parentFolderId: f.parentFolderId,
          itemCount: extra
              .where((i) => !i.isFolder && i.parentFolderId == f.id)
              .length,
          previewItemIds: sortVaultItems(
            extra
                .where(
                  (i) =>
                      !i.isFolder && i.parentFolderId == f.id && i.hasThumbnail,
                )
                .toList(),
            sortMode: sortMode,
            manualOrder: sortMode == BrowserSortMode.manual
                ? manualOrderForFolder(boxId, f.id)
                : const <String>[],
            foldersFirst: false,
          ).map((i) => i.id).take(4).toList(),
        ),
    ];
  }

  @override
  Future<Uint8List?> loadThumbnail(String boxId, String itemId) async =>
      _testPng;
}

class _TrackingMockVaultRepository extends MockVaultRepository {
  _TrackingMockVaultRepository({required super.capabilities})
    : super(seeded: false);

  int pickPhotosCalls = 0;
  int captureCameraCalls = 0;
  int pickFilesCalls = 0;

  @override
  Future<List<StagedImportFile>> pickPhotosForImport({
    bool deleteOriginals = false,
  }) async {
    pickPhotosCalls++;
    return const [];
  }

  @override
  Future<List<StagedImportFile>> captureFromCameraForImport() async {
    captureCameraCalls++;
    return const [];
  }

  @override
  Future<List<StagedImportFile>> pickFilesForImport() async {
    pickFilesCalls++;
    return const [];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget wrapApp(Widget child) {
    return GlassTheme(
      data: const GlassThemeData(),
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(body: child),
      ),
    );
  }

  testWidgets(
    'Folders always render as FannedFolderCard inside MinimalistMasonryGrid with top-chrome bleed',
    (tester) async {
      tester.view.physicalSize = const Size(900, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      await prefs.load();

      // Seeded box has 1 root folder ('Trips') + media items
      await tester.pumpWidget(
        wrapApp(
          BoxBrowserView(
            vaultRepository: repo,
            preferencesRepository: prefs,
            batchImportUseCase: BatchImportUseCase(vaultRepository: repo),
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
      expect(grid.padding.resolve(TextDirection.ltr).top, greaterThanOrEqualTo(68.0));
      expect(find.byType(GlassScrollEdgeEffect), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(MinimalistMasonryGrid),
          matching: find.byType(FannedFolderCard),
        ),
        findsOneWidget,
      );

      // Add 6 more folders (7 total > 5) — still inside MinimalistMasonryGrid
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
    'Filter & Sort GlassMenu renders section headers, all 6 sort modes, all 6 filter items, updates folder cover preview, and enables Manual drag-to-reorder',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _PreviewMockVaultRepository();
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

      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      await prefs.load();

      await tester.pumpWidget(
        wrapApp(
          BoxBrowserView(
            vaultRepository: repo,
            preferencesRepository: prefs,
            batchImportUseCase: BatchImportUseCase(vaultRepository: repo),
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

      // Open Filter & Sort in-place GlassMenu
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

      // Selecting Oldest updates folder preview cover to oldestItem and closes menu
      await tester.tap(
        find.descendant(
          of: find.byType(GlassMenuItem),
          matching: find.text('Oldest'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(GlassMenuSectionHeader), findsNothing);
      expect(folderTile().folderPreviewItemIds.first, equals(oldestItem.id));

      // Selecting Manual keeps BrowserDraggableTile + DragTarget<VaultDragPayload> active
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

      // Context menu in Manual mode offers 'Move to Front' and 'Select'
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

      // Local-only storage picker pill ('On This iPad' / GlassPicker) is omitted
      expect(find.byType(GlassPicker), findsNothing);
      expect(find.text('On This iPad'), findsNothing);

      // Password field starts obscured and toggles via 'Show password'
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

      // Face ID button is an exact 38x38 circle (zero vertical squishing)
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
      expect(tester.widget<GlassMenu>(menuFinder).menuBorderRadius, equals(30));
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
    'Grouped action pill unmounts background glass while Filter & Sort menu is open, morphs from pill rect, and restores glass on dismiss',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      await prefs.load();

      await tester.pumpWidget(
        wrapApp(
          BoxBrowserView(
            vaultRepository: repo,
            preferencesRepository: prefs,
            batchImportUseCase: BatchImportUseCase(vaultRepository: repo),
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

      // Background GlassContainer is unmounted while open (zero ghost glass)
      expect(pillGlassFinder, findsNothing);

      // Menu platter anchors directly over the pill's right edge and top - 4
      final platterFinder = find.ancestor(
        of: find.byType(GlassMenuSectionHeader).first,
        matching: find.byType(LiquidGlass),
      );
      expect(platterFinder, findsOneWidget);
      final platterRect = tester.getRect(platterFinder);
      expect(platterRect.right, closeTo(pillRect.right, 1.0));
      expect(platterRect.top, closeTo(pillRect.top - 4.0, 1.0));

      // Dismiss by tapping outside the menu platter
      await tester.tapAt(const Offset(20, 400));
      await tester.pumpAndSettle();

      expect(find.byType(GlassMenuSectionHeader), findsNothing);
      expect(pillGlassFinder, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Empty Box with Photo Library and Camera shows Photo Library, Camera, and Files buttons plus Camera in import menu',
    (tester) async {
      tester.view.physicalSize = const Size(900, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _TrackingMockVaultRepository(
        capabilities: const VaultCapabilities(
          biometryKind: BiometryKind.faceID,
          isICloudAvailable: true,
          supportsPhotoLibrary: true,
          supportsCamera: true,
        ),
      );
      await repo.initialize();
      final box = await repo.createBox(
        name: 'Empty Mobile',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      await prefs.load();

      await tester.pumpWidget(
        wrapApp(
          BoxBrowserView(
            vaultRepository: repo,
            preferencesRepository: prefs,
            batchImportUseCase: BatchImportUseCase(vaultRepository: repo),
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
      expect(
        find.descendant(
          of: find.byType(GlassEmptyState),
          matching: find.text('Photo Library'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(GlassEmptyState),
          matching: find.text('Camera'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(GlassEmptyState),
          matching: find.text('Files'),
        ),
        findsOneWidget,
      );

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

      // Top-right import menu also lists Camera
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

      final repo = _TrackingMockVaultRepository(
        capabilities: const VaultCapabilities(
          biometryKind: BiometryKind.none,
          isICloudAvailable: false,
          supportsPhotoLibrary: false,
          supportsCamera: false,
        ),
      );
      await repo.initialize();
      final box = await repo.createBox(
        name: 'Empty Desktop',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      await prefs.load();

      await tester.pumpWidget(
        wrapApp(
          BoxBrowserView(
            vaultRepository: repo,
            preferencesRepository: prefs,
            batchImportUseCase: BatchImportUseCase(vaultRepository: repo),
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
      expect(find.text('Drag and drop files here'), findsOneWidget);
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

      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      final deps = AppDependencies.mock(vaultRepository: repo);

      await tester.pumpWidget(
        wrapApp(WorkspaceView(dependencies: deps)),
      );
      await tester.pumpAndSettle();

      final hideFinder = find.bySemanticsLabel('Hide Sidebar');
      expect(hideFinder, findsOneWidget);
      final openRect = tester.getRect(hideFinder);

      // Hide sidebar: toggle stays pinned at the exact same Rect mid-slide and settled
      await tester.tap(hideFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final showFinder = find.bySemanticsLabel('Show Sidebar');
      expect(showFinder, findsOneWidget);
      expect(tester.getRect(showFinder), equals(openRect));

      await tester.pumpAndSettle();
      expect(tester.getRect(showFinder), equals(openRect));

      // Reopen sidebar: toggle remains pinned at the exact same Rect
      await tester.tap(showFinder);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Hide Sidebar'), findsOneWidget);
      expect(tester.getRect(find.bySemanticsLabel('Hide Sidebar')), equals(openRect));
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
      await repo.initialize();
      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      await prefs.load();

      await tester.pumpWidget(
        wrapApp(
          BoxBrowserView(
            vaultRepository: repo,
            preferencesRepository: prefs,
            batchImportUseCase: BatchImportUseCase(vaultRepository: repo),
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

      // Compute expected expanded width for the BrowserTopBar pane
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
    'Press-and-hold on Filter & Sort inside grouped pill opens menu and drag-to-select activates Oldest',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _PreviewMockVaultRepository();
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

      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      await prefs.load();

      await tester.pumpWidget(
        wrapApp(
          BoxBrowserView(
            vaultRepository: repo,
            preferencesRepository: prefs,
            batchImportUseCase: BatchImportUseCase(vaultRepository: repo),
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

      final dockGlassFinder = find.byKey(const ValueKey('selection-dock-glass'));
      expect(dockGlassFinder, findsOneWidget);
      final dockRect = tester.getRect(dockGlassFinder);

      // Open Move popover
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
      expect(tester.getRect(movePlatter).center.dx, closeTo(dockRect.center.dx, 1.0));

      // Dismiss Move popover
      await tester.tapAt(const Offset(20, 40));
      await tester.pumpAndSettle();
      expect(find.byType(BrowserNestedFolderPicker), findsNothing);
      expect(dockGlassFinder, findsOneWidget);

      // Open Collections popover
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
      expect(tester.getRect(colPlatter).center.dx, closeTo(dockRect.center.dx, 1.0));

      // Dismiss Collections popover
      await tester.tapAt(const Offset(20, 40));
      await tester.pumpAndSettle();
      expect(
        find.byType(BrowserCollectionsMultiSelectPopover),
        findsNothing,
      );
      expect(dockGlassFinder, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
