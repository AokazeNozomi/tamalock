import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/media/trickplay_pack.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/core/storage/biometric_seed_store.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/features/box_browser/box_browser_controller.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/vault_items_service.dart';
import 'package:tamalock/features/vault/vault_providers.dart';
import 'package:tamalock/platform/generated/platform_apis.g.dart';
import 'package:tamalock/platform/tamalock_platform_bridge.dart';

import '../fakes/in_memory_preferences_service.dart';
import '../fakes/test_media_fixtures.dart';
import '../fakes/test_vault_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Vault Riverpod services', () {
    test('persists CRDT collections, nested folders, CBZ cover thumbs, and instant changePassword', () async {
      final env = createTestVaultEnv(
        prefix: 'tamalock_repo_crud_',
        deviceId: 'test-device-crud',
        withICloud: true,
      );
      await env.initialize();

      final box = await env.catalog.createBox(
        name: 'Study Vault',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'old-password',
      );
      expect(box.isUnlocked, isTrue);

      final rootFolder = await env.items.createFolder(
        boxId: box.id,
        name: 'Trips',
      );
      final childFolder = await env.items.createFolder(
        boxId: box.id,
        name: 'Kyoto',
        parentFolderId: rootFolder.id,
      );
      final sampleFile = File('${env.root.path}/note.txt')
        ..writeAsStringSync('encrypted-secret-payload');
      final item = await env.items.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: sampleFile.path,
          name: 'note.txt',
          kind: VaultItemKind.file,
          mimeType: 'text/plain',
        ),
      );

      final col = await env.items.createCollection(
        boxId: box.id,
        name: 'Favorites',
      );
      await env.items.setItemsInCollection(
        boxId: box.id,
        itemIds: [item.id],
        collectionId: col.id,
        member: true,
      );
      await env.items.moveItems(
        boxId: box.id,
        itemIds: [item.id],
        targetFolderId: childFolder.id,
      );

      final tree = await env.items.listFolderTree(box.id);
      expect(tree.length, 1);
      expect(tree.first.name, 'Trips');
      expect(tree.first.children.single.name, 'Kyoto');
      expect(tree.first.children.single.itemCount, 1);

      await env.catalog.changePassword(
        boxId: box.id,
        currentPassword: 'old-password',
        newPassword: 'new-password-pq',
      );
      await env.catalog.setBoxStorageMode(
        boxId: box.id,
        storageMode: StorageMode.icloud,
      );
      expect(await env.catalog.boxSizeBytes(box.id), greaterThan(0));

      await env.catalog.lockBox(box.id);
      expect(
        env.container.read(boxSummaryProvider(box.id))?.isUnlocked,
        isFalse,
      );
      expect(
        env.container.read(boxSummaryProvider(box.id))?.name,
        'Study Vault',
      );

      await env.catalog.unlockBox(boxId: box.id, password: 'new-password-pq');
      expect(env.items.collectionsForBox(box.id).single.name, 'Favorites');
      expect(env.items.collectionIdsForItem(box.id, item.id), contains(col.id));

      final cbzFile = File('${env.root.path}/volume01.cbz')
        ..writeAsBytesSync(buildMinimalTestZip({'001.png': kTestPng1x1}));
      final comic = await env.items.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: cbzFile.path,
          name: 'volume01.cbz',
          kind: VaultItemKind.comic,
          mimeType: 'application/vnd.comicbook+zip',
        ),
      );
      expect(comic.hasThumbnail, isTrue);
      expect(comic.width, 1);
      expect(comic.height, 1);
      expect(await env.media.loadThumbnail(box.id, comic.id), kTestPng1x1);

      await env.store.attachSubtitle(
        boxId: box.id,
        itemId: item.id,
        subtitleBytes: Uint8List.fromList(
          utf8.encode('1\n00:00:01,000 --> 00:00:02,000\nHi\n'),
        ),
        label: 'English',
        languageCode: 'en',
        format: 'srt',
      );
      expect(env.media.subtitleTracksForItem(box.id, item.id), hasLength(1));
      await env.items.deleteItems(boxId: box.id, itemIds: [rootFolder.id]);
      expect(env.media.subtitleTracksForItem(box.id, item.id), isEmpty);
    });

    test(
      'listFolderTree populates recursive previewItemIds capped at 4',
      () async {
        final env = createTestVaultEnv(
          prefix: 'tamalock_previews_',
          deviceId: 'test-device-previews',
          withICloud: true,
        );
        await env.initialize();

        final box = await env.catalog.createBox(
          name: 'Gallery',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        final parent = await env.items.createFolder(
          boxId: box.id,
          name: 'Parent',
        );
        final child = await env.items.createFolder(
          boxId: box.id,
          name: 'Child',
          parentFolderId: parent.id,
        );

        Future<VaultItem> importComic(String name, String folderId) async {
          final f = File('${env.root.path}/$name')
            ..writeAsBytesSync(
              buildMinimalTestZip({
                '001.png': kTestPng1x1,
                'id.txt': Uint8List.fromList(utf8.encode(name)),
              }),
            );
          await Future<void>.delayed(const Duration(milliseconds: 2));
          return env.items.importStagedFile(
            boxId: box.id,
            parentFolderId: folderId,
            file: StagedImportFile(
              path: f.path,
              name: name,
              kind: VaultItemKind.comic,
              mimeType: 'application/vnd.comicbook+zip',
            ),
          );
        }

        final direct1 = await importComic('d1.cbz', parent.id);
        final direct2 = await importComic('d2.cbz', parent.id);
        final nested1 = await importComic('n1.cbz', child.id);
        final nested2 = await importComic('n2.cbz', child.id);
        final nested3 = await importComic('n3.cbz', child.id);

        final tree = await env.items.listFolderTree(box.id);
        final parentNode = tree.single;
        final childNode = parentNode.children.single;

        expect(childNode.previewItemIds, [nested3.id, nested2.id, nested1.id]);
        expect(parentNode.previewItemIds.length, 4);
        expect(parentNode.previewItemIds, [
          direct2.id,
          direct1.id,
          nested3.id,
          nested2.id,
        ]);
      },
    );

    test('persists SetManualOrderOp across lock/unlock and builds sort-aware folder previews', () async {
      final env = createTestVaultEnv(
        prefix: 'tamalock_manual_order_',
        deviceId: 'test-device-order',
        withICloud: true,
      );
      await env.initialize();

      final box = await env.catalog.createBox(
        name: 'Sort Vault',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final folder = await env.items.createFolder(boxId: box.id, name: 'Album');

      Future<VaultItem> importComic(
        String name, {
        int extraPadBytes = 0,
      }) async {
        final entries = <String, Uint8List>{
          '001.png': kTestPng1x1,
          if (extraPadBytes > 0) 'pad.txt': Uint8List(extraPadBytes),
        };
        final f = File('${env.root.path}/$name')
          ..writeAsBytesSync(buildMinimalTestZip(entries));
        await Future<void>.delayed(const Duration(milliseconds: 3));
        return env.items.importStagedFile(
          boxId: box.id,
          parentFolderId: folder.id,
          file: StagedImportFile(
            path: f.path,
            name: name,
            kind: VaultItemKind.comic,
            mimeType: 'application/vnd.comicbook+zip',
          ),
        );
      }

      final bravo = await importComic('Bravo.cbz', extraPadBytes: 512);
      final alpha = await importComic('Alpha.cbz');
      final charlie = await importComic('Charlie.cbz', extraPadBytes: 128);

      expect(
        (await env.items.listFolderTree(
          box.id,
          sortMode: BrowserSortMode.newest,
        )).single.previewItemIds.first,
        charlie.id,
      );
      expect(
        (await env.items.listFolderTree(
          box.id,
          sortMode: BrowserSortMode.oldest,
        )).single.previewItemIds.first,
        bravo.id,
      );
      expect(
        (await env.items.listFolderTree(
          box.id,
          sortMode: BrowserSortMode.nameAsc,
        )).single.previewItemIds.first,
        alpha.id,
      );
      expect(
        (await env.items.listFolderTree(
          box.id,
          sortMode: BrowserSortMode.nameDesc,
        )).single.previewItemIds.first,
        charlie.id,
      );
      expect(
        (await env.items.listFolderTree(
          box.id,
          sortMode: BrowserSortMode.largest,
        )).single.previewItemIds.first,
        bravo.id,
      );

      await env.items.setManualOrder(
        boxId: box.id,
        parentFolderId: folder.id,
        orderedIds: [alpha.id, charlie.id, bravo.id, alpha.id],
      );
      expect(env.items.manualOrderForFolder(box.id, folder.id), [
        alpha.id,
        charlie.id,
        bravo.id,
      ]);
      expect(
        (await env.items.listFolderTree(
          box.id,
          sortMode: BrowserSortMode.manual,
        )).single.previewItemIds,
        [alpha.id, charlie.id, bravo.id],
      );

      await env.catalog.lockBox(box.id);
      final reloadedStore = TamalockBundleStore(
        localRootDir: Directory('${env.root.path}/local'),
        iCloudRootDir: Directory('${env.root.path}/icloud'),
        deviceId: 'test-device-order',
        defaultArgon2Params: Argon2idParams.testing,
      );
      final reloadedContainer = ProviderContainer(
        overrides: [
          vaultStoreOverrideProvider.overrideWithValue(reloadedStore),
          platformBridgeProvider.overrideWithValue(env.bridge),
          preferencesStoreProvider.overrideWithValue(env.prefsStore),
          initialCapabilitiesOverrideProvider.overrideWithValue(
            env.capabilities,
          ),
          renderCacheEvictorProvider.overrideWithValue(() {}),
        ],
      );
      addTearDown(reloadedContainer.dispose);
      final reloadedCatalog = reloadedContainer.read(
        boxCatalogControllerProvider.notifier,
      );
      final reloadedItems = reloadedContainer.read(vaultItemsServiceProvider);
      await reloadedCatalog.initialize();
      await reloadedCatalog.unlockBox(boxId: box.id, password: 'pw');

      expect(reloadedItems.manualOrderForFolder(box.id, folder.id), [
        alpha.id,
        charlie.id,
        bravo.id,
      ]);
      expect(
        (await reloadedItems.listFolderTree(
          box.id,
          sortMode: BrowserSortMode.manual,
        )).single.previewItemIds,
        [alpha.id, charlie.id, bravo.id],
      );

      final browserSub = reloadedContainer.listen(
        boxBrowserControllerProvider(box.id),
        (_, _) {},
      );
      addTearDown(browserSub.close);
      final visibleSub = reloadedContainer.listen(
        boxBrowserVisibleItemsProvider(box.id),
        (_, _) {},
      );
      addTearDown(visibleSub.close);
      final browser = reloadedContainer.read(
        boxBrowserControllerProvider(box.id).notifier,
      );
      // Let BoxBrowserController.build()'s initial microtask run first so it
      // does not supersede the explicit browser.load() generation below.
      await Future<void>.delayed(Duration.zero);
      await browser.load();
      browser.openFolder(
        reloadedContainer
            .read(boxBrowserVisibleItemsProvider(box.id))
            .singleWhere((i) => i.id == folder.id),
      );
      await browser.load();
      expect(
        reloadedContainer
            .read(boxBrowserVisibleItemsProvider(box.id))
            .map((i) => i.id)
            .toList(),
        [charlie.id, alpha.id, bravo.id],
      );

      await browser.reorderItem(draggedId: bravo.id, targetId: alpha.id);
      expect(
        reloadedContainer.read(boxBrowserControllerProvider(box.id)).sortMode,
        BrowserSortMode.manual,
      );
      expect(
        reloadedContainer
            .read(boxBrowserVisibleItemsProvider(box.id))
            .map((i) => i.id)
            .toList(),
        [charlie.id, bravo.id, alpha.id],
      );
      expect(
        reloadedContainer
            .read(boxBrowserControllerProvider(box.id))
            .folderTree
            .single
            .previewItemIds
            .first,
        charlie.id,
      );

      await browser.moveItemToFront(alpha.id);
      expect(
        reloadedContainer
            .read(boxBrowserVisibleItemsProvider(box.id))
            .map((i) => i.id)
            .toList(),
        [alpha.id, charlie.id, bravo.id],
      );
      expect(
        reloadedContainer
            .read(boxBrowserControllerProvider(box.id))
            .folderTree
            .single
            .previewItemIds
            .first,
        alpha.id,
      );

      await browser.reorderItem(draggedId: bravo.id, targetId: alpha.id);
      expect(
        reloadedContainer
            .read(boxBrowserVisibleItemsProvider(box.id))
            .map((i) => i.id)
            .toList(),
        [bravo.id, alpha.id, charlie.id],
      );
      expect(
        reloadedContainer
            .read(boxBrowserControllerProvider(box.id))
            .folderTree
            .single
            .previewItemIds
            .first,
        bravo.id,
      );
    });

    test('persists trickplay .tpt, returns recursive search hits, renames collection, and deletes .tpt', () async {
      final env = createTestVaultEnv(prefix: 'tamalock_viewer_test_');
      await env.initialize();

      final box = await env.catalog.createBox(
        name: 'Media Box',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final parent = await env.items.createFolder(boxId: box.id, name: 'Trips');
      final child = await env.items.createFolder(
        boxId: box.id,
        name: 'Kyoto',
        parentFolderId: parent.id,
      );

      final sampleFile = File('${env.root.path}/clip.mp4');
      await sampleFile.writeAsBytes(
        Uint8List.fromList(List<int>.filled(64, 7)),
      );
      final item = await env.items.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: sampleFile.path,
          name: 'sunset_walk.mp4',
          kind: VaultItemKind.video,
          mimeType: 'video/mp4',
          durationSeconds: 30,
        ),
        parentFolderId: child.id,
      );

      final pack = TrickplayPack.encode([
        Uint8List.fromList([0xFF, 0xD8, 0xFF, 0x01]),
        Uint8List.fromList([0xFF, 0xD8, 0xFF, 0x02]),
      ]);
      await env.media.saveTrickplay(
        boxId: box.id,
        itemId: item.id,
        trickplayBytes: pack,
      );
      expect(await env.media.loadTrickplay(box.id, item.id), equals(pack));

      final tptFile = File(
        '${env.root.path}/local/${box.id.toLowerCase()}.tamalock/thumbs/${item.id.toLowerCase()}.tpt',
      );
      expect(await tptFile.exists(), isTrue);

      final hits = await env.items.searchBox(boxId: box.id, query: 'sunset');
      expect(hits.length, 1);
      expect(hits.first.item.id, item.id);
      expect(hits.first.folderPathNames, equals(['Trips', 'Kyoto']));

      final col = await env.items.createCollection(
        boxId: box.id,
        name: 'Drafts',
      );
      final renamed = await env.items.renameCollection(
        boxId: box.id,
        collectionId: col.id,
        name: 'Favorites',
      );
      expect(renamed.name, 'Favorites');
      expect(
        env.items
            .collectionsForBox(box.id)
            .singleWhere((c) => c.id == col.id)
            .name,
        'Favorites',
      );

      await env.items.deleteItems(boxId: box.id, itemIds: [item.id]);
      expect(await tptFile.exists(), isFalse);
    });

    test('renameOrMoveFolder, store.moveItems, and VaultItemsService.moveItems reject cycles', () async {
      final env = createTestVaultEnv(prefix: 'tamalock_cycle_');
      await env.initialize();

      final box = await env.catalog.createBox(
        name: 'Tree',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final parent = await env.items.createFolder(
        boxId: box.id,
        name: 'Parent',
      );
      final child = await env.items.createFolder(
        boxId: box.id,
        name: 'Child',
        parentFolderId: parent.id,
      );

      await expectLater(
        env.store.renameOrMoveFolder(
          boxId: box.id,
          folderId: parent.id,
          newParentFolderId: parent.id,
          updateParent: true,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'invalid_move',
          ),
        ),
      );
      await expectLater(
        env.store.renameOrMoveFolder(
          boxId: box.id,
          folderId: parent.id,
          newParentFolderId: child.id,
          updateParent: true,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'invalid_move',
          ),
        ),
      );

      await env.store.moveItems(
        boxId: box.id,
        itemIds: [parent.id],
        newParentFolderId: child.id,
      );
      await expectLater(
        env.items.moveItems(
          boxId: box.id,
          itemIds: [parent.id],
          targetFolderId: child.id,
        ),
        throwsStateError,
      );
      final tree = await env.items.listFolderTree(box.id);
      expect(tree.length, 1);
      expect(tree.first.id, parent.id);
      expect(tree.first.children.single.id, child.id);
    });

    test('VaultItemsService.moveItems blocks folder cycles (self & descendant) and moves valid items', () async {
      final env = createTestVaultEnv(prefix: 'tamalock_move_org_');
      final seeded = await seedTestVault(env);
      final boxId = seeded.primaryBox.id;
      final trips = seeded.folder;
      final kyoto = await env.items.createFolder(
        boxId: boxId,
        name: 'Kyoto',
        parentFolderId: trips.id,
      );

      await expectLater(
        env.items.moveItems(
          boxId: boxId,
          itemIds: [trips.id],
          targetFolderId: trips.id,
        ),
        throwsStateError,
      );
      await expectLater(
        env.items.moveItems(
          boxId: boxId,
          itemIds: [trips.id],
          targetFolderId: kyoto.id,
        ),
        throwsStateError,
      );

      await env.items.moveItems(
        boxId: boxId,
        itemIds: [seeded.photo.id],
        targetFolderId: kyoto.id,
      );
      final inKyoto = await env.items.listItems(
        boxId: boxId,
        parentFolderId: kyoto.id,
      );
      expect(inKyoto.any((i) => i.id == seeded.photo.id), isTrue);
    });

    test(
      'lockBox clears itemCount to null and deleteBox/dispose complete cleanly',
      () async {
        final ctx = createSyncTestStore(
          prefix: 'tamalock_repo_lock_',
          deviceId: 'test-dev-lock',
        );
        final container = ProviderContainer(
          overrides: [
            vaultStoreOverrideProvider.overrideWithValue(ctx.store),
            platformBridgeProvider.overrideWithValue(
              TamalockPlatformBridge(
                system: SystemIntegrationClient(api: _FakeLockSystemApi()),
              ),
            ),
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
          name: 'Lock Me',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        final srcFile = File('${ctx.root.path}/a.bin')
          ..writeAsBytesSync([9, 8, 7]);
        await items.importStagedFile(
          boxId: box.id,
          file: StagedImportFile(
            path: srcFile.path,
            name: 'a.bin',
            kind: VaultItemKind.file,
            mimeType: 'application/octet-stream',
          ),
        );
        expect(container.read(boxSummaryProvider(box.id))?.itemCount, 1);

        int? syncItemCount;
        container.listen(boxCatalogControllerProvider, (_, next) {
          final current = next.findBox(box.id);
          if (current != null && !current.isUnlocked) {
            syncItemCount ??= current.itemCount;
          }
        });

        await catalog.lockBox(box.id);
        expect(syncItemCount, isNull);
        expect(container.read(boxSummaryProvider(box.id))?.isUnlocked, isFalse);
        expect(container.read(boxSummaryProvider(box.id))?.itemCount, isNull);

        await catalog.deleteBox(box.id);
        expect(container.read(boxSummaryProvider(box.id)), isNull);

        container.dispose();
      },
    );

    test(
      'renameBox and setBiometricEnabled persist across lock and unlock',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'tamalock_repo_life_',
        );
        addTearDown(() async {
          if (await root.exists()) await root.delete(recursive: true);
        });
        final bioStore = InMemoryBiometricPqSeedStore();
        final store = TamalockBundleStore(
          localRootDir: Directory('${root.path}/local'),
          deviceId: 'test-dev-life',
          biometricStore: bioStore,
          defaultArgon2Params: Argon2idParams.testing,
        );
        final bridge = TestVaultPlatformBridge(root, deviceId: 'test-dev-life');
        final container = ProviderContainer(
          overrides: [
            vaultStoreOverrideProvider.overrideWithValue(store),
            platformBridgeProvider.overrideWithValue(bridge),
            preferencesStoreProvider.overrideWithValue(
              InMemoryPreferencesService(),
            ),
            renderCacheEvictorProvider.overrideWithValue(() {}),
          ],
        );
        addTearDown(container.dispose);

        final catalog = container.read(boxCatalogControllerProvider.notifier);
        await catalog.initialize();

        final box = await catalog.createBox(
          name: 'Initial Name',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        expect(box.unlockPolicy, UnlockPolicy.passwordOnly);

        final renamed = await catalog.renameBox(
          boxId: box.id,
          name: 'Renamed Vault',
        );
        expect(renamed.name, 'Renamed Vault');

        final bioEnabled = await catalog.setBiometricEnabled(
          boxId: box.id,
          enabled: true,
        );
        expect(bioEnabled.unlockPolicy, UnlockPolicy.biometricOrPassword);

        await catalog.lockBox(box.id);
        final bioUnlocked = await catalog.unlockBox(
          boxId: box.id,
          useBiometric: true,
        );
        expect(bioUnlocked.name, 'Renamed Vault');
        expect(bioUnlocked.unlockPolicy, UnlockPolicy.biometricOrPassword);

        final bioDisabled = await catalog.setBiometricEnabled(
          boxId: box.id,
          enabled: false,
        );
        expect(bioDisabled.unlockPolicy, UnlockPolicy.passwordOnly);

        await catalog.lockBox(box.id);
        await expectLater(
          catalog.unlockBox(boxId: box.id, useBiometric: true),
          throwsA(isA<VaultCryptoException>()),
        );
        final pwUnlocked = await catalog.unlockBox(
          boxId: box.id,
          password: 'pw',
        );
        expect(pwUnlocked.name, 'Renamed Vault');
        expect(pwUnlocked.unlockPolicy, UnlockPolicy.passwordOnly);
      },
    );

    test('importBoxArchive opens an existing external bundle and cleans up temp staging dir', () async {
      final sourceCtx = await createFastTestStore(
        prefix: 'tamalock_src_bundle_',
        deviceId: 'source-dev',
      );
      final created = await sourceCtx.store.createBox(
        name: 'Imported Archive',
        password: 'import-pw',
      );
      await sourceCtx.store.importBytesChecked(
        boxId: created.boxId,
        bytes: Uint8List.fromList(utf8.encode('archived-payload')),
        name: 'doc.txt',
        kind: VaultItemKind.file,
        mimeType: 'text/plain',
      );

      final tempStagingParent = await Directory.systemTemp.createTemp(
        'tamalock_bundle_',
      );
      final stagedBundle = Directory(
        '${tempStagingParent.path}/${created.boxId}.tamalock',
      );
      await stagedBundle.create(recursive: true);
      await for (final entity in created.bundleDir.list(recursive: true)) {
        final rel = entity.path.substring(created.bundleDir.path.length + 1);
        final dstPath = '${stagedBundle.path}/$rel';
        if (entity is Directory) {
          await Directory(dstPath).create(recursive: true);
        } else if (entity is File) {
          await File(dstPath).parent.create(recursive: true);
          await entity.copy(dstPath);
        }
      }

      final destEnv = createTestVaultEnv(
        prefix: 'tamalock_dst_repo_',
        deviceId: 'dest-dev',
      );
      await destEnv.initialize();
      destEnv.bridge.pickedBundlePath = stagedBundle.path;

      final imported = await destEnv.catalog.importBoxArchive();
      expect(imported, isNotNull);
      expect(imported!.id, created.boxId);
      expect(tempStagingParent.existsSync(), isFalse);

      await destEnv.catalog.unlockBox(
        boxId: imported.id,
        password: 'import-pw',
      );
      final items = await destEnv.items.listItems(boxId: imported.id);
      expect(items.single.name, 'doc.txt');
    });

    test('importStagedFileDetailed deduplicates across box, propagates contentSha256, cleans staging files, and skips revision/count bumps', () async {
      final env = createTestVaultEnv(prefix: 'tamalock_repo_dup_');
      await env.initialize();

      final box = await env.catalog.createBox(
        name: 'Dedup Vault',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final payload = List<int>.generate(128, (i) => i);
      final stageDir = Directory('${env.root.path}/tamalock_stage_dup')
        ..createSync();
      final stagedA = File('${stageDir.path}/photo_a.bin')
        ..writeAsBytesSync(payload);
      final stagedB = File('${stageDir.path}/photo_b.bin')
        ..writeAsBytesSync(payload);

      final first = await env.items.importStagedFileDetailed(
        boxId: box.id,
        file: StagedImportFile(
          path: stagedA.path,
          name: 'photo_a.bin',
          kind: VaultItemKind.photo,
          mimeType: 'image/jpeg',
          deleteStagingFileAfterImport: true,
        ),
      );
      expect(first.isDuplicate, isFalse);
      expect(first.item.contentSha256, isNotNull);
      expect(first.item.contentSha256, hasLength(64));
      expect(stagedA.existsSync(), isFalse);

      final countAfterFirst = env.container
          .read(boxSummaryProvider(box.id))
          ?.itemCount;
      final revAfterFirst = env.container.read(
        boxMetadataRevisionProvider(box.id),
      );

      final second = await env.items.importStagedFileDetailed(
        boxId: box.id,
        file: StagedImportFile(
          path: stagedB.path,
          name: 'photo_b.bin',
          kind: VaultItemKind.photo,
          mimeType: 'image/jpeg',
          deleteStagingFileAfterImport: true,
        ),
      );
      expect(second.isDuplicate, isTrue);
      expect(second.item.id, first.item.id);
      expect(second.item.contentSha256, first.item.contentSha256);
      expect(stagedB.existsSync(), isFalse);
      expect(stageDir.existsSync(), isFalse);
      expect(
        env.container.read(boxSummaryProvider(box.id))?.itemCount,
        countAfterFirst,
      );
      expect(
        env.container.read(boxMetadataRevisionProvider(box.id)),
        revAfterFirst,
      );
    });

    test('deleteBox flips state.isUnlocked(boxId) to false synchronously even if store.deleteBox throws', () async {
      final root = await Directory.systemTemp.createTemp(
        'tamalock_repo_del_err_',
      );
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });
      final bridge = TestVaultPlatformBridge(
        root,
        deviceId: 'test-dev-del-err',
      );
      final store = TamalockBundleStore(
        localRootDir: Directory('${root.path}/local'),
        deviceId: 'test-dev-del-err',
        biometricStore: bridge,
        defaultArgon2Params: Argon2idParams.testing,
      );
      final container = ProviderContainer(
        overrides: [
          vaultStoreOverrideProvider.overrideWithValue(store),
          platformBridgeProvider.overrideWithValue(bridge),
          preferencesStoreProvider.overrideWithValue(
            InMemoryPreferencesService(),
          ),
          renderCacheEvictorProvider.overrideWithValue(() {}),
        ],
      );
      addTearDown(container.dispose);

      final catalog = container.read(boxCatalogControllerProvider.notifier);
      await catalog.initialize();
      final box = await catalog.createBox(
        name: 'Fail Delete',
        unlockPolicy: UnlockPolicy.biometricOrPassword,
        password: 'pw',
      );
      expect(
        container.read(boxCatalogControllerProvider).isUnlocked(box.id),
        isTrue,
      );

      var syncFlippedLocked = false;
      bool? unlockedDuringDelete;
      container.listen(boxCatalogControllerProvider, (_, next) {
        if (!next.isUnlocked(box.id)) {
          syncFlippedLocked = true;
        }
      });
      bridge.onDeleteBiometricSeed96 = (_) async {
        unlockedDuringDelete = container
            .read(boxCatalogControllerProvider)
            .isUnlocked(box.id);
        throw StateError('keystore delete failed');
      };

      await expectLater(catalog.deleteBox(box.id), throwsA(isA<StateError>()));
      expect(syncFlippedLocked, isTrue);
      expect(unlockedDuringDelete, isFalse);
      expect(
        container.read(boxCatalogControllerProvider).isUnlocked(box.id),
        isFalse,
      );
    });

    test('createFolder with deferRefresh: true persists folder without triggering refreshBoxes', () async {
      final env = createTestVaultEnv(prefix: 'tamalock_defer_refresh_');
      await env.initialize();
      final box = await env.catalog.createBox(
        name: 'Folders',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );

      var boxesNotifications = 0;
      final sub = env.container.listen(
        boxCatalogControllerProvider.select((s) => s.boxes),
        (_, _) => boxesNotifications++,
      );
      addTearDown(sub.close);

      await env.items.createFolder(
        boxId: box.id,
        name: 'Deferred',
        deferRefresh: true,
      );
      final afterDeferredItems = await env.items.listItems(boxId: box.id);
      expect(
        afterDeferredItems.any((i) => i.isFolder && i.name == 'Deferred'),
        isTrue,
      );
      expect(boxesNotifications, 0);
      expect(env.container.read(boxSummaryProvider(box.id))?.itemCount, 0);

      await env.catalog.refreshBoxes();
      expect(boxesNotifications, 1);
      expect(env.container.read(boxSummaryProvider(box.id))?.itemCount, 1);

      await env.items.createFolder(
        boxId: box.id,
        name: 'Immediate',
        deferRefresh: false,
      );
      expect(boxesNotifications, 2);
      expect(env.container.read(boxSummaryProvider(box.id))?.itemCount, 2);
    });
  });
}

class _FakeLockSystemApi extends SystemIntegrationApi {
  @override
  Future<void> syncDomains(List<HostBoxDomain> boxes) async {}
  @override
  Future<List<String>?> listUnlockedSessionBoxIds() async => const [];
  @override
  Future<void> syncSessionUnlock(
    String boxId,
    String boxName,
    Uint8List masterKeyBytes,
  ) async {}
  @override
  Future<void> syncSessionLock(String boxId, String boxName) async {}
  @override
  Future<void> syncSessionLockAll(List<HostBoxDomain> boxes) async {}
  @override
  Future<Map<String, String>> getBoxLabels() async => const {};
  @override
  Future<String?> readLegacyBoxLabelsJson() async => null;
  @override
  Future<void> setBoxLabel(String boxId, String name) async {}
  @override
  Future<void> deleteBoxLabel(String boxId) async {}
  @override
  Future<void> syncHostPreferences(HostSyncedPreferences prefs) async {}
  @override
  Future<void> updateNowPlaying(HostNowPlayingMetadata metadata) async {}
  @override
  Future<void> clearNowPlaying() async {}
}
