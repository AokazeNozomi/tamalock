import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/storage/biometric_seed_store.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/data/repositories/local_vault_repository.dart';
import 'package:tamalock/data/repositories/mock_vault_repository.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/data/services/apple_platform_bridge.dart';
import 'package:tamalock/data/services/preferences_service.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/domain/use_cases/batch_import_use_case.dart';
import 'package:tamalock/domain/use_cases/lock_vault_use_case.dart';
import 'package:tamalock/domain/use_cases/move_and_organize_items_use_case.dart';
import 'package:tamalock/ui/features/box_auth/view_models/create_box_view_model.dart';
import 'package:tamalock/ui/features/box_auth/view_models/unlock_box_view_model.dart';
import 'package:tamalock/ui/features/box_browser/view_models/box_browser_view_model.dart';
import 'package:tamalock/ui/features/box_settings/view_models/box_settings_view_model.dart';
import 'package:tamalock/ui/features/settings/view_models/settings_view_model.dart';
import 'package:tamalock/ui/features/workspace/view_models/workspace_view_model.dart';

import 'helpers/zip_test_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Milestone 2A.1 — Data Repositories & Domain Use Cases', () {
    test('PreferencesRepository persists and clamps all preferences', () async {
      final service = InMemoryPreferencesService();
      final repo = PreferencesRepository(service: service);
      await repo.load();
      expect(repo.preferences.themeMode, ThemeMode.dark);
      expect(repo.preferences.lockOnFold, isTrue);

      await repo.setThemeMode(ThemeMode.light);
      await repo.setLockOnFold(false);
      await repo.setAutoLockOnBackground(false);
      await repo.setDeleteOriginalsByDefault(false);
      await repo.setMangaPagesGridColumns(12); // clamps to 8

      final reloaded = PreferencesRepository(service: service);
      await reloaded.load();
      expect(reloaded.preferences.themeMode, ThemeMode.light);
      expect(reloaded.preferences.lockOnFold, isFalse);
      expect(reloaded.preferences.autoLockOnBackground, isFalse);
      expect(reloaded.preferences.deleteOriginalsByDefault, isFalse);
      expect(reloaded.preferences.mangaPagesGridColumns, 8);
    });

    test(
      'LocalVaultRepository persists CRDT collections, nested folders, and instant Change Password',
      () async {
        final tmp = await Directory.systemTemp.createTemp('tamalock_2a1_');
        addTearDown(() async {
          if (await tmp.exists()) await tmp.delete(recursive: true);
        });

        final store = TamalockBundleStore(
          localRootDir: Directory('${tmp.path}/local'),
          iCloudRootDir: Directory('${tmp.path}/icloud'),
          deviceId: 'test-device-2a1',
          defaultArgon2Params: const Argon2idParams(
            memoryKiB: 1024,
            iterations: 1,
            parallelism: 1,
          ),
        );
        final repo = LocalVaultRepository(
          platformBridge: ApplePlatformBridge(),
          storeOverride: store,
        );
        await repo.initialize();

        final box = await repo.createBox(
          name: 'Study Vault',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'old-password',
        );
        expect(box.isUnlocked, isTrue);

        // Create nested folders & import a staged file
        final rootFolder = await repo.createFolder(
          boxId: box.id,
          name: 'Trips',
        );
        final childFolder = await repo.createFolder(
          boxId: box.id,
          name: 'Kyoto',
          parentFolderId: rootFolder.id,
        );
        final sampleFile = File('${tmp.path}/note.txt')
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

        // Persist CRDT collection & move item into nested folder
        final col = await repo.createCollection(
          boxId: box.id,
          name: 'Favorites',
        );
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

        // Instant Change Password + Storage location move + bundle size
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

        // Lock & re-unlock with new password; verify cached display label and
        // CRDT collection both survive!
        await repo.lockBox(box.id);
        expect(repo.findBox(box.id)?.isUnlocked, isFalse);
        expect(repo.findBox(box.id)?.name, 'Study Vault');

        await repo.unlockBox(boxId: box.id, password: 'new-password-pq');
        expect(repo.collectionsForBox(box.id).single.name, 'Favorites');
        expect(repo.collectionIdsForItem(box.id, item.id), contains(col.id));

        // Verify pure-Dart CBZ cover thumbnail extraction on import
        final pngBytes = Uint8List.fromList(<int>[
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
        final cbzFile = File('${tmp.path}/volume01.cbz')
          ..writeAsBytesSync(buildMinimalTestZip({'001.png': pngBytes}));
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
        expect(await repo.loadThumbnail(box.id, comic.id), pngBytes);

        // Verify deleteFolder tombstones attached subtitles cleanly
        await store.attachSubtitle(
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
      },
    );

    test(
      'LocalVaultRepository.listFolderTree populates recursive previewItemIds capped at 4',
      () async {
        final tmp = await Directory.systemTemp.createTemp('tamalock_previews_');
        addTearDown(() async {
          if (await tmp.exists()) await tmp.delete(recursive: true);
        });

        final store = TamalockBundleStore(
          localRootDir: Directory('${tmp.path}/local'),
          iCloudRootDir: Directory('${tmp.path}/icloud'),
          deviceId: 'test-device-previews',
          defaultArgon2Params: const Argon2idParams(
            memoryKiB: 1024,
            iterations: 1,
            parallelism: 1,
          ),
        );
        final repo = LocalVaultRepository(
          platformBridge: ApplePlatformBridge(),
          storeOverride: store,
        );
        await repo.initialize();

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

        final pngBytes = Uint8List.fromList(<int>[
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

        Future<VaultItem> importComic(String name, String folderId) async {
          final f = File('${tmp.path}/$name')
            ..writeAsBytesSync(buildMinimalTestZip({'001.png': pngBytes}));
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

    test(
      'LocalVaultRepository persists SetManualOrderOp across lock/unlock and builds sort-aware folder previews',
      () async {
        final tmp = await Directory.systemTemp.createTemp('tamalock_manual_order_');
        addTearDown(() async {
          if (await tmp.exists()) await tmp.delete(recursive: true);
        });

        final localDir = Directory('${tmp.path}/local');
        final iCloudDir = Directory('${tmp.path}/icloud');
        final store = TamalockBundleStore(
          localRootDir: localDir,
          iCloudRootDir: iCloudDir,
          deviceId: 'test-device-order',
          defaultArgon2Params: const Argon2idParams(
            memoryKiB: 1024,
            iterations: 1,
            parallelism: 1,
          ),
        );
        final repo = LocalVaultRepository(
          platformBridge: ApplePlatformBridge(),
          storeOverride: store,
        );
        await repo.initialize();

        final box = await repo.createBox(
          name: 'Sort Vault',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        final folder = await repo.createFolder(boxId: box.id, name: 'Album');

        final pngBytes = Uint8List.fromList(<int>[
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

        Future<VaultItem> importComic(String name, {int extraPadBytes = 0}) async {
          final entries = <String, Uint8List>{
            '001.png': pngBytes,
            if (extraPadBytes > 0) 'pad.txt': Uint8List(extraPadBytes),
          };
          final f = File('${tmp.path}/$name')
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

        // Oldest, name middle, largest size
        final bravo = await importComic('Bravo.cbz', extraPadBytes: 512);
        // Middle age, name first, smallest size
        final alpha = await importComic('Alpha.cbz');
        // Newest, name last, medium size
        final charlie = await importComic('Charlie.cbz', extraPadBytes: 128);

        expect(
          (await repo.listFolderTree(box.id, sortMode: BrowserSortMode.newest))
              .single
              .previewItemIds
              .first,
          charlie.id,
        );
        expect(
          (await repo.listFolderTree(box.id, sortMode: BrowserSortMode.oldest))
              .single
              .previewItemIds
              .first,
          bravo.id,
        );
        expect(
          (await repo.listFolderTree(box.id, sortMode: BrowserSortMode.nameAsc))
              .single
              .previewItemIds
              .first,
          alpha.id,
        );
        expect(
          (await repo.listFolderTree(box.id, sortMode: BrowserSortMode.nameDesc))
              .single
              .previewItemIds
              .first,
          charlie.id,
        );
        expect(
          (await repo.listFolderTree(box.id, sortMode: BrowserSortMode.largest))
              .single
              .previewItemIds
              .first,
          bravo.id,
        );

        // Persist manual order (with a duplicate id to verify deduplication)
        await repo.setManualOrder(
          boxId: box.id,
          parentFolderId: folder.id,
          orderedIds: [alpha.id, charlie.id, bravo.id, alpha.id],
        );
        expect(
          repo.manualOrderForFolder(box.id, folder.id),
          [alpha.id, charlie.id, bravo.id],
        );
        expect(
          (await repo.listFolderTree(box.id, sortMode: BrowserSortMode.manual))
              .single
              .previewItemIds,
          [alpha.id, charlie.id, bravo.id],
        );

        // Lock, reload into a fresh store/repository instance, and unlock
        await repo.lockBox(box.id);
        final reloadedStore = TamalockBundleStore(
          localRootDir: localDir,
          iCloudRootDir: iCloudDir,
          deviceId: 'test-device-order',
          defaultArgon2Params: const Argon2idParams(
            memoryKiB: 1024,
            iterations: 1,
            parallelism: 1,
          ),
        );
        final reloadedRepo = LocalVaultRepository(
          platformBridge: ApplePlatformBridge(),
          storeOverride: reloadedStore,
        );
        await reloadedRepo.initialize();
        await reloadedRepo.unlockBox(boxId: box.id, password: 'pw');

        expect(
          reloadedRepo.manualOrderForFolder(box.id, folder.id),
          [alpha.id, charlie.id, bravo.id],
        );
        expect(
          (await reloadedRepo.listFolderTree(
            box.id,
            sortMode: BrowserSortMode.manual,
          )).single.previewItemIds,
          [alpha.id, charlie.id, bravo.id],
        );

        // Reorder via BoxBrowserViewModel inside the folder
        final prefs = PreferencesRepository(service: InMemoryPreferencesService());
        await prefs.load();
        final vm = BoxBrowserViewModel(
          vaultRepository: reloadedRepo,
          preferencesRepository: prefs,
          batchImportUseCase: BatchImportUseCase(vaultRepository: reloadedRepo),
          moveAndOrganizeUseCase: MoveAndOrganizeItemsUseCase(
            vaultRepository: reloadedRepo,
          ),
          boxId: box.id,
        );
        addTearDown(vm.dispose);
        await vm.load();
        vm.openFolder(vm.visibleItems.singleWhere((i) => i.id == folder.id));
        await vm.load();
        // Starts in `newest` order: [charlie, alpha, bravo].
        expect(vm.visibleItems.map((i) => i.id).toList(), [
          charlie.id,
          alpha.id,
          bravo.id,
        ]);
        // Reordering from `newest` switches to `manual`: dragging bravo onto
        // alpha moves bravo into alpha's slot -> [charlie, bravo, alpha].
        await vm.reorderItem(draggedId: bravo.id, targetId: alpha.id);
        expect(vm.state.sortMode, BrowserSortMode.manual);
        expect(vm.visibleItems.map((i) => i.id).toList(), [
          charlie.id,
          bravo.id,
          alpha.id,
        ]);
        expect(
          vm.state.folderTree.single.previewItemIds.first,
          charlie.id,
        );

        await vm.moveItemToFront(alpha.id);
        expect(vm.visibleItems.map((i) => i.id).toList(), [
          alpha.id,
          charlie.id,
          bravo.id,
        ]);
        expect(
          vm.state.folderTree.single.previewItemIds.first,
          alpha.id,
        );

        await vm.reorderItem(draggedId: bravo.id, targetId: alpha.id);
        expect(vm.visibleItems.map((i) => i.id).toList(), [
          bravo.id,
          alpha.id,
          charlie.id,
        ]);
        expect(
          vm.state.folderTree.single.previewItemIds.first,
          bravo.id,
        );
      },
    );

    test(
      'TamalockBundleStore supports biometricOnly creation without a password',
      () async {
        final tmp = await Directory.systemTemp.createTemp('tamalock_bio_only_');
        addTearDown(() async {
          if (await tmp.exists()) await tmp.delete(recursive: true);
        });

        final bioStore = InMemoryBiometricPqSeedStore();
        final store = TamalockBundleStore(
          localRootDir: Directory('${tmp.path}/local'),
          iCloudRootDir: Directory('${tmp.path}/icloud'),
          deviceId: 'test-bio-device',
          biometricStore: bioStore,
          defaultArgon2Params: const Argon2idParams(
            memoryKiB: 1024,
            iterations: 1,
            parallelism: 1,
          ),
        );
        final created = await store.createBox(
          name: 'Face ID Only',
          password: null,
          enableBiometricPq: true,
        );
        expect(store.isUnlocked(created.boxId), isTrue);
        expect(created.manifest.hasBiometricPqSlot, isTrue);

        store.lockBox(created.boxId);
        expect(store.isUnlocked(created.boxId), isFalse);
        final unlocked = await store.unlockWithBiometric(
          boxId: created.boxId,
          reason: 'Test biometric unlock',
        );
        expect(store.isUnlocked(unlocked.boxId), isTrue);
      },
    );

    test(
      'ApplePlatformBridge isolates event handlers by MethodChannel name',
      () async {
        final chA = MethodChannel('com.aokazenozomi.tamalock/test_a_${DateTime.now().microsecondsSinceEpoch}');
        final chB = MethodChannel('com.aokazenozomi.tamalock/test_b_${DateTime.now().microsecondsSinceEpoch}');
        final bridgeA = ApplePlatformBridge(channel: chA);
        final bridgeB = ApplePlatformBridge(channel: chB);
        var aCount = 0;
        var bCount = 0;
        bridgeA.setVaultStateChangedHandler(() => aCount++);
        bridgeB.setVaultStateChangedHandler(() => bCount++);

        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              chA.name,
              const StandardMethodCodec().encodeMethodCall(
                const MethodCall('vaultStateChanged'),
              ),
              (_) {},
            );
        expect(aCount, 1);
        expect(bCount, 0);
      },
    );

    test(
      'MoveAndOrganizeItemsUseCase blocks folder cycles (self & descendant)',
      () async {
        final repo = MockVaultRepository(seeded: true);
        await repo.initialize();
        final useCase = MoveAndOrganizeItemsUseCase(vaultRepository: repo);

        // folder-trips -> folder-kyoto
        await expectLater(
          useCase.moveItems(
            boxId: 'box-manga',
            itemIds: ['folder-trips'],
            targetFolderId: 'folder-trips',
          ),
          throwsStateError,
        );
        await expectLater(
          useCase.moveItems(
            boxId: 'box-manga',
            itemIds: ['folder-trips'],
            targetFolderId: 'folder-kyoto',
          ),
          throwsStateError,
        );

        // Valid move: photo into folder-kyoto
        await useCase.moveItems(
          boxId: 'box-manga',
          itemIds: ['item-photo-1'],
          targetFolderId: 'folder-kyoto',
        );
        final inKyoto = await repo.listItems(
          boxId: 'box-manga',
          parentFolderId: 'folder-kyoto',
        );
        expect(inKyoto.any((i) => i.id == 'item-photo-1'), isTrue);
      },
    );

    test(
      'BatchImportUseCase keeps encrypted items on Cancel and aborts on LockVaultUseCase',
      () async {
        final repo = _SlowMockVaultRepository();
        await repo.initialize();
        final batchImport = BatchImportUseCase(vaultRepository: repo);
        final lockUseCase = LockVaultUseCase(
          vaultRepository: repo,
          batchImport: batchImport,
        );

        final files = List.generate(
          5,
          (i) => StagedImportFile(
            path: '/mock/f$i.jpg',
            name: 'f$i.jpg',
            kind: VaultItemKind.photo,
            mimeType: 'image/jpeg',
          ),
        );

        // 1. Cancel after first item completes -> keeps already-encrypted items
        final firstDone = Completer<void>();
        final secondGate = Completer<void>();
        repo.onBeforeItem = (index) async {
          if (index == 1) {
            firstDone.complete();
            await secondGate.future;
          }
        };
        final cancelFuture = batchImport.importFiles(
          boxId: 'box-manga',
          files: files,
        );
        await firstDone.future;
        batchImport.cancel();
        secondGate.complete();
        final cancelResult = await cancelFuture;
        expect(cancelResult.importedItems.length, greaterThanOrEqualTo(1));
        expect(cancelResult.importedItems.length, lessThan(5));
        expect(batchImport.progress.value, isNull);

        // 2. Lock box mid-import -> aborts immediately and locks vault
        final lockStarted = Completer<void>();
        final lockGate = Completer<void>();
        repo.resetCounter();
        repo.onBeforeItem = (index) async {
          if (index == 1) {
            lockStarted.complete();
            await lockGate.future;
          }
        };
        final lockFuture = batchImport.importFiles(
          boxId: 'box-manga',
          files: files,
        );
        await lockStarted.future;
        await lockUseCase.lockBox('box-manga');
        lockGate.complete();
        await lockFuture;
        expect(batchImport.progress.value, isNull);
        expect(repo.findBox('box-manga')?.isUnlocked, isFalse);
      },
    );
  });

  group('Milestone 2A.3–2A.5 — Feature ViewModels', () {
    test('CreateBoxViewModel validates and creates a new PQ v2 box', () async {
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      final vm = CreateBoxViewModel(vaultRepository: repo);
      addTearDown(vm.dispose);

      expect(await vm.submit(name: '', password: ''), isNull);
      expect(vm.state.errorMessage, isNotNull);

      final created = await vm.submit(name: 'Travel', password: 'secret');
      expect(created, isNotNull);
      expect(created!.name, 'Travel');
      expect(created.isUnlocked, isTrue);
    });

    test('UnlockBoxViewModel rejects wrong password and unlocks with correct one', () async {
      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      final locked = repo.boxes.firstWhere((b) => !b.isUnlocked);
      final vm = UnlockBoxViewModel(vaultRepository: repo, box: locked);
      addTearDown(vm.dispose);

      expect(await vm.unlockWithPassword('wrong-pw'), isNull);
      expect(vm.state.errorMessage, isNotNull);

      final unlocked = await vm.unlockWithPassword('demo123');
      expect(unlocked, isNotNull);
      expect(unlocked!.isUnlocked, isTrue);
    });

    test('BoxBrowserViewModel navigates nested folders, multi-selects, and moves', () async {
      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      await prefs.load();
      final batchImport = BatchImportUseCase(vaultRepository: repo);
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

      // Multi-select + toggle collection
      final media = vm.visibleItems.firstWhere((i) => !i.isFolder);
      vm.toggleSelection(media.id);
      expect(vm.state.isSelectionMode, isTrue);
      await vm.createCollection('Archive');
      final col = vm.state.collections.firstWhere((c) => c.name == 'Archive');
      await vm.toggleCollectionForSelected(col.id);
      expect(repo.collectionIdsForItem('box-manga', media.id), contains(col.id));
      vm.clearSelection();
      expect(vm.state.isSelectionMode, isFalse);
    });

    test('SettingsViewModel & BoxSettingsViewModel mutate preferences and box policies', () async {
      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      await prefs.load();

      final settingsVm = SettingsViewModel(
        preferencesRepository: prefs,
        vaultRepository: repo,
      );
      addTearDown(settingsVm.dispose);
      await settingsVm.setThemeMode(ThemeMode.light);
      await settingsVm.setLockOnFold(false);
      expect(settingsVm.preferences.themeMode, ThemeMode.light);
      expect(settingsVm.preferences.lockOnFold, isFalse);

      final boxVm = BoxSettingsViewModel(
        vaultRepository: repo,
        initialBox: repo.boxes.first,
      );
      addTearDown(boxVm.dispose);
      expect(await boxVm.renameBox('Renamed Vault'), isTrue);
      expect(boxVm.state.box.name, 'Renamed Vault');
      expect(
        await boxVm.changePassword(
          currentPassword: 'demo123',
          newPassword: 'next-password',
          confirmPassword: 'next-password',
        ),
        isNull,
      );
    });

    test('WorkspaceViewModel switches boxes, settings destination, and locks all', () async {
      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      final batchImport = BatchImportUseCase(vaultRepository: repo);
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
  });
}

class _SlowMockVaultRepository extends MockVaultRepository {
  int _callCount = 0;
  Future<void> Function(int index)? onBeforeItem;

  void resetCounter() => _callCount = 0;

  @override
  Future<VaultItem> importStagedFile({
    required String boxId,
    required StagedImportFile file,
    String? parentFolderId,
    bool deferRefresh = false,
  }) async {
    final idx = _callCount++;
    if (onBeforeItem != null) {
      await onBeforeItem!(idx);
    }
    return super.importStagedFile(
      boxId: boxId,
      file: file,
      parentFolderId: parentFolderId,
      deferRefresh: deferRefresh,
    );
  }
}
