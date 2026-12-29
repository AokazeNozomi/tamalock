import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/vault_comic_service.dart';
import 'package:tamalock/features/vault/vault_items_service.dart';
import 'package:tamalock/features/vault/vault_media_data_service.dart';
import 'package:tamalock/features/vault/vault_providers.dart';
import 'package:tamalock/features/work/work_controller.dart';
import 'package:tamalock/platform/vault_external_drag_exporter.dart';

import '../fakes/test_vault_harness.dart';

class _GatedRangeReader implements VaultItemRangeReader {
  _GatedRangeReader({
    required this.inner,
    required this.gate,
    required this.onReadStart,
  });

  final VaultItemRangeReader inner;
  final Completer<void> gate;
  final void Function() onReadStart;
  bool _gatedOnce = false;

  @override
  int get plaintextSize => inner.plaintextSize;

  @override
  Future<Uint8List> readRange({
    required int offset,
    required int length,
  }) async {
    if (!_gatedOnce) {
      _gatedOnce = true;
      onReadStart();
      await gate.future;
    }
    return inner.readRange(offset: offset, length: length);
  }

  @override
  Future<void> close() => inner.close();
}

class _GatedMediaDataService extends VaultMediaDataService {
  const _GatedMediaDataService({
    required super.catalog,
    required super.bridge,
    required this.gates,
    required this.onReadStart,
  });

  final Map<String, Completer<void>> gates;
  final void Function() onReadStart;

  @override
  Future<VaultItemRangeReader> openItemRangeReader({
    required String boxId,
    required String itemId,
  }) async {
    final inner = await super.openItemRangeReader(boxId: boxId, itemId: itemId);
    final gate = gates[itemId];
    if (gate == null) return inner;
    return _GatedRangeReader(
      inner: inner,
      gate: gate,
      onReadStart: onReadStart,
    );
  }
}

class _CyclicFolderVaultItemsService extends VaultItemsService {
  _CyclicFolderVaultItemsService({
    required super.catalog,
    required super.bridge,
    required this.treeByFolder,
    required this.deletedItemIds,
  });

  String? sourceBoxId;
  final Map<String?, List<VaultItem>> treeByFolder;
  final List<String> deletedItemIds;

  @override
  Future<List<VaultItem>> listItems({
    required String boxId,
    String? parentFolderId,
  }) async {
    if (sourceBoxId != null && boxId == sourceBoxId) {
      return treeByFolder[parentFolderId] ?? const [];
    }
    return super.listItems(boxId: boxId, parentFolderId: parentFolderId);
  }

  @override
  Future<void> deleteItems({
    required String boxId,
    required List<String> itemIds,
  }) async {
    deletedItemIds.addAll(itemIds);
    return super.deleteItems(boxId: boxId, itemIds: itemIds);
  }
}

Set<String> _snapshotTempEntries() => Directory.systemTemp
    .listSync(followLinks: false)
    .map((e) => e.path)
    .where((p) => p.contains('tamalock_transfer_'))
    .toSet();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WorkController streaming cross-box transfer', () {
    test(
      'copies by default, moves when requested, and aborts on lock',
      () async {
        final env = createTestVaultEnv(prefix: 'tamalock_xfer_basic_');
        await env.initialize();

        final src = await env.catalog.createBox(
          name: 'Source',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw1',
        );
        final dst = await env.catalog.createBox(
          name: 'Dest',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw2',
        );
        final file = File('${env.root.path}/note.txt');
        await file.writeAsBytes(utf8.encode('secret hello'));
        final item = await env.items.importStagedFile(
          boxId: src.id,
          file: StagedImportFile(
            path: file.path,
            name: 'note.txt',
            kind: VaultItemKind.file,
            mimeType: 'text/plain',
          ),
        );

        final progressSub = env.container.listen(
          workProgressForBoxProvider(dst.id),
          (_, _) {},
        );
        addTearDown(progressSub.close);
        final work = env.container.read(workControllerProvider.notifier);

        final copied = await work.copyItems(
          sourceBoxId: src.id,
          destinationBoxId: dst.id,
          itemIds: [item.id],
        );
        expect(copied, 1);
        expect((await env.items.listItems(boxId: src.id)).length, 1);
        expect((await env.items.listItems(boxId: dst.id)).length, 1);

        final moved = await work.moveItems(
          sourceBoxId: src.id,
          destinationBoxId: dst.id,
          itemIds: [item.id],
        );
        expect(moved, 1);
        expect((await env.items.listItems(boxId: src.id)).isEmpty, isTrue);
        // Moving identical content already present in dst deduplicates cleanly.
        expect((await env.items.listItems(boxId: dst.id)).length, 1);

        await env.catalog.lockBox(dst.id);
        expect(env.container.read(workProgressForBoxProvider(dst.id)), isNull);
      },
    );

    test(
      'moving both folder F and child C succeeds and preserves C inside F',
      () async {
        final env = createTestVaultEnv(prefix: 'tamalock_xfer_nested_');
        await env.initialize();

        final srcBox = await env.catalog.createBox(
          name: 'Source',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        final dstBox = await env.catalog.createBox(
          name: 'Dest',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        final folder = await env.items.createFolder(
          boxId: srcBox.id,
          name: 'Album',
        );
        final srcFile = File('${env.root.path}/pic.bin')
          ..writeAsBytesSync([1, 2, 3, 4]);
        final child = await env.items.importStagedFile(
          boxId: srcBox.id,
          parentFolderId: folder.id,
          file: StagedImportFile(
            path: srcFile.path,
            name: 'pic.bin',
            kind: VaultItemKind.file,
            mimeType: 'application/octet-stream',
          ),
        );

        final work = env.container.read(workControllerProvider.notifier);
        final count = await work.moveItems(
          sourceBoxId: srcBox.id,
          destinationBoxId: dstBox.id,
          itemIds: [folder.id, child.id],
        );
        expect(count, 2);
        expect(await env.items.listItems(boxId: srcBox.id), isEmpty);

        final dstRoots = await env.items.listItems(boxId: dstBox.id);
        expect(dstRoots, hasLength(1));
        expect(dstRoots.single.isFolder, isTrue);
        expect(dstRoots.single.name, 'Album');
        final dstChildren = await env.items.listItems(
          boxId: dstBox.id,
          parentFolderId: dstRoots.single.id,
        );
        expect(dstChildren, hasLength(1));
        expect(dstChildren.single.name, 'pic.bin');
      },
    );

    test('streaming transfer creates zero temp files, clears progress synchronously on abort/lock, closes range reader, and leaves zero orphan blobs', () async {
      final gates = <String, Completer<void>>{};
      final readStarted = Completer<void>();
      final env = createTestVaultEnv(
        prefix: 'tamalock_xfer_abort_',
        extraOverrides: [
          vaultMediaDataServiceProvider.overrideWith(
            (ref) => _GatedMediaDataService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              gates: gates,
              onReadStart: () {
                if (!readStarted.isCompleted) readStarted.complete();
              },
            ),
          ),
        ],
      );
      await env.initialize();

      final src = await env.catalog.createBox(
        name: 'Src',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw1',
      );
      final dst = await env.catalog.createBox(
        name: 'Dst',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw2',
      );
      final item = await env.importUtf8(
        boxId: src.id,
        name: 'secret.txt',
        text: 'secret streaming payload',
      );
      final gate = Completer<void>();
      gates[item.id] = gate;

      final beforeTemp = _snapshotTempEntries();
      final progressSub = env.container.listen(
        workProgressForBoxProvider(dst.id),
        (_, _) {},
      );
      addTearDown(progressSub.close);
      final work = env.container.read(workControllerProvider.notifier);

      final future = work.copyItems(
        sourceBoxId: src.id,
        destinationBoxId: dst.id,
        itemIds: [item.id],
      );
      await readStarted.future;

      // Zero tamalock_transfer_* staging dirs or files created during transfer.
      expect(_snapshotTempEntries().difference(beforeTemp), isEmpty);
      expect(env.container.read(workProgressForBoxProvider(dst.id)), isNotNull);

      final srcSession = env.catalog.requireStore.requireUnlocked(src.id);
      expect(srcSession.openRangeReaderCount, 1);

      // Lock aborts synchronously, clears progress immediately, and revokes reader.
      await env.catalog.lockBox(src.id);
      expect(env.container.read(workProgressForBoxProvider(dst.id)), isNull);
      expect(srcSession.openRangeReaderCount, 0);

      gate.complete();
      expect(await future, 0);
      expect(await env.items.listItems(boxId: dst.id), isEmpty);

      final dstSession = env.catalog.requireStore.requireUnlocked(dst.id);
      final itemsDir = Directory('${dstSession.bundleDir.path}/items');
      final orphanBlobs = itemsDir.existsSync()
          ? itemsDir.listSync(followLinks: false)
          : const <FileSystemEntity>[];
      expect(orphanBlobs, isEmpty);
    });

    test(
      'terminates on cyclic folder graphs and refuses cyclic/unresolved moves',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'tamalock_xfer_cyc_',
        );
        addTearDown(() async {
          if (await tempDir.exists()) await tempDir.delete(recursive: true);
        });
        final treeByFolder = <String?, List<VaultItem>>{};
        final deletedItemIds = <String>[];
        late final _CyclicFolderVaultItemsService cyclicItems;

        final env = createTestVaultEnv(
          prefix: 'tamalock_xfer_cyc_env_',
          extraOverrides: [
            vaultItemsServiceProvider.overrideWith((ref) {
              cyclicItems = _CyclicFolderVaultItemsService(
                catalog: ref.watch(boxCatalogControllerProvider.notifier),
                bridge: ref.watch(platformBridgeProvider),
                treeByFolder: treeByFolder,
                deletedItemIds: deletedItemIds,
              );
              return cyclicItems;
            }),
          ],
        );
        await env.initialize();
        final src = await env.catalog.createBox(
          name: 'CycleSrc',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw1',
        );
        final dst = await env.catalog.createBox(
          name: 'CycleDst',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw2',
        );

        final folderA = await env.items.createFolder(boxId: src.id, name: 'A');
        final folderB = await env.items.createFolder(
          boxId: src.id,
          name: 'B',
          parentFolderId: folderA.id,
        );

        treeByFolder[null] = [folderA];
        treeByFolder[folderA.id] = [folderB];
        treeByFolder[folderB.id] = [folderA];
        cyclicItems.sourceBoxId = src.id;

        final work = env.container.read(workControllerProvider.notifier);
        final copied = await work.copyItems(
          sourceBoxId: src.id,
          destinationBoxId: dst.id,
          itemIds: [folderA.id],
        );
        expect(copied, 2);

        await expectLater(
          work.moveItems(
            sourceBoxId: src.id,
            destinationBoxId: dst.id,
            itemIds: [folderA.id],
          ),
          throwsStateError,
        );
        expect(deletedItemIds, isEmpty);

        await expectLater(
          work.moveItems(
            sourceBoxId: src.id,
            destinationBoxId: dst.id,
            itemIds: ['missing-id'],
          ),
          throwsStateError,
        );
        expect(deletedItemIds, isEmpty);

        final exporter = VaultExternalDragExporter(source: cyclicItems);
        addTearDown(exporter.dispose);
        final dragId = exporter.registerSession(
          boxId: src.id,
          itemIds: [folderA.id],
        );
        final ok = await exporter.fulfillItem(
          dragId: dragId,
          itemId: folderA.id,
          destinationPath: '${tempDir.path}/cycle_export',
        );
        expect(ok, isFalse);
        expect(Directory('${tempDir.path}/cycle_export').existsSync(), isFalse);
      },
    );

    test('moveItems merges missing trickplay and deduped subtitles on duplicate destination item', () async {
      final env = createTestVaultEnv(prefix: 'tamalock_xfer_dup_merge_');
      await env.initialize();

      final src = await env.catalog.createBox(
        name: 'Source',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw1',
      );
      final dst = await env.catalog.createBox(
        name: 'Dest',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw2',
      );

      final videoBytes = Uint8List.fromList(
        List.generate(2048, (i) => i & 0xFF),
      );
      final srcVideoFile = File('${env.root.path}/src_clip.mp4')
        ..writeAsBytesSync(videoBytes);
      final dstVideoFile = File('${env.root.path}/dst_clip.mp4')
        ..writeAsBytesSync(videoBytes);

      final srcVideo = await env.items.importStagedFile(
        boxId: src.id,
        file: StagedImportFile(
          path: srcVideoFile.path,
          name: 'clip.mp4',
          kind: VaultItemKind.video,
          mimeType: 'video/mp4',
          durationSeconds: 30,
        ),
      );
      final dstVideo = await env.items.importStagedFile(
        boxId: dst.id,
        file: StagedImportFile(
          path: dstVideoFile.path,
          name: 'clip.mp4',
          kind: VaultItemKind.video,
          mimeType: 'video/mp4',
          durationSeconds: 30,
        ),
      );

      final trickplayBytes = Uint8List.fromList([0x54, 0x50, 0x01, 0x02, 0x03]);
      final enSrt = Uint8List.fromList(
        utf8.encode('1\n00:00:01,000 --> 00:00:03,000\nHello world\n'),
      );
      final jaSrt = Uint8List.fromList(
        utf8.encode('1\n00:00:01,000 --> 00:00:03,000\nこんにちは世界\n'),
      );

      await env.media.saveTrickplay(
        boxId: src.id,
        itemId: srcVideo.id,
        trickplayBytes: trickplayBytes,
      );
      await env.media.attachSubtitleBytes(
        boxId: src.id,
        itemId: srcVideo.id,
        subtitleBytes: enSrt,
        label: 'English',
        languageCode: 'en',
        format: 'srt',
      );
      await env.media.attachSubtitleBytes(
        boxId: src.id,
        itemId: srcVideo.id,
        subtitleBytes: jaSrt,
        label: 'Japanese',
        languageCode: 'ja',
        format: 'srt',
      );
      await env.media.attachSubtitleBytes(
        boxId: dst.id,
        itemId: dstVideo.id,
        subtitleBytes: enSrt,
        label: 'English',
        languageCode: 'en',
        format: 'srt',
      );

      final work = env.container.read(workControllerProvider.notifier);

      // Copy first: must not duplicate existing English subtitle, should merge trickplay + Japanese.
      final copied = await work.copyItems(
        sourceBoxId: src.id,
        destinationBoxId: dst.id,
        itemIds: [srcVideo.id],
      );
      expect(copied, 1);

      var dstItems = await env.items.listItems(boxId: dst.id);
      expect(dstItems, hasLength(1));
      var dstTracks = env.media.subtitleTracksForItem(
        dst.id,
        dstItems.single.id,
      );
      expect(dstTracks, hasLength(2));
      expect(dstTracks.map((t) => t.languageCode).toSet(), {'en', 'ja'});
      expect(dstItems.single.hasTrickplay, isTrue);
      expect(
        await env.media.loadTrickplay(dst.id, dstItems.single.id),
        trickplayBytes,
      );
      expect(await env.items.listItems(boxId: src.id), hasLength(1));

      // Move next: still 1 video, 2 unique subtitles, trickplay intact, and source deleted.
      final moved = await work.moveItems(
        sourceBoxId: src.id,
        destinationBoxId: dst.id,
        itemIds: [srcVideo.id],
      );
      expect(moved, 1);

      dstItems = await env.items.listItems(boxId: dst.id);
      expect(dstItems, hasLength(1));
      dstTracks = env.media.subtitleTracksForItem(dst.id, dstItems.single.id);
      expect(dstTracks, hasLength(2));
      expect(dstTracks.map((t) => t.languageCode).toSet(), {'en', 'ja'});
      expect(dstItems.single.hasTrickplay, isTrue);
      expect(
        await env.media.loadTrickplay(dst.id, dstItems.single.id),
        trickplayBytes,
      );
      expect(await env.items.listItems(boxId: src.id), isEmpty);
    });

    test('preserves EXIF, thumbnails, remapped subtitle progress, clip bookmarks, comic progress, page bookmarks, and wide spreads across copy and move', () async {
      final env = createTestVaultEnv(prefix: 'tamalock_xfer_meta_');
      await env.initialize();
      final comic = env.container.read(vaultComicServiceProvider);
      final work = env.container.read(workControllerProvider.notifier);

      final src = await env.catalog.createBox(
        name: 'Source',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw1',
      );
      final dst = await env.catalog.createBox(
        name: 'Dest',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw2',
      );

      // 1. Photo with EXIF + dimensions + thumbnail
      final photoThumb = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);
      final photoRec = (await env.catalog.requireStore.importBytesChecked(
        boxId: src.id,
        bytes: Uint8List.fromList([10, 20, 30, 40, 50]),
        name: 'sunset.jpg',
        kind: VaultItemKind.photo,
        mimeType: 'image/jpeg',
        width: 1920,
        height: 1080,
        thumbnailBytes: photoThumb,
        exif: const {'camera': 'Leica Q3', 'iso': 200},
      )).record;

      // 2. Video with trickplay + dual subtitles + progress + clip bookmark
      final videoRec = (await env.catalog.requireStore.importBytesChecked(
        boxId: src.id,
        bytes: Uint8List.fromList(List.generate(512, (i) => (i * 3) & 0xFF)),
        name: 'movie.mp4',
        kind: VaultItemKind.video,
        mimeType: 'video/mp4',
        width: 1280,
        height: 720,
        durationSeconds: 120.0,
      )).record;
      final trickplay = Uint8List.fromList([0x54, 0x50, 9, 8, 7]);
      await env.media.saveTrickplay(
        boxId: src.id,
        itemId: videoRec.id,
        trickplayBytes: trickplay,
      );
      final enTrack = (await env.media.attachSubtitleBytes(
        boxId: src.id,
        itemId: videoRec.id,
        subtitleBytes: Uint8List.fromList(
          utf8.encode('1\n00:00:00,000 --> 00:00:02,000\nEnglish line\n'),
        ),
        label: 'English',
        languageCode: 'en',
        format: 'srt',
      ))!;
      final jaTrack = (await env.media.attachSubtitleBytes(
        boxId: src.id,
        itemId: videoRec.id,
        subtitleBytes: Uint8List.fromList(
          utf8.encode('1\n00:00:00,000 --> 00:00:02,000\n日本語\n'),
        ),
        label: 'Japanese',
        languageCode: 'ja',
        format: 'srt',
      ))!;
      await env.media.updateMediaProgress(
        boxId: src.id,
        itemId: videoRec.id,
        positionMilliseconds: 42000,
        durationMilliseconds: 120000,
        playbackRate: 1.5,
        audioTrackId: 'track-2',
        primarySubtitleId: enTrack.subId,
        secondarySubtitleId: jaTrack.subId,
        lastOpenedAtMilliseconds: 1700000000000,
      );
      await env.media.upsertClipBookmark(
        boxId: src.id,
        itemId: videoRec.id,
        startMs: 5000,
        endMs: 12000,
        label: 'Favorite Scene',
        isLooping: true,
      );

      // 3. Comic with reading progress + page bookmarks + wide spreads
      final comicRec = (await env.catalog.requireStore.importBytesChecked(
        boxId: src.id,
        bytes: Uint8List.fromList(List.generate(256, (i) => (i + 7) & 0xFF)),
        name: 'vol1.cbz',
        kind: VaultItemKind.comic,
        mimeType: 'application/vnd.comicbook+zip',
      )).record;
      await comic.updateComicProgress(
        boxId: src.id,
        itemId: comicRec.id,
        pageIndex: 14,
        totalPages: 180,
        readingDirection: 'rtl',
        layoutMode: 'double',
        offsetFirstPage: false,
      );
      await comic.upsertPageBookmark(
        boxId: src.id,
        itemId: comicRec.id,
        pageIndex: 22,
        chapterLabel: 'Ch. 2',
        note: 'Splash page',
      );
      await comic.setWideSpreadOverride(
        boxId: src.id,
        itemId: comicRec.id,
        pageIndex: 22,
        isWideSpread: true,
      );

      // Copy first, then move (repeat verifies dedup on clips & page bookmarks).
      expect(
        await work.copyItems(
          sourceBoxId: src.id,
          destinationBoxId: dst.id,
          itemIds: [photoRec.id, videoRec.id, comicRec.id],
        ),
        3,
      );
      expect(
        await work.moveItems(
          sourceBoxId: src.id,
          destinationBoxId: dst.id,
          itemIds: [photoRec.id, videoRec.id, comicRec.id],
        ),
        3,
      );
      expect(await env.items.listItems(boxId: src.id), isEmpty);

      final dstItems = await env.items.listItems(boxId: dst.id);
      expect(dstItems, hasLength(3));

      final dstPhoto = dstItems.firstWhere((i) => i.name == 'sunset.jpg');
      expect(dstPhoto.width, 1920);
      expect(dstPhoto.height, 1080);
      expect(dstPhoto.exif['camera'], 'Leica Q3');
      expect(dstPhoto.exif['iso'], 200);
      expect(await env.media.loadThumbnail(dst.id, dstPhoto.id), photoThumb);

      final dstVideo = dstItems.firstWhere((i) => i.name == 'movie.mp4');
      expect(await env.media.loadTrickplay(dst.id, dstVideo.id), trickplay);
      final dstTracks = env.media.subtitleTracksForItem(dst.id, dstVideo.id);
      expect(dstTracks, hasLength(2));
      final dstEn = dstTracks.firstWhere((t) => t.languageCode == 'en');
      final dstJa = dstTracks.firstWhere((t) => t.languageCode == 'ja');
      final dstProg = env.media.mediaProgressForItem(dst.id, dstVideo.id)!;
      expect(dstProg.positionMilliseconds, 42000);
      expect(dstProg.durationMilliseconds, 120000);
      expect(dstProg.playbackRate, 1.5);
      expect(dstProg.audioTrackId, 'track-2');
      expect(dstProg.primarySubtitleId, dstEn.subId);
      expect(dstProg.secondarySubtitleId, dstJa.subId);
      expect(dstProg.primarySubtitleId, isNot(enTrack.subId));
      expect(dstProg.secondarySubtitleId, isNot(jaTrack.subId));
      final dstClips = env.media.clipBookmarksForItem(dst.id, dstVideo.id);
      expect(dstClips, hasLength(1));
      expect(dstClips.single.label, 'Favorite Scene');
      expect(dstClips.single.startMs, 5000);
      expect(dstClips.single.endMs, 12000);
      expect(dstClips.single.isLooping, isTrue);

      final dstComic = dstItems.firstWhere((i) => i.name == 'vol1.cbz');
      expect(dstComic.comicProgress?.pageIndex, 14);
      expect(dstComic.comicProgress?.totalPages, 180);
      expect(dstComic.comicProgress?.readingDirection, 'rtl');
      expect(dstComic.comicProgress?.layoutMode, 'double');
      expect(dstComic.comicProgress?.offsetFirstPage, isFalse);
      final dstPageMarks = comic.pageBookmarksForItem(dst.id, dstComic.id);
      expect(dstPageMarks, hasLength(1));
      expect(dstPageMarks.single.pageIndex, 22);
      expect(dstPageMarks.single.chapterLabel, 'Ch. 2');
      expect(dstPageMarks.single.note, 'Splash page');
      expect(comic.wideSpreadPagesForItem(dst.id, dstComic.id), {22});
    });

    test('transfers a 0-byte file cleanly with zero temp files', () async {
      final env = createTestVaultEnv(prefix: 'tamalock_xfer_empty_');
      await env.initialize();
      final src = await env.catalog.createBox(
        name: 'Source',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw1',
      );
      final dst = await env.catalog.createBox(
        name: 'Dest',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw2',
      );
      final emptyRec = (await env.catalog.requireStore.importBytesChecked(
        boxId: src.id,
        bytes: Uint8List(0),
        name: 'empty.bin',
        kind: VaultItemKind.file,
        mimeType: 'application/octet-stream',
      )).record;
      final beforeTemp = _snapshotTempEntries();
      final work = env.container.read(workControllerProvider.notifier);
      expect(
        await work.copyItems(
          sourceBoxId: src.id,
          destinationBoxId: dst.id,
          itemIds: [emptyRec.id],
        ),
        1,
      );
      expect(_snapshotTempEntries().difference(beforeTemp), isEmpty);
      final dstItems = await env.items.listItems(boxId: dst.id);
      expect(dstItems, hasLength(1));
      expect(dstItems.single.sizeBytes, 0);
      expect(
        await env.media.readItemBytes(
          boxId: dst.id,
          itemId: dstItems.single.id,
        ),
        isEmpty,
      );
    });
  });
}
