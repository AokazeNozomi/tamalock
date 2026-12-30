import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/core/io/file_handles.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/platform/desktop_drop_service.dart';
import 'package:tamalock/platform/vault_external_drag_exporter.dart';

import '../fakes/test_media_fixtures.dart';

final class _FakeExternalDragSource implements ExternalDragVaultSource {
  final Set<String> unlockedBoxes = {'box-1'};
  final StreamController<String?> _lockController =
      StreamController<String?>.broadcast(sync: true);
  final Map<String?, List<VaultItem>> treeByFolder = {};
  final Map<String, Uint8List> bytesByItem = {};
  final Map<String, Completer<void>> itemGates = {};
  final Set<String> failDecryptBeforeCommitIds = {};
  void Function()? onDecryptStart;

  void putUtf8(String itemId, String text) {
    bytesByItem[itemId] = Uint8List.fromList(utf8.encode(text));
  }

  void lockBox(String boxId) {
    unlockedBoxes.remove(boxId);
    _lockController.add(boxId);
  }

  void dispose() => unawaited(_lockController.close());

  @override
  bool isBoxUnlocked(String boxId) => unlockedBoxes.contains(boxId);

  @override
  Stream<String?> get onBoxLocked => _lockController.stream;

  @override
  VaultItem? findItem(String boxId, String itemId) {
    for (final list in treeByFolder.values) {
      for (final item in list) {
        if (item.id == itemId) return item;
      }
    }
    return null;
  }

  @override
  Future<List<VaultItem>> listItems({
    required String boxId,
    String? parentFolderId,
  }) async => List<VaultItem>.from(treeByFolder[parentFolderId] ?? const []);

  @override
  Future<void> decryptItemToFile({
    required String boxId,
    required String itemId,
    required File destFile,
    bool Function()? isCancelled,
  }) async {
    onDecryptStart?.call();
    if (isCancelled?.call() == true) {
      throw StateError('Decryption cancelled.');
    }
    if (failDecryptBeforeCommitIds.contains(itemId)) {
      throw StateError('Simulated pre-commit decrypt failure.');
    }
    final gate = itemGates[itemId];
    if (gate != null) {
      await gate.future;
    }
    if (isCancelled?.call() == true) {
      throw StateError('Decryption cancelled.');
    }
    if (await FileSystemEntity.isLink(destFile.path)) {
      throw StateError('Refusing to overwrite symlink.');
    }
    await destFile.parent.create(recursive: true);
    final bytes = bytesByItem[itemId] ?? Uint8List(0);
    final tmp = File('${destFile.path}.tmp');
    final writer = await NativeFileHandles.openExclusivePrivateFile(tmp.path);
    try {
      await writer.writeFrom(bytes);
      await writer.flush();
    } finally {
      await writer.close();
    }
    await NativeFileHandles.replaceAtomically(tmp, destFile);
  }
}

final class _StoreExternalDragSource implements ExternalDragVaultSource {
  const _StoreExternalDragSource(this._store, this.onBoxLocked);

  final TamalockBundleStore _store;

  @override
  final Stream<String?> onBoxLocked;

  @override
  bool isBoxUnlocked(String boxId) => _store.isUnlocked(boxId);

  @override
  VaultItem? findItem(String boxId, String itemId) {
    if (!_store.isUnlocked(boxId)) return null;
    final index = _store.requireUnlocked(boxId).index;
    final folder = index.folderById(itemId);
    if (folder != null) {
      return VaultItem(
        id: folder.id,
        parentFolderId: folder.parentFolderId,
        kind: VaultItemKind.folder,
        name: folder.name,
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          folder.createdAtMs,
          isUtc: true,
        ),
        hasThumbnail: false,
      );
    }
    final rec = index.itemById(itemId);
    if (rec == null) return null;
    return VaultItem(
      id: rec.id,
      parentFolderId: rec.parentFolderId,
      kind: VaultItemKind.fromWire(rec.kind),
      name: rec.name,
      mimeType: rec.mimeType,
      sizeBytes: rec.sizeBytes,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        rec.createdAtMs,
        isUtc: true,
      ),
      hasThumbnail: rec.hasThumbnail,
    );
  }

  @override
  Future<List<VaultItem>> listItems({
    required String boxId,
    String? parentFolderId,
  }) async {
    final index = _store.requireUnlocked(boxId).index;
    return [
      for (final f in index.childFolders(parentFolderId))
        findItem(boxId, f.id)!,
      for (final rec in index.childItems(parentFolderId))
        findItem(boxId, rec.id)!,
    ];
  }

  @override
  Future<void> decryptItemToFile({
    required String boxId,
    required String itemId,
    required File destFile,
    bool Function()? isCancelled,
  }) => _store.decryptItemToFile(
    boxId: boxId,
    itemId: itemId,
    destFile: destFile,
    isCancelled: isCancelled,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VaultExternalDragExporter', () {
    test('lazily exports folders and aborts on box lock', () async {
      final ctx = await createFastTestStore(prefix: 'tamalock_drag_lazy_');
      final session = await ctx.store.createBox(name: 'Export', password: 'pw');
      final folder = await ctx.store.createFolder(
        boxId: session.boxId,
        name: 'Bundle',
      );
      final f1 = File('${ctx.root.path}/a.txt');
      await f1.writeAsBytes(utf8.encode('alpha'));
      await ctx.store.importFileChecked(
        boxId: session.boxId,
        sourceFile: f1,
        name: 'a.txt',
        kind: VaultItemKind.file,
        mimeType: 'text/plain',
        parentFolderId: folder.id,
      );

      final lockStream = StreamController<String?>.broadcast(sync: true);
      addTearDown(lockStream.close);
      final exporter = VaultExternalDragExporter(
        source: _StoreExternalDragSource(ctx.store, lockStream.stream),
      );
      addTearDown(exporter.dispose);

      final dragId = exporter.registerSession(
        boxId: session.boxId,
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

      ctx.store.lockBox(session.boxId);
      lockStream.add(session.boxId);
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
      final source = _FakeExternalDragSource();
      addTearDown(source.dispose);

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
      source
        ..treeByFolder[null] = [folder]
        ..treeByFolder[folder.id] = [childFile]
        ..putUtf8(childFile.id, 'secret');

      final exporter = VaultExternalDragExporter(source: source);
      addTearDown(exporter.dispose);

      final dragId = exporter.registerSession(
        boxId: 'box-1',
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
      final source = _FakeExternalDragSource();
      addTearDown(source.dispose);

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
      source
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

      final exporter = VaultExternalDragExporter(source: source);
      addTearDown(exporter.dispose);

      final dragId = exporter.registerSession(
        boxId: 'box-1',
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
      source.lockBox('box-1');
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
      final source = _FakeExternalDragSource();
      addTearDown(source.dispose);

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
      source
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

      final exporter = VaultExternalDragExporter(source: source);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(
        boxId: 'box-1',
        itemIds: [root.id],
      );

      final future = exporter.fulfillItem(
        dragId: dragId,
        itemId: root.id,
        destinationPath: destRoot.path,
      );
      await blockerStarted.future.timeout(const Duration(seconds: 2));
      source.lockBox('box-1');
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
      final source = _FakeExternalDragSource();
      addTearDown(source.dispose);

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
      source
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

      final exporter = VaultExternalDragExporter(source: source);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(
        boxId: 'box-1',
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
      final source = _FakeExternalDragSource();
      addTearDown(source.dispose);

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
      source
        ..treeByFolder[null] = [root]
        ..treeByFolder[root.id] = [newSub]
        ..treeByFolder[newSub.id] = [exportedFile]
        ..putUtf8(exportedFile.id, 'secret');

      final preExistingDir = Directory('${tempDir.path}/existing_target')
        ..createSync();
      final unrelatedUserFile = File('${preExistingDir.path}/keep_me.txt')
        ..writeAsStringSync('unrelated');

      final exporter = VaultExternalDragExporter(source: source);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(
        boxId: 'box-1',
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

      await exporter.cancelSession(dragId, rollback: true);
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
      final source = _FakeExternalDragSource();
      addTearDown(source.dispose);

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
      source
        ..treeByFolder[null] = [root]
        ..treeByFolder[root.id] = [sub]
        ..treeByFolder[sub.id] = [file]
        ..putUtf8(file.id, 'secret');

      final preExistingDir = Directory('${tempDir.path}/existing')
        ..createSync();
      final userFile = File('${preExistingDir.path}/user.txt')
        ..writeAsStringSync('keep-me');

      final exporter = VaultExternalDragExporter(source: source);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(
        boxId: 'box-1',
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

      source.lockBox('box-1');
      expect(exporter.activeSessionCount, 0);
      await exporter.cancelSession(dragId);
      expect(exporter.uncommittedExportCount, 1);

      await exporter.cancelSession(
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
        final source = _FakeExternalDragSource();
        addTearDown(source.dispose);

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
        source
          ..treeByFolder[null] = [item1, item2]
          ..treeByFolder[item2.id] = [nested]
          ..putUtf8(item1.id, 'one')
          ..putUtf8(nested.id, 'two');

        final path1 = '${tempDir.path}/one.txt';
        final dir2 = Directory('${tempDir.path}/dir2')..createSync();
        final unrelated = File('${dir2.path}/unrelated.txt')
          ..writeAsStringSync('stay');

        final exporter = VaultExternalDragExporter(source: source);
        addTearDown(exporter.dispose);
        final dragId = exporter.registerSession(
          boxId: 'box-1',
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

        source.lockBox('box-1');
        await exporter.cancelSession(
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

    test('DesktopDropService routes commit and scoped rollback messages to exporter', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tamalock_drag_ch_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final source = _FakeExternalDragSource();
      addTearDown(source.dispose);
      const channel = MethodChannel('com.aokazenozomi.tamalock/desktop_drop');
      final dropService = DesktopDropService(
        channel: channel,
        bindChannel: true,
      );
      final exporter = VaultExternalDragExporter(source: source);
      dropService.setExternalDragHandlers(
        onBegin: ({required boxId, required itemIds}) =>
            exporter.registerSession(boxId: boxId, itemIds: itemIds),
        onFulfill: exporter.fulfillItem,
        onCommit: exporter.commitItem,
        onCancel: (dragId, {rollback = false, itemId, destinationPath}) =>
            exporter.cancelSession(
              dragId,
              rollback: rollback,
              itemId: itemId,
              destinationPath: destinationPath,
            ),
      );
      addTearDown(() {
        dropService.dispose();
        exporter.dispose();
      });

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
      source
        ..treeByFolder[null] = [item1, item2]
        ..putUtf8(item1.id, 'a')
        ..putUtf8(item2.id, 'b');

      final path1 = '${tempDir.path}/a.txt';
      final path2 = '${tempDir.path}/b.txt';
      final dragId = exporter.registerSession(
        boxId: 'box-1',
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
      expect(exporter.uncommittedExportCount, 1);

      source.lockBox('box-1');
      await invokeFromNative('cancelExternalDragSession', {
        'dragId': dragId,
        'rollback': true,
        'itemId': item2.id,
        'destinationPath': path2,
      });

      expect(File(path1).readAsStringSync(), 'a');
      expect(File(path2).existsSync(), isFalse);
      expect(exporter.uncommittedExportCount, 0);
    });

    test('fails closed at maxUncommittedExports without evicting rollback metadata', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'tamalock_drag_cap_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final source = _FakeExternalDragSource();
      addTearDown(source.dispose);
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
      source.treeByFolder[null] = items;

      final exporter = VaultExternalDragExporter(source: source);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(
        boxId: 'box-1',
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

      source.lockBox('box-1');
      await exporter.cancelSession(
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
      final source = _FakeExternalDragSource();
      addTearDown(source.dispose);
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
      source
        ..treeByFolder[null] = [folder]
        ..treeByFolder[folder.id] = [item1, item2]
        ..putUtf8(item1.id, 'one')
        ..putUtf8(item2.id, 'two');

      final exporter = VaultExternalDragExporter(source: source);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(
        boxId: 'box-1',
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
