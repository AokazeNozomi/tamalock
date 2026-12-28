import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/media/trickplay_pack.dart';
import 'package:tamalock/core/storage/atomic_file_io.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/data/repositories/local_vault_repository.dart';
import 'package:tamalock/data/repositories/mock_vault_repository.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/data/services/preferences_service.dart';
import 'package:tamalock/data/services/tamalock_platform_bridge.dart';
import 'package:tamalock/data/services/vault_external_drag_exporter.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/domain/use_cases/cross_box_transfer_use_case.dart';
import 'package:tamalock/ui/core/vault_audio_playback_controller.dart';
import 'package:tamalock/ui/features/file_viewer/offline_document_sanitizer.dart';
import 'package:tamalock/ui/features/file_viewer/view_models/file_viewer_view_model.dart';
import 'package:tamalock/ui/features/photo_viewer/view_models/photo_viewer_view_model.dart';
import 'package:tamalock/ui/features/video_player/view_models/video_player_view_model.dart';

class _TrackingMemoryVaultRepository extends MockVaultRepository {
  _TrackingMemoryVaultRepository({super.seeded = false});

  Uint8List? lastReadBytes;
  Uint8List? lastThumbnailBytes;
  Uint8List? lastTrickplayBytes;
  final Map<String, Uint8List> bytesByItemId = {};
  final Map<String?, List<VaultItem>> nullableItemsByParent = {};
  final Map<String, Completer<void>> beforeDecryptGates = {};
  VoidCallback? onDecryptStart;
  bool useCustomTree = false;
  int listItemsCalls = 0;

  @override
  Future<List<VaultItem>> listItems({
    required String boxId,
    String? parentFolderId,
  }) async {
    listItemsCalls++;
    if (useCustomTree) {
      return nullableItemsByParent[parentFolderId] ?? const [];
    }
    return super.listItems(boxId: boxId, parentFolderId: parentFolderId);
  }

  @override
  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) async {
    return bytesByItemId[itemId]?.length ??
        await super.readItemPlaintextSize(boxId: boxId, itemId: itemId);
  }

  @override
  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) async {
    final custom = bytesByItemId[itemId];
    if (custom != null) {
      if (maxPlaintextBytes != null && custom.length > maxPlaintextBytes) {
        throw const VaultCryptoException(
          'size_limit_exceeded',
          'Item exceeds size limit.',
        );
      }
      lastReadBytes = custom;
      return custom;
    }
    final raw = await super.readItemBytes(
      boxId: boxId,
      itemId: itemId,
      maxPlaintextBytes: maxPlaintextBytes,
    );
    final owned = Uint8List.fromList(raw);
    lastReadBytes = owned;
    return owned;
  }

  @override
  Future<Uint8List?> loadThumbnail(String boxId, String itemId) async {
    final custom = lastThumbnailBytes;
    if (custom != null) return custom;
    return super.loadThumbnail(boxId, itemId);
  }

  @override
  Future<Uint8List?> loadTrickplay(String boxId, String itemId) async {
    return lastTrickplayBytes;
  }

  @override
  Future<void> decryptItemToFile({
    required String boxId,
    required String itemId,
    required File destFile,
    bool Function()? isCancelled,
  }) async {
    onDecryptStart?.call();
    final gate = beforeDecryptGates[itemId];
    if (gate != null) {
      await gate.future;
    }
    if (isCancelled?.call() == true) {
      throw StateError('Decryption cancelled.');
    }
    final payload = bytesByItemId[itemId] ?? utf8.encode('secret-$itemId');
    await destFile.parent.create(recursive: true);
    await destFile.writeAsBytes(payload, flush: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Finding 1: VaultExternalDragExporter symlink & mid-export cleanup', () {
    late Directory tempDir;
    late _TrackingMemoryVaultRepository repo;
    late BoxSummary box;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('tamalock_sec_f1_');
      repo = _TrackingMemoryVaultRepository(seeded: false);
      await repo.initialize();
      box = await repo.createBox(
        name: 'Drag',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
    });

    tearDown(() async {
      repo.dispose();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('refuses symlink file destination, symlink folder destination, and symlink child', () async {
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
        ..useCustomTree = true
        ..nullableItemsByParent[null] = [folder]
        ..nullableItemsByParent[folder.id] = [childFile]
        ..bytesByItemId[childFile.id] = Uint8List.fromList(utf8.encode('secret'));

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
      final gate = Completer<void>();
      repo
        ..useCustomTree = true
        ..nullableItemsByParent[null] = [folder]
        ..nullableItemsByParent[folder.id] = [first, second]
        ..bytesByItemId[first.id] = Uint8List.fromList(utf8.encode('first'))
        ..bytesByItemId[second.id] = Uint8List.fromList(utf8.encode('second'))
        ..beforeDecryptGates[second.id] = gate;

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

      // Give first.txt time to materialize before locking the box.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await repo.lockBox(box.id);
      gate.complete();

      expect(await exportFuture, isFalse);
      expect(Directory(outPath).existsSync(), isFalse);
    });
  });

  group('Finding 2: CrossBoxTransferUseCase staging cleanup on abort', () {
    test('abortForBox immediately removes active tamalock_transfer_* directory', () async {
      final repo = _TrackingMemoryVaultRepository(seeded: false);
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
        ..useCustomTree = true
        ..nullableItemsByParent[null] = [item]
        ..bytesByItemId[item.id] = Uint8List.fromList(utf8.encode('secret'))
        ..beforeDecryptGates[item.id] = gate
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
  });

  group('Finding 4: TOCTOU-free private temp file & symlink refusal', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('tamalock_sec_f4_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('createExclusivePrivateFile creates mode 0600 and rejects symlinks', () {
      if (Platform.isWindows) return;
      final filePath = '${tempDir.path}/private.tmp';
      AtomicFileIo.createExclusivePrivateFile(filePath);
      final mode = File(filePath).statSync().mode & 0x1FF;
      expect(mode, 0x180);

      expect(
        () => AtomicFileIo.createExclusivePrivateFile(filePath),
        throwsA(isA<FileSystemException>()),
      );

      final target = File('${tempDir.path}/real.txt')..writeAsStringSync('x');
      final linkPath = '${tempDir.path}/symlink.tmp';
      Link(linkPath).createSync(target.path);
      expect(
        () => AtomicFileIo.createExclusivePrivateFile(linkPath),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('TamalockBundleStore.decryptItemToFile refuses symlinked destination', () async {
      if (Platform.isWindows) return;
      final store = TamalockBundleStore(
        localRootDir: Directory('${tempDir.path}/boxes'),
        deviceId: 'test-device-sec',
        defaultArgon2Params: const Argon2idParams(
          memoryKiB: 1024,
          iterations: 1,
          parallelism: 1,
        ),
      );
      final session = await store.createBox(
        name: 'Vault',
        password: 'pw',
      );
      final input = File('${tempDir.path}/src.txt')..writeAsStringSync('hello');
      final imported = await store.importFile(
        boxId: session.boxId,
        sourceFile: input,
        name: 'src.txt',
        kind: 'file',
        mimeType: 'text/plain',
      );

      final victim = File('${tempDir.path}/victim.txt')
        ..writeAsStringSync('untouched');
      final link = Link('${tempDir.path}/dest_link.txt')
        ..createSync(victim.path);

      await expectLater(
        store.decryptItemToFile(
          boxId: session.boxId,
          itemId: imported.id,
          destFile: File(link.path),
        ),
        throwsA(isA<VaultCryptoException>()),
      );
      expect(victim.readAsStringSync(), 'untouched');
    });
  });

  group('Finding 5: RAM buffer zeroization across viewers & trickplay', () {
    test('TrickplayPack.zeroize clears backing buffer and all frames', () {
      final f1 = Uint8List.fromList([1, 2, 3, 4]);
      final f2 = Uint8List.fromList([5, 6, 7]);
      final encoded = TrickplayPack.encode([f1, f2]);
      final decoded = TrickplayPack.decode(encoded);
      decoded.zeroize();

      expect(encoded.every((b) => b == 0), isTrue);
      for (final frame in decoded.frames) {
        expect(frame.every((b) => b == 0), isTrue);
      }
    });

    test('FileViewerViewModel zeroizes source buffer, owned rawBytes, and sanitizedSvgBytes on lock', () async {
      final repo = _TrackingMemoryVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'Docs',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final svgText = '<svg viewBox="0 0 10 10"><rect width="10" height="10"/></svg>';
      final source = Uint8List.fromList(utf8.encode(svgText));
      final item = VaultItem(
        id: 'svg-1',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'icon.svg',
        mimeType: 'image/svg+xml',
        sizeBytes: source.length,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo.bytesByItemId[item.id] = source;

      final vm = FileViewerViewModel(
        vaultRepository: repo,
        boxId: box.id,
        item: item,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Original readItemBytes buffer must already be zeroized immediately after copy.
      expect(source.every((b) => b == 0), isTrue);
      final owned = vm.state.rawBytes!;
      final sanitized = vm.state.sanitizedSvgBytes!;
      expect(owned.any((b) => b != 0), isTrue);
      expect(sanitized.any((b) => b != 0), isTrue);

      await repo.lockBox(box.id);
      expect(owned.every((b) => b == 0), isTrue);
      expect(sanitized.every((b) => b == 0), isTrue);
      vm.dispose();
    });

    test('PhotoViewerViewModel zeroizes cached photo buffers on lock', () async {
      final repo = _TrackingMemoryVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'Photos',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final photoBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4]);
      final photo = VaultItem(
        id: 'photo-1',
        parentFolderId: null,
        kind: VaultItemKind.photo,
        name: 'pic.png',
        mimeType: 'image/png',
        sizeBytes: photoBytes.length,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo.bytesByItemId[photo.id] = photoBytes;

      final vm = PhotoViewerViewModel(
        vaultRepository: repo,
        boxId: box.id,
        photos: [photo],
        initialIndex: 0,
      );
      final loaded = await vm.loadPhotoBytes(photo);
      expect(loaded.any((b) => b != 0), isTrue);

      await repo.lockBox(box.id);
      expect(loaded.every((b) => b == 0), isTrue);
      vm.dispose();
    });

    test('VideoPlayerViewModel zeroizes thumbnailBytes and trickplayPack on lock', () async {
      final repo = _TrackingMemoryVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'Videos',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final thumb = Uint8List.fromList([11, 22, 33, 44]);
      final packBytes = TrickplayPack.encode([Uint8List.fromList([9, 8, 7, 6])]);
      repo
        ..lastThumbnailBytes = thumb
        ..lastTrickplayBytes = packBytes;

      final video = VaultItem(
        id: 'video-1',
        parentFolderId: null,
        kind: VaultItemKind.video,
        name: 'clip.mp4',
        mimeType: 'video/mp4',
        sizeBytes: 128,
        durationSeconds: 30,
        createdAt: DateTime.utc(2026),
        hasThumbnail: true,
        hasTrickplay: true,
      );
      repo.bytesByItemId[video.id] = Uint8List(128);

      final vm = VideoPlayerViewModel(
        vaultRepository: repo,
        boxId: box.id,
        item: video,
        enableNativePlayback: false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(vm.state.thumbnailBytes, same(thumb));
      expect(vm.state.trickplayPack, isNotNull);

      await repo.lockBox(box.id);
      expect(thumb.every((b) => b == 0), isTrue);
      expect(packBytes.every((b) => b == 0), isTrue);
      vm.dispose();
    });

    test('VaultAudioPlaybackController zeroizes artworkBytes on stopAll', () async {
      final repo = _TrackingMemoryVaultRepository(seeded: false);
      await repo.initialize();
      addTearDown(repo.dispose);
      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      await prefs.load();
      addTearDown(prefs.dispose);

      final box = await repo.createBox(
        name: 'Audio',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final artwork = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
      repo.lastThumbnailBytes = artwork;

      final track = VaultItem(
        id: 'audio-1',
        parentFolderId: null,
        kind: VaultItemKind.audio,
        name: 'song.mp3',
        mimeType: 'audio/mpeg',
        sizeBytes: 64,
        durationSeconds: 120,
        createdAt: DateTime.utc(2026),
        hasThumbnail: true,
      );
      repo.bytesByItemId[track.id] = Uint8List(64);

      final controller = VaultAudioPlaybackController(
        vaultRepository: repo,
        preferencesRepository: prefs,
        enableNativePlayback: false,
      );
      addTearDown(controller.dispose);

      await controller.playQueue(
        boxId: box.id,
        items: [track],
        initialIndex: 0,
      );
      expect(controller.state.artworkBytes, same(artwork));

      controller.stopAll();
      expect(artwork.every((b) => b == 0), isTrue);
    });
  });

  group('Finding 6: Linear O(L) HTML/SVG sanitizer', () {
    test('handles adversarial unclosed tags/URLs without ReDoS and preserves safe markup', () {
      final sw = Stopwatch()..start();
      final unclosedScripts = List.filled(25000, '<script>').join();
      final unclosedForeign = List.filled(25000, '<foreignObject>').join();
      final unclosedUrls = List.filled(15000, 'url(https://evil.test/').join();
      final unclosedImports = List.filled(
        15000,
        '@import "https://evil.test/',
      ).join();

      final htmlOut = sanitizeOfflineHtml(
        '$unclosedScripts$unclosedUrls$unclosedImports',
      );
      final svgOut = sanitizeOfflineSvg('$unclosedForeign$unclosedUrls');
      sw.stop();

      expect(sw.elapsedMilliseconds, lessThan(500));
      expect(htmlOut.toLowerCase().contains('<script'), isFalse);
      expect(htmlOut.toLowerCase().contains('https://evil.test'), isFalse);
      expect(svgOut.toLowerCase().contains('<foreignobject'), isFalse);
      expect(svgOut.toLowerCase().contains('https://evil.test'), isFalse);

      final validSvg =
          '<svg viewBox="0 0 100 100"><defs><linearGradient id="g"></linearGradient></defs>'
          '<script>alert(1)</script><foreignObject><div>x</div></foreignObject>'
          '<image href="https://tracker.test/p.png" xlink:href="https://tracker.test/q.png"/>'
          '<rect fill="url(https://evil.test/bg)" stroke="url(#g)"/></svg>';
      final cleanSvg = sanitizeOfflineSvg(validSvg);
      expect(cleanSvg, contains('viewBox="0 0 100 100"'));
      expect(cleanSvg, contains('<linearGradient id="g">'));
      expect(cleanSvg, contains('stroke="url(#g)"'));
      expect(cleanSvg, isNot(contains('<script')));
      expect(cleanSvg, isNot(contains('foreignObject')));
      expect(cleanSvg, isNot(contains('tracker.test')));
      expect(cleanSvg, isNot(contains('evil.test')));

      final validHtml =
          '<p>Safe</p><script>bad()</script><iframe src="https://x.test"></iframe>'
          '<meta http-equiv="refresh" content="0"><link rel="stylesheet" href="https://x.test">'
          '<div style="background:url(https://x.test/a.png)">ok</div>'
          '<style>@import url("https://x.test/c.css");</style>';
      final cleanHtml = sanitizeOfflineHtml(validHtml);
      expect(cleanHtml, contains('<p>Safe</p>'));
      expect(cleanHtml, contains('ok'));
      expect(cleanHtml, isNot(contains('bad()')));
      expect(cleanHtml, isNot(contains('<iframe')));
      expect(cleanHtml, isNot(contains('<meta')));
      expect(cleanHtml, isNot(contains('<link')));
      expect(cleanHtml, isNot(contains('x.test')));
    });
  });

  group('Finding 7: Folder cycle guards & bounded recursion', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('tamalock_sec_f7_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('renameOrMoveFolder and LocalVaultRepository.moveItems reject cycles', () async {
      final store = TamalockBundleStore(
        localRootDir: Directory('${tempDir.path}/boxes'),
        deviceId: 'test-device-sec',
        defaultArgon2Params: const Argon2idParams(
          memoryKiB: 1024,
          iterations: 1,
          parallelism: 1,
        ),
      );
      final repo = LocalVaultRepository(
        platformBridge: TamalockPlatformBridge(),
        storeOverride: store,
      );
      addTearDown(repo.dispose);
      await repo.initialize();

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
        store.renameOrMoveFolder(
          boxId: box.id,
          folderId: parent.id,
          newParentFolderId: parent.id,
          updateParent: true,
        ),
        throwsA(
          isA<VaultCryptoException>().having((e) => e.code, 'code', 'invalid_move'),
        ),
      );
      await expectLater(
        store.renameOrMoveFolder(
          boxId: box.id,
          folderId: parent.id,
          newParentFolderId: child.id,
          updateParent: true,
        ),
        throwsA(
          isA<VaultCryptoException>().having((e) => e.code, 'code', 'invalid_move'),
        ),
      );

      // LocalVaultRepository.moveItems must delegate to store.moveItems and ignore cycles.
      await repo.moveItems(
        boxId: box.id,
        itemIds: [parent.id],
        targetFolderId: child.id,
      );
      final tree = await repo.listFolderTree(box.id);
      expect(tree.length, 1);
      expect(tree.first.id, parent.id);
      expect(tree.first.children.single.id, child.id);
    });

    test('CrossBoxTransferUseCase and VaultExternalDragExporter terminate on cyclic folder graphs', () async {
      final repo = _TrackingMemoryVaultRepository(seeded: false);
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
        ..useCustomTree = true
        ..nullableItemsByParent[null] = [folderA]
        ..nullableItemsByParent[folderA.id] = [folderB]
        ..nullableItemsByParent[folderB.id] = [folderA];

      final transfer = CrossBoxTransferUseCase(vaultRepository: repo);
      addTearDown(transfer.dispose);
      final copied = await transfer.copyItems(
        sourceBoxId: src.id,
        destinationBoxId: dst.id,
        itemIds: [folderA.id],
      );
      expect(copied, 2);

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
