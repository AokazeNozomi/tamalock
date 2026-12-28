import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_reader_kit/manga_reader_kit.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/media/audio_metadata_extractor.dart';
import 'package:tamalock/core/storage/atomic_file_io.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'fakes/mock_vault_repository.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/data/services/vault_external_drag_exporter.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/domain/use_cases/cross_box_transfer_use_case.dart';
import 'package:tamalock/ui/core/vault_audio_playback_controller.dart';
import 'package:tamalock/ui/features/manga_reader/view_models/manga_reader_view_model.dart';
import 'package:tamalock/ui/features/photo_viewer/view_models/photo_viewer_view_model.dart';
import 'fakes/in_memory_preferences_service.dart';

class _Pass2Repo extends MockVaultRepository {
  _Pass2Repo() : super(seeded: false);

  final Map<String?, List<VaultItem>> tree = {};
  final Map<String, Uint8List> bytesByItem = {};
  final Map<String, Uint8List> thumbsByItem = {};
  final Map<int, Uint8List> comicPages = {};
  final Map<String, Completer<void>> itemGates = {};
  final Map<int, Completer<void>> pageGates = {};
  final List<String> deletedItemIds = [];
  bool useTree = false;

  @override
  VaultItem? findItem(String boxId, String itemId) {
    if (useTree) {
      for (final items in tree.values) {
        for (final item in items) {
          if (item.id == itemId) return item;
        }
      }
      return null;
    }
    return super.findItem(boxId, itemId);
  }

  @override
  Future<List<VaultItem>> listItems({
    required String boxId,
    String? parentFolderId,
  }) async {
    if (useTree) return tree[parentFolderId] ?? const [];
    return super.listItems(boxId: boxId, parentFolderId: parentFolderId);
  }

  @override
  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) async => bytesByItem[itemId]?.length ?? 64;

  @override
  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) async {
    final gate = itemGates[itemId];
    if (gate != null) await gate.future;
    final bytes = bytesByItem[itemId] ?? Uint8List(8);
    if (maxPlaintextBytes != null && bytes.length > maxPlaintextBytes) {
      throw const VaultCryptoException(
        'size_limit_exceeded',
        'Item exceeds size limit.',
      );
    }
    return bytes;
  }

  @override
  Future<Uint8List?> loadThumbnail(String boxId, String itemId) async =>
      thumbsByItem[itemId];

  @override
  Future<void> decryptItemToFile({
    required String boxId,
    required String itemId,
    required File destFile,
    bool Function()? isCancelled,
  }) async {
    final gate = itemGates[itemId];
    if (gate != null) await gate.future;
    if (isCancelled?.call() == true) {
      throw StateError('Decryption cancelled.');
    }
    await destFile.parent.create(recursive: true);
    await destFile.writeAsBytes(
      bytesByItem[itemId] ?? utf8.encode('secret-$itemId'),
      flush: true,
    );
  }

  @override
  Future<void> deleteItems({
    required String boxId,
    required List<String> itemIds,
  }) async {
    deletedItemIds.addAll(itemIds);
    await super.deleteItems(boxId: boxId, itemIds: itemIds);
  }

  @override
  Future<Uint8List> readComicPage({
    required String sessionId,
    required int pageIndex,
  }) async {
    final gate = pageGates[pageIndex];
    if (gate != null) await gate.future;
    return comicPages[pageIndex] ?? Uint8List(0);
  }
}

Uint8List _u32be(int v) {
  final b = Uint8List(4);
  ByteData.sublistView(b).setUint32(0, v, Endian.big);
  return b;
}

Uint8List _u32le(int v) {
  final b = Uint8List(4);
  ByteData.sublistView(b).setUint32(0, v, Endian.little);
  return b;
}

Uint8List _mp4Box(String type, Uint8List body) {
  final b = BytesBuilder()
    ..add(_u32be(8 + body.length))
    ..add(latin1.encode(type))
    ..add(body);
  return b.toBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Finding 2: Fail-closed moveItems & cancelled decryptItemToFile', () {
    test('moveItems refuses cyclic trees and unresolved IDs without deleting source items', () async {
      final repo = _Pass2Repo();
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
        ..useTree = true
        ..tree[null] = [folderA]
        ..tree[folderA.id] = [folderB]
        ..tree[folderB.id] = [folderA];

      final transfer = CrossBoxTransferUseCase(vaultRepository: repo);
      addTearDown(transfer.dispose);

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
    });

    test('TamalockBundleStore.decryptItemToFile aborts before creating deleted parent dir when cancelled', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p2_f2_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final store = TamalockBundleStore(
        localRootDir: Directory('${tempDir.path}/boxes'),
        deviceId: 'test-device-p2',
        defaultArgon2Params: const Argon2idParams(
          memoryKiB: 1024,
          iterations: 1,
          parallelism: 1,
        ),
      );
      final session = await store.createBox(name: 'Vault', password: 'pw');
      final input = File('${tempDir.path}/in.txt')..writeAsStringSync('secret');
      final rec = await store.importFile(
        boxId: session.boxId,
        sourceFile: input,
        name: 'in.txt',
        kind: 'file',
        mimeType: 'text/plain',
      );
      final deletedParent = Directory('${tempDir.path}/gone_staging');
      await expectLater(
        store.decryptItemToFile(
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
  });

  group('Finding 3: VaultExternalDragExporter pre-existing directory rollback', () {
    test('cleans every written file inside pre-existing subfolders and colliding files on lock', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p2_f3_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final repo = _Pass2Repo();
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
      final gate = Completer<void>();
      repo
        ..useTree = true
        ..tree[null] = [root]
        ..tree[root.id] = [colliding, sub]
        ..tree[sub.id] = [nested, blocker]
        ..bytesByItem[colliding.id] = Uint8List.fromList(utf8.encode('PLAINTEXT'))
        ..bytesByItem[nested.id] = Uint8List.fromList(utf8.encode('PLAINTEXT'))
        ..bytesByItem[blocker.id] = Uint8List.fromList(utf8.encode('BLOCKER'))
        ..itemGates[blocker.id] = gate;

      // Pre-existing destination directory, subfolder, and colliding file.
      final destRoot = Directory('${tempDir.path}/preexisting')..createSync();
      final destSub = Directory('${destRoot.path}/Sub')..createSync();
      final collidingFile = File('${destRoot.path}/existing.txt')
        ..writeAsStringSync('old');

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(boxId: box.id, itemIds: [root.id]);

      final future = exporter.fulfillItem(
        dragId: dragId,
        itemId: root.id,
        destinationPath: destRoot.path,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await repo.lockBox(box.id);
      gate.complete();

      expect(await future, isFalse);
      expect(collidingFile.existsSync(), isFalse);
      expect(File('${destSub.path}/nested.txt').existsSync(), isFalse);
      expect(File('${destSub.path}/blocker.txt').existsSync(), isFalse);
      expect(destRoot.existsSync(), isTrue);
      expect(destSub.existsSync(), isTrue);
    });
  });

  group('Finding 4: Shared AtomicFileIo.sanitizeExportFilename', () {
    test('neutralizes ADS colons, illegal chars, reserved Windows names, and UTF-8 byte overflows', () {
      expect(
        AtomicFileIo.sanitizeExportFilename('report.txt:hidden'),
        'report.txt_hidden',
      );
      expect(
        AtomicFileIo.sanitizeExportFilename('a<b>c:d"e|f?g*.txt'),
        'a_b_c_d_e_f_g_.txt',
      );
      expect(AtomicFileIo.sanitizeExportFilename('CON'), '_CON');
      expect(AtomicFileIo.sanitizeExportFilename('nul.txt'), '_nul.txt');
      expect(AtomicFileIo.sanitizeExportFilename('com1.log'), '_com1.log');
      expect(AtomicFileIo.sanitizeExportFilename('LPT9.pdf'), '_LPT9.pdf');
      expect(AtomicFileIo.sanitizeExportFilename('trail. . '), 'trail');

      final emojiName = '${List.filled(100, '🔐').join()}.png';
      final sanitized = AtomicFileIo.sanitizeExportFilename(
        emojiName,
        maxUtf8Bytes: 180,
      );
      expect(utf8.encode(sanitized).length, lessThanOrEqualTo(180));
      expect(sanitized.endsWith('.png'), isTrue);
      // Must round-trip cleanly as valid UTF-8.
      expect(utf8.decode(utf8.encode(sanitized)), sanitized);
    });
  });

  group('Finding 6: Audio, Comic, and Photo RAM zeroization', () {
    test('VaultAudioPlaybackController zeroizes track 1 artwork when switching to track 2', () async {
      final repo = _Pass2Repo();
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
      final art1 = Uint8List.fromList([1, 2, 3, 4, 5]);
      final art2 = Uint8List.fromList([9, 8, 7, 6, 5]);
      final t1 = VaultItem(
        id: 'a1',
        parentFolderId: null,
        kind: VaultItemKind.audio,
        name: 'one.mp3',
        mimeType: 'audio/mpeg',
        sizeBytes: 32,
        durationSeconds: 60,
        createdAt: DateTime.utc(2026),
        hasThumbnail: true,
      );
      final t2 = VaultItem(
        id: 'a2',
        parentFolderId: null,
        kind: VaultItemKind.audio,
        name: 'two.mp3',
        mimeType: 'audio/mpeg',
        sizeBytes: 32,
        durationSeconds: 60,
        createdAt: DateTime.utc(2026),
        hasThumbnail: true,
      );
      repo
        ..thumbsByItem[t1.id] = art1
        ..thumbsByItem[t2.id] = art2;

      final controller = VaultAudioPlaybackController(
        vaultRepository: repo,
        preferencesRepository: prefs,
        enableNativePlayback: false,
      );
      addTearDown(controller.dispose);

      await controller.playQueue(boxId: box.id, items: [t1, t2], initialIndex: 0);
      expect(art1.any((b) => b != 0), isTrue);

      await controller.playTrackAtIndex(1);
      expect(art1.every((b) => b == 0), isTrue);
      expect(controller.state.artworkBytes, same(art2));
    });

    test('VaultComicPageSource zeroizes evicted, cleared, and post-close page buffers', () async {
      final repo = _Pass2Repo();
      await repo.initialize();
      addTearDown(repo.dispose);
      final pagesMeta = [
        for (var i = 0; i < 16; i++)
          ComicPageMeta(index: i, label: '${i + 1}', width: 100, height: 150),
      ];
      for (var i = 0; i < 16; i++) {
        repo.comicPages[i] = Uint8List.fromList([i + 1, i + 2, i + 3]);
      }
      final lateGate = Completer<void>();
      repo.pageGates[15] = lateGate;

      final source = VaultComicPageSource(
        vaultRepository: repo,
        sessionId: 'sess-1',
        title: 'Comic',
        pages: pagesMeta,
        chapters: const [],
      );

      final p0 = await source.loadPageBytes(0);
      expect(p0, isNotNull);
      for (var i = 1; i < 15; i++) {
        await source.loadPageBytes(i);
      }
      // Page 0 must have been LRU-evicted and zeroized.
      expect(p0!.every((b) => b == 0), isTrue);

      final lateFuture = source.loadPageBytes(15);
      final p14 = repo.comicPages[14]!;
      source.clearCache();
      expect(p14.every((b) => b == 0), isTrue);

      lateGate.complete();
      expect(await lateFuture, isNull);
      expect(repo.comicPages[15]!.every((b) => b == 0), isTrue);
    });

    test('PhotoViewerViewModel zeroizes evicted in-flight photo buffers', () async {
      final repo = _Pass2Repo();
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'Photos',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final photos = [
        for (var i = 0; i < 10; i++)
          VaultItem(
            id: 'p-$i',
            parentFolderId: null,
            kind: VaultItemKind.photo,
            name: 'p$i.png',
            mimeType: 'image/png',
            sizeBytes: 8,
            createdAt: DateTime.utc(2026),
            hasThumbnail: false,
          ),
      ];
      for (var i = 0; i < 10; i++) {
        repo.bytesByItem['p-$i'] = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, i + 1]);
      }
      final slowGate = Completer<void>();
      repo.itemGates['p-0'] = slowGate;

      final vm = PhotoViewerViewModel(
        vaultRepository: repo,
        boxId: box.id,
        photos: photos,
        initialIndex: 2,
      );
      addTearDown(vm.dispose);

      final evictedLoad = vm.loadPhotoBytes(photos[0]);
      // Load 8 other photos to evict p-0 while still in-flight.
      for (var i = 1; i <= 8; i++) {
        await vm.loadPhotoBytes(photos[i]);
      }
      slowGate.complete();
      await expectLater(evictedLoad, throwsStateError);
      expect(repo.bytesByItem['p-0']!.every((b) => b == 0), isTrue);
    });
  });

  group('Finding 7: AudioMetadataExtractor tag bounds & control-char stripping', () {
    test('ignores oversized frames and strips control chars across ID3v2, FLAC, and MP4', () {
      // ID3v2.3 with oversized TIT2 (10 KiB) and control-char TPE1
      final bigPayload = Uint8List.fromList([3, ...List.filled(10 * 1024, 0x01)]);
      final artistPayload = Uint8List.fromList([
        3,
        ...utf8.encode('A\x01B\x07C'),
      ]);
      final id3 = BytesBuilder()
        ..add(ascii.encode('ID3'))
        ..add([3, 0, 0])
        ..add([0, 0, 0x54, 0x00]) // > 10 KiB syncsafe
        ..add(ascii.encode('TIT2'))
        ..add(_u32be(bigPayload.length))
        ..add([0, 0])
        ..add(bigPayload)
        ..add(ascii.encode('TPE1'))
        ..add(_u32be(artistPayload.length))
        ..add([0, 0])
        ..add(artistPayload);
      final id3Meta = AudioMetadataExtractor.extract(id3.toBytes());
      expect(id3Meta.title, isNull);
      expect(id3Meta.artist, 'ABC');

      // FLAC Vorbis with oversized TITLE and control-char ARTIST
      final bigTitle = utf8.encode('TITLE=${List.filled(9000, 'x').join()}');
      final okArtist = utf8.encode('ARTIST=DJ\x01\x02Test');
      final vendor = utf8.encode('v');
      final vorbis = BytesBuilder()
        ..add(_u32le(vendor.length))
        ..add(vendor)
        ..add(_u32le(2))
        ..add(_u32le(bigTitle.length))
        ..add(bigTitle)
        ..add(_u32le(okArtist.length))
        ..add(okArtist);
      final vBytes = vorbis.toBytes();
      final flac = BytesBuilder()
        ..add(ascii.encode('fLaC'))
        ..add([0x84, (vBytes.length >> 16) & 0xFF, (vBytes.length >> 8) & 0xFF, vBytes.length & 0xFF])
        ..add(vBytes);
      final flacMeta = AudioMetadataExtractor.extract(flac.toBytes());
      expect(flacMeta.title, isNull);
      expect(flacMeta.artist, 'DJTest');

      // MP4 with oversized ©nam and control-char ©ART
      final bigNamData = _mp4Box(
        'data',
        Uint8List.fromList([0, 0, 0, 1, 0, 0, 0, 0, ...List.filled(9000, 0x41)]),
      );
      final okArtData = _mp4Box(
        'data',
        Uint8List.fromList([0, 0, 0, 1, 0, 0, 0, 0, ...utf8.encode('S\x01o\x1Fn\x7Fg')]),
      );
      final ilst = _mp4Box(
        'ilst',
        Uint8List.fromList([
          ..._mp4Box('\u00A9nam', bigNamData),
          ..._mp4Box('\u00A9ART', okArtData),
        ]),
      );
      final mp4 = Uint8List.fromList([
        ..._mp4Box('ftyp', Uint8List.fromList(ascii.encode('M4A \x00\x00\x00\x00'))),
        ..._mp4Box('moov', _mp4Box('udta', _mp4Box('meta', Uint8List.fromList([0, 0, 0, 0, ...ilst])))),
      ]);
      final mp4Meta = AudioMetadataExtractor.extract(mp4);
      expect(mp4Meta.title, isNull);
      expect(mp4Meta.artist, 'Song');
    });
  });

  group('Finding 8: AtomicFileIo.openExclusivePrivateFile POSIX fd writer', () {
    test('writes directly to verified 0600 fd, flushes, closes, and rejects symlinks', () async {
      if (Platform.isWindows) return;
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p2_f8_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final path = '${tempDir.path}/direct.bin';
      final payload = Uint8List.fromList(List.generate(300 * 1024, (i) => i % 251));
      final writer = await AtomicFileIo.openExclusivePrivateFile(path);
      try {
        await writer.writeFrom(payload);
        await writer.flush();
      } finally {
        await writer.close();
      }

      final f = File(path);
      expect(f.statSync().mode & 0x1FF, 0x180);
      expect(f.readAsBytesSync(), equals(payload));

      final linkPath = '${tempDir.path}/link.bin';
      Link(linkPath).createSync(path);
      await expectLater(
        AtomicFileIo.openExclusivePrivateFile(linkPath),
        throwsA(isA<FileSystemException>()),
      );
    });
  });
}
