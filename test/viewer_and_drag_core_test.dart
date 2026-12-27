import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/media/audio_metadata_extractor.dart';
import 'package:tamalock/core/media/trickplay_pack.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/core/vault/metadata_log.dart';
import 'package:tamalock/data/repositories/local_vault_repository.dart';
import 'package:tamalock/data/repositories/mock_vault_repository.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/data/services/preferences_service.dart';
import 'package:tamalock/data/services/tamalock_platform_bridge.dart';
import 'package:tamalock/data/services/vault_external_drag_exporter.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/domain/use_cases/cross_box_transfer_use_case.dart';
import 'package:tamalock/ui/core/vault_audio_playback_controller.dart';

Uint8List _u32be(int v) {
  final out = Uint8List(4);
  ByteData.sublistView(out).setUint32(0, v, Endian.big);
  return out;
}

Uint8List _u32le(int v) {
  final out = Uint8List(4);
  ByteData.sublistView(out).setUint32(0, v, Endian.little);
  return out;
}

Uint8List _buildFlacWithVorbisComments(List<String> comments) {
  final payload = BytesBuilder();
  final vendor = utf8.encode('test');
  payload
    ..add(_u32le(vendor.length))
    ..add(vendor)
    ..add(_u32le(comments.length));
  for (final c in comments) {
    final bytes = utf8.encode(c);
    payload
      ..add(_u32le(bytes.length))
      ..add(bytes);
  }
  final block = payload.toBytes();
  final out = BytesBuilder()
    ..add(ascii.encode('fLaC'))
    // last-metadata-block flag (0x80) | VORBIS_COMMENT type (4) = 0x84
    ..add([0x84, (block.length >> 16) & 0xFF, (block.length >> 8) & 0xFF, block.length & 0xFF])
    ..add(block);
  return out.toBytes();
}

Uint8List _mp4Box(String type, Uint8List body) {
  final out = BytesBuilder()
    ..add(_u32be(8 + body.length))
    ..add(ascii.encode(type))
    ..add(body);
  return out.toBytes();
}

Uint8List _mp4TextAtom(String type, String value) {
  final text = utf8.encode(value);
  final dataBody = BytesBuilder()
    ..add([0, 0, 0, 1]) // UTF-8 type flag
    ..add([0, 0, 0, 0]) // locale
    ..add(text);
  final dataBox = _mp4Box('data', dataBody.toBytes());
  final out = BytesBuilder()
    ..add(_u32be(8 + dataBox.length))
    ..add(latin1.encode(type))
    ..add(dataBox);
  return out.toBytes();
}

Uint8List _buildM4aWithTags({
  required String title,
  required String artist,
  required String album,
}) {
  final ftyp = _mp4Box('ftyp', Uint8List.fromList(ascii.encode('M4A \x00\x00\x00\x00')));
  final ilstBody = BytesBuilder()
    ..add(_mp4TextAtom('\u00A9nam', title))
    ..add(_mp4TextAtom('\u00A9ART', artist))
    ..add(_mp4TextAtom('\u00A9alb', album));
  final ilst = _mp4Box('ilst', ilstBody.toBytes());
  final metaBody = BytesBuilder()
    ..add([0, 0, 0, 0]) // version/flags
    ..add(ilst);
  final meta = _mp4Box('meta', metaBody.toBytes());
  final udta = _mp4Box('udta', meta);
  final moov = _mp4Box('moov', udta);
  return (BytesBuilder()
        ..add(ftyp)
        ..add(moov))
      .toBytes();
}

Uint8List _buildOggOpusWithComments(List<String> comments) {
  final packet = BytesBuilder()..add(ascii.encode('OpusTags'));
  final vendor = utf8.encode('test');
  packet
    ..add(_u32le(vendor.length))
    ..add(vendor)
    ..add(_u32le(comments.length));
  for (final c in comments) {
    final bytes = utf8.encode(c);
    packet
      ..add(_u32le(bytes.length))
      ..add(bytes);
  }
  final body = packet.toBytes();
  final header = BytesBuilder()
    ..add(ascii.encode('OggS'))
    ..add([0, 0]) // version, headerType
    ..add(Uint8List(8)) // granule
    ..add(Uint8List(4)) // serial
    ..add(Uint8List(4)) // seq
    ..add(Uint8List(4)) // crc
    ..add([1, body.length])
    ..add(body);
  return header.toBytes();
}

class _InMemoryTestBridge extends TamalockPlatformBridge {
  _InMemoryTestBridge(this.rootDir);

  final Directory rootDir;

  @override
  Future<PlatformVaultEnvironment> getEnvironment() async {
    return PlatformVaultEnvironment(
      biometryKind: BiometryKind.none,
      isICloudAvailable: false,
      localBoxesDir: Directory('${rootDir.path}/local'),
      deviceId: 'test-device-01',
    );
  }

  @override
  Future<void> syncDomains(List<({String id, String name})> boxes) async {}
  @override
  Future<void> syncSessionUnlock({
    required String boxId,
    required String boxName,
    required Uint8List masterKeyBytes,
  }) async {}
  @override
  Future<void> syncSessionLock({
    required String boxId,
    required String boxName,
  }) async {}
  @override
  Future<void> syncSessionLockAll(List<({String id, String name})> boxes) async {}
  @override
  Future<Set<String>?> listUnlockedSessionBoxIds() async => const {};
  @override
  Future<void> updateNowPlaying({
    required String title,
    String? artist,
    required double durationSeconds,
    required double positionSeconds,
    required bool isPlaying,
    double playbackRate = 1.0,
    Uint8List? artworkBytes,
  }) async {}
  @override
  Future<void> clearNowPlaying() async {}
}

void main() {
  group('Trickplay Crypto & Pack Format', () {
    test('deriveTrickplayKey separates domains per item UUID', () async {
      final master = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      final keyA = await PqCrypto.deriveTrickplayKey(master, 'item-aaa');
      final keyB = await PqCrypto.deriveTrickplayKey(master, 'item-bbb');
      final keyAUpper = await PqCrypto.deriveTrickplayKey(master, 'ITEM-AAA');
      final thumbA = await PqCrypto.deriveThumbKey(master, 'item-aaa');

      expect(keyA, equals(keyAUpper));
      expect(keyA, isNot(equals(keyB)));
      expect(keyA, isNot(equals(thumbA)));
    });

    test('TrickplayPack round-trips frames and rejects corrupt bounds', () {
      final f1 = Uint8List.fromList([1, 2, 3, 4]);
      final f2 = Uint8List.fromList([5, 6, 7, 8, 9]);
      final f3 = Uint8List.fromList([10, 11]);
      final encoded = TrickplayPack.encode([f1, f2, f3]);
      final decoded = TrickplayPack.decode(encoded);

      expect(decoded.frameCount, 3);
      expect(decoded.frameBytesAt(0.0), equals(f1));
      expect(decoded.frameBytesAt(0.5), equals(f2));
      expect(decoded.frameBytesAt(1.0), equals(f3));

      expect(() => TrickplayPack.encode(const []), throwsFormatException);
      expect(
        () => TrickplayPack.decode(Uint8List.fromList([0, 0, 0, 0, 0, 0, 0, 0])),
        throwsFormatException,
      );
      final tooMany = List<Uint8List>.filled(
        TrickplayPack.maxFrames + 1,
        Uint8List.fromList([1]),
      );
      expect(() => TrickplayPack.encode(tooMany), throwsFormatException);

      final corrupt = Uint8List.fromList(encoded);
      ByteData.sublistView(corrupt).setUint32(8, 999999, Endian.big);
      expect(() => TrickplayPack.decode(corrupt), throwsFormatException);
    });
  });

  group('CRDT Forward-Compatibility & Media Progress', () {
    test('UpsertMediaProgressOp and UnknownMetaOp preserve wire data across compaction', () {
      final t1 = const HlcTimestamp(wallMs: 1000, counter: 0, deviceId: 'dev-a');
      final t2 = const HlcTimestamp(wallMs: 2000, counter: 0, deviceId: 'dev-a');
      final unknownJson = <String, dynamic>{
        'opId': 'op-future-1',
        'ts': t1.toJson(),
        'kind': 'future_reaction_v9',
        'targetId': 'item-1',
        'payload': {'emoji': 'star', 'nested': {'score': 42}},
      };
      final unknownOp = VaultMetaOp.fromJson(unknownJson);
      expect(unknownOp, isA<UnknownMetaOp>());
      expect(unknownOp.wireKind, 'future_reaction_v9');

      final log = EncryptedMetadataLog(
        deviceId: 'dev-a',
        ops: [
          UpsertMediaProgressOp(
            opId: 'prog-1',
            timestamp: t1,
            targetId: 'vid-1',
            positionMilliseconds: 1000,
            durationMilliseconds: 60000,
            lastOpenedAtMilliseconds: 1000,
          ),
          UpsertMediaProgressOp(
            opId: 'prog-2',
            timestamp: t2,
            targetId: 'vid-1',
            positionMilliseconds: 15000,
            durationMilliseconds: 60000,
            playbackRate: 1.5,
            lastOpenedAtMilliseconds: 2000,
          ),
          unknownOp,
        ],
      );

      final compacted = log.compact();
      expect(compacted.ops.length, 2);
      final roundTripped = EncryptedMetadataLog.fromJson(compacted.toJson());
      final prog = roundTripped.ops.whereType<UpsertMediaProgressOp>().single;
      expect(prog.positionMilliseconds, 15000);
      expect(prog.playbackRate, 1.5);
      final keptUnknown = roundTripped.ops.whereType<UnknownMetaOp>().single;
      expect(keptUnknown.rawKind, 'future_reaction_v9');
      expect(keptUnknown.rawPayload['nested']['score'], 42);
    });
  });

  group('AudioMetadataExtractor Text Tags', () {
    test('extracts FLAC, M4A, and Ogg/Opus title/artist/album tags', () {
      final flac = AudioMetadataExtractor.extract(
        _buildFlacWithVorbisComments([
          'TITLE=Dawn Track',
          'ARTIST=Composer One',
          'ALBUM=Night Sessions',
        ]),
      );
      expect(flac.title, 'Dawn Track');
      expect(flac.artist, 'Composer One');
      expect(flac.album, 'Night Sessions');

      final m4a = AudioMetadataExtractor.extract(
        _buildM4aWithTags(
          title: 'Glass Harbor',
          artist: 'Studio Two',
          album: 'Coastal',
        ),
      );
      expect(m4a.title, 'Glass Harbor');
      expect(m4a.artist, 'Studio Two');
      expect(m4a.album, 'Coastal');

      final ogg = AudioMetadataExtractor.extract(
        _buildOggOpusWithComments([
          'title=Echo Field',
          'artist=Signal Three',
          'album=Tape IV',
        ]),
      );
      expect(ogg.title, 'Echo Field');
      expect(ogg.artist, 'Signal Three');
      expect(ogg.album, 'Tape IV');
    });
  });

  group('LocalVaultRepository Search, Collections & Trickplay Cleanup', () {
    late Directory tempDir;
    late LocalVaultRepository repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('tamalock_viewer_test_');
      final store = TamalockBundleStore(
        localRootDir: Directory('${tempDir.path}/local'),
        deviceId: 'test-device-01',
        defaultArgon2Params: const Argon2idParams(
          memoryKiB: 1024,
          iterations: 1,
          parallelism: 1,
        ),
      );
      repo = LocalVaultRepository(
        platformBridge: _InMemoryTestBridge(tempDir),
        storeOverride: store,
      );
      await repo.initialize();
    });

    tearDown(() async {
      repo.dispose();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('persists trickplay .tpt, returns recursive search hits, renames collection, and deletes .tpt', () async {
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

      final sampleFile = File('${tempDir.path}/clip.mp4');
      await sampleFile.writeAsBytes(Uint8List.fromList(List<int>.filled(64, 7)));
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
      final loaded = await repo.loadTrickplay(box.id, item.id);
      expect(loaded, equals(pack));

      final tptFile = File(
        '${tempDir.path}/local/${box.id.toLowerCase()}.tamalock/thumbs/${item.id.toLowerCase()}.tpt',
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
  });

  group('CrossBoxTransferUseCase & VaultExternalDragExporter', () {
    late Directory tempDir;
    late LocalVaultRepository repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('tamalock_transfer_test_');
      final store = TamalockBundleStore(
        localRootDir: Directory('${tempDir.path}/local'),
        deviceId: 'test-device-02',
        defaultArgon2Params: const Argon2idParams(
          memoryKiB: 1024,
          iterations: 1,
          parallelism: 1,
        ),
      );
      repo = LocalVaultRepository(
        platformBridge: _InMemoryTestBridge(tempDir),
        storeOverride: store,
      );
      await repo.initialize();
    });

    tearDown(() async {
      repo.dispose();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('CrossBoxTransferUseCase copies by default, moves when requested, and aborts on lock', () async {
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
      final file = File('${tempDir.path}/note.txt');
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

      // Abort clears progress cleanly on box lock
      await repo.lockBox(dst.id);
      transfer.abortForBox(dst.id);
      expect(transfer.progress.value, isNull);
    });

    test('VaultExternalDragExporter lazily exports folders and aborts on box lock', () async {
      final box = await repo.createBox(
        name: 'Export',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final folder = await repo.createFolder(boxId: box.id, name: 'Bundle');
      final f1 = File('${tempDir.path}/a.txt');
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
      final outDir = '${tempDir.path}/dropped_bundle';
      final ok = await exporter.fulfillItem(
        dragId: dragId,
        itemId: folder.id,
        destinationPath: outDir,
      );
      expect(ok, isTrue);
      expect(await File('$outDir/a.txt').readAsString(), 'alpha');

      // Locking box immediately aborts active sessions
      await repo.lockBox(box.id);
      expect(exporter.activeSessionCount, 0);
      final blocked = await exporter.fulfillItem(
        dragId: dragId,
        itemId: folder.id,
        destinationPath: '${tempDir.path}/dropped_after_lock',
      );
      expect(blocked, isFalse);
    });
  });

  group('VaultAudioPlaybackController', () {
    test('supports queue navigation, repeat/shuffle, video-pause guard, and lockout teardown', () async {
      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      final prefs = PreferencesRepository(service: InMemoryPreferencesService());
      await prefs.load();
      final controller = VaultAudioPlaybackController(
        vaultRepository: repo,
        preferencesRepository: prefs,
        enableNativePlayback: false,
      );
      addTearDown(controller.dispose);

      final baseAudio = (await repo.listItems(boxId: 'box-manga'))
          .firstWhere((i) => i.isAudio);
      final secondAudio = VaultItem(
        id: 'audio-2',
        parentFolderId: baseAudio.parentFolderId,
        kind: VaultItemKind.audio,
        name: 'Track 2.mp3',
        mimeType: baseAudio.mimeType,
        sizeBytes: baseAudio.sizeBytes,
        createdAt: baseAudio.createdAt,
        hasThumbnail: false,
      );

      await controller.playQueue(
        boxId: 'box-manga',
        items: [baseAudio, secondAudio],
        initialIndex: 0,
        autoPlay: true,
      );
      expect(controller.state.hasActiveTrack, isTrue);
      expect(controller.state.isPlaying, isTrue);
      expect(controller.state.hasNext, isTrue);

      await controller.skipNext();
      expect(controller.state.currentIndex, 1);

      controller.cycleRepeatMode();
      expect(controller.state.repeatMode, AudioRepeatMode.all);
      controller.toggleShuffle();
      expect(controller.state.shuffleEnabled, isTrue);

      controller.pauseForVideoPlayback();
      expect(controller.state.isPlaying, isFalse);

      await repo.lockBox('box-manga');
      expect(controller.state.hasActiveTrack, isFalse);
      expect(controller.state.isPlaying, isFalse);
    });
  });
}
