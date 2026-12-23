import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_kit/liquid_glass_kit.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tamalock/data/repositories/mock_vault_repository.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/data/services/preferences_service.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/domain/use_cases/batch_import_use_case.dart';
import 'package:tamalock/domain/use_cases/move_and_organize_items_use_case.dart';
import 'package:tamalock/theme/app_theme.dart';
import 'package:tamalock/ui/features/box_browser/views/box_browser_view.dart';
import 'package:tamalock/ui/features/box_browser/views/browser_item_cards.dart';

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
      expect(grid.padding.resolve(TextDirection.ltr).top, equals(6.0));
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
    'Filter & Sort GlassPopover displays all 6 sort modes, filter pills, updates folder cover preview, and enables Manual drag-to-reorder',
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

      // Open Filter & Sort GlassPopover
      await tester.tap(find.bySemanticsLabel('Filter & Sort'));
      await tester.pumpAndSettle();

      expect(find.text('Sort'), findsOneWidget);
      expect(find.text('Filter'), findsOneWidget);
      for (final mode in BrowserSortMode.values) {
        expect(find.text(mode.label), findsOneWidget);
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
            of: find.byType(Wrap),
            matching: find.text(label),
          ),
          findsOneWidget,
        );
      }

      // Selecting Oldest updates folder preview cover to oldestItem and closes popover
      await tester.tap(find.text('Oldest'));
      await tester.pumpAndSettle();
      expect(find.text('Sort'), findsNothing);
      expect(folderTile().folderPreviewItemIds.first, equals(oldestItem.id));

      // Selecting Manual enables LongPressDraggable + DragTarget
      expect(find.byType(LongPressDraggable<String>), findsNothing);
      await tester.tap(find.bySemanticsLabel('Filter & Sort'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manual'));
      await tester.pumpAndSettle();

      expect(find.byType(LongPressDraggable<String>), findsOneWidget);
      expect(find.byType(DragTarget<String>), findsOneWidget);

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
}
