import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/data/services/desktop_drop_service.dart';
import 'package:tamalock/data/services/vault_external_drag_exporter.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/ui/core/app_dependencies.dart';

import '../fakes/in_memory_preferences_service.dart';
import '../fakes/mock_vault_repository.dart';
import '../fakes/test_media_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VaultExternalDragExporter', () {
    test('lazily exports folders and aborts on box lock', () async {
      final ctx = await createFastTestRepo(prefix: 'tamalock_drag_lazy_');
      final repo = ctx.repo;

      final box = await repo.createBox(
        name: 'Export',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final folder = await repo.createFolder(boxId: box.id, name: 'Bundle');
      final f1 = File('${ctx.root.path}/a.txt');
      await f1.writeAsBytes(utf8.encode('alpha'));
      await repo.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: f1.path,
          name: 'a.txt',
          kind: VaultItemKind.file,
          mimeType: 'text/plain',
        ),
        parentFolderId: folder.id,
      );

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
      addTearDown(exporter.dispose);

      final dragId = exporter.registerSession(
        boxId: box.id,
        itemIds: [folder.id],
      );
      final outDir = '${ctx.root.path}/dropped_bundle';
      final ok = await exporter.fulfillItem(
        dragId: dragId,
        itemId: folder.id,
        destinationPath: outDir,
      );
      expect(ok, isTrue);
      expect(await File('$outDir/a.txt').readAsString(), 'alpha');

      await repo.lockBox(box.id);
      expect(exporter.activeSessionCount, 0);
      final blocked = await exporter.fulfillItem(
        dragId: dragId,
        itemId: folder.id,
        destinationPath: '${ctx.root.path}/dropped_after_lock',
      );
      expect(blocked, isFalse);
    });

    test('refuses symlink file destination, symlink folder destination, and symlink child', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tamalock_drag_sym_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'Drag',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );

      final outsideDir = Directory('${tempDir.path}/outside')..createSync();
      final outsideFile = File('${outsideDir.path}/victim.txt')
        ..writeAsStringSync('keep');
      final fileLink = Link('${tempDir.path}/file_link.txt')
        ..createSync(outsideFile.path);
      final dirLink = Link('${tempDir.path}/dir_link')
        ..createSync(outsideDir.path);

      final folder = VaultItem(
        id: 'folder-1',
        parentFolderId: null,
        kind: VaultItemKind.folder,
        name: 'ExportMe',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final childFile = VaultItem(
        id: 'item-1',
        parentFolderId: folder.id,
        kind: VaultItemKind.file,
        name: 'secret.txt',
        mimeType: 'text/plain',
        sizeBytes: 6,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo
        ..useTreeOverride = true
        ..treeByFolder[null] = [folder]
        ..treeByFolder[folder.id] = [childFile]
        ..putUtf8(childFile.id, 'secret');

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
      addTearDown(exporter.dispose);

      final dragId = exporter.registerSession(
        boxId: box.id,
        itemIds: [folder.id, childFile.id],
      );

      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: childFile.id,
          destinationPath: fileLink.path,
        ),
        isFalse,
      );
      expect(outsideFile.readAsStringSync(), 'keep');

      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: folder.id,
          destinationPath: dirLink.path,
        ),
        isFalse,
      );

      final targetDir = Directory('${tempDir.path}/real_dir')..createSync();
      Link('${targetDir.path}/secret.txt').createSync(outsideFile.path);
      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: folder.id,
          destinationPath: targetDir.path,
        ),
        isFalse,
      );
      expect(outsideFile.readAsStringSync(), 'keep');
    });

    test('deletes already-decrypted folder contents when cancelled or locked mid-export', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tamalock_drag_mid_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'Drag',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );

      final folder = VaultItem(
        id: 'folder-export',
        parentFolderId: null,
        kind: VaultItemKind.folder,
        name: 'Docs',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final first = VaultItem(
        id: 'item-first',
        parentFolderId: folder.id,
        kind: VaultItemKind.file,
        name: 'first.txt',
        mimeType: 'text/plain',
        sizeBytes: 5,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final second = VaultItem(
        id: 'item-second',
        parentFolderId: folder.id,
        kind: VaultItemKind.file,
        name: 'second.txt',
        mimeType: 'text/plain',
        sizeBytes: 6,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final secondStarted = Completer<void>();
      final gate = Completer<void>();
      var decryptCalls = 0;
      repo
        ..useTreeOverride = true
        ..treeByFolder[null] = [folder]
        ..treeByFolder[folder.id] = [first, second]
        ..putUtf8(first.id, 'first')
        ..putUtf8(second.id, 'second')
        ..itemGates[second.id] = gate
        ..onDecryptStart = () {
          decryptCalls++;
          if (decryptCalls == 2 && !secondStarted.isCompleted) {
            secondStarted.complete();
          }
        };

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
      addTearDown(exporter.dispose);

      final dragId = exporter.registerSession(
        boxId: box.id,
        itemIds: [folder.id],
      );
      final outPath = '${tempDir.path}/new_folder_export';
      final exportFuture = exporter.fulfillItem(
        dragId: dragId,
        itemId: folder.id,
        destinationPath: outPath,
      );

      await secondStarted.future.timeout(const Duration(seconds: 2));
      expect(File('$outPath/first.txt').existsSync(), isTrue);
      await repo.lockBox(box.id);
      gate.complete();

      expect(await exportFuture, isFalse);
      expect(Directory(outPath).existsSync(), isFalse);
    });

    test('cleans every written file inside pre-existing subfolders and colliding files on lock', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tamalock_drag_rb_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'Export',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );

      final root = VaultItem(
        id: 'folder-root',
        parentFolderId: null,
        kind: VaultItemKind.folder,
        name: 'Root',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final sub = VaultItem(
        id: 'folder-sub',
        parentFolderId: root.id,
        kind: VaultItemKind.folder,
        name: 'Sub',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final colliding = VaultItem(
        id: 'item-collide',
        parentFolderId: root.id,
        kind: VaultItemKind.file,
        name: 'existing.txt',
        mimeType: 'text/plain',
        sizeBytes: 9,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final nested = VaultItem(
        id: 'item-nested',
        parentFolderId: sub.id,
        kind: VaultItemKind.file,
        name: 'nested.txt',
        mimeType: 'text/plain',
        sizeBytes: 9,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final blocker = VaultItem(
        id: 'item-blocker',
        parentFolderId: sub.id,
        kind: VaultItemKind.file,
        name: 'blocker.txt',
        mimeType: 'text/plain',
        sizeBytes: 7,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final blockerStarted = Completer<void>();
      final gate = Completer<void>();
      var decryptCalls = 0;
      repo
        ..useTreeOverride = true
        ..treeByFolder[null] = [root]
        ..treeByFolder[root.id] = [colliding, sub]
        ..treeByFolder[sub.id] = [nested, blocker]
        ..putUtf8(colliding.id, 'PLAINTEXT')
        ..putUtf8(nested.id, 'PLAINTEXT')
        ..putUtf8(blocker.id, 'BLOCKER')
        ..itemGates[blocker.id] = gate
        ..onDecryptStart = () {
          decryptCalls++;
          if (decryptCalls == 3 && !blockerStarted.isCompleted) {
            blockerStarted.complete();
          }
        };

      final destRoot = Directory('${tempDir.path}/preexisting')..createSync();
      final destSub = Directory('${destRoot.path}/Sub')..createSync();
      final collidingFile = File('${destRoot.path}/existing.txt')
        ..writeAsStringSync('old');

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(
        boxId: box.id,
        itemIds: [root.id],
      );

      final future = exporter.fulfillItem(
        dragId: dragId,
        itemId: root.id,
        destinationPath: destRoot.path,
      );
      await blockerStarted.future.timeout(const Duration(seconds: 2));
      await repo.lockBox(box.id);
      gate.complete();

      expect(await future, isFalse);
      expect(collidingFile.existsSync(), isFalse);
      expect(File('${destSub.path}/nested.txt').existsSync(), isFalse);
      expect(File('${destSub.path}/blocker.txt').existsSync(), isFalse);
      expect(destRoot.existsSync(), isTrue);
      expect(destSub.existsSync(), isTrue);
    });

    test('keeps pre-existing untouched files when decrypt fails pre-commit and deletes overwritten files', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tamalock_drag_pre_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'Drag',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );

      final singleItem = VaultItem(
        id: 'item-single',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'keep.txt',
        mimeType: 'text/plain',
        sizeBytes: 6,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final folder = VaultItem(
        id: 'folder-root',
        parentFolderId: null,
        kind: VaultItemKind.folder,
        name: 'Root',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final overwritten = VaultItem(
        id: 'item-over',
        parentFolderId: folder.id,
        kind: VaultItemKind.file,
        name: 'overwritten.txt',
        mimeType: 'text/plain',
        sizeBytes: 9,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final preCommitFail = VaultItem(
        id: 'item-fail',
        parentFolderId: folder.id,
        kind: VaultItemKind.file,
        name: 'untouched.txt',
        mimeType: 'text/plain',
        sizeBytes: 9,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo
        ..useTreeOverride = true
        ..treeByFolder[null] = [singleItem, folder]
        ..treeByFolder[folder.id] = [overwritten, preCommitFail]
        ..putUtf8(overwritten.id, 'PLAINTEXT')
        ..failDecryptBeforeCommitIds.addAll([singleItem.id, preCommitFail.id]);

      final existingSingle = File('${tempDir.path}/keep.txt')
        ..writeAsStringSync('user-data');
      final destDir = Directory('${tempDir.path}/dest')..createSync();
      final existingOver = File('${destDir.path}/overwritten.txt')
        ..writeAsStringSync('old-over');
      final existingUntouched = File('${destDir.path}/untouched.txt')
        ..writeAsStringSync('user-untouched');

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(
        boxId: box.id,
        itemIds: [singleItem.id, folder.id],
      );

      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: singleItem.id,
          destinationPath: existingSingle.path,
        ),
        isFalse,
      );
      expect(existingSingle.readAsStringSync(), 'user-data');

      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: folder.id,
          destinationPath: destDir.path,
        ),
        isFalse,
      );
      expect(existingOver.existsSync(), isFalse);
      expect(existingUntouched.readAsStringSync(), 'user-untouched');
    });

    test('cancelSession(rollback: true) after folder export removes only exported files and new dirs', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tamalock_drag_cancel_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'DragRollback',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final root = VaultItem(
        id: 'folder-rb',
        parentFolderId: null,
        kind: VaultItemKind.folder,
        name: 'Root',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final newSub = VaultItem(
        id: 'folder-newsub',
        parentFolderId: root.id,
        kind: VaultItemKind.folder,
        name: 'NewSub',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final exportedFile = VaultItem(
        id: 'item-rb-file',
        parentFolderId: newSub.id,
        kind: VaultItemKind.file,
        name: 'secret.txt',
        mimeType: 'text/plain',
        sizeBytes: 6,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo
        ..useTreeOverride = true
        ..treeByFolder[null] = [root]
        ..treeByFolder[root.id] = [newSub]
        ..treeByFolder[newSub.id] = [exportedFile]
        ..putUtf8(exportedFile.id, 'secret');

      final preExistingDir = Directory('${tempDir.path}/existing_target')
        ..createSync();
      final unrelatedUserFile = File('${preExistingDir.path}/keep_me.txt')
        ..writeAsStringSync('unrelated');

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(
        boxId: box.id,
        itemIds: [root.id],
      );

      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: root.id,
          destinationPath: preExistingDir.path,
        ),
        isTrue,
      );
      expect(
        File('${preExistingDir.path}/NewSub/secret.txt').existsSync(),
        isTrue,
      );

      exporter.cancelSession(dragId, rollback: true);
      expect(
        File('${preExistingDir.path}/NewSub/secret.txt').existsSync(),
        isFalse,
      );
      expect(Directory('${preExistingDir.path}/NewSub').existsSync(), isFalse);
      expect(preExistingDir.existsSync(), isTrue);
      expect(unrelatedUserFile.readAsStringSync(), 'unrelated');
    });

    test('retains rollback metadata across lockBox and cancelSession(rollback: false)', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tamalock_drag_meta_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'DragMeta',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final root = VaultItem(
        id: 'folder-root',
        parentFolderId: null,
        kind: VaultItemKind.folder,
        name: 'Root',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final sub = VaultItem(
        id: 'folder-sub',
        parentFolderId: root.id,
        kind: VaultItemKind.folder,
        name: 'NewSub',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final file = VaultItem(
        id: 'item-secret',
        parentFolderId: sub.id,
        kind: VaultItemKind.file,
        name: 'secret.txt',
        mimeType: 'text/plain',
        sizeBytes: 6,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo
        ..useTreeOverride = true
        ..treeByFolder[null] = [root]
        ..treeByFolder[root.id] = [sub]
        ..treeByFolder[sub.id] = [file]
        ..putUtf8(file.id, 'secret');

      final preExistingDir = Directory('${tempDir.path}/existing')
        ..createSync();
      final userFile = File('${preExistingDir.path}/user.txt')
        ..writeAsStringSync('keep-me');

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(
        boxId: box.id,
        itemIds: [root.id],
      );

      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: root.id,
          destinationPath: preExistingDir.path,
        ),
        isTrue,
      );
      expect(exporter.uncommittedExportCount, 1);
      expect(
        File('${preExistingDir.path}/NewSub/secret.txt').existsSync(),
        isTrue,
      );

      await repo.lockBox(box.id);
      expect(exporter.activeSessionCount, 0);
      exporter.cancelSession(dragId);
      expect(exporter.uncommittedExportCount, 1);

      exporter.cancelSession(
        dragId,
        rollback: true,
        itemId: root.id,
        destinationPath: preExistingDir.path,
      );
      expect(exporter.uncommittedExportCount, 0);
      expect(
        File('${preExistingDir.path}/NewSub/secret.txt').existsSync(),
        isFalse,
      );
      expect(Directory('${preExistingDir.path}/NewSub').existsSync(), isFalse);
      expect(preExistingDir.existsSync(), isTrue);
      expect(userFile.readAsStringSync(), 'keep-me');
    });

    test(
      'multi-item drag rollback preserves already-committed sibling',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'tamalock_drag_sib_',
        );
        addTearDown(() async {
          if (await tempDir.exists()) await tempDir.delete(recursive: true);
        });
        final repo = MockVaultRepository(seeded: false);
        await repo.initialize();
        addTearDown(repo.dispose);
        final box = await repo.createBox(
          name: 'DragSib',
          unlockPolicy: UnlockPolicy.passwordOnly,
          password: 'pw',
        );
        final item1 = VaultItem(
          id: 'item-1',
          parentFolderId: null,
          kind: VaultItemKind.file,
          name: 'one.txt',
          mimeType: 'text/plain',
          sizeBytes: 3,
          createdAt: DateTime.utc(2026),
          hasThumbnail: false,
        );
        final item2 = VaultItem(
          id: 'folder-2',
          parentFolderId: null,
          kind: VaultItemKind.folder,
          name: 'Two',
          mimeType: 'inode/directory',
          sizeBytes: 0,
          createdAt: DateTime.utc(2026),
          hasThumbnail: false,
        );
        final nested = VaultItem(
          id: 'item-2-child',
          parentFolderId: item2.id,
          kind: VaultItemKind.file,
          name: 'two.txt',
          mimeType: 'text/plain',
          sizeBytes: 3,
          createdAt: DateTime.utc(2026),
          hasThumbnail: false,
        );
        repo
          ..useTreeOverride = true
          ..treeByFolder[null] = [item1, item2]
          ..treeByFolder[item2.id] = [nested]
          ..putUtf8(item1.id, 'one')
          ..putUtf8(nested.id, 'two');

        final path1 = '${tempDir.path}/one.txt';
        final dir2 = Directory('${tempDir.path}/dir2')..createSync();
        final unrelated = File('${dir2.path}/unrelated.txt')
          ..writeAsStringSync('stay');

        final exporter = VaultExternalDragExporter(vaultRepository: repo);
        addTearDown(exporter.dispose);
        final dragId = exporter.registerSession(
          boxId: box.id,
          itemIds: [item1.id, item2.id],
        );

        expect(
          await exporter.fulfillItem(
            dragId: dragId,
            itemId: item1.id,
            destinationPath: path1,
          ),
          isTrue,
        );
        exporter.commitItem(
          dragId: dragId,
          itemId: item1.id,
          destinationPath: path1,
        );
        expect(exporter.uncommittedExportCount, 0);

        expect(
          await exporter.fulfillItem(
            dragId: dragId,
            itemId: item2.id,
            destinationPath: dir2.path,
          ),
          isTrue,
        );
        expect(exporter.uncommittedExportCount, 1);

        await repo.lockBox(box.id);
        exporter.cancelSession(
          dragId,
          rollback: true,
          itemId: item2.id,
          destinationPath: dir2.path,
        );

        expect(File(path1).readAsStringSync(), 'one');
        expect(File('${dir2.path}/two.txt').existsSync(), isFalse);
        expect(dir2.existsSync(), isTrue);
        expect(unrelated.readAsStringSync(), 'stay');
        expect(exporter.uncommittedExportCount, 0);
      },
    );

    test('DesktopDropService and AppDependencies route commit and scoped rollback messages', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tamalock_drag_ch_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final localRepo = MockVaultRepository(seeded: false);
      await localRepo.initialize();
      final localBox = await localRepo.createBox(
        name: 'DragCh',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      const channel = MethodChannel('com.aokazenozomi.tamalock/desktop_drop');
      final dropService = DesktopDropService(
        channel: channel,
        bindChannel: true,
      );
      final deps = AppDependencies(
        vaultRepository: localRepo,
        preferencesRepository: PreferencesRepository(
          service: InMemoryPreferencesService(),
        ),
        desktopDropService: dropService,
      );
      addTearDown(deps.dispose);

      Future<void> invokeFromNative(
        String method,
        Map<String, Object?> args,
      ) async {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final encoded = const StandardMethodCodec().encodeMethodCall(
          MethodCall(method, args),
        );
        await messenger.handlePlatformMessage(channel.name, encoded, (_) {});
      }

      final item1 = VaultItem(
        id: 'ch-item-1',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'a.txt',
        mimeType: 'text/plain',
        sizeBytes: 1,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final item2 = VaultItem(
        id: 'ch-item-2',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'b.txt',
        mimeType: 'text/plain',
        sizeBytes: 1,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      localRepo
        ..useTreeOverride = true
        ..treeByFolder[null] = [item1, item2]
        ..putUtf8(item1.id, 'a')
        ..putUtf8(item2.id, 'b');

      final path1 = '${tempDir.path}/a.txt';
      final path2 = '${tempDir.path}/b.txt';
      final dragId = deps.externalDragExporter.registerSession(
        boxId: localBox.id,
        itemIds: [item1.id, item2.id],
      );

      await invokeFromNative('fulfillExternalDragItem', {
        'dragId': dragId,
        'itemId': item1.id,
        'destinationPath': path1,
      });
      await invokeFromNative('commitExternalDragItem', {
        'dragId': dragId,
        'itemId': item1.id,
        'destinationPath': path1,
      });
      await invokeFromNative('fulfillExternalDragItem', {
        'dragId': dragId,
        'itemId': item2.id,
        'destinationPath': path2,
      });
      expect(deps.externalDragExporter.uncommittedExportCount, 1);

      await localRepo.lockBox(localBox.id);
      await invokeFromNative('cancelExternalDragSession', {
        'dragId': dragId,
        'rollback': true,
        'itemId': item2.id,
        'destinationPath': path2,
      });

      expect(File(path1).readAsStringSync(), 'a');
      expect(File(path2).existsSync(), isFalse);
      expect(deps.externalDragExporter.uncommittedExportCount, 0);
    });

    test('fails closed at maxUncommittedExports without evicting rollback metadata', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tamalock_drag_cap_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'CapBox',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final totalItems = VaultExternalDragExporter.maxUncommittedExports + 1;
      final items = List.generate(
        totalItems,
        (i) => VaultItem(
          id: 'cap-item-$i',
          parentFolderId: null,
          kind: VaultItemKind.file,
          name: 'f$i.txt',
          mimeType: 'text/plain',
          sizeBytes: 1,
          createdAt: DateTime.utc(2026),
          hasThumbnail: false,
        ),
      );
      repo
        ..useTreeOverride = true
        ..treeByFolder[null] = items;

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(
        boxId: box.id,
        itemIds: items.map((e) => e.id).toList(),
      );

      for (
        var i = 0;
        i < VaultExternalDragExporter.maxUncommittedExports;
        i++
      ) {
        final ok = await exporter.fulfillItem(
          dragId: dragId,
          itemId: items[i].id,
          destinationPath: '${tempDir.path}/f$i.txt',
        );
        expect(ok, isTrue);
      }
      expect(
        exporter.uncommittedExportCount,
        VaultExternalDragExporter.maxUncommittedExports,
      );

      final overflowIdx = VaultExternalDragExporter.maxUncommittedExports;
      final overflowPath = '${tempDir.path}/f$overflowIdx.txt';
      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: items[overflowIdx].id,
          destinationPath: overflowPath,
        ),
        isFalse,
      );
      expect(File(overflowPath).existsSync(), isFalse);

      final lastFilled = VaultExternalDragExporter.maxUncommittedExports - 1;
      exporter.commitItem(
        dragId: dragId,
        itemId: items[lastFilled].id,
        destinationPath: '${tempDir.path}/f$lastFilled.txt',
      );
      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: items[overflowIdx].id,
          destinationPath: overflowPath,
        ),
        isTrue,
      );

      await repo.lockBox(box.id);
      exporter.cancelSession(
        dragId,
        rollback: true,
        itemId: items.first.id,
        destinationPath: '${tempDir.path}/f0.txt',
      );
      expect(File('${tempDir.path}/f0.txt').existsSync(), isFalse);
      expect(File('${tempDir.path}/f$lastFilled.txt').existsSync(), isTrue);
    });

    test('handles colliding 180-byte .pdf names in a folder export', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tamalock_drag_dup_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final repo = MockVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'DupExport',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final folder = VaultItem(
        id: 'dup-folder',
        parentFolderId: null,
        kind: VaultItemKind.folder,
        name: 'Dupes',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final longName = '${'a' * 176}.pdf';
      final item1 = VaultItem(
        id: 'dup-1',
        parentFolderId: folder.id,
        kind: VaultItemKind.file,
        name: longName,
        mimeType: 'application/pdf',
        sizeBytes: 3,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final item2 = VaultItem(
        id: 'dup-2',
        parentFolderId: folder.id,
        kind: VaultItemKind.file,
        name: longName,
        mimeType: 'application/pdf',
        sizeBytes: 3,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo
        ..useTreeOverride = true
        ..treeByFolder[null] = [folder]
        ..treeByFolder[folder.id] = [item1, item2]
        ..putUtf8(item1.id, 'one')
        ..putUtf8(item2.id, 'two');

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(
        boxId: box.id,
        itemIds: [folder.id],
      );
      final outDir = Directory('${tempDir.path}/out');
      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: folder.id,
          destinationPath: outDir.path,
        ),
        isTrue,
      );
      final files = outDir.listSync().whereType<File>().toList();
      expect(files.length, 2);
      expect(files.map((f) => f.readAsStringSync()).toSet(), {'one', 'two'});
    });
  });
}
