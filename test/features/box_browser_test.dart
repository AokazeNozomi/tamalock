import 'dart:async';
import 'dart:io';

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/features/box_browser/box_browser_controller.dart';
import 'package:tamalock/features/box_browser/box_browser_model.dart';
import 'package:tamalock/features/box_browser/box_browser_view.dart';
import 'package:tamalock/features/box_browser/browser_drag_targets.dart';
import 'package:tamalock/features/box_browser/browser_item_cards.dart';
import 'package:tamalock/features/box_browser/browser_selection_dock.dart';
import 'package:tamalock/features/box_browser/browser_top_bar.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/vault_items_service.dart';
import 'package:tamalock/features/vault/vault_media_data_service.dart';
import 'package:tamalock/features/vault/vault_organization_pickers.dart';
import 'package:tamalock/features/vault/vault_providers.dart';
import 'package:tamalock/features/work/work_controller.dart';
import 'package:tamalock/features/workspace/workspace_view.dart';
import 'package:tamalock/i18n/strings.g.dart';
import 'package:tamalock/shared/theme.dart';

import '../fakes/test_media_fixtures.dart';
import '../fakes/test_vault_harness.dart';

class _FaultyVaultItemsService extends VaultItemsService {
  _FaultyVaultItemsService({
    required super.catalog,
    required super.bridge,
    this.shouldFailListItems,
    this.shouldFailDeleteItems,
  });

  bool Function()? shouldFailListItems;
  bool Function()? shouldFailDeleteItems;

  @override
  Future<List<VaultItem>> listItems({
    required String boxId,
    String? parentFolderId,
  }) async {
    if (shouldFailListItems?.call() == true) {
      throw StateError('Corrupt folder index');
    }
    return super.listItems(boxId: boxId, parentFolderId: parentFolderId);
  }

  @override
  Future<void> deleteItems({
    required String boxId,
    required List<String> itemIds,
  }) async {
    if (shouldFailDeleteItems?.call() == true) {
      throw StateError('Delete failed');
    }
    return super.deleteItems(boxId: boxId, itemIds: itemIds);
  }
}

class _FaultyVaultMediaDataService extends VaultMediaDataService {
  _FaultyVaultMediaDataService({
    required super.catalog,
    required super.bridge,
    this.onLoadThumbnail,
  });

  Future<Uint8List?> Function(String boxId, String itemId)? onLoadThumbnail;

  @override
  Future<Uint8List?> loadThumbnail(String boxId, String itemId) {
    final hook = onLoadThumbnail;
    if (hook != null) return hook(boxId, itemId);
    return super.loadThumbnail(boxId, itemId);
  }
}

Future<void> _waitUntilAsync(
  WidgetTester tester,
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 16));
    if (predicate()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  throw TimeoutException('Timed out waiting for condition after $timeout.');
}

Future<void> _pumpBrowserLoaded(
  WidgetTester tester,
  TestVaultEnv env,
  String boxId,
) async {
  await _waitUntilAsync(
    tester,
    () => !env.container.read(boxBrowserControllerProvider(boxId)).isLoading,
  );
  await tester.pumpAndSettle();
}

Future<void> _waitForControllerLoaded(
  ProviderContainer container,
  String boxId,
) async {
  final provider = boxBrowserControllerProvider(boxId);
  if (!container.read(provider).isLoading) return;
  final c = Completer<void>();
  final sub = container.listen<BoxBrowserState>(provider, (_, next) {
    if (!next.isLoading && !c.isCompleted) c.complete();
  });
  try {
    await c.future.timeout(const Duration(seconds: 5));
  } finally {
    sub.close();
  }
}

Future<void> _waitForImportDone(
  WidgetTester tester,
  TestVaultEnv env, {
  bool Function()? doneCondition,
}) async {
  if (doneCondition != null) {
    await _waitUntilAsync(
      tester,
      () => doneCondition() && !env.container.read(hasActiveWorkProvider),
    );
  } else {
    // Wait for FakeAsync microtasks to kick off workControllerProvider,
    // then wait for real disk/crypto I/O to complete.
    await _waitUntilAsync(
      tester,
      () => env.container.read(hasActiveWorkProvider),
      timeout: const Duration(seconds: 1),
    );
    await _waitUntilAsync(
      tester,
      () => !env.container.read(hasActiveWorkProvider),
    );
  }
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 20)),
  );
  await tester.pumpAndSettle();
}

Future<({String boxId, VaultItem folder, VaultItem oldest, VaultItem newest})>
_seedFolderWithOrderedComics(
  WidgetTester tester,
  TestVaultEnv env, {
  required String boxName,
}) async {
  final result = await tester.runAsync(() async {
    await env.initialize();
    final box = await env.catalog.createBox(
      name: boxName,
      unlockPolicy: UnlockPolicy.passwordOnly,
      password: 'pw',
    );
    final folder = await env.items.createFolder(boxId: box.id, name: 'Album');
    final oldest = await env.importBytes(
      boxId: box.id,
      parentFolderId: folder.id,
      name: 'Oldest.cbz',
      bytes: buildMinimalTestZip({'01.png': kTestPng1x1}),
      kind: VaultItemKind.comic,
      mimeType: 'application/vnd.comicbook+zip',
    );
    await Future<void>.delayed(const Duration(milliseconds: 25));
    final newest = await env.importBytes(
      boxId: box.id,
      parentFolderId: folder.id,
      name: 'Newest.cbz',
      bytes: buildMinimalTestZip({'01.png': kTestPng1x1}),
      kind: VaultItemKind.comic,
      mimeType: 'application/vnd.comicbook+zip',
    );
    return (boxId: box.id, folder: folder, oldest: oldest, newest: newest);
  });
  return result!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget wrapPureApp(Widget child) =>
      wrapRiverpodGlass(Scaffold(body: child), overrides: const []);

  Widget wrapEnv(TestVaultEnv env, Widget child) => UncontrolledProviderScope(
    container: env.container,
    child: TranslationProvider(
      child: GlassTheme(
        data: const GlassThemeData(),
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(body: child),
        ),
      ),
    ),
  );

  Widget wrapEnvNoScaffold(TestVaultEnv env, Widget child) =>
      UncontrolledProviderScope(
        container: env.container,
        child: TranslationProvider(
          child: GlassTheme(
            data: const GlassThemeData(),
            child: MaterialApp(theme: AppTheme.darkTheme(), home: child),
          ),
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

  group('BoxBrowserController', () {
    test(
      'navigates nested folders, multi-selects, and assigns collections',
      () async {
        final env = createTestVaultEnv();
        final seeded = await seedTestVault(env);
        final boxId = seeded.primaryBox.id;

        final provider = boxBrowserControllerProvider(boxId);
        final sub = env.container.listen(provider, (_, _) {});
        addTearDown(sub.close);
        final visibleSub = env.container.listen(
          boxBrowserVisibleItemsProvider(boxId),
          (_, _) {},
        );
        addTearDown(visibleSub.close);

        final ctrl = env.container.read(provider.notifier);
        // Wait for the initial build() microtask load so it does not supersede
        // our subsequent explicit load() via _loadGeneration.
        await _waitForControllerLoaded(env.container, boxId);

        var visible = env.container.read(boxBrowserVisibleItemsProvider(boxId));
        expect(visible, isNotEmpty);
        final folder = visible.firstWhere((i) => i.isFolder);
        ctrl.openFolder(folder);
        await ctrl.load();
        expect(env.container.read(provider).currentFolder?.id, folder.id);
        ctrl.popFolder();
        await ctrl.load();
        expect(env.container.read(provider).currentFolder, isNull);

        visible = env.container.read(boxBrowserVisibleItemsProvider(boxId));
        final media = visible.firstWhere((i) => !i.isFolder);
        ctrl.toggleSelection(media.id);
        expect(env.container.read(provider).isSelectionMode, isTrue);
        await ctrl.createCollection('Archive');
        final col = env.container
            .read(provider)
            .collections
            .firstWhere((c) => c.name == 'Archive');
        await ctrl.toggleCollectionForSelected(col.id);
        expect(
          env.items.collectionIdsForItem(boxId, media.id),
          contains(col.id),
        );
        ctrl.clearSelection();
        expect(env.container.read(provider).isSelectionMode, isFalse);
      },
    );

    test(
      'caches visibleItems and refreshes when metadataRevision changes',
      () async {
        final env = createTestVaultEnv();
        final seeded = await seedTestVault(env);
        final boxId = seeded.primaryBox.id;

        final provider = boxBrowserControllerProvider(boxId);
        final visibleProvider = boxBrowserVisibleItemsProvider(boxId);
        final sub = env.container.listen(provider, (_, _) {});
        addTearDown(sub.close);
        final visibleSub = env.container.listen(visibleProvider, (_, _) {});
        addTearDown(visibleSub.close);

        final ctrl = env.container.read(provider.notifier);
        await ctrl.load();
        final first = env.container.read(visibleProvider);
        final second = env.container.read(visibleProvider);
        expect(identical(first, second), isTrue);

        await env.items.createFolder(boxId: boxId, name: 'Synced Folder');
        await _waitForControllerLoaded(env.container, boxId);
        await ctrl.load();
        expect(
          env.container
              .read(visibleProvider)
              .any((i) => i.name == 'Synced Folder'),
          isTrue,
        );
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

        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final boxId = seeded.primaryBox.id;

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: boxId,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, boxId);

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

        await tester.runAsync(() async {
          for (var i = 0; i < 6; i++) {
            await env.items.createFolder(boxId: boxId, name: 'Folder $i');
          }
        });
        await _pumpBrowserLoaded(tester, env, boxId);
        await _waitUntilAsync(
          tester,
          () =>
              env.container
                  .read(boxBrowserVisibleItemsProvider(boxId))
                  .where((i) => i.isFolder)
                  .length ==
              7,
        );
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

        final env = createTestVaultEnv();
        final seeded = await _seedFolderWithOrderedComics(
          tester,
          env,
          boxName: 'Covers',
        );

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: seeded.boxId,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, seeded.boxId);

        BrowserMasonryTile folderTile() => tester.widget<BrowserMasonryTile>(
          find.byType(BrowserMasonryTile).first,
        );
        expect(
          folderTile().folderPreviewItemIds.first,
          equals(seeded.newest.id),
        );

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
        expect(
          folderTile().folderPreviewItemIds.first,
          equals(seeded.oldest.id),
        );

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

        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final boxId = seeded.primaryBox.id;

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: boxId,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, boxId);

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

        final env = createTestVaultEnv(
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: true,
            supportsPhotoLibrary: true,
            supportsCamera: true,
          ),
        );
        final box = (await tester.runAsync(() async {
          await env.initialize();
          return env.catalog.createBox(
            name: 'Empty Mobile',
            unlockPolicy: UnlockPolicy.passwordOnly,
            password: 'pw',
          );
        }))!;

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: box.id,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, box.id);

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
        expect(env.bridge.pickPhotosCalls, equals(1));

        await tester.tap(
          find.descendant(
            of: find.byType(GlassEmptyState),
            matching: find.text('Camera'),
          ),
        );
        await tester.pumpAndSettle();
        expect(env.bridge.captureCameraCalls, equals(1));

        await tester.tap(
          find.descendant(
            of: find.byType(GlassEmptyState),
            matching: find.text('Files'),
          ),
        );
        await tester.pumpAndSettle();
        expect(env.bridge.pickFilesCalls, equals(1));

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

        final env = createTestVaultEnv(
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.none,
            isICloudAvailable: false,
            supportsPhotoLibrary: false,
            supportsCamera: false,
          ),
        );
        final box = (await tester.runAsync(() async {
          await env.initialize();
          return env.catalog.createBox(
            name: 'Empty Desktop',
            unlockPolicy: UnlockPolicy.passwordOnly,
            password: 'pw',
          );
        }))!;

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: box.id,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, box.id);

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

        final env = createTestVaultEnv();
        await tester.runAsync(() => seedTestVault(env));

        await tester.pumpWidget(wrapEnvNoScaffold(env, const WorkspaceView()));
        await _pumpBrowserLoaded(
          tester,
          env,
          env.container.read(vaultBoxesProvider).first.id,
        );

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

        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() async {
          final s = await seedTestVault(env);
          await env.importBytes(
            boxId: s.primaryBox.id,
            name: 'Shibuya_01.cbz',
            bytes: buildMinimalTestZip({'01.png': kTestPng1x1}),
            kind: VaultItemKind.comic,
            mimeType: 'application/vnd.comicbook+zip',
          );
          return s;
        }))!;
        final boxId = seeded.primaryBox.id;

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: boxId,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, boxId);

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

        final env = createTestVaultEnv();
        final seeded = await _seedFolderWithOrderedComics(
          tester,
          env,
          boxName: 'Hold Covers',
        );

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: seeded.boxId,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, seeded.boxId);

        BrowserMasonryTile folderTile() => tester.widget<BrowserMasonryTile>(
          find.byType(BrowserMasonryTile).first,
        );
        expect(
          folderTile().folderPreviewItemIds.first,
          equals(seeded.newest.id),
        );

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
        expect(
          folderTile().folderPreviewItemIds.first,
          equals(seeded.oldest.id),
        );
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
          wrapPureApp(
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
              wrapPureApp(
                Center(
                  child: SizedBox(
                    width: width,
                    height: 60,
                    child: BrowserTopBar(
                      state: state.copyWith(searchExpanded: searchExpanded),
                      boxId: 'box-1',
                      showSidebarButton: true,
                      actions: BrowserTopBarActions(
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

        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final boxId = seeded.primaryBox.id;

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: boxId,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, boxId);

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
            wrapPureApp(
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
            wrapPureApp(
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
            wrapPureApp(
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
      const channel = MethodChannel('com.aokazenozomi.tamalock/desktop_drop');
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

        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final boxId = seeded.primaryBox.id;

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: boxId,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, boxId);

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
        if (!targetFolder) {
          await _waitUntilAsync(
            tester,
            () => startedCalls.isNotEmpty,
            timeout: const Duration(seconds: 2),
          );
        } else {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
        }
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
        final env = createTestVaultEnv();
        final seeded = await seedTestVault(env);
        final boxId = seeded.primaryBox.id;

        final provider = boxBrowserControllerProvider(boxId);
        final sub = env.container.listen(provider, (_, _) {});
        addTearDown(sub.close);
        final visibleSub = env.container.listen(
          boxBrowserVisibleItemsProvider(boxId),
          (_, _) {},
        );
        addTearDown(visibleSub.close);

        final ctrl = env.container.read(provider.notifier);
        // Wait for the initial build() microtask load before navigating.
        await _waitForControllerLoaded(env.container, boxId);

        expect(env.container.read(provider).folderTransitionDirection, 0);
        final folder = env.container
            .read(boxBrowserVisibleItemsProvider(boxId))
            .firstWhere((i) => i.isFolder);
        ctrl.openFolder(folder);
        expect(env.container.read(provider).folderTransitionDirection, 1);
        await ctrl.load();

        ctrl.popFolder();
        expect(env.container.read(provider).folderTransitionDirection, -1);
        await ctrl.load();

        ctrl.openFolder(folder);
        expect(env.container.read(provider).folderTransitionDirection, 1);
        await ctrl.load();

        ctrl.popToFolderDepth(0);
        expect(env.container.read(provider).folderTransitionDirection, -1);
        await ctrl.load();
      },
    );

    testWidgets(
      'BoxBrowserView slides folders cleanly with AnimatedSwitcher and handles rapid open/pop',
      (tester) async {
        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final boxId = seeded.primaryBox.id;

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: boxId,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, boxId);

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

        final env = createTestVaultEnv(
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: true,
            supportsPhotoLibrary: true,
            supportsCamera: false,
          ),
        );
        final photoBytes = <int>[10, 20, 30, 40, 50];
        final otherBytes = <int>[60, 70, 80, 90, 100];
        final dupOnlyFile = env.writeTempFile('dup_only.jpg', photoBytes);
        final dupMixedFile = env.writeTempFile('dup_mixed.jpg', photoBytes);
        final newMixedFile = env.writeTempFile('new_mixed.jpg', otherBytes);

        final box = (await tester.runAsync(() async {
          await env.initialize();
          final b = await env.catalog.createBox(
            name: 'Dup UI',
            unlockPolicy: UnlockPolicy.passwordOnly,
            password: 'pw',
          );
          await env.importBytes(
            boxId: b.id,
            name: 'initial.jpg',
            bytes: photoBytes,
            kind: VaultItemKind.photo,
            mimeType: 'image/jpeg',
          );
          return b;
        }))!;

        var pickRound = 0;
        env.bridge.onPickPhotos = (_) async {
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

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: box.id,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, box.id);

        await tester.tap(find.bySemanticsLabel('Import or New Folder'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(GlassMenuItem),
            matching: find.text('Photo Library'),
          ),
        );
        await _waitForImportDone(
          tester,
          env,
          doneCondition: () =>
              find.text('Already in this box.').evaluate().isNotEmpty,
        );
        expect(find.text('Already in this box.'), findsOneWidget);

        await tester.tap(find.bySemanticsLabel('Import or New Folder'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(GlassMenuItem),
            matching: find.text('Photo Library'),
          ),
        );
        await _waitForImportDone(
          tester,
          env,
          doneCondition: () => find
              .text('Imported 1 · 1 duplicate skipped.')
              .evaluate()
              .isNotEmpty,
        );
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

        final env = createTestVaultEnv(
          capabilities: const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: true,
            supportsPhotoLibrary: true,
            supportsCamera: false,
          ),
        );
        final photoBytes = <int>[11, 22, 33, 44, 55];
        final stageDirA = Directory.systemTemp.createTempSync(
          'tamalock_stage_dup_',
        );
        addTearDown(() {
          if (stageDirA.existsSync()) stageDirA.deleteSync(recursive: true);
        });
        final dupFile1 = File('${stageDirA.path}/dup1.jpg')
          ..writeAsBytesSync(photoBytes);
        final dupFile2 = env.writeTempFile('dup2.jpg', photoBytes);

        final seeded = (await tester.runAsync(() async {
          final s = await seedTestVault(env);
          await env.importBytes(
            boxId: s.primaryBox.id,
            name: 'seed.jpg',
            bytes: photoBytes,
            kind: VaultItemKind.photo,
            mimeType: 'image/jpeg',
          );
          return s;
        }))!;
        final primaryId = seeded.primaryBox.id;
        final otherId = seeded.secondaryBox.id;

        // Case (a): switch to another unlocked box before import completes.
        final pickCompleterA = Completer<List<StagedImportFile>>();
        env.bridge.onPickPhotos = (_) => pickCompleterA.future;

        Widget buildForBox(String boxId) => wrapEnv(
          env,
          BoxBrowserView(
            boxId: boxId,
            onOpenItem: (_, _) {},
            onOpenBoxSettings: () {},
            onLockBox: () {},
          ),
        );

        await tester.pumpWidget(buildForBox(primaryId));
        await _pumpBrowserLoaded(tester, env, primaryId);
        // Keep primary controller alive across the widget switch so the import
        // finishes on primaryId and genuinely exercises isActiveBox() == false.
        final keepPrimarySub = env.container.listen(
          boxBrowserControllerProvider(primaryId),
          (_, _) {},
        );
        addTearDown(keepPrimarySub.close);
        final primaryItemsBefore = (await tester.runAsync(
          () => env.items.listItems(boxId: primaryId),
        ))!;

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
        await tester.pumpWidget(buildForBox(otherId));
        await _pumpBrowserLoaded(tester, env, otherId);

        pickCompleterA.complete([
          StagedImportFile(
            path: dupFile1.path,
            name: 'dup1.jpg',
            kind: VaultItemKind.photo,
            mimeType: 'image/jpeg',
            deleteStagingFileAfterImport: true,
          ),
        ]);
        await _waitUntilAsync(
          tester,
          () =>
              !dupFile1.existsSync() &&
              !env.container.read(hasActiveWorkProvider),
        );
        await tester.pumpAndSettle();
        final primaryItemsAfter = (await tester.runAsync(
          () => env.items.listItems(boxId: primaryId),
        ))!;
        expect(primaryItemsAfter.length, primaryItemsBefore.length);
        expect(find.text('Already in this box.'), findsNothing);
        keepPrimarySub.close();

        // Case (b): lock primary box before import completes.
        final pickCompleterB = Completer<List<StagedImportFile>>();
        env.bridge.onPickPhotos = (_) => pickCompleterB.future;

        await tester.pumpWidget(buildForBox(primaryId));
        await _pumpBrowserLoaded(tester, env, primaryId);

        await tester.tap(find.bySemanticsLabel('Import or New Folder'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(GlassMenuItem),
            matching: find.text('Photo Library'),
          ),
        );
        await tester.pump();

        await tester.runAsync(() => env.catalog.lockBox(primaryId));
        await tester.pump();

        pickCompleterB.complete([
          StagedImportFile(
            path: dupFile2.path,
            name: 'dup2.jpg',
            kind: VaultItemKind.photo,
            mimeType: 'image/jpeg',
          ),
        ]);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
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

          final env = createTestVaultEnv();
          final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
          final boxId = seeded.primaryBox.id;

          await tester.pumpWidget(
            wrapEnv(
              env,
              BoxBrowserView(
                boxId: boxId,
                onOpenItem: (_, _) {},
                onOpenBoxSettings: () {},
                onLockBox: () {},
              ),
            ),
          );
          await _pumpBrowserLoaded(tester, env, boxId);

          final tiles = tester
              .widgetList<BrowserDraggableTile>(
                find.byType(BrowserDraggableTile),
              )
              .toList();
          final photoTile = tiles.firstWhere(
            (t) => t.item.id == seeded.photo.id,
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
          await _waitUntilAsync(tester, () {
            final inFolder = env.store
                .requireUnlocked(boxId)
                .index
                .childItems(folderTile.item.id);
            return inFolder.any((i) => i.id == seeded.photo.id);
          });
          await tester.pumpAndSettle();

          final lists = (await tester.runAsync(() async {
            final rootItems = await env.items.listItems(boxId: boxId);
            final folderItems = await env.items.listItems(
              boxId: boxId,
              parentFolderId: folderTile.item.id,
            );
            return (rootItems: rootItems, folderItems: folderItems);
          }))!;
          expect(lists.rootItems.any((i) => i.id == seeded.photo.id), isFalse);
          expect(lists.folderItems.any((i) => i.id == seeded.photo.id), isTrue);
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

        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final boxId = seeded.primaryBox.id;

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: boxId,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, boxId);

        final tiles = tester
            .widgetList<BrowserDraggableTile>(find.byType(BrowserDraggableTile))
            .toList();
        final photoTile = tiles.firstWhere((t) => t.item.id == seeded.photo.id);
        final folderTile = tiles.firstWhere((t) => t.item.isFolder);

        final photoCenter = tester.getCenter(find.byWidget(photoTile));
        final folderCenter = tester.getCenter(find.byWidget(folderTile));

        final gesture = await tester.startGesture(photoCenter);
        await tester.pump(const Duration(milliseconds: 20));
        await gesture.moveTo(folderCenter);
        await tester.pump(const Duration(milliseconds: 40));
        await gesture.up();
        await _waitUntilAsync(tester, () {
          final inFolder = env.store
              .requireUnlocked(boxId)
              .index
              .childItems(folderTile.item.id);
          return inFolder.any((i) => i.id == seeded.photo.id);
        });
        await tester.pumpAndSettle();

        final lists = (await tester.runAsync(() async {
          final rootItems = await env.items.listItems(boxId: boxId);
          final folderItems = await env.items.listItems(
            boxId: boxId,
            parentFolderId: folderTile.item.id,
          );
          return (rootItems: rootItems, folderItems: folderItems);
        }))!;
        expect(lists.rootItems.any((i) => i.id == seeded.photo.id), isFalse);
        expect(lists.folderItems.any((i) => i.id == seeded.photo.id), isTrue);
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

        final env = createTestVaultEnv();
        final clipBytes = <int>[1, 2, 3, 4, 5, 6, 7];
        final clipFile1 = env.writeTempFile('clip1.png', clipBytes);
        final clipFile2 = env.writeTempFile('clip2.png', clipBytes);
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final boxId = seeded.primaryBox.id;

        var round = 0;
        env.bridge.onReadClipboard = () async {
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

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: boxId,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, boxId);

        Future<void> tapPasteMenuItem() async {
          await tester.tap(find.bySemanticsLabel('Import or New Folder'));
          await tester.pumpAndSettle();
          await tester.tap(
            find.descendant(
              of: find.byType(GlassMenuItem),
              matching: find.text('Paste'),
            ),
          );
          await tester.pump();
        }

        // First paste imports the image.
        await tapPasteMenuItem();
        await _waitForImportDone(
          tester,
          env,
          doneCondition: () =>
              env.bridge.readClipboardCalls >= 1 &&
              env.store
                  .requireUnlocked(boxId)
                  .index
                  .allItems
                  .any((i) => i.name == 'Pasted_1.png'),
        );
        expect(env.bridge.readClipboardCalls, 1);
        final items = (await tester.runAsync(
          () => env.items.listItems(boxId: boxId),
        ))!;
        expect(items.any((i) => i.name == 'Pasted_1.png'), isTrue);

        // Second paste of identical bytes reports duplicate.
        await tapPasteMenuItem();
        await _waitForImportDone(
          tester,
          env,
          doneCondition: () =>
              env.bridge.readClipboardCalls >= 2 &&
              find.text('Already in this box.').evaluate().isNotEmpty,
        );
        expect(env.bridge.readClipboardCalls, 2);
        expect(find.text('Already in this box.'), findsOneWidget);

        // Third paste with empty clipboard shows notice.
        await tapPasteMenuItem();
        await tester.pumpAndSettle();
        expect(env.bridge.readClipboardCalls, 3);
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

        final env = createTestVaultEnv();
        final cmdVFile = env.writeTempFile(
          'cmd_v.png',
          buildFakePngWithDimensions(3, 4),
        );
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final boxId = seeded.primaryBox.id;
        env.bridge.onReadClipboard = () async => [
          StagedImportFile(
            path: cmdVFile.path,
            name: 'CmdV.png',
            kind: VaultItemKind.photo,
            mimeType: 'image/png',
          ),
        ];

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: boxId,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, boxId);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await _waitForImportDone(
          tester,
          env,
          doneCondition: () =>
              env.bridge.readClipboardCalls >= 1 &&
              env.store
                  .requireUnlocked(boxId)
                  .index
                  .allItems
                  .any((i) => i.name == 'CmdV.png'),
        );

        expect(env.bridge.readClipboardCalls, 1);
        final items = (await tester.runAsync(
          () => env.items.listItems(boxId: boxId),
        ))!;
        expect(items.any((i) => i.name == 'CmdV.png'), isTrue);

        // Expand search and verify Cmd+V does not trigger vault paste.
        await tester.tap(find.bySemanticsLabel('Search'));
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pumpAndSettle();

        expect(env.bridge.readClipboardCalls, 1);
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

        final env = createTestVaultEnv();
        final ctrlVFile = env.writeTempFile(
          'ctrl_v.png',
          buildFakePngWithDimensions(5, 6),
        );
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final boxId = seeded.primaryBox.id;
        env.bridge.onReadClipboard = () async => [
          StagedImportFile(
            path: ctrlVFile.path,
            name: 'CtrlV.png',
            kind: VaultItemKind.photo,
            mimeType: 'image/png',
          ),
        ];

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: boxId,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, boxId);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await _waitForImportDone(
          tester,
          env,
          doneCondition: () =>
              env.bridge.readClipboardCalls >= 1 &&
              env.store
                  .requireUnlocked(boxId)
                  .index
                  .allItems
                  .any((i) => i.name == 'CtrlV.png'),
        );

        expect(env.bridge.readClipboardCalls, 1);
        final items = (await tester.runAsync(
          () => env.items.listItems(boxId: boxId),
        ))!;
        expect(items.any((i) => i.name == 'CtrlV.png'), isTrue);

        // Expand search and verify Ctrl+V does not trigger vault paste.
        await tester.tap(find.bySemanticsLabel('Search'));
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        expect(env.bridge.readClipboardCalls, 1);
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

        final env = createTestVaultEnv();
        final droppedFile = env.writeTempFile(
          'obscured_drop.png',
          buildFakePngWithDimensions(7, 8),
        );
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final boxId = seeded.primaryBox.id;
        final folderId = seeded.folder.id;

        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: env.container,
            child: TranslationProvider(
              child: GlassTheme(
                data: const GlassThemeData(),
                child: MaterialApp(
                  navigatorKey: navKey,
                  theme: AppTheme.darkTheme(),
                  home: Scaffold(
                    body: BoxBrowserView(
                      boxId: boxId,
                      onOpenItem: (_, _) {},
                      onOpenBoxSettings: () {},
                      onLockBox: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, boxId);
        expect(env.dropService.hasActiveBrowserDropTarget, isTrue);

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
        expect(env.dropService.hasActiveBrowserDropTarget, isFalse);

        final beforeCount = (await tester.runAsync(
          () => env.items.listItems(boxId: boxId),
        ))!.length;
        env.dropService.emitDroppedFiles([
          StagedImportFile(
            path: droppedFile.path,
            name: 'ObscuredDrop.png',
            kind: VaultItemKind.photo,
            mimeType: 'image/png',
          ),
        ], position: folderCenter);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        final counts = (await tester.runAsync(() async {
          final rootItems = await env.items.listItems(boxId: boxId);
          final inFolder = await env.items.listItems(
            boxId: boxId,
            parentFolderId: folderId,
          );
          return (afterCount: rootItems.length, inFolder: inFolder);
        }))!;
        expect(counts.afterCount, beforeCount);
        expect(
          counts.inFolder.any((i) => i.name == 'ObscuredDrop.png'),
          isFalse,
        );

        // Popping the route re-registers BoxBrowserView as the active drop target.
        navKey.currentState!.pop();
        await tester.pumpAndSettle();
        expect(env.dropService.hasActiveBrowserDropTarget, isTrue);
      },
    );

    testWidgets('renders load error state with Retry instead of Empty Box', (
      WidgetTester tester,
    ) async {
      var failListItems = true;
      final env = createTestVaultEnv(
        extraOverrides: [
          vaultItemsServiceProvider.overrideWith(
            (ref) => _FaultyVaultItemsService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              shouldFailListItems: () => failListItems,
            ),
          ),
        ],
      );
      final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
      final boxId = seeded.primaryBox.id;

      await tester.pumpWidget(
        wrapEnv(
          env,
          BoxBrowserView(
            boxId: boxId,
            onOpenItem: (_, _) {},
            onOpenBoxSettings: () {},
            onLockBox: () {},
          ),
        ),
      );
      await _pumpBrowserLoaded(tester, env, boxId);

      expect(find.textContaining('Corrupt folder index'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      failListItems = false;
      await tester.tap(find.text('Retry'));
      await _pumpBrowserLoaded(tester, env, boxId);
      expect(find.textContaining('Corrupt folder index'), findsNothing);
    });

    testWidgets('cancels external drag session if loadThumbnail throws', (
      WidgetTester tester,
    ) async {
      var loadThumbnailCalls = 0;
      final env = createTestVaultEnv(
        extraOverrides: [
          vaultMediaDataServiceProvider.overrideWith(
            (ref) => _FaultyVaultMediaDataService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              onLoadThumbnail: (boxId, itemId) async {
                loadThumbnailCalls++;
                throw StateError('Thumbnail decrypt failed');
              },
            ),
          ),
        ],
      );
      final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
      final boxId = seeded.primaryBox.id;
      final exporter = env.container.read(externalDragExporterProvider);

      await tester.pumpWidget(
        wrapEnv(
          env,
          BoxBrowserView(
            boxId: boxId,
            onOpenItem: (_, _) {},
            onOpenBoxSettings: () {},
            onLockBox: () {},
          ),
        ),
      );
      await _pumpBrowserLoaded(tester, env, boxId);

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
      expect(loadThumbnailCalls, greaterThan(0));
      expect(exporter.activeSessionCount, 0);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets(
      'cleans up deleteStagingFileAfterImport temp files when box locks or unmounts during pickers',
      (tester) async {
        final env = createTestVaultEnv();
        final seeded = (await tester.runAsync(() => seedTestVault(env)))!;
        final boxId = seeded.primaryBox.id;

        Future<File> makeStaged(String name) async {
          final dir = await Directory.systemTemp.createTemp('tamalock_stage_');
          final file = File('${dir.path}/$name');
          await file.writeAsBytes(kTestPng1x1, flush: true);
          return file;
        }

        final photoFile = (await tester.runAsync(() => makeStaged('p.png')))!;
        final pickedFile = (await tester.runAsync(() => makeStaged('f.png')))!;
        final clipFile = (await tester.runAsync(() => makeStaged('c.png')))!;
        final camFile = (await tester.runAsync(() => makeStaged('cam.png')))!;
        addTearDown(() async {
          for (final f in [photoFile, pickedFile, clipFile, camFile]) {
            if (f.parent.existsSync()) f.parent.deleteSync(recursive: true);
          }
        });

        final photoC = Completer<List<StagedImportFile>>();
        final fileC = Completer<List<StagedImportFile>>();
        final clipC = Completer<List<StagedImportFile>>();
        final camC = Completer<List<StagedImportFile>>();
        env.bridge.onPickPhotos = (_) => photoC.future;
        env.bridge.onPickFiles = (_) => fileC.future;
        env.bridge.onReadClipboard = () => clipC.future;
        env.bridge.onCaptureFromCamera = () => camC.future;

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: boxId,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, boxId);

        final ctrl = env.container.read(
          boxBrowserControllerProvider(boxId).notifier,
        );
        final results = await tester.runAsync(() async {
          final f1 = ctrl.importPhotos();
          final f2 = ctrl.importFiles();
          final f3 = ctrl.pasteFromClipboard();
          final f4 = ctrl.importFromCamera();
          return (f1, f2, f3, f4);
        });

        // Unmount BoxBrowserView so auto-dispose BoxBrowserController disposes.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        StagedImportFile wrapStaged(File f, String n) => StagedImportFile(
          path: f.path,
          name: n,
          kind: VaultItemKind.photo,
          mimeType: 'image/png',
          deleteStagingFileAfterImport: true,
        );

        await tester.runAsync(() async {
          photoC.complete([wrapStaged(photoFile, 'p.png')]);
          fileC.complete([wrapStaged(pickedFile, 'f.png')]);
          clipC.complete([wrapStaged(clipFile, 'c.png')]);
          camC.complete([wrapStaged(camFile, 'cam.png')]);
          await Future.wait([results!.$1, results.$2, results.$3, results.$4]);
        });
        expect(photoFile.existsSync(), isFalse);
        expect(pickedFile.existsSync(), isFalse);
        expect(clipFile.existsSync(), isFalse);
        expect(camFile.existsSync(), isFalse);
      },
    );

    testWidgets(
      'wide BoxBrowserView renders standalone New Collection button without overflow and deleteSelected failure preserves selection',
      (tester) async {
        tester.view.physicalSize = const Size(960, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var failDelete = false;
        final env = createTestVaultEnv(
          extraOverrides: [
            vaultItemsServiceProvider.overrideWith(
              (ref) => _FaultyVaultItemsService(
                catalog: ref.watch(boxCatalogControllerProvider.notifier),
                bridge: ref.watch(platformBridgeProvider),
                shouldFailDeleteItems: () => failDelete,
              ),
            ),
          ],
        );
        final seeded = (await tester.runAsync(() async {
          final s = await seedTestVault(env);
          final col = await env.items.createCollection(
            boxId: s.primaryBox.id,
            name: 'Favorites',
          );
          await env.items.createCollection(
            boxId: s.primaryBox.id,
            name: 'Reading List',
          );
          return (boxId: s.primaryBox.id, photoId: s.photo.id, colId: col.id);
        }))!;

        await tester.pumpWidget(
          wrapEnv(
            env,
            BoxBrowserView(
              boxId: seeded.boxId,
              onOpenItem: (_, _) {},
              onOpenBoxSettings: () {},
              onLockBox: () {},
            ),
          ),
        );
        await _pumpBrowserLoaded(tester, env, seeded.boxId);

        final newColFinder = find.bySemanticsLabel('New Collection');
        expect(newColFinder, findsOneWidget);

        // Selecting an active collection still keeps the standalone button visible without overflow.
        env.container
            .read(boxBrowserControllerProvider(seeded.boxId).notifier)
            .selectCollection(seeded.colId);
        await tester.pumpAndSettle();
        expect(newColFinder, findsOneWidget);
        expect(tester.takeException(), isNull);

        // deleteSelected() failure preserves selectedIds.
        final ctrl = env.container.read(
          boxBrowserControllerProvider(seeded.boxId).notifier,
        );
        ctrl.selectCollection(null);
        await tester.pumpAndSettle();
        ctrl.toggleSelection(seeded.photoId);
        expect(
          env.container
              .read(boxBrowserControllerProvider(seeded.boxId))
              .selectedIds,
          contains(seeded.photoId),
        );
        failDelete = true;
        Object? caught;
        await tester.runAsync(() async {
          try {
            await ctrl.deleteSelected();
          } catch (e) {
            caught = e;
          }
        });
        expect(caught, isA<StateError>());
        expect(
          env.container
              .read(boxBrowserControllerProvider(seeded.boxId))
              .selectedIds,
          contains(seeded.photoId),
        );
      },
    );
  });
}
