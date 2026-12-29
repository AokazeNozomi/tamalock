import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/media/trickplay_pack.dart';
import 'package:tamalock/core/storage/biometric_seed_store.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/data/repositories/local_vault_repository.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/platform/generated/platform_apis.g.dart';
import 'package:tamalock/platform/tamalock_platform_bridge.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/domain/use_cases/batch_import_use_case.dart';
import 'package:tamalock/domain/use_cases/move_and_organize_items_use_case.dart';
import 'package:tamalock/ui/features/box_browser/view_models/box_browser_view_model.dart';

import '../fakes/in_memory_preferences_service.dart';
import '../fakes/test_media_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocalVaultRepository', () {
    test('persists CRDT collections, nested folders, CBZ cover thumbs, and instant changePassword', () async {
      final ctx = await createFastTestRepo(
        prefix: 'tamalock_repo_crud_',
        deviceId: 'test-device-crud',
        withICloud: true,
      );
      final repo = ctx.repo;

      final box = await repo.createBox(
        name: 'Study Vault',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'old-password',
      );
      expect(box.isUnlocked, isTrue);

      final rootFolder = await repo.createFolder(boxId: box.id, name: 'Trips');
      final childFolder = await repo.createFolder(
        boxId: box.id,
        name: 'Kyoto',
        parentFolderId: rootFolder.id,
      );
      final sampleFile = File('${ctx.root.path}/note.txt')
        ..writeAsStringSync('encrypted-secret-payload');
      final item = await repo.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: sampleFile.path,
          name: 'note.txt',
          kind: VaultItemKind.file,
          mimeType: 'text/plain',
        ),
      );

      final col = await repo.createCollection(boxId: box.id, name: 'Favorites');
      await repo.setItemsInCollection(
        boxId: box.id,
        itemIds: [item.id],
        collectionId: col.id,
        member: true,
      );
      await repo.moveItems(
        boxId: box.id,
        itemIds: [item.id],
        targetFolderId: childFolder.id,
      );

      final tree = await repo.listFolderTree(box.id);
      expect(tree.length, 1);
      expect(tree.first.name, 'Trips');
      expect(tree.first.children.single.name, 'Kyoto');
      expect(tree.first.children.single.itemCount, 1);

      await repo.changePassword(
        boxId: box.id,
        currentPassword: 'old-password',
        newPassword: 'new-password-pq',
      );
      await repo.setBoxStorageMode(
        boxId: box.id,
        storageMode: StorageMode.icloud,
      );
      expect(await repo.boxSizeBytes(box.id), greaterThan(0));

      await repo.lockBox(box.id);
      expect(repo.findBox(box.id)?.isUnlocked, isFalse);
      expect(repo.findBox(box.id)?.name, 'Study Vault');

      await repo.unlockBox(boxId: box.id, password: 'new-password-pq');
      expect(repo.collectionsForBox(box.id).single.name, 'Favorites');
      expect(repo.collectionIdsForItem(box.id, item.id), contains(col.id));

      final cbzFile = File('${ctx.root.path}/volume01.cbz')
        ..writeAsBytesSync(buildMinimalTestZip({'001.png': kTestPng1x1}));
      final comic = await repo.importStagedFile(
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
      expect(await repo.loadThumbnail(box.id, comic.id), kTestPng1x1);

      await ctx.store.attachSubtitle(
        boxId: box.id,
        itemId: item.id,
        subtitleBytes: Uint8List.fromList(
          utf8.encode('1\n00:00:01,000 --> 00:00:02,000\nHi\n'),
        ),
        label: 'English',
        languageCode: 'en',
        format: 'srt',
      );
      expect(repo.subtitleTracksForItem(box.id, item.id), hasLength(1));
      await repo.deleteItems(boxId: box.id, itemIds: [rootFolder.id]);
      expect(repo.subtitleTracksForItem(box.id, item.id), isEmpty);
    });

    test(
      'listFolderTree populates recursive previewItemIds capped at 4',
      () async {
        final ctx = await createFastTestRepo(
          prefix: 'tamalock_previews_',
          deviceId: 'test-device-previews',
          withICloud: true,
        );
        final repo = ctx.repo;

        final box = await repo.createBox(
          name: 'Gallery',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        final parent = await repo.createFolder(boxId: box.id, name: 'Parent');
        final child = await repo.createFolder(
          boxId: box.id,
          name: 'Child',
          parentFolderId: parent.id,
        );

        Future<VaultItem> importComic(String name, String folderId) async {
          final f = File('${ctx.root.path}/$name')
            ..writeAsBytesSync(
              buildMinimalTestZip({
                '001.png': kTestPng1x1,
                'id.txt': Uint8List.fromList(utf8.encode(name)),
              }),
            );
          await Future<void>.delayed(const Duration(milliseconds: 2));
          return repo.importStagedFile(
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

        final tree = await repo.listFolderTree(box.id);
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
      final ctx = await createFastTestRepo(
        prefix: 'tamalock_manual_order_',
        deviceId: 'test-device-order',
        withICloud: true,
      );
      final repo = ctx.repo;

      final box = await repo.createBox(
        name: 'Sort Vault',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final folder = await repo.createFolder(boxId: box.id, name: 'Album');

      Future<VaultItem> importComic(
        String name, {
        int extraPadBytes = 0,
      }) async {
        final entries = <String, Uint8List>{
          '001.png': kTestPng1x1,
          if (extraPadBytes > 0) 'pad.txt': Uint8List(extraPadBytes),
        };
        final f = File('${ctx.root.path}/$name')
          ..writeAsBytesSync(buildMinimalTestZip(entries));
        await Future<void>.delayed(const Duration(milliseconds: 3));
        return repo.importStagedFile(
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
        (await repo.listFolderTree(
          box.id,
          sortMode: BrowserSortMode.newest,
        )).single.previewItemIds.first,
        charlie.id,
      );
      expect(
        (await repo.listFolderTree(
          box.id,
          sortMode: BrowserSortMode.oldest,
        )).single.previewItemIds.first,
        bravo.id,
      );
      expect(
        (await repo.listFolderTree(
          box.id,
          sortMode: BrowserSortMode.nameAsc,
        )).single.previewItemIds.first,
        alpha.id,
      );
      expect(
        (await repo.listFolderTree(
          box.id,
          sortMode: BrowserSortMode.nameDesc,
        )).single.previewItemIds.first,
        charlie.id,
      );
      expect(
        (await repo.listFolderTree(
          box.id,
          sortMode: BrowserSortMode.largest,
        )).single.previewItemIds.first,
        bravo.id,
      );

      await repo.setManualOrder(
        boxId: box.id,
        parentFolderId: folder.id,
        orderedIds: [alpha.id, charlie.id, bravo.id, alpha.id],
      );
      expect(repo.manualOrderForFolder(box.id, folder.id), [
        alpha.id,
        charlie.id,
        bravo.id,
      ]);
      expect(
        (await repo.listFolderTree(
          box.id,
          sortMode: BrowserSortMode.manual,
        )).single.previewItemIds,
        [alpha.id, charlie.id, bravo.id],
      );

      await repo.lockBox(box.id);
      final reloadedStore = TamalockBundleStore(
        localRootDir: Directory('${ctx.root.path}/local'),
        iCloudRootDir: Directory('${ctx.root.path}/icloud'),
        deviceId: 'test-device-order',
        defaultArgon2Params: Argon2idParams.testing,
      );
      final reloadedRepo = LocalVaultRepository(
        platformBridge: ctx.bridge,
        storeOverride: reloadedStore,
      );
      addTearDown(reloadedRepo.dispose);
      await reloadedRepo.initialize();
      await reloadedRepo.unlockBox(boxId: box.id, password: 'pw');

      expect(reloadedRepo.manualOrderForFolder(box.id, folder.id), [
        alpha.id,
        charlie.id,
        bravo.id,
      ]);
      expect(
        (await reloadedRepo.listFolderTree(
          box.id,
          sortMode: BrowserSortMode.manual,
        )).single.previewItemIds,
        [alpha.id, charlie.id, bravo.id],
      );

      final prefs = PreferencesRepository(store: InMemoryPreferencesService());
      addTearDown(prefs.dispose);
      await prefs.load();
      final batch = BatchImportUseCase(vaultRepository: reloadedRepo);
      addTearDown(batch.dispose);
      final vm = BoxBrowserViewModel(
        vaultRepository: reloadedRepo,
        preferencesRepository: prefs,
        batchImportUseCase: batch,
        moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
          vaultRepository: reloadedRepo,
        ),
        boxId: box.id,
      );
      addTearDown(vm.dispose);
      await vm.load();
      vm.openFolder(vm.visibleItems.singleWhere((i) => i.id == folder.id));
      await vm.load();
      expect(vm.visibleItems.map((i) => i.id).toList(), [
        charlie.id,
        alpha.id,
        bravo.id,
      ]);

      await vm.reorderItem(draggedId: bravo.id, targetId: alpha.id);
      expect(vm.state.sortMode, BrowserSortMode.manual);
      expect(vm.visibleItems.map((i) => i.id).toList(), [
        charlie.id,
        bravo.id,
        alpha.id,
      ]);
      expect(vm.state.folderTree.single.previewItemIds.first, charlie.id);

      await vm.moveItemToFront(alpha.id);
      expect(vm.visibleItems.map((i) => i.id).toList(), [
        alpha.id,
        charlie.id,
        bravo.id,
      ]);
      expect(vm.state.folderTree.single.previewItemIds.first, alpha.id);

      await vm.reorderItem(draggedId: bravo.id, targetId: alpha.id);
      expect(vm.visibleItems.map((i) => i.id).toList(), [
        bravo.id,
        alpha.id,
        charlie.id,
      ]);
      expect(vm.state.folderTree.single.previewItemIds.first, bravo.id);
    });

    test('persists trickplay .tpt, returns recursive search hits, renames collection, and deletes .tpt', () async {
      final ctx = await createFastTestRepo(prefix: 'tamalock_viewer_test_');
      final repo = ctx.repo;

      final box = await repo.createBox(
        name: 'Media Box',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final parent = await repo.createFolder(boxId: box.id, name: 'Trips');
      final child = await repo.createFolder(
        boxId: box.id,
        name: 'Kyoto',
        parentFolderId: parent.id,
      );

      final sampleFile = File('${ctx.root.path}/clip.mp4');
      await sampleFile.writeAsBytes(
        Uint8List.fromList(List<int>.filled(64, 7)),
      );
      final item = await repo.importStagedFile(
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
      await repo.saveTrickplay(
        boxId: box.id,
        itemId: item.id,
        trickplayBytes: pack,
      );
      expect(await repo.loadTrickplay(box.id, item.id), equals(pack));

      final tptFile = File(
        '${ctx.root.path}/local/${box.id.toLowerCase()}.tamalock/thumbs/${item.id.toLowerCase()}.tpt',
      );
      expect(await tptFile.exists(), isTrue);

      final hits = await repo.searchBox(boxId: box.id, query: 'sunset');
      expect(hits.length, 1);
      expect(hits.first.item.id, item.id);
      expect(hits.first.folderPathNames, equals(['Trips', 'Kyoto']));

      final col = await repo.createCollection(boxId: box.id, name: 'Drafts');
      final renamed = await repo.renameCollection(
        boxId: box.id,
        collectionId: col.id,
        name: 'Favorites',
      );
      expect(renamed.name, 'Favorites');
      expect(
        repo.collectionsForBox(box.id).singleWhere((c) => c.id == col.id).name,
        'Favorites',
      );

      await repo.deleteItems(boxId: box.id, itemIds: [item.id]);
      expect(await tptFile.exists(), isFalse);
    });

    test(
      'renameOrMoveFolder and LocalVaultRepository.moveItems reject cycles',
      () async {
        final ctx = await createFastTestRepo(prefix: 'tamalock_cycle_');
        final repo = ctx.repo;

        final box = await repo.createBox(
          name: 'Tree',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        final parent = await repo.createFolder(boxId: box.id, name: 'Parent');
        final child = await repo.createFolder(
          boxId: box.id,
          name: 'Child',
          parentFolderId: parent.id,
        );

        await expectLater(
          ctx.store.renameOrMoveFolder(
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
          ctx.store.renameOrMoveFolder(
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

        await repo.moveItems(
          boxId: box.id,
          itemIds: [parent.id],
          targetFolderId: child.id,
        );
        final tree = await repo.listFolderTree(box.id);
        expect(tree.length, 1);
        expect(tree.first.id, parent.id);
        expect(tree.first.children.single.id, child.id);
      },
    );

    test(
      'lockBox clears itemCount to null and deleteBox/dispose complete cleanly',
      () async {
        final tmp = await Directory.systemTemp.createTemp(
          'tamalock_repo_lock_',
        );
        addTearDown(() async {
          if (await tmp.exists()) await tmp.delete(recursive: true);
        });

        final store = TamalockBundleStore(
          localRootDir: Directory('${tmp.path}/local'),
          deviceId: 'test-dev-lock',
          defaultArgon2Params: Argon2idParams.testing,
        );
        final repo = LocalVaultRepository(
          platformBridge: TamalockPlatformBridge(
            system: SystemIntegrationClient(api: _FakeLockSystemApi()),
          ),
          storeOverride: store,
        );
        await repo.initialize();

        final box = await repo.createBox(
          name: 'Lock Me',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        final srcFile = File('${tmp.path}/a.bin')..writeAsBytesSync([9, 8, 7]);
        await repo.importStagedFile(
          boxId: box.id,
          file: StagedImportFile(
            path: srcFile.path,
            name: 'a.bin',
            kind: VaultItemKind.file,
            mimeType: 'application/octet-stream',
          ),
        );
        expect(repo.findBox(box.id)?.itemCount, 1);

        int? syncItemCount;
        repo.addListener(() {
          final current = repo.findBox(box.id);
          if (current != null && !current.isUnlocked) {
            syncItemCount ??= current.itemCount;
          }
        });

        await repo.lockBox(box.id);
        expect(syncItemCount, isNull);
        expect(repo.findBox(box.id)?.isUnlocked, isFalse);
        expect(repo.findBox(box.id)?.itemCount, isNull);

        await repo.deleteBox(box.id);
        expect(repo.findBox(box.id), isNull);

        repo.dispose();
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
        final bridge = InMemoryTestPlatformBridge(
          root,
          deviceId: 'test-dev-life',
        );
        final repo = LocalVaultRepository(
          platformBridge: bridge,
          storeOverride: store,
        );
        addTearDown(repo.dispose);
        await repo.initialize();

        final box = await repo.createBox(
          name: 'Initial Name',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        expect(box.unlockPolicy, UnlockPolicy.passwordOnly);

        final renamed = await repo.renameBox(
          boxId: box.id,
          name: 'Renamed Vault',
        );
        expect(renamed.name, 'Renamed Vault');

        final bioEnabled = await repo.setBiometricEnabled(
          boxId: box.id,
          enabled: true,
        );
        expect(bioEnabled.unlockPolicy, UnlockPolicy.biometricOrPassword);

        await repo.lockBox(box.id);
        final bioUnlocked = await repo.unlockBox(
          boxId: box.id,
          useBiometric: true,
        );
        expect(bioUnlocked.name, 'Renamed Vault');
        expect(bioUnlocked.unlockPolicy, UnlockPolicy.biometricOrPassword);

        final bioDisabled = await repo.setBiometricEnabled(
          boxId: box.id,
          enabled: false,
        );
        expect(bioDisabled.unlockPolicy, UnlockPolicy.passwordOnly);

        await repo.lockBox(box.id);
        await expectLater(
          repo.unlockBox(boxId: box.id, useBiometric: true),
          throwsA(isA<VaultCryptoException>()),
        );
        final pwUnlocked = await repo.unlockBox(boxId: box.id, password: 'pw');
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
      await sourceCtx.store.importBytes(
        boxId: created.boxId,
        bytes: Uint8List.fromList(utf8.encode('archived-payload')),
        name: 'doc.txt',
        kind: 'file',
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

      final destCtx = await createFastTestRepo(
        prefix: 'tamalock_dst_repo_',
        deviceId: 'dest-dev',
      );
      destCtx.bridge.pickedBundlePath = stagedBundle.path;

      final imported = await destCtx.repo.importBoxArchive();
      expect(imported, isNotNull);
      expect(imported!.id, created.boxId);
      expect(tempStagingParent.existsSync(), isFalse);

      await destCtx.repo.unlockBox(boxId: imported.id, password: 'import-pw');
      final items = await destCtx.repo.listItems(boxId: imported.id);
      expect(items.single.name, 'doc.txt');
    });

    test('importStagedFileDetailed deduplicates across box, propagates contentSha256, cleans staging files, and skips revision/count bumps', () async {
      final ctx = await createFastTestRepo(prefix: 'tamalock_repo_dup_');
      final repo = ctx.repo;

      final box = await repo.createBox(
        name: 'Dedup Vault',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final payload = List<int>.generate(128, (i) => i);
      final stagedA = File('${ctx.root.path}/photo_a.bin')
        ..writeAsBytesSync(payload);
      final stagedB = File('${ctx.root.path}/photo_b.bin')
        ..writeAsBytesSync(payload);

      final first = await repo.importStagedFileDetailed(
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

      final countAfterFirst = repo.findBox(box.id)?.itemCount;
      final revAfterFirst = repo.metadataRevision(box.id);

      final second = await repo.importStagedFileDetailed(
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
      expect(repo.findBox(box.id)?.itemCount, countAfterFirst);
      expect(repo.metadataRevision(box.id), revAfterFirst);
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
  Future<void> setBoxLabel(String boxId, String name) async {}
  @override
  Future<void> deleteBoxLabel(String boxId) async {}
  @override
  Future<void> syncHostPreferences(HostSyncedPreferences prefs) async {}
  @override
  Future<void> setBlockScreenCapture(bool enabled) async {}
  @override
  Future<void> updateNowPlaying(HostNowPlayingMetadata metadata) async {}
  @override
  Future<void> clearNowPlaying() async {}
}
