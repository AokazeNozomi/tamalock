import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/features/settings/preferences_controller.dart';
import 'package:tamalock/features/settings/settings_controller.dart';
import 'package:tamalock/features/settings/settings_model.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/vault_comic_service.dart';
import 'package:tamalock/features/vault/vault_items_service.dart';
import 'package:tamalock/features/vault/vault_media_data_service.dart';
import 'package:tamalock/features/vault/vault_providers.dart';
import 'package:tamalock/theme/app_theme.dart';

import '../fakes/in_memory_preferences_service.dart';
import '../fakes/test_media_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Pass 2C.1 Vault Foundation & Settings', () {
    test('BoxCatalogController enforces synchronous lock order before async cleanup', () async {
      final ctx = await createFastTestStore(prefix: 'tamalock_2c1_lock_');
      final bridge = InMemoryTestPlatformBridge(ctx.root);
      final events = <String>[];
      final container = ProviderContainer.test(
        overrides: [
          vaultStoreOverrideProvider.overrideWithValue(ctx.store),
          platformBridgeProvider.overrideWithValue(bridge),
          preferencesStoreProvider.overrideWithValue(
            InMemoryPreferencesService(),
          ),
          renderCacheEvictorProvider.overrideWithValue(
            () => events.add('evict'),
          ),
        ],
      );

      final catalog = container.read(boxCatalogControllerProvider.notifier);
      await catalog.initialize();
      final box = await catalog.createBox(
        name: 'Primary',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      expect(container.read(isBoxUnlockedProvider(box.id)), isTrue);

      final sub = catalog.onBoxLocking.listen((id) {
        events.add('locking:$id:storeUnlocked=${ctx.store.isUnlocked(box.id)}');
      });
      addTearDown(sub.cancel);

      container.listen<bool>(
        boxCatalogControllerProvider.select((s) => s.isUnlocked(box.id)),
        (prev, next) {
          events.add('catalog:$prev->$next');
        },
      );
      final derivedEvents = <String>[];
      container.listen<bool>(isBoxUnlockedProvider(box.id), (prev, next) {
        derivedEvents.add('derived:$prev->$next');
      });

      final lockFuture = catalog.lockBox(box.id);
      // Must have fired locking event, evicted caches, wiped store, and
      // flipped Riverpod catalog state synchronously BEFORE awaiting I/O.
      expect(events, [
        'locking:${box.id}:storeUnlocked=true',
        'evict',
        'catalog:true->false',
      ]);
      expect(ctx.store.isUnlocked(box.id), isFalse);
      expect(container.read(isBoxUnlockedProvider(box.id)), isFalse);
      await lockFuture;
      expect(derivedEvents, ['derived:true->false']);
    });

    test('VaultItemsService handles CRUD, cycle-checked moves, search, and collections', () async {
      final ctx = await createFastTestStore(prefix: 'tamalock_2c1_items_');
      final bridge = InMemoryTestPlatformBridge(ctx.root);
      final container = ProviderContainer.test(
        overrides: [
          vaultStoreOverrideProvider.overrideWithValue(ctx.store),
          platformBridgeProvider.overrideWithValue(bridge),
          preferencesStoreProvider.overrideWithValue(
            InMemoryPreferencesService(),
          ),
          renderCacheEvictorProvider.overrideWithValue(() {}),
        ],
      );

      final catalog = container.read(boxCatalogControllerProvider.notifier);
      final items = container.read(vaultItemsServiceProvider);
      await catalog.initialize();
      final box = await catalog.createBox(
        name: 'Work',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );

      final parent = await items.createFolder(boxId: box.id, name: 'Parent');
      final child = await items.createFolder(
        boxId: box.id,
        name: 'Child',
        parentFolderId: parent.id,
      );

      await expectLater(
        items.moveItems(
          boxId: box.id,
          itemIds: [parent.id],
          targetFolderId: parent.id,
        ),
        throwsStateError,
      );
      await expectLater(
        items.moveItems(
          boxId: box.id,
          itemIds: [parent.id],
          targetFolderId: child.id,
        ),
        throwsStateError,
      );

      final noteFile = File('${ctx.root.path}/readme.txt')
        ..writeAsStringSync('hello riverpod');
      final note = await items.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: noteFile.path,
          name: 'readme.txt',
          kind: VaultItemKind.file,
          mimeType: 'text/plain',
        ),
      );
      final col = await items.createCollection(boxId: box.id, name: 'Pinned');
      await items.setItemsInCollection(
        boxId: box.id,
        itemIds: [note.id],
        collectionId: col.id,
        member: true,
      );
      expect(items.collectionIdsForItem(box.id, note.id), contains(col.id));
      expect(items.collectionsForBox(box.id).single.itemCount, 1);
      expect(await items.searchBox(boxId: box.id, query: 'readme'), isNotEmpty);
      expect(
        container.read(boxMetadataRevisionProvider(box.id)),
        greaterThan(0),
      );
    });

    test('VaultMediaDataService and VaultComicService persist clips, subtitles, and bookmarks', () async {
      final ctx = await createFastTestStore(prefix: 'tamalock_2c1_media_');
      final bridge = InMemoryTestPlatformBridge(ctx.root);
      final container = ProviderContainer.test(
        overrides: [
          vaultStoreOverrideProvider.overrideWithValue(ctx.store),
          platformBridgeProvider.overrideWithValue(bridge),
          preferencesStoreProvider.overrideWithValue(
            InMemoryPreferencesService(),
          ),
          renderCacheEvictorProvider.overrideWithValue(() {}),
        ],
      );

      final catalog = container.read(boxCatalogControllerProvider.notifier);
      final items = container.read(vaultItemsServiceProvider);
      final media = container.read(vaultMediaDataServiceProvider);
      final comic = container.read(vaultComicServiceProvider);
      await catalog.initialize();
      final box = await catalog.createBox(
        name: 'Media',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );

      final cbz = File('${ctx.root.path}/vol1.cbz')
        ..writeAsBytesSync(buildMinimalTestZip({'001.png': kTestPng1x1}));
      final item = await items.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: cbz.path,
          name: 'vol1.cbz',
          kind: VaultItemKind.comic,
          mimeType: 'application/vnd.comicbook+zip',
        ),
      );

      final clip = await media.upsertClipBookmark(
        boxId: box.id,
        itemId: item.id,
        startMs: 1000,
        endMs: 5000,
        label: 'Intro',
        isLooping: true,
      );
      expect(media.clipBookmarksForItem(box.id, item.id).single.id, clip.id);

      final sub = await media.attachSubtitleBytes(
        boxId: box.id,
        itemId: item.id,
        subtitleBytes: Uint8List.fromList(
          utf8.encode('1\n00:00:01,000 --> 00:00:02,000\nHi\n'),
        ),
        label: 'English',
        languageCode: 'en',
        format: 'srt',
      );
      expect(sub, isNotNull);
      expect(
        utf8.decode(
          await media.readSubtitleBytes(boxId: box.id, subId: sub!.subId),
        ),
        contains('Hi'),
      );

      final manifest = await comic.openComicSession(
        boxId: box.id,
        itemId: item.id,
      );
      expect(manifest.pageCount, 1);
      final bm = await comic.upsertPageBookmark(
        boxId: box.id,
        itemId: item.id,
        pageIndex: 0,
        chapterLabel: 'Ch. 1',
      );
      expect(comic.pageBookmarksForItem(box.id, item.id).single.id, bm.id);
      await comic.closeComicSession(manifest.sessionId);
    });

    test('SettingsController updates preferences and category', () async {
      final prefsStore = InMemoryPreferencesService();
      final container = ProviderContainer.test(
        overrides: [preferencesStoreProvider.overrideWithValue(prefsStore)],
      );

      final sub = container.listen(settingsControllerProvider, (_, _) {});
      addTearDown(sub.close);
      final ctrl = container.read(settingsControllerProvider.notifier);
      ctrl.selectCategory(SettingsCategory.security);
      expect(
        container.read(settingsControllerProvider).selectedCategory,
        SettingsCategory.security,
      );

      await ctrl.setThemeMode(ThemeMode.light);
      await ctrl.setGlassOpticalProfile(GlassOpticalProfile.regular);
      final prefs = container.read(preferencesControllerProvider);
      expect(prefs.themeMode.toFlutterThemeMode(), ThemeMode.light);
      expect(
        prefs.glassOpticalProfile.toGlassOpticalProfile(),
        GlassOpticalProfile.regular,
      );
      expect(
        (await prefsStore.load()).themeMode.toFlutterThemeMode(),
        ThemeMode.light,
      );
    });
  });
}
