import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/data/services/vault_external_drag_exporter.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/domain/use_cases/cross_box_transfer_use_case.dart';

import '../fakes/mock_vault_repository.dart';
import '../fakes/test_media_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CrossBoxTransferUseCase', () {
    test('copies by default, moves when requested, and aborts on lock', () async {
      final ctx = await createFastTestRepo(prefix: 'tamalock_xfer_basic_');
      final repo = ctx.repo;

      final src = await repo.createBox(
        name: 'Source',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw1',
      );
      final dst = await repo.createBox(
        name: 'Dest',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw2',
      );
      final file = File('${ctx.root.path}/note.txt');
      await file.writeAsBytes(utf8.encode('secret hello'));
      final item = await repo.importStagedFile(
        boxId: src.id,
        file: StagedImportFile(
          path: file.path,
          name: 'note.txt',
          kind: VaultItemKind.file,
          mimeType: 'text/plain',
        ),
      );

      final transfer = CrossBoxTransferUseCase(vaultRepository: repo);
      addTearDown(transfer.dispose);

      final copied = await transfer.copyItems(
        sourceBoxId: src.id,
        destinationBoxId: dst.id,
        itemIds: [item.id],
      );
      expect(copied, 1);
      expect((await repo.listItems(boxId: src.id)).length, 1);
      expect((await repo.listItems(boxId: dst.id)).length, 1);

      final moved = await transfer.moveItems(
        sourceBoxId: src.id,
        destinationBoxId: dst.id,
        itemIds: [item.id],
      );
      expect(moved, 1);
      expect((await repo.listItems(boxId: src.id)).isEmpty, isTrue);
      expect((await repo.listItems(boxId: dst.id)).length, 2);

      await repo.lockBox(dst.id);
      transfer.abortForBox(dst.id);
      expect(transfer.progress.value, isNull);
    });

    test('moving both folder F and child C succeeds and preserves C inside F', () async {
      final ctx = await createFastTestRepo(prefix: 'tamalock_xfer_nested_');
      final repo = ctx.repo;

      final srcBox = await repo.createBox(
        name: 'Source',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final dstBox = await repo.createBox(
        name: 'Dest',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final folder = await repo.createFolder(boxId: srcBox.id, name: 'Album');
      final srcFile = File('${ctx.root.path}/pic.bin')..writeAsBytesSync([1, 2, 3, 4]);
      final child = await repo.importStagedFile(
        boxId: srcBox.id,
        parentFolderId: folder.id,
        file: StagedImportFile(
          path: srcFile.path,
          name: 'pic.bin',
          kind: VaultItemKind.file,
          mimeType: 'application/octet-stream',
        ),
      );

      final transfer = CrossBoxTransferUseCase(vaultRepository: repo);
      addTearDown(transfer.dispose);

      final count = await transfer.moveItems(
        sourceBoxId: srcBox.id,
        destinationBoxId: dstBox.id,
        itemIds: [folder.id, child.id],
      );
      expect(count, 2);
      expect(await repo.listItems(boxId: srcBox.id), isEmpty);

      final dstRoots = await repo.listItems(boxId: dstBox.id);
      expect(dstRoots, hasLength(1));
      expect(dstRoots.single.isFolder, isTrue);
      expect(dstRoots.single.name, 'Album');
      final dstChildren = await repo.listItems(
        boxId: dstBox.id,
        parentFolderId: dstRoots.single.id,
      );
      expect(dstChildren, hasLength(1));
      expect(dstChildren.single.name, 'pic.bin');
    });

    test('abortForBox immediately removes active tamalock_transfer_* staging directory', () async {
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final src = await repo.createBox(
        name: 'Src',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw1',
      );
      final dst = await repo.createBox(
        name: 'Dst',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw2',
      );
      final item = VaultItem(
        id: 'item-slow',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'secret.txt',
        mimeType: 'text/plain',
        sizeBytes: 6,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final gate = Completer<void>();
      final decryptStarted = Completer<void>();
      repo
        ..useTreeOverride = true
        ..treeByFolder[null] = [item]
        ..putUtf8(item.id, 'secret')
        ..itemGates[item.id] = gate
        ..onDecryptStart = () {
          if (!decryptStarted.isCompleted) decryptStarted.complete();
        };

      final beforeDirs = Directory.systemTemp
          .listSync(followLinks: false)
          .whereType<Directory>()
          .map((d) => d.path)
          .where((p) => p.contains('tamalock_transfer_'))
          .toSet();

      final transfer = CrossBoxTransferUseCase(vaultRepository: repo);
      addTearDown(transfer.dispose);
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
          .where((p) => p.contains('tamalock_transfer_') && !beforeDirs.contains(p))
          .toList();
      expect(duringDirs, isNotEmpty);

      transfer.abortForBox(src.id);
      for (final path in duringDirs) {
        expect(Directory(path).existsSync(), isFalse);
      }

      gate.complete();
      expect(await future, 0);
    });

    test('terminates on cyclic folder graphs and refuses cyclic/unresolved moves', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_xfer_cyc_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final src = await repo.createBox(
        name: 'CycleSrc',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw1',
      );
      final dst = await repo.createBox(
        name: 'CycleDst',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw2',
      );

      final folderA = VaultItem(
        id: 'folder-a',
        parentFolderId: null,
        kind: VaultItemKind.folder,
        name: 'A',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final folderB = VaultItem(
        id: 'folder-b',
        parentFolderId: folderA.id,
        kind: VaultItemKind.folder,
        name: 'B',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo
        ..useTreeOverride = true
        ..treeByFolder[null] = [folderA]
        ..treeByFolder[folderA.id] = [folderB]
        ..treeByFolder[folderB.id] = [folderA];

      final transfer = CrossBoxTransferUseCase(vaultRepository: repo);
      addTearDown(transfer.dispose);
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
      expect(repo.deletedItemIds, isEmpty);

      await expectLater(
        transfer.moveItems(
          sourceBoxId: src.id,
          destinationBoxId: dst.id,
          itemIds: ['missing-id'],
        ),
        throwsStateError,
      );
      expect(repo.deletedItemIds, isEmpty);

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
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
    });
  });
}
