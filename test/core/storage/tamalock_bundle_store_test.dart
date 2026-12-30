import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/chunked_cipher_v2.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/crypto/vault_manifest.dart';
import 'package:tamalock/core/crypto/vault_uuid.dart';
import 'package:tamalock/core/storage/export_filename_sanitizer.dart';
import 'package:tamalock/core/storage/biometric_seed_store.dart';
import 'package:tamalock/core/storage/bundle_paths.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/core/storage/vault_blob_repository.dart';
import 'package:tamalock/core/vault/metadata_log.dart';
import 'package:tamalock/core/vault/vault_index.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/vault_comic_service.dart';
import 'package:tamalock/features/vault/vault_items_service.dart';
import 'package:tamalock/features/vault/vault_media_data_service.dart';
import 'package:tamalock/features/vault/vault_providers.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock_native_ffi/tamalock_native_ffi.dart';

import '../../fakes/in_memory_preferences_service.dart';
import '../../fakes/test_media_fixtures.dart';
import '../../fakes/test_vault_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TamalockBundleStore Lifecycle & Zero-Plaintext Audit', () {
    test('full lifecycle, instant changePassword, RAM search & wipe', () async {
      final ctx = await createFastTestStore(
        prefix: 'tml2_store_',
        deviceId: 'device-test-mac',
      );
      final store = ctx.store;

      final session = await store.createBox(
        name: 'TOP_SECRET_BOX_NAME',
        password: 'initial-password-123',
        enableBiometricPq: true,
      );
      final boxId = session.boxId;

      final parentFolder = await store.createFolder(
        boxId: boxId,
        name: 'SECRET_KYOTO_FOLDER',
      );
      final nestedFolder = await store.createFolder(
        boxId: boxId,
        name: 'NESTED_ARASHIYAMA_SHRINE',
        parentFolderId: parentFolder.id,
      );

      final mediaBytes = Uint8List.fromList(
        utf8.encode('RAW_MEDIA_SENTINEL_BYTES_' * 4000),
      );
      final thumbBytes = Uint8List.fromList(
        utf8.encode('SECRET_THUMB_SENTINEL_PNG_DATA'),
      );
      final item = (await store.importBytesChecked(
        boxId: boxId,
        bytes: mediaBytes,
        name: 'MY_SECRET_MANGA_VOL1.cbz',
        kind: VaultItemKind.comic,
        mimeType: 'application/vnd.comicbook+zip',
        parentFolderId: nestedFolder.id,
        thumbnailBytes: thumbBytes,
      )).record;

      final col = await store.upsertCollection(
        boxId: boxId,
        name: 'PRIVATE_COLLECTION_FAVES',
      );
      await store.setItemsCollections(
        boxId: boxId,
        itemCollectionIds: {
          item.id: {col.id},
        },
      );
      await store.upsertPageBookmark(
        boxId: boxId,
        itemId: item.id,
        pageIndex: 42,
        chapterLabel: 'Chapter 5',
        note: 'CHAPTER_5_SPOILER_NOTE',
      );
      await store.setWideSpreadOverride(
        boxId: boxId,
        itemId: item.id,
        pageIndex: 43,
        isWideSpread: true,
      );
      await store.upsertClipBookmark(
        boxId: boxId,
        itemId: item.id,
        startMs: 12000,
        endMs: 45000,
        label: 'A_TO_B_SECRET_CLIP',
        isLooping: true,
      );
      final sub = await store.attachSubtitle(
        boxId: boxId,
        itemId: item.id,
        subtitleBytes: Uint8List.fromList(
          utf8.encode(
            'WEBVTT\n\n00:00.000 --> 00:03.000\nSECRET_SUBTITLE_TRACK_TEXT\n',
          ),
        ),
        label: 'Japanese Fansub Track',
        languageCode: 'ja',
        format: 'vtt',
      );

      expect(session.index.search('MANGA_VOL1').items.length, 1);
      expect(session.index.search('COLLECTION_FAVES').items.length, 1);
      expect(session.index.search('SPOILER_NOTE').items.length, 1);
      expect(session.index.search('ARASHIYAMA').folders.length, 1);
      expect(session.index.wideSpreadPagesForItem(item.id), {43});

      expect(
        await store.readThumbnail(boxId: boxId, itemId: item.id),
        thumbBytes,
      );
      expect(
        utf8.decode(
          await store.readSubtitleBytes(boxId: boxId, subId: sub.subId),
        ),
        contains('SECRET_SUBTITLE_TRACK_TEXT'),
      );

      final blobFile = File('${session.bundleDir.path}/items/${item.id}.tmi');
      final blobBefore = await blobFile.readAsBytes();
      await store.changePassword(
        boxId: boxId,
        currentPassword: 'initial-password-123',
        newPassword: 'rotated-pq-password-456',
        argon2Params: Argon2idParams.testing,
      );
      expect(await blobFile.readAsBytes(), blobBefore);

      final indexRef = session.index;
      final thumbCacheRef = session.thumbCache;
      store.lockBox(boxId);
      expect(store.isUnlocked(boxId), isFalse);
      expect(indexRef.allItems, isEmpty);
      expect(indexRef.allFolders, isEmpty);
      expect(thumbCacheRef.length, 0);

      await expectLater(
        store.unlockWithPassword(
          boxId: boxId,
          password: 'initial-password-123',
        ),
        throwsA(isA<VaultCryptoException>()),
      );
      final unlockedByPw = await store.unlockWithPassword(
        boxId: boxId,
        password: 'rotated-pq-password-456',
      );
      expect(unlockedByPw.header.name, 'TOP_SECRET_BOX_NAME');
      expect(
        await store.readItemBytes(boxId: boxId, itemId: item.id),
        mediaBytes,
      );

      store.lockBox(boxId);
      final unlockedByBio = await store.unlockWithBiometric(boxId: boxId);
      expect(unlockedByBio.header.name, 'TOP_SECRET_BOX_NAME');
      expect(unlockedByBio.index.allItems.length, 1);

      const sentinels = [
        'TOP_SECRET_BOX_NAME',
        'SECRET_KYOTO_FOLDER',
        'NESTED_ARASHIYAMA_SHRINE',
        'MY_SECRET_MANGA_VOL1',
        'PRIVATE_COLLECTION_FAVES',
        'CHAPTER_5_SPOILER_NOTE',
        'A_TO_B_SECRET_CLIP',
        'SECRET_SUBTITLE_TRACK_TEXT',
        'SECRET_THUMB_SENTINEL_PNG_DATA',
        'RAW_MEDIA_SENTINEL_BYTES',
        'Japanese Fansub Track',
      ];
      await for (final entity in unlockedByBio.bundleDir.list(
        recursive: true,
      )) {
        final pathStr = entity.path;
        for (final s in sentinels) {
          expect(
            pathStr.contains(s),
            isFalse,
            reason: 'Plaintext sentinel "$s" leaked in path: $pathStr',
          );
        }
        if (entity is File) {
          final raw = await entity.readAsBytes();
          final latin1Text = latin1.decode(raw);
          for (final s in sentinels) {
            expect(
              latin1Text.contains(s),
              isFalse,
              reason: 'Plaintext sentinel "$s" leaked in file bytes: $pathStr',
            );
          }
        }
      }
    });

    test('supports generic Synced Folder storage root', () async {
      final root = await Directory.systemTemp.createTemp('tamalock_sync_');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });
      final localDir = Directory('${root.path}/local');
      final syncedDir = Directory('${root.path}/syncthing');
      final store = TamalockBundleStore(
        localRootDir: localDir,
        syncedRootDir: syncedDir,
        deviceId: PqCrypto.generateUuidV4(),
        defaultArgon2Params: Argon2idParams.testing,
      );
      final session = await store.createBox(
        name: 'Cross OS Vault',
        password: 'password123',
        storageLocation: StorageMode.syncedFolder,
      );
      expect(
        ExportFilenameSanitizer.isPathInsideRoot(
          session.bundleDir.path,
          syncedDir.path,
        ),
        isTrue,
      );

      final manifests = await store.listManifests();
      expect(manifests.map((m) => m.boxId), contains(session.boxId));

      store.updateSyncedRootDir(null);
      expect(await store.listManifests(), isEmpty);
      expect(await session.bundleDir.exists(), isTrue);
    });

    test('multi-OS Synced Folder round-trip: Device A -> Device B -> CRDT merge + zero plaintext', () async {
      final root = await Directory.systemTemp.createTemp('tamalock_xplat_');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });
      final syncedDir = Directory('${root.path}/synced_vaults');
      final localA = Directory('${root.path}/local_apple');
      final localB = Directory('${root.path}/local_desktop');
      final staging = Directory('${root.path}/staging');
      await staging.create(recursive: true);

      final storeA = TamalockBundleStore(
        localRootDir: localA,
        syncedRootDir: syncedDir,
        deviceId: PqCrypto.generateUuidV4(),
        defaultArgon2Params: Argon2idParams.testing,
      );
      final containerA = ProviderContainer.test(
        overrides: [
          vaultStoreOverrideProvider.overrideWithValue(storeA),
          platformBridgeProvider.overrideWithValue(
            TestVaultPlatformBridge(root),
          ),
          preferencesStoreProvider.overrideWithValue(
            InMemoryPreferencesService(),
          ),
          renderCacheEvictorProvider.overrideWithValue(() {}),
        ],
      );
      final catalogA = containerA.read(boxCatalogControllerProvider.notifier);
      final itemsA = containerA.read(vaultItemsServiceProvider);
      final mediaA = containerA.read(vaultMediaDataServiceProvider);
      final comicsA = containerA.read(vaultComicServiceProvider);
      await catalogA.initialize();

      final box = await catalogA.createBox(
        name: 'Portable Synced Box',
        unlockPolicy: UnlockPolicy.passwordOnly,
        storageMode: StorageMode.syncedFolder,
        password: 'portable-secret-password',
      );
      final folder = await itemsA.createFolder(
        boxId: box.id,
        name: 'Kyoto Secret Folder',
      );
      final collection = await itemsA.createCollection(
        boxId: box.id,
        name: 'Favorites',
      );

      final pngBytes = encodeRgbaToPng(
        width: 2,
        height: 2,
        rgba: Uint8List.fromList([
          255,
          0,
          0,
          255,
          0,
          255,
          0,
          255,
          0,
          0,
          255,
          255,
          255,
          255,
          255,
          255,
        ]),
      );
      final cbzFile = File('${staging.path}/Vol01.cbz');
      await cbzFile.writeAsBytes(
        buildMinimalTestZip({'001.png': pngBytes, '002.png': pngBytes}),
      );
      final pdfFile = File('${staging.path}/Manual.pdf');
      await pdfFile.writeAsBytes(buildMinimalValidPdfBytes());
      final videoFile = File('${staging.path}/Clip.mkv');
      await videoFile.writeAsBytes(Uint8List.fromList(List.filled(4096, 0x42)));

      final cbzItem = await itemsA.importStagedFile(
        boxId: box.id,
        parentFolderId: folder.id,
        file: StagedImportFile(
          path: cbzFile.path,
          name: 'SecretManga_Vol01.cbz',
          kind: VaultItemKind.comic,
          mimeType: 'application/vnd.comicbook+zip',
        ),
      );
      final pdfItem = await itemsA.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: pdfFile.path,
          name: 'ConfidentialDoc.pdf',
          kind: VaultItemKind.comic,
          mimeType: 'application/pdf',
        ),
      );
      final videoItem = await itemsA.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: videoFile.path,
          name: 'PrivateMovie.mkv',
          kind: VaultItemKind.video,
          mimeType: 'video/x-matroska',
          durationSeconds: 120.0,
        ),
      );

      await itemsA.setItemsInCollection(
        boxId: box.id,
        itemIds: [cbzItem.id, pdfItem.id],
        collectionId: collection.id,
        member: true,
      );
      await comicsA.upsertPageBookmark(
        boxId: box.id,
        itemId: cbzItem.id,
        pageIndex: 1,
        chapterLabel: 'Chapter 1',
      );
      await comicsA.setWideSpreadOverride(
        boxId: box.id,
        itemId: cbzItem.id,
        pageIndex: 0,
        isWideSpread: true,
      );
      await mediaA.upsertClipBookmark(
        boxId: box.id,
        itemId: videoItem.id,
        startMs: 10000,
        endMs: 25000,
        label: 'Intro Loop',
        isLooping: true,
      );

      final storeB = TamalockBundleStore(
        localRootDir: localB,
        syncedRootDir: syncedDir,
        deviceId: PqCrypto.generateUuidV4(),
        defaultArgon2Params: Argon2idParams.testing,
      );
      final containerB = ProviderContainer.test(
        overrides: [
          vaultStoreOverrideProvider.overrideWithValue(storeB),
          platformBridgeProvider.overrideWithValue(
            TestVaultPlatformBridge(root),
          ),
          preferencesStoreProvider.overrideWithValue(
            InMemoryPreferencesService(),
          ),
          renderCacheEvictorProvider.overrideWithValue(() {}),
        ],
      );
      final catalogB = containerB.read(boxCatalogControllerProvider.notifier);
      final itemsB = containerB.read(vaultItemsServiceProvider);
      final mediaB = containerB.read(vaultMediaDataServiceProvider);
      final comicsB = containerB.read(vaultComicServiceProvider);
      await catalogB.initialize();

      expect(
        containerB.read(vaultBoxesProvider).map((b) => b.id),
        contains(box.id),
      );
      await catalogB.unlockBox(
        boxId: box.id,
        password: 'portable-secret-password',
      );

      final rootItemsB = await itemsB.listItems(boxId: box.id);
      expect(rootItemsB.any((i) => i.name == 'Kyoto Secret Folder'), isTrue);
      expect(rootItemsB.any((i) => i.name == 'ConfidentialDoc.pdf'), isTrue);
      expect(rootItemsB.any((i) => i.name == 'PrivateMovie.mkv'), isTrue);

      final folderItemsB = await itemsB.listItems(
        boxId: box.id,
        parentFolderId: folder.id,
      );
      expect(folderItemsB.single.name, 'SecretManga_Vol01.cbz');

      final cbzSession = await comicsB.openComicSession(
        boxId: box.id,
        itemId: cbzItem.id,
      );
      expect(cbzSession.pageCount, 2);
      final page0 = await comicsB.readComicPage(
        sessionId: cbzSession.sessionId,
        pageIndex: 0,
      );
      expect(page0, pngBytes);
      await comicsB.closeComicSession(cbzSession.sessionId);

      expect(
        comicsB.pageBookmarksForItem(box.id, cbzItem.id).single.pageIndex,
        1,
      );
      expect(comicsB.wideSpreadPagesForItem(box.id, cbzItem.id), contains(0));
      expect(
        mediaB.clipBookmarksForItem(box.id, videoItem.id).single.label,
        'Intro Loop',
      );

      final folderFromB = await itemsB.createFolder(
        boxId: box.id,
        name: 'Linux Synced Note',
      );
      await storeA.syncMetadataLogs(box.id);
      final syncedRootA = await itemsA.listItems(boxId: box.id);
      expect(
        syncedRootA.any(
          (i) => i.id == folderFromB.id && i.name == 'Linux Synced Note',
        ),
        isTrue,
      );

      const forbiddenStrings = [
        'Portable Synced Box',
        'Kyoto Secret Folder',
        'SecretManga_Vol01',
        'ConfidentialDoc',
        'PrivateMovie',
        'Intro Loop',
        'Linux Synced Note',
        'Favorites',
      ];
      await for (final entity in syncedDir.list(recursive: true)) {
        for (final secret in forbiddenStrings) {
          expect(
            entity.path.contains(secret),
            isFalse,
            reason: 'Plaintext "$secret" leaked into path ${entity.path}',
          );
        }
        if (entity is File) {
          final raw = await entity.readAsBytes();
          final latin = latin1.decode(raw, allowInvalid: true);
          for (final secret in forbiddenStrings) {
            expect(
              latin.contains(secret),
              isFalse,
              reason: 'Plaintext "$secret" leaked into ${entity.path}',
            );
          }
        }
      }
    });

    test('supports biometricOnly creation without a password', () async {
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
        defaultArgon2Params: Argon2idParams.testing,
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
    });

    test(
      'setBiometricEnabled(false) refuses to brick biometricOnly boxes',
      () async {
        final tmp = await Directory.systemTemp.createTemp(
          'tamalock_bio_guard_',
        );
        addTearDown(() async {
          if (await tmp.exists()) await tmp.delete(recursive: true);
        });
        final store = TamalockBundleStore(
          localRootDir: tmp,
          deviceId: 'sec-test-device',
          biometricStore: InMemoryBiometricPqSeedStore(),
          defaultArgon2Params: Argon2idParams.testing,
        );
        final bioOnly = await store.createBox(
          name: 'Bio Only',
          enableBiometricPq: true,
        );
        await expectLater(
          store.setBiometricEnabled(boxId: bioOnly.boxId, enabled: false),
          throwsA(isA<VaultCryptoException>()),
        );
      },
    );

    test(
      'cross-box biometricAccount spoofing is blocked on unlock and delete',
      () async {
        final tmp = await Directory.systemTemp.createTemp(
          'tamalock_bio_spoof_',
        );
        addTearDown(() async {
          if (await tmp.exists()) await tmp.delete(recursive: true);
        });
        final store = TamalockBundleStore(
          localRootDir: tmp,
          deviceId: 'sec-test-device',
          biometricStore: InMemoryBiometricPqSeedStore(),
          defaultArgon2Params: Argon2idParams.testing,
        );

        final victim = await store.createBox(
          name: 'Victim Vault',
          password: 'victim-password',
          enableBiometricPq: true,
        );
        final attacker = await store.createBox(
          name: 'Attacker Vault',
          password: 'attacker-password',
          enableBiometricPq: true,
        );

        final victimManifestFile = File(
          '${tmp.path}/${victim.boxId}.tamalock/manifest.tml',
        );
        final victimJson = jsonDecode(
          await victimManifestFile.readAsString(),
        ) as Map<String, dynamic>;
        final victimBioSlot = (victimJson['slots'] as List)
            .cast<Map<String, dynamic>>()
            .firstWhere((s) => s['kind'] == 'hybrid_mlkem1024_x25519');
        final victimBioAccount = victimBioSlot['biometricAccount'] as String;

        final attackerManifestFile = File(
          '${tmp.path}/${attacker.boxId}.tamalock/manifest.tml',
        );
        final attackerJson = jsonDecode(
          await attackerManifestFile.readAsString(),
        ) as Map<String, dynamic>;
        for (final slot
            in (attackerJson['slots'] as List).cast<Map<String, dynamic>>()) {
          if (slot['kind'] == 'hybrid_mlkem1024_x25519') {
            slot['biometricAccount'] = victimBioAccount;
          }
        }
        await attackerManifestFile.writeAsString(jsonEncode(attackerJson));

        store.lockAllBoxes();

        await expectLater(
          store.unlockWithBiometric(boxId: attacker.boxId),
          throwsA(isA<VaultCryptoException>()),
        );

        await store.deleteBox(attacker.boxId);
        final unlockedVictim = await store.unlockWithBiometric(
          boxId: victim.boxId,
        );
        expect(unlockedVictim.header.name, 'Victim Vault');
      },
    );

    test(
      'openExistingBox rejects boxId collisions and symlink escapes',
      () async {
        final ctx = await createFastTestStore(prefix: 'tamalock_open_sec_');
        final store = ctx.store;
        final existing = await store.createBox(
          name: 'Original Box',
          password: 'pw',
        );
        final existingBundle = Directory(
          '${ctx.root.path}/local/${existing.boxId}.tamalock',
        );

        await expectLater(
          store.openExistingBox(
            sourceBundleDir: existingBundle,
            storageLocation: StorageMode.local,
          ),
          throwsA(isA<VaultCryptoException>()),
        );

        final evilDir = Directory('${ctx.root.path}/evil.tamalock');
        await evilDir.create();
        final evilManifest = Map<String, dynamic>.from(
          jsonDecode(
            await File('${existingBundle.path}/manifest.tml').readAsString(),
          ) as Map,
        );
        evilManifest['boxId'] = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
        await File('${evilDir.path}/manifest.tml')
            .writeAsString(jsonEncode(evilManifest));
        await Link('${evilDir.path}/items').create(ctx.root.path);

        await expectLater(
          store.openExistingBox(
            sourceBundleDir: evilDir,
            storageLocation: StorageMode.local,
          ),
          throwsA(isA<VaultCryptoException>()),
        );
      },
    );

    test(
      'blocks path-traversal IDs and cleans descendant blobs on deleteFolder',
      () async {
        expect(
          () => VaultUuid.requireSafeId('../escape', fieldName: 'boxId'),
          throwsA(isA<VaultCryptoException>()),
        );
        expect(
          () => VaultUuid.requireSafeId('dir/sub', fieldName: 'itemId'),
          throwsA(isA<VaultCryptoException>()),
        );

        final ctx = await createFastTestStore(
          prefix: 'tml2_del_',
          deviceId: 'del-test-dev',
        );
        final store = ctx.store;
        final session = await store.createBox(name: 'Cleanup', password: 'pw');
        final parent = await store.createFolder(
          boxId: session.boxId,
          name: 'Parent',
        );
        final child = await store.createFolder(
          boxId: session.boxId,
          name: 'Child',
          parentFolderId: parent.id,
        );
        final item = (await store.importBytesChecked(
          boxId: session.boxId,
          bytes: Uint8List.fromList([1, 2, 3, 4]),
          name: 'nested.bin',
          kind: VaultItemKind.file,
          mimeType: 'application/octet-stream',
          parentFolderId: child.id,
          thumbnailBytes: Uint8List.fromList([9, 8, 7]),
        )).record;
        final sub = await store.attachSubtitle(
          boxId: session.boxId,
          itemId: item.id,
          subtitleBytes: Uint8List.fromList(utf8.encode('WEBVTT\n')),
          label: 'EN',
          languageCode: 'en',
          format: 'vtt',
        );

        await store.deleteItems(boxId: session.boxId, itemIds: [parent.id]);
        expect(session.index.allFolders, isEmpty);
        expect(session.index.allItems, isEmpty);
        expect(
          await store.paths.itemFile(session.bundleDir, item.id).exists(),
          isFalse,
        );
        expect(
          await store.paths.thumbFile(session.bundleDir, item.id).exists(),
          isFalse,
        );
        expect(
          await store.paths.subFile(session.bundleDir, sub.subId).exists(),
          isFalse,
        );
      },
    );

    test('moveItems/moveFolders and deleteItems/deleteFolders batch folder+item ops cleanly', () async {
      final ctx = await createFastTestStore(
        prefix: 'tml2_batch_',
        deviceId: 'batch-dev',
      );
      final store = ctx.store;
      final session = await store.createBox(
        name: 'Batch Box',
        password: 'batch-password',
      );
      final target = await store.createFolder(
        boxId: session.boxId,
        name: 'Target',
      );
      final f1 = await store.createFolder(
        boxId: session.boxId,
        name: 'Folder 1',
      );
      final f2 = await store.createFolder(
        boxId: session.boxId,
        name: 'Folder 2',
      );
      final i1 = (await store.importBytesChecked(
        boxId: session.boxId,
        bytes: Uint8List.fromList([1, 2, 3]),
        name: 'a.bin',
        kind: VaultItemKind.file,
        mimeType: 'application/octet-stream',
      )).record;
      final nestedItem = (await store.importBytesChecked(
        boxId: session.boxId,
        bytes: Uint8List.fromList([4, 5, 6]),
        name: 'nested.bin',
        kind: VaultItemKind.file,
        mimeType: 'application/octet-stream',
        parentFolderId: f1.id,
      )).record;

      await store.moveItems(
        boxId: session.boxId,
        itemIds: [f1.id, f2.id, i1.id],
        newParentFolderId: target.id,
      );
      expect(session.index.folderById(f1.id)?.parentFolderId, target.id);
      expect(session.index.folderById(f2.id)?.parentFolderId, target.id);
      expect(session.index.itemById(i1.id)?.parentFolderId, target.id);

      await store.moveItems(
        boxId: session.boxId,
        itemIds: [target.id],
        newParentFolderId: f1.id,
      );
      expect(session.index.folderById(target.id)?.parentFolderId, isNull);

      await store.deleteItems(boxId: session.boxId, itemIds: [f1.id, i1.id]);
      expect(session.index.folderById(f1.id), isNull);
      expect(session.index.itemById(nestedItem.id), isNull);
      expect(session.index.itemById(i1.id), isNull);
      expect(
        await store.paths.itemFile(session.bundleDir, nestedItem.id).exists(),
        isFalse,
      );
      expect(
        await store.paths.itemFile(session.bundleDir, i1.id).exists(),
        isFalse,
      );

      await store.deleteItems(
        boxId: session.boxId,
        itemIds: [target.id, f2.id],
      );
      expect(session.index.allFolders, isEmpty);
    });

    test('concurrent CRDT mutations and manifest updates are serialized without lost ops', () async {
      final ctx = await createFastTestStore(prefix: 'tamalock_serial_');
      final store = ctx.store;
      final session = await store.createBox(
        name: 'Concurrent Box',
        password: 'secret-password',
      );

      final folderFutures = List.generate(
        20,
        (i) => store.createFolder(boxId: session.boxId, name: 'Folder $i'),
      );
      final manifestFutures = <Future<Object?>>[
        store.renameBox(boxId: session.boxId, newName: 'Renamed Box'),
        store.setBiometricEnabled(boxId: session.boxId, enabled: true),
      ];
      await Future.wait([...folderFutures, ...manifestFutures]);

      store.lockBox(session.boxId);
      final reopened = await store.unlockWithPassword(
        boxId: session.boxId,
        password: 'secret-password',
      );
      final names = reopened.index.allFolders.map((f) => f.name).toSet();
      expect(names.length, 20);
      for (var i = 0; i < 20; i++) {
        expect(names, contains('Folder $i'));
      }
      expect(reopened.header.name, 'Renamed Box');
      expect(reopened.manifest.hasBiometricPqSlot, isTrue);
    });

    test('concurrent lock during unlock, changePassword, commit, and createBox fails closed', () async {
      final ctx = await createFastTestStore(prefix: 'tamalock_lock_race_');
      final store = ctx.store;
      final created = await store.createBox(
        name: 'Race Vault',
        password: 'pw1',
      );
      final boxId = created.boxId;

      final rotateFuture = store.changePassword(
        boxId: boxId,
        currentPassword: 'pw1',
        newPassword: 'pw2',
        argon2Params: Argon2idParams.testing,
      );
      store.lockBox(boxId);
      await expectLater(rotateFuture, throwsA(isA<VaultCryptoException>()));

      final reopened = await store.unlockWithPassword(
        boxId: boxId,
        password: 'pw1',
      );
      expect(reopened.header.name, 'Race Vault');
      store.lockBox(boxId);

      final unlockFuture = store.unlockWithPassword(
        boxId: boxId,
        password: 'pw1',
      );
      store.lockAllBoxes();
      await expectLater(unlockFuture, throwsA(isA<VaultCryptoException>()));
      expect(store.isUnlocked(boxId), isFalse);

      await store.unlockWithPassword(boxId: boxId, password: 'pw1');
      final preserved = await store.createFolder(
        boxId: boxId,
        name: 'Preserved Folder',
      );
      final raceFolderFuture = store.createFolder(
        boxId: boxId,
        name: 'Raced Folder',
      );
      store.lockBox(boxId);
      await expectLater(raceFolderFuture, throwsA(isA<VaultCryptoException>()));

      final afterRace = await store.unlockWithPassword(
        boxId: boxId,
        password: 'pw1',
      );
      expect(
        afterRace.index.allFolders.any(
          (f) => f.id == preserved.id && f.name == 'Preserved Folder',
        ),
        isTrue,
      );
      store.lockBox(boxId);

      final createFuture = store.createBox(
        name: 'Orphan Check',
        password: 'pw',
      );
      store.lockAllBoxes();
      await expectLater(createFuture, throwsA(isA<VaultCryptoException>()));
      final manifests = await store.listManifests();
      expect(manifests.length, 1);
      expect(manifests.single.boxId, boxId);
    });

    test('cross-language live interop: Dart creates box -> Swift unlocks & imports -> Dart syncs & decrypts', () async {
      if (!Platform.isMacOS) {
        markTestSkipped('Swift interop test requires macOS.');
        return;
      }
      final ctx = await createFastTestStore(
        prefix: 'tml2_interop_',
        deviceId: 'dart-interop-device',
      );
      final store = ctx.store;
      const pw = 'cross-language-pq-secret-2026';
      final session = await store.createBox(
        name: 'Dart-Swift Interop Vault',
        password: pw,
      );
      final folder = await store.createFolder(
        boxId: session.boxId,
        name: 'Shared Interop Folder',
      );
      await store.importBytesChecked(
        boxId: session.boxId,
        bytes: Uint8List.fromList(utf8.encode('Hello from Dart PQ Core!')),
        name: 'from_dart.txt',
        kind: VaultItemKind.file,
        mimeType: 'text/plain',
        parentFolderId: folder.id,
        thumbnailBytes: Uint8List.fromList(utf8.encode('DART_THUMB_BYTES')),
      );

      final proc = await Process.run(
        'swift',
        ['test', '--filter', 'testCrossLanguageInteropFromEnv'],
        workingDirectory: 'ios/Packages/TamalockCore',
        environment: {
          ...Platform.environment,
          'TAMALOCK_INTEROP_ROOT': '${ctx.root.path}/local',
          'TAMALOCK_INTEROP_BOX_ID': session.boxId,
          'TAMALOCK_INTEROP_PASSWORD': pw,
        },
      );
      expect(
        proc.exitCode,
        0,
        reason: 'Swift interop failed:\n${proc.stdout}\n${proc.stderr}',
      );

      await store.syncMetadataLogs(session.boxId);
      final items = session.index.childItems(folder.id);
      expect(items.map((i) => i.name).toSet(), {
        'from_dart.txt',
        'from_swift.txt',
      });

      final swiftItem = items.firstWhere((i) => i.name == 'from_swift.txt');
      final decryptedFromSwift = await store.readItemBytes(
        boxId: session.boxId,
        itemId: swiftItem.id,
      );
      expect(
        utf8.decode(decryptedFromSwift),
        'Hello back from Swift TamalockCore!',
      );
      final swiftThumb = await store.readThumbnail(
        boxId: session.boxId,
        itemId: swiftItem.id,
      );
      expect(utf8.decode(swiftThumb!), 'SWIFT_THUMB_BYTES');
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  group('TamalockItemRangeReader & decryptItemToFile', () {
    test('multi-range reads across chunk boundaries and auto-rejection on lockBox()', () async {
      final ctx = await createFastTestStore(
        prefix: 'tml2_reader_',
        deviceId: 'reader-test-dev',
      );
      final store = ctx.store;
      final session = await store.createBox(
        name: 'Streaming Box',
        password: 'stream-password',
      );

      const payloadLen = 350 * 1024 + 37;
      final payload = Uint8List(payloadLen);
      for (var i = 0; i < payloadLen; i++) {
        payload[i] = (i * 73 + 19) & 0xFF;
      }

      final item = (await store.importBytesChecked(
        boxId: session.boxId,
        bytes: payload,
        name: 'movie.mp4',
        kind: VaultItemKind.video,
        mimeType: 'video/mp4',
      )).record;

      final reader = await store.openItemRangeReader(
        boxId: session.boxId,
        itemId: item.id,
      );
      expect(reader.plaintextSize, payloadLen);

      final probes = [
        (offset: 0, len: 1024),
        (offset: 65500, len: 2048),
        (offset: 131072, len: 65536),
        (offset: 200000, len: 90000),
        (offset: payloadLen - 500, len: 1000),
        (offset: payloadLen, len: 100),
      ];
      final results = await Future.wait([
        for (final p in probes)
          reader.readRange(offset: p.offset, length: p.len),
      ]);
      for (var i = 0; i < probes.length; i++) {
        final p = probes[i];
        final expectedEnd = (p.offset + p.len) > payloadLen
            ? payloadLen
            : (p.offset + p.len);
        final expected = p.offset >= payloadLen
            ? Uint8List(0)
            : Uint8List.sublistView(payload, p.offset, expectedEnd);
        expect(results[i], expected, reason: 'Probe $i failed');
      }

      final outFile = File('${ctx.root.path}/decrypted.mp4');
      await store.decryptItemToFile(
        boxId: session.boxId,
        itemId: item.id,
        destFile: outFile,
      );
      expect(await outFile.readAsBytes(), payload);

      store.lockBox(session.boxId);
      expect(reader.isClosed, isTrue);
      await expectLater(
        reader.readRange(offset: 0, length: 64),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'box_locked',
          ),
        ),
      );
      await reader.close();

      await store.unlockWithPassword(
        boxId: session.boxId,
        password: 'stream-password',
      );
      final reader2 = await store.openItemRangeReader(
        boxId: session.boxId,
        itemId: item.id,
      );
      await reader2.close();
      await expectLater(
        reader2.readRange(offset: 0, length: 16),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'reader_closed',
          ),
        ),
      );
    });

    test('decryptItemToFile aborts before creating deleted parent dir when cancelled', () async {
      final ctx = await createFastTestStore(prefix: 'tamalock_cancel_dec_');
      final session = await ctx.store.createBox(name: 'Vault', password: 'pw');
      final input = File('${ctx.root.path}/in.txt')
        ..writeAsStringSync('secret');
      final rec = (await ctx.store.importFileChecked(
        boxId: session.boxId,
        sourceFile: input,
        name: 'in.txt',
        kind: VaultItemKind.file,
        mimeType: 'text/plain',
      )).record;
      final deletedParent = Directory('${ctx.root.path}/gone_staging');
      await expectLater(
        ctx.store.decryptItemToFile(
          boxId: session.boxId,
          itemId: rec.id,
          destFile: File('${deletedParent.path}/out.txt'),
          isCancelled: () => true,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'operation_cancelled',
          ),
        ),
      );
      expect(deletedParent.existsSync(), isFalse);
    });

    test('decryptItemToFile refuses symlinked destination', () async {
      if (Platform.isWindows) {
        markTestSkipped('POSIX symlink check requires non-Windows host.');
        return;
      }
      final ctx = await createFastTestStore(prefix: 'tamalock_sym_dec_');
      final session = await ctx.store.createBox(name: 'Vault', password: 'pw');
      final input = File('${ctx.root.path}/src.txt')
        ..writeAsStringSync('hello');
      final imported = (await ctx.store.importFileChecked(
        boxId: session.boxId,
        sourceFile: input,
        name: 'src.txt',
        kind: VaultItemKind.file,
        mimeType: 'text/plain',
      )).record;

      final victim = File('${ctx.root.path}/victim.txt')
        ..writeAsStringSync('untouched');
      final link = Link('${ctx.root.path}/dest_link.txt')
        ..createSync(victim.path);

      await expectLater(
        ctx.store.decryptItemToFile(
          boxId: session.boxId,
          itemId: imported.id,
          destFile: File(link.path),
        ),
        throwsA(isA<VaultCryptoException>()),
      );
      expect(victim.readAsStringSync(), 'untouched');
    });
  });

  group('Manifest & VaultBlobRepository bounds / symlink hardening', () {
    test('readManifestBytesBounded rejects >256 KiB / symlinked manifests and decodeBytes wraps FormatException', () async {
      final root = await Directory.systemTemp.createTemp('tamalock_manifest_');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });
      final oversized = File('${root.path}/oversized.tml');
      await oversized.writeAsBytes(
        Uint8List(VaultManifestV2.maxManifestBytes + 1),
      );
      await expectLater(
        () => BundlePaths.readManifestBytesBounded(oversized),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );

      final realFile = File('${root.path}/real.tml');
      await realFile.writeAsString('{}');
      final link = Link('${root.path}/link.tml');
      await link.create(realFile.path);
      await expectLater(
        () => BundlePaths.readManifestBytesBounded(File(link.path)),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );

      expect(
        () => VaultManifestV2.decodeBytes(
          Uint8List.fromList(const [0xFF, 0xFE, 0xFD]),
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );
      expect(
        () => VaultManifestV2.decodeBytes(
          Uint8List.fromList('{not-valid-json'.codeUnits),
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );
    });

    test(
      'VaultBlobRepository and ChunkedCipherV2 reject symlinked item blobs',
      () async {
        final ctx = await createFastTestStore(prefix: 'tamalock_sym_item_');
        final store = ctx.store;
        final session = await store.createBox(
          name: 'Symlink Box',
          password: 'secret-password',
        );
        final item = (await store.importBytesChecked(
          boxId: session.boxId,
          bytes: Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]),
          name: 'test.bin',
          kind: VaultItemKind.file,
          mimeType: 'application/octet-stream',
        )).record;

        final itemFile = store.paths.itemFile(session.bundleDir, item.id);
        final externalCopy = File('${ctx.root.path}/external.tmi');
        await itemFile.rename(externalCopy.path);
        await Link(itemFile.path).create(externalCopy.path);

        await expectLater(
          () => store.readItemBytes(boxId: session.boxId, itemId: item.id),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'corrupted_container',
            ),
          ),
        );
        await expectLater(
          () => store.readItemRange(
            boxId: session.boxId,
            itemId: item.id,
            offset: 0,
            length: 4,
          ),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'corrupted_container',
            ),
          ),
        );
        await expectLater(
          () => ChunkedCipherV2.decryptFile(
            encryptedFile: itemFile,
            masterKey: session.masterKey,
            expectedItemUuid: item.id,
          ),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'corrupted_container',
            ),
          ),
        );
        await expectLater(
          () => ChunkedCipherV2.readRangeFromFile(
            encryptedFile: itemFile,
            masterKey: session.masterKey,
            offset: 0,
            length: 4,
            expectedItemUuid: item.id,
          ),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'corrupted_container',
            ),
          ),
        );
      },
    );

    test('readSubtitle returns empty Uint8List when .tms is absent', () async {
      final ctx = await createFastTestStore(prefix: 'tml2_sub_');
      final session = await ctx.store.createBox(
        name: 'Subtitle Box',
        password: 'sub-password',
      );
      final bytes = await ctx.store.readSubtitleBytes(
        boxId: session.boxId,
        subId: VaultUuid.generateV4(),
      );
      expect(bytes, isEmpty);
    });

    test(
      'writeSubtitle throws invalid_argument when exceeding maxSubtitleBytes',
      () async {
        final tmp = await Directory.systemTemp.createTemp('tamalock_sub_cap_');
        addTearDown(() async {
          if (await tmp.exists()) await tmp.delete(recursive: true);
        });
        final repo = VaultBlobRepository(BundlePaths(localRootDir: tmp));
        final oversized = Uint8List(VaultBlobRepository.maxSubtitleBytes + 1);
        final masterKey = Uint8List(32);

        await expectLater(
          () => repo.writeSubtitle(
            bundleDir: tmp,
            masterKey: masterKey,
            subId: PqCrypto.generateUuidV4(),
            subtitleBytes: oversized,
          ),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'invalid_argument',
            ),
          ),
        );
      },
    );

    test('enforces bounded non-symlink reads for trickplay, thumbnail, and subtitle', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tamalock_blob_cap_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final paths = BundlePaths(localRootDir: tempDir);
      final bundleDir = Directory('${tempDir.path}/box.tamalock');
      await paths.ensureBundleStructure(bundleDir);
      final blobs = VaultBlobRepository(paths);
      final cache = RamThumbnailLruCache();
      final masterKey = Uint8List.fromList(List.generate(32, (i) => i + 1));
      const itemId = '11111111-1111-4111-8111-111111111111';
      const subId = '22222222-2222-4222-8222-222222222222';

      final bigTrick = paths.trickplayFile(bundleDir, itemId);
      final rafT = await bigTrick.open(mode: FileMode.write);
      await rafT.truncate(VaultBlobRepository.maxTrickplayBytes + 65);
      await rafT.close();
      await expectLater(
        blobs.readTrickplay(
          bundleDir: bundleDir,
          masterKey: masterKey,
          cache: cache,
          itemId: itemId,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );

      final bigThumb = paths.thumbFile(bundleDir, itemId);
      final rafTh = await bigThumb.open(mode: FileMode.write);
      await rafTh.truncate(8 * 1024 * 1024 + 65);
      await rafTh.close();
      await expectLater(
        blobs.readThumbnail(
          bundleDir: bundleDir,
          masterKey: masterKey,
          cache: cache,
          itemId: itemId,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );

      final bigSub = paths.subFile(bundleDir, subId);
      final rafS = await bigSub.open(mode: FileMode.write);
      await rafS.truncate(10 * 1024 * 1024 + 65);
      await rafS.close();
      await expectLater(
        blobs.readSubtitle(
          bundleDir: bundleDir,
          masterKey: masterKey,
          subId: subId,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );

      if (!Platform.isWindows) {
        final victim = File('${tempDir.path}/victim.dat')
          ..writeAsBytesSync([1, 2, 3]);
        await bigTrick.delete();
        await bigThumb.delete();
        await bigSub.delete();
        Link(bigTrick.path).createSync(victim.path);
        Link(bigThumb.path).createSync(victim.path);
        Link(bigSub.path).createSync(victim.path);

        expect(
          await blobs.readTrickplay(
            bundleDir: bundleDir,
            masterKey: masterKey,
            cache: cache,
            itemId: itemId,
          ),
          isNull,
        );
        expect(
          await blobs.readThumbnail(
            bundleDir: bundleDir,
            masterKey: masterKey,
            cache: cache,
            itemId: itemId,
          ),
          isNull,
        );
        await expectLater(
          blobs.readSubtitle(
            bundleDir: bundleDir,
            masterKey: masterKey,
            subId: subId,
          ),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'corrupted_container',
            ),
          ),
        );
      }
    });
  });

  group('TamalockBundleStore Content Deduplication (SHA-256)', () {
    Future<int> countFilesWithExtension(Directory dir, String ext) async {
      if (!await dir.exists()) return 0;
      var count = 0;
      await for (final entity in dir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File && entity.path.endsWith(ext)) count++;
      }
      return count;
    }

    test('importFileChecked and importBytesChecked skip duplicates across folders/names and keep 1 .tmi/.tmt', () async {
      final ctx = await createFastTestStore(
        prefix: 'tml2_dedup_basic_',
        deviceId: 'dedup-basic-dev',
      );
      final store = ctx.store;
      final session = await store.createBox(
        name: 'Dedup Vault',
        password: 'dedup-password',
      );
      final folderA = await store.createFolder(boxId: session.boxId, name: 'A');
      final folderB = await store.createFolder(boxId: session.boxId, name: 'B');

      // Use > 64 KiB payload to exercise multi-chunk streaming hash.
      final payload = Uint8List.fromList(
        List.generate(140 * 1024 + 19, (i) => (i * 31 + 7) & 0xFF),
      );
      final file1 = File('${ctx.root.path}/first.bin')
        ..writeAsBytesSync(payload);
      final file2 = File('${ctx.root.path}/second_copy.bin')
        ..writeAsBytesSync(payload);
      final thumb = Uint8List.fromList([1, 2, 3, 4, 5]);

      final first = await store.importFileChecked(
        boxId: session.boxId,
        sourceFile: file1,
        name: 'first.bin',
        kind: VaultItemKind.photo,
        mimeType: 'application/octet-stream',
        parentFolderId: folderA.id,
        thumbnailBytes: thumb,
      );
      expect(first.isDuplicate, isFalse);
      expect(first.record.contentSha256, isNotNull);
      expect(first.record.contentSha256!.length, 64);
      expect(
        first.record.contentSha256,
        await ChunkedCipherV2.computeBytesSha256(payload),
      );

      final second = await store.importFileChecked(
        boxId: session.boxId,
        sourceFile: file2,
        name: 'renamed_copy.bin',
        kind: VaultItemKind.photo,
        mimeType: 'application/octet-stream',
        parentFolderId: folderB.id,
        thumbnailBytes: Uint8List.fromList([9, 9, 9]),
      );
      expect(second.isDuplicate, isTrue);
      expect(second.record.id, first.record.id);

      final third = await store.importBytesChecked(
        boxId: session.boxId,
        bytes: payload,
        name: 'from_bytes.bin',
        kind: VaultItemKind.photo,
        mimeType: 'application/octet-stream',
        parentFolderId: folderB.id,
        thumbnailBytes: Uint8List.fromList([8, 8, 8]),
      );
      expect(third.isDuplicate, isTrue);
      expect(third.record.id, first.record.id);

      expect(session.index.allItems.length, 1);
      expect(await countFilesWithExtension(session.bundleDir, '.tmi'), 1);
      expect(await countFilesWithExtension(session.bundleDir, '.tmt'), 1);

      // Verify zero plaintext digest leak is irrelevant (hash is encrypted inside .tmm),
      // confirm digest never appears in manifest.tml or filenames.
      final digest = first.record.contentSha256!;
      final manifestText = await store.paths
          .manifestFile(session.bundleDir)
          .readAsString();
      expect(manifestText.contains(digest), isFalse);
      await for (final entity in session.bundleDir.list(recursive: true)) {
        expect(entity.path.contains(digest), isFalse);
      }
    });

    test('lazily backfills matching same-size legacy item without touching unrelated legacy items', () async {
      final ctx = await createFastTestStore(
        prefix: 'tml2_dedup_legacy_',
        deviceId: 'dedup-legacy-dev',
      );
      final store = ctx.store;
      final session = await store.createBox(
        name: 'Legacy Vault',
        password: 'legacy-password',
      );

      final matchBytes = Uint8List.fromList(
        List.generate(4096, (i) => (i + 3) & 0xFF),
      );
      final diffSizeBytes = Uint8List.fromList(
        List.generate(2048, (i) => (i + 9) & 0xFF),
      );

      // Seed two legacy items directly via blobs + UpsertItemOp with contentSha256 == null.
      final legacyMatchId = VaultUuid.generateV4();
      final legacyDiffId = VaultUuid.generateV4();
      await store.blobs.writeItemBytes(
        bundleDir: session.bundleDir,
        masterKey: session.masterKey,
        itemId: legacyMatchId,
        plaintext: matchBytes,
      );
      await store.blobs.writeItemBytes(
        bundleDir: session.bundleDir,
        masterKey: session.masterKey,
        itemId: legacyDiffId,
        plaintext: diffSizeBytes,
      );
      // Corrupt the different-size legacy blob on disk to prove dedup never reads/hashes it.
      await store.paths.itemFile(session.bundleDir, legacyDiffId).delete();

      final ts1 = session.clock.tick();
      final ts2 = session.clock.tick();
      final seededOps = [
        UpsertItemOp(
          opId: VaultUuid.generateV4(),
          timestamp: ts1,
          targetId: legacyMatchId,
          itemKind: 'file',
          name: 'legacy_match.bin',
          mimeType: 'application/octet-stream',
          sizeBytes: matchBytes.length,
          createdAtMs: ts1.wallMs,
        ),
        UpsertItemOp(
          opId: VaultUuid.generateV4(),
          timestamp: ts2,
          targetId: legacyDiffId,
          itemKind: 'file',
          name: 'legacy_diff.bin',
          mimeType: 'application/octet-stream',
          sizeBytes: diffSizeBytes.length,
          createdAtMs: ts2.wallMs,
        ),
      ];
      session.localOps = await store.metadataStore.commitOps(
        bundleDir: session.bundleDir,
        boxId: session.boxId,
        masterKey: session.masterKey,
        localOps: session.localOps,
        index: session.index,
        ops: seededOps,
      );
      expect(session.index.itemById(legacyMatchId)?.contentSha256, isNull);
      expect(session.index.itemById(legacyDiffId)?.contentSha256, isNull);

      final reimport = await store.importBytesChecked(
        boxId: session.boxId,
        bytes: matchBytes,
        name: 'new_name.bin',
        kind: VaultItemKind.file,
        mimeType: 'application/octet-stream',
      );
      expect(reimport.isDuplicate, isTrue);
      expect(reimport.record.id, legacyMatchId);
      final expectedHash = await ChunkedCipherV2.computeBytesSha256(matchBytes);
      expect(reimport.record.contentSha256, expectedHash);
      expect(session.index.itemById(legacyDiffId)?.contentSha256, isNull);

      // Lock and re-open to verify backfill was persisted inside encrypted .tmm.
      store.lockBox(session.boxId);
      final reopened = await store.unlockWithPassword(
        boxId: session.boxId,
        password: 'legacy-password',
      );
      expect(
        reopened.index.itemById(legacyMatchId)?.contentSha256,
        expectedHash,
      );
      expect(reopened.index.itemById(legacyDiffId)?.contentSha256, isNull);
    });

    test(
      'deleting an item allows re-importing identical bytes with a new item ID',
      () async {
        final ctx = await createFastTestStore(
          prefix: 'tml2_dedup_reimport_',
          deviceId: 'dedup-reimport-dev',
        );
        final store = ctx.store;
        final session = await store.createBox(
          name: 'Reimport Vault',
          password: 'pw',
        );
        final bytes = Uint8List.fromList(
          utf8.encode('SAME_CONTENT_REIMPORT_TEST'),
        );

        final first = await store.importBytesChecked(
          boxId: session.boxId,
          bytes: bytes,
          name: 'one.txt',
          kind: VaultItemKind.file,
          mimeType: 'text/plain',
        );
        expect(first.isDuplicate, isFalse);

        await store.deleteItems(
          boxId: session.boxId,
          itemIds: [first.record.id],
        );
        expect(session.index.itemById(first.record.id), isNull);

        final second = await store.importBytesChecked(
          boxId: session.boxId,
          bytes: bytes,
          name: 'two.txt',
          kind: VaultItemKind.file,
          mimeType: 'text/plain',
        );
        expect(second.isDuplicate, isFalse);
        expect(second.record.id, isNot(first.record.id));
      },
    );

    test(
      'renameOrMoveItem, moveItems, and writeTrickplay preserve contentSha256',
      () async {
        final ctx = await createFastTestStore(
          prefix: 'tml2_dedup_preserve_',
          deviceId: 'dedup-preserve-dev',
        );
        final store = ctx.store;
        final session = await store.createBox(
          name: 'Preserve Vault',
          password: 'pw',
        );
        final f1 = await store.createFolder(boxId: session.boxId, name: 'F1');
        final f2 = await store.createFolder(boxId: session.boxId, name: 'F2');
        final bytes = Uint8List.fromList(utf8.encode('PRESERVE_HASH_CONTENT'));

        final imported = await store.importBytesChecked(
          boxId: session.boxId,
          bytes: bytes,
          name: 'orig.mp4',
          kind: VaultItemKind.video,
          mimeType: 'video/mp4',
        );
        final digest = imported.record.contentSha256!;

        final renamed = await store.renameOrMoveItem(
          boxId: session.boxId,
          itemId: imported.record.id,
          newName: 'renamed.mp4',
          newParentFolderId: f1.id,
          updateParent: true,
        );
        expect(renamed.contentSha256, digest);

        await store.moveItems(
          boxId: session.boxId,
          itemIds: [imported.record.id],
          newParentFolderId: f2.id,
        );
        expect(
          session.index.itemById(imported.record.id)?.contentSha256,
          digest,
        );

        await store.writeTrickplay(
          boxId: session.boxId,
          itemId: imported.record.id,
          trickplayBytes: Uint8List.fromList([1, 2, 3, 4]),
        );
        expect(
          session.index.itemById(imported.record.id)?.contentSha256,
          digest,
        );
        expect(
          session.index.itemById(imported.record.id)?.hasTrickplay,
          isTrue,
        );

        final dup = await store.importBytesChecked(
          boxId: session.boxId,
          bytes: bytes,
          name: 'again.mp4',
          kind: VaultItemKind.video,
          mimeType: 'video/mp4',
        );
        expect(dup.isDuplicate, isTrue);
        expect(dup.record.id, imported.record.id);
      },
    );

    test('concurrent importFileChecked calls commit only 1 item with zero orphan .tmi/.tmt files', () async {
      final ctx = await createFastTestStore(
        prefix: 'tml2_dedup_race_',
        deviceId: 'dedup-race-dev',
      );
      final store = ctx.store;
      final session = await store.createBox(
        name: 'Race Dedup Vault',
        password: 'pw',
      );
      final payload = Uint8List.fromList(
        List.generate(128 * 1024 + 13, (i) => (i * 17 + 5) & 0xFF),
      );
      final fileA = File('${ctx.root.path}/race_a.bin')
        ..writeAsBytesSync(payload);
      final fileB = File('${ctx.root.path}/race_b.bin')
        ..writeAsBytesSync(payload);
      final thumb = Uint8List.fromList([7, 7, 7, 7]);

      final results = await Future.wait([
        store.importFileChecked(
          boxId: session.boxId,
          sourceFile: fileA,
          name: 'race_a.bin',
          kind: VaultItemKind.photo,
          mimeType: 'application/octet-stream',
          thumbnailBytes: thumb,
        ),
        store.importFileChecked(
          boxId: session.boxId,
          sourceFile: fileB,
          name: 'race_b.bin',
          kind: VaultItemKind.photo,
          mimeType: 'application/octet-stream',
          thumbnailBytes: thumb,
        ),
      ]);

      final createdCount = results.where((r) => !r.isDuplicate).length;
      final dupCount = results.where((r) => r.isDuplicate).length;
      expect(createdCount, 1);
      expect(dupCount, 1);
      expect(results[0].record.id, results[1].record.id);
      expect(session.index.allItems.length, 1);
      expect(await countFilesWithExtension(session.bundleDir, '.tmi'), 1);
      expect(await countFilesWithExtension(session.bundleDir, '.tmt'), 1);
    });

    test(
      'empty file dedup works and sidecars do not block main item import',
      () async {
        final ctx = await createFastTestStore(
          prefix: 'tml2_dedup_empty_sidecar_',
          deviceId: 'dedup-empty-dev',
        );
        final store = ctx.store;
        final session = await store.createBox(
          name: 'Empty Sidecar Vault',
          password: 'pw',
        );
        final emptyFile = File('${ctx.root.path}/empty.bin')
          ..writeAsBytesSync(Uint8List(0));

        final e1 = await store.importFileChecked(
          boxId: session.boxId,
          sourceFile: emptyFile,
          name: 'empty1.bin',
          kind: VaultItemKind.file,
          mimeType: 'application/octet-stream',
        );
        final e2 = await store.importFileChecked(
          boxId: session.boxId,
          sourceFile: emptyFile,
          name: 'empty2.bin',
          kind: VaultItemKind.file,
          mimeType: 'application/octet-stream',
        );
        expect(e1.isDuplicate, isFalse);
        expect(e2.isDuplicate, isTrue);
        expect(e2.record.id, e1.record.id);
        expect(
          e1.record.contentSha256,
          'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
        );

        final sidecarBytes = Uint8List.fromList(
          utf8.encode('SIDE_OR_MAIN_BYTES'),
        );
        final sidecar = await store.importBytesChecked(
          boxId: session.boxId,
          bytes: sidecarBytes,
          name: 'sidecar.vtt',
          kind: VaultItemKind.file,
          mimeType: 'text/vtt',
          attachedToItemId: e1.record.id,
        );
        expect(sidecar.isDuplicate, isFalse);

        final mainItem = await store.importBytesChecked(
          boxId: session.boxId,
          bytes: sidecarBytes,
          name: 'main.txt',
          kind: VaultItemKind.file,
          mimeType: 'text/plain',
        );
        expect(mainItem.isDuplicate, isFalse);
        expect(mainItem.record.id, isNot(sidecar.record.id));
      },
    );

    test('importFileChecked deletes orphan .tmi blob when TOCTOU drift backfill throws', () async {
      final ctx = await createFastTestStore(
        prefix: 'tml2_toctou_leak_',
        deviceId: 'toctou-leak-dev',
      );
      final store = ctx.store;
      final session = await store.createBox(
        name: 'TOCTOU Leak Vault',
        password: 'pw',
      );

      final initialBytes = Uint8List.fromList(utf8.encode('SMALL'));
      final driftedBytes = Uint8List.fromList(utf8.encode('DRIFTED_SIZE_DATA'));
      expect(initialBytes.length, isNot(driftedBytes.length));

      // Seed a legacy item (contentSha256: null) whose sizeBytes matches driftedBytes
      // but whose .tmi blob is missing/corrupted so _findOrBackfillDuplicate throws.
      final legacyId = VaultUuid.generateV4();
      final ts = session.clock.tick();
      session.localOps = await store.metadataStore.commitOps(
        bundleDir: session.bundleDir,
        boxId: session.boxId,
        masterKey: session.masterKey,
        localOps: session.localOps,
        index: session.index,
        ops: [
          UpsertItemOp(
            opId: VaultUuid.generateV4(),
            timestamp: ts,
            targetId: legacyId,
            itemKind: 'file',
            name: 'legacy_corrupt.bin',
            mimeType: 'application/octet-stream',
            sizeBytes: driftedBytes.length,
            createdAtMs: ts.wallMs,
          ),
        ],
      );
      expect(await countFilesWithExtension(session.bundleDir, '.tmi'), 0);

      final sourceFile = File('${ctx.root.path}/mutating.bin')
        ..writeAsBytesSync(initialBytes, flush: true);
      store.debugBeforeEncrypt = (file) async {
        file.writeAsBytesSync(driftedBytes, flush: true);
      };
      addTearDown(() => store.debugBeforeEncrypt = null);

      await expectLater(
        store.importFileChecked(
          boxId: session.boxId,
          sourceFile: sourceFile,
          name: 'mutating.bin',
          kind: VaultItemKind.file,
          mimeType: 'application/octet-stream',
        ),
        throwsA(isA<VaultCryptoException>()),
      );
      expect(await countFilesWithExtension(session.bundleDir, '.tmi'), 0);
    });

    test('writeTrickplay rolls back orphan .tpt on commit failure and serializes with storage move', () async {
      final ctx = await createFastTestStore(
        prefix: 'tml2_trickplay_race_',
        deviceId: 'dev-race',
        withICloud: true,
      );
      final store = ctx.store;
      final session = await store.createBox(name: 'Race Box', password: 'pw');
      final item = (await store.importBytesChecked(
        boxId: session.boxId,
        bytes: Uint8List.fromList([1, 2, 3, 4]),
        name: 'clip.mp4',
        kind: VaultItemKind.video,
        mimeType: 'video/mp4',
      )).record;
      store.debugBeforeWriteTrickplayCommit = () async {
        throw const VaultCryptoException(
          'io_error',
          'Simulated commit failure',
        );
      };
      addTearDown(() => store.debugBeforeWriteTrickplayCommit = null);

      await expectLater(
        store.writeTrickplay(
          boxId: session.boxId,
          itemId: item.id,
          trickplayBytes: Uint8List.fromList(List.filled(64, 0x5A)),
        ),
        throwsA(
          isA<VaultCryptoException>().having((e) => e.code, 'code', 'io_error'),
        ),
      );
      expect(session.index.itemById(item.id)!.hasTrickplay, isFalse);
      expect(
        store.paths.trickplayFile(session.bundleDir, item.id).existsSync(),
        isFalse,
      );

      // Now verify concurrent writeTrickplay + setBoxStorageLocation never
      // leaves an orphan .tpt in the old dir or inconsistent metadata.
      store.debugBeforeWriteTrickplayCommit = null;
      final oldBundleDir = session.bundleDir;
      await Future.wait([
        store.writeTrickplay(
          boxId: session.boxId,
          itemId: item.id,
          trickplayBytes: Uint8List.fromList(List.filled(64, 0x5A)),
        ),
        store.setBoxStorageLocation(
          boxId: session.boxId,
          storageLocation: StorageMode.icloud,
        ),
      ]);
      expect(
        store.paths.trickplayFile(oldBundleDir, item.id).existsSync(),
        isFalse,
      );
      expect(session.index.itemById(item.id)!.hasTrickplay, isTrue);
      expect(
        store.paths.trickplayFile(session.bundleDir, item.id).existsSync(),
        isTrue,
      );
    });

    test('deleteItems removes blobs before releasing box lock during concurrent move', () async {
      final ctx = await createFastTestStore(
        prefix: 'tml2_delete_race_',
        deviceId: 'dev-del-race',
        withICloud: true,
      );
      final store = ctx.store;
      final session = await store.createBox(
        name: 'Delete Race Box',
        password: 'pw',
      );
      final item = (await store.importBytesChecked(
        boxId: session.boxId,
        bytes: Uint8List.fromList(List.filled(4096, 0x42)),
        name: 'secret.bin',
        kind: VaultItemKind.file,
        mimeType: 'application/octet-stream',
      )).record;
      final deleteFuture = store.deleteItems(
        boxId: session.boxId,
        itemIds: [item.id],
      );
      final moveFuture = store.setBoxStorageLocation(
        boxId: session.boxId,
        storageLocation: StorageMode.icloud,
      );
      await Future.wait([deleteFuture, moveFuture]);
      expect(
        store.paths.itemFile(session.bundleDir, item.id).existsSync(),
        isFalse,
        reason: 'Tombstoned blob must not be copied to the new bundle dir',
      );
    });

    test('serializes importFromReaderChecked (with thumbnail) against concurrent setBoxStorageLocation', () async {
      final ctx = await createFastTestStore(
        prefix: 'tml2_import_move_race_',
        deviceId: 'dev-import-move',
        withICloud: true,
      );
      final store = ctx.store;
      final session = await store.createBox(
        name: 'Import Move Box',
        password: 'pw',
      );
      final oldDir = session.bundleDir;
      final payload = Uint8List.fromList(List<int>.generate(256, (i) => i));
      final thumb = Uint8List.fromList(const [0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);
      final readEntered = Completer<void>();
      final allowReadFinish = Completer<void>();

      final importFuture = store.importFromReaderChecked(
        boxId: session.boxId,
        plaintextSize: payload.length,
        readRange: (offset, length) async {
          if (!readEntered.isCompleted) readEntered.complete();
          await allowReadFinish.future;
          final end = (offset + length).clamp(0, payload.length);
          // Return a copy because encryptFromReaderWithHash zeroizes slices.
          return Uint8List.fromList(payload.sublist(offset, end));
        },
        name: 'streamed.bin',
        kind: VaultItemKind.file,
        mimeType: 'application/octet-stream',
        thumbnailBytes: thumb,
      );

      await readEntered.future;
      final moveFuture = store.setBoxStorageLocation(
        boxId: session.boxId,
        storageLocation: StorageMode.icloud,
      );
      await Future<void>.delayed(const Duration(milliseconds: 25));
      allowReadFinish.complete();

      final results = await Future.wait<Object?>([importFuture, moveFuture]);
      final imported = results[0]! as ImportedItemResult;

      expect(oldDir.existsSync(), isFalse);
      expect(session.bundleDir.path, isNot(oldDir.path));
      expect(await countFilesWithExtension(session.bundleDir, '.tmi'), 1);
      expect(await countFilesWithExtension(session.bundleDir, '.tmt'), 1);
      final decrypted = await store.readItemBytes(
        boxId: session.boxId,
        itemId: imported.record.id,
      );
      expect(decrypted, payload);
      final readThumb = await store.readThumbnail(
        boxId: session.boxId,
        itemId: imported.record.id,
      );
      expect(readThumb, thumb);
    });

    test(
      'serializes attachSubtitle against concurrent setBoxStorageLocation',
      () async {
        final ctx = await createFastTestStore(
          prefix: 'tml2_sub_move_race_',
          deviceId: 'dev-sub-move',
          withICloud: true,
        );
        final store = ctx.store;
        final session = await store.createBox(
          name: 'Sub Move Box',
          password: 'pw',
        );
        final item = (await store.importBytesChecked(
          boxId: session.boxId,
          bytes: Uint8List.fromList([1, 2, 3, 4]),
          name: 'video.mp4',
          kind: VaultItemKind.video,
          mimeType: 'video/mp4',
        )).record;
        final oldDir = session.bundleDir;
        final subBytes = Uint8List.fromList(
          '1\n00:00:01,000 --> 00:00:02,000\nHi\n'.codeUnits,
        );

        final results = await Future.wait<Object?>([
          store.attachSubtitle(
            boxId: session.boxId,
            itemId: item.id,
            subtitleBytes: subBytes,
            label: 'English',
            languageCode: 'en',
            format: 'srt',
          ),
          store.setBoxStorageLocation(
            boxId: session.boxId,
            storageLocation: StorageMode.icloud,
          ),
        ]);
        final sub = results[0]! as SubtitleTrackRecord;

        expect(oldDir.existsSync(), isFalse);
        expect(await countFilesWithExtension(session.bundleDir, '.tms'), 1);
        expect(
          await store.readSubtitleBytes(boxId: session.boxId, subId: sub.subId),
          subBytes,
        );
      },
    );

    test('deleteItems cascades attached sidecars, attachSubtitle cleans up orphan, search excludes sidecars', () async {
      final ctx = await createFastTestStore(prefix: 'tml2_sidecar_cascade_');
      final store = ctx.store;
      final session = await store.createBox(name: 'Cascade', password: 'pw');
      final video = (await store.importBytesChecked(
        boxId: session.boxId,
        bytes: Uint8List.fromList([1, 2, 3, 4]),
        name: 'movie.mp4',
        kind: VaultItemKind.video,
        mimeType: 'video/mp4',
      )).record;
      final attached = (await store.importBytesChecked(
        boxId: session.boxId,
        bytes: Uint8List.fromList([5, 6, 7]),
        name: 'poster.jpg',
        kind: VaultItemKind.photo,
        mimeType: 'image/jpeg',
        attachedToItemId: video.id,
      )).record;
      final sub = await store.attachSubtitle(
        boxId: session.boxId,
        itemId: attached.id,
        subtitleBytes: Uint8List.fromList(
          '1\n00:00:00,000 --> 00:00:01,000\nHi\n'.codeUnits,
        ),
        label: 'EN',
        languageCode: 'en',
        format: 'srt',
      );

      final emptyHits = session.index.searchWithReasons('');
      expect(emptyHits.items.map((e) => e.item.id), [video.id]);

      await store.deleteItems(boxId: session.boxId, itemIds: [video.id]);
      expect(session.index.itemById(video.id), isNull);
      expect(session.index.itemById(attached.id), isNull);
      expect(session.index.subtitlesForItem(attached.id), isEmpty);
      expect(
        store.paths.itemFile(session.bundleDir, attached.id).existsSync(),
        isFalse,
      );
      expect(
        store.paths.subFile(session.bundleDir, sub.subId).existsSync(),
        isFalse,
      );

      await expectLater(
        store.attachSubtitle(
          boxId: session.boxId,
          itemId: video.id,
          subtitleBytes: Uint8List.fromList('hi'.codeUnits),
          label: 'EN',
          languageCode: 'en',
          format: 'srt',
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'item_not_found',
          ),
        ),
      );
      expect(await countFilesWithExtension(session.bundleDir, '.tms'), 0);
    });

    test('writeThumbnail enforces 8 MiB limit and setBoxStorageLocation revokes open range readers', () async {
      final ctx = await createFastTestStore(
        prefix: 'tml2_thumb_cap_reloc_',
        withICloud: true,
      );
      final store = ctx.store;
      final session = await store.createBox(name: 'Limits', password: 'pw');
      final item = (await store.importBytesChecked(
        boxId: session.boxId,
        bytes: Uint8List.fromList([1, 2, 3, 4, 5]),
        name: 'clip.mp4',
        kind: VaultItemKind.video,
        mimeType: 'video/mp4',
      )).record;

      await expectLater(
        store.blobs.writeThumbnail(
          bundleDir: session.bundleDir,
          masterKey: Uint8List.fromList(session.masterKey),
          cache: session.thumbCache,
          itemId: item.id,
          thumbnailBytes: Uint8List(VaultBlobRepository.maxThumbnailBytes + 1),
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'invalid_argument',
          ),
        ),
      );

      final reader = await store.openItemRangeReader(
        boxId: session.boxId,
        itemId: item.id,
      );
      expect(session.openRangeReaderCount, 1);

      final updatedHeader = await store.setBoxStorageLocation(
        boxId: session.boxId,
        storageLocation: StorageMode.icloud,
      );
      expect(updatedHeader.storageLocation, StorageMode.icloud.wireValue);
      expect(session.openRangeReaderCount, 0);
      await expectLater(
        reader.readRange(offset: 0, length: 1),
        throwsA(isA<VaultCryptoException>()),
      );
      final reopened = await store.blobs.readItemBytes(
        bundleDir: session.bundleDir,
        masterKey: Uint8List.fromList(session.masterKey),
        itemId: item.id,
      );
      expect(reopened, [1, 2, 3, 4, 5]);
    });
  });
}
