import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/features/vault/box_catalog_controller.dart';
import 'package:tamalock/features/vault/vault_batch_operations.dart';
import 'package:tamalock/features/vault/vault_items_service.dart';
import 'package:tamalock/features/vault/vault_media_data_service.dart';
import 'package:tamalock/features/vault/vault_providers.dart';
import 'package:tamalock/platform/vault_external_drag_exporter.dart';

import '../fakes/test_vault_harness.dart';

class _GatedMediaDataService extends VaultMediaDataService {
  const _GatedMediaDataService({
    required super.catalog,
    required super.bridge,
    required this.gates,
    required this.onDecryptStart,
  });

  final Map<String, Completer<void>> gates;
  final void Function() onDecryptStart;

  @override
  Future<void> decryptItemToFile({
    required String boxId,
    required String itemId,
    required File destFile,
    bool Function()? isCancelled,
  }) async {
    onDecryptStart();
    final gate = gates[itemId];
    if (gate != null) {
      await gate.future;
    }
    return super.decryptItemToFile(
      boxId: boxId,
      itemId: itemId,
      destFile: destFile,
      isCancelled: isCancelled,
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CrossBoxTransferController', () {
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

        final transferSub = env.container.listen(
          crossBoxTransferControllerProvider,
          (_, _) {},
        );
        addTearDown(transferSub.close);
        final transfer = env.container.read(
          crossBoxTransferControllerProvider.notifier,
        );

        final copied = await transfer.copyItems(
          sourceBoxId: src.id,
          destinationBoxId: dst.id,
          itemIds: [item.id],
        );
        expect(copied, 1);
        expect((await env.items.listItems(boxId: src.id)).length, 1);
        expect((await env.items.listItems(boxId: dst.id)).length, 1);

        final moved = await transfer.moveItems(
          sourceBoxId: src.id,
          destinationBoxId: dst.id,
          itemIds: [item.id],
        );
        expect(moved, 1);
        expect((await env.items.listItems(boxId: src.id)).isEmpty, isTrue);
        // Moving identical content already present in dst deduplicates cleanly.
        expect((await env.items.listItems(boxId: dst.id)).length, 1);

        await env.catalog.lockBox(dst.id);
        transfer.abortForBox(dst.id);
        expect(env.container.read(crossBoxTransferControllerProvider), isNull);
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

        final transferSub = env.container.listen(
          crossBoxTransferControllerProvider,
          (_, _) {},
        );
        addTearDown(transferSub.close);
        final transfer = env.container.read(
          crossBoxTransferControllerProvider.notifier,
        );

        final count = await transfer.moveItems(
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

    test('abortForBox immediately removes active tamalock_transfer_* staging directory', () async {
      final gates = <String, Completer<void>>{};
      final decryptStarted = Completer<void>();
      final env = createTestVaultEnv(
        prefix: 'tamalock_xfer_abort_',
        extraOverrides: [
          vaultMediaDataServiceProvider.overrideWith(
            (ref) => _GatedMediaDataService(
              catalog: ref.watch(boxCatalogControllerProvider.notifier),
              bridge: ref.watch(platformBridgeProvider),
              gates: gates,
              onDecryptStart: () {
                if (!decryptStarted.isCompleted) decryptStarted.complete();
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
        text: 'secret',
      );
      final gate = Completer<void>();
      gates[item.id] = gate;

      final beforeDirs = Directory.systemTemp
          .listSync(followLinks: false)
          .whereType<Directory>()
          .map((d) => d.path)
          .where((p) => p.contains('tamalock_transfer_'))
          .toSet();

      final transferSub = env.container.listen(
        crossBoxTransferControllerProvider,
        (_, _) {},
      );
      addTearDown(transferSub.close);
      final transfer = env.container.read(
        crossBoxTransferControllerProvider.notifier,
      );
      final future = transfer.copyItems(
        sourceBoxId: src.id,
        destinationBoxId: dst.id,
        itemIds: [item.id],
      );
      await decryptStarted.future;

      final duringDirs = Directory.systemTemp
          .listSync(followLinks: false)
          .whereType<Directory>()
          .map((d) => d.path)
          .where(
            (p) => p.contains('tamalock_transfer_') && !beforeDirs.contains(p),
          )
          .toList();
      expect(duringDirs, isNotEmpty);

      transfer.abortForBox(src.id);
      for (final path in duringDirs) {
        expect(Directory(path).existsSync(), isFalse);
      }

      gate.complete();
      expect(await future, 0);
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

        final transferSub = env.container.listen(
          crossBoxTransferControllerProvider,
          (_, _) {},
        );
        addTearDown(transferSub.close);
        final transfer = env.container.read(
          crossBoxTransferControllerProvider.notifier,
        );

        final copied = await transfer.copyItems(
          sourceBoxId: src.id,
          destinationBoxId: dst.id,
          itemIds: [folderA.id],
        );
        expect(copied, 2);

        await expectLater(
          transfer.moveItems(
            sourceBoxId: src.id,
            destinationBoxId: dst.id,
            itemIds: [folderA.id],
          ),
          throwsStateError,
        );
        expect(deletedItemIds, isEmpty);

        await expectLater(
          transfer.moveItems(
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

      final transferSub = env.container.listen(
        crossBoxTransferControllerProvider,
        (_, _) {},
      );
      addTearDown(transferSub.close);
      final transfer = env.container.read(
        crossBoxTransferControllerProvider.notifier,
      );

      // Copy first: must not duplicate existing English subtitle, should merge trickplay + Japanese.
      final copied = await transfer.copyItems(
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
      final moved = await transfer.moveItems(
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
  });
}
