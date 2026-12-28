import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tamalock/core/crypto/crypto_worker.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/media/audio_metadata_extractor.dart';
import 'package:tamalock/core/storage/bundle_paths.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/core/storage/vault_blob_repository.dart';
import 'package:tamalock/data/repositories/local_vault_repository.dart';
import 'package:tamalock/data/repositories/mock_vault_repository.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/data/repositories/vault_repository.dart';
import 'package:tamalock/data/services/preferences_service.dart';
import 'package:tamalock/data/services/tamalock_platform_bridge.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/domain/use_cases/cross_box_transfer_use_case.dart';
import 'package:tamalock/reader/subtitle_parser.dart';
import 'package:tamalock/services/encrypted_media_server.dart';
import 'package:tamalock/theme/app_theme.dart';
import 'package:tamalock/ui/core/vault_audio_playback_controller.dart';
import 'package:tamalock/ui/core/vault_lockout_guard.dart';
import 'package:tamalock/ui/features/box_auth/view_models/unlock_box_view_model.dart';
import 'package:tamalock/ui/features/box_browser/view_models/box_browser_view_model.dart';
import 'package:tamalock/ui/features/box_browser/views/browser_top_bar.dart';
import 'package:tamalock/ui/features/media_gallery/views/media_gallery_view.dart';
import 'package:tamalock/ui/features/photo_viewer/views/photo_viewer_view.dart';

class _ThrowingBiometricEnrollRepo extends MockVaultRepository {
  _ThrowingBiometricEnrollRepo({required super.capabilities})
    : super(seeded: true);

  @override
  Future<BoxSummary> unlockBox({
    required String boxId,
    String? password,
    bool useBiometric = false,
  }) async {
    final target = findBox(boxId)!;
    final unlocked = target.copyWith(isUnlocked: true);
    // Delegate to MockVaultRepository so listeners and box list update.
    return super.unlockBox(
      boxId: boxId,
      password: password,
      useBiometric: useBiometric,
    ).catchError((_) => unlocked);
  }

  @override
  Future<BoxSummary> setBiometricEnabled({
    required String boxId,
    required bool enabled,
  }) async {
    throw StateError('Biometric hardware enrollment failed');
  }
}

class _ZeroByteTmsRepo extends MockVaultRepository {
  _ZeroByteTmsRepo() : super(seeded: true);

  final Map<String, Uint8List> _videoBytes = {};

  void putVideo(String itemId, Uint8List bytes) {
    _videoBytes[itemId] = bytes;
  }

  @override
  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) async {
    if (_videoBytes.containsKey(itemId)) {
      return _videoBytes[itemId]!.length;
    }
    throw PathNotFoundException(itemId, const OSError('No .tmi item', 2));
  }

  @override
  Future<Uint8List> readSubtitleBytes({
    required String boxId,
    required String subId,
  }) async => Uint8List(0);

  @override
  Future<VaultItemRangeReader> openItemRangeReader({
    required String boxId,
    required String itemId,
  }) async {
    final data = _videoBytes[itemId] ?? Uint8List(0);
    return _MemoryRangeReader(data);
  }
}

final class _MemoryRangeReader implements VaultItemRangeReader {
  _MemoryRangeReader(this._data);
  final Uint8List _data;

  @override
  int get plaintextSize => _data.length;

  @override
  Future<Uint8List> readRange({
    required int offset,
    required int length,
  }) async {
    if (offset >= _data.length) return Uint8List(0);
    final end = (offset + length).clamp(offset, _data.length);
    return Uint8List.fromList(_data.sublist(offset, end));
  }

  @override
  Future<void> close() async {}
}

class _CountingThumbnailRepo extends MockVaultRepository {
  _CountingThumbnailRepo() : super(seeded: true);

  final Map<String, int> thumbnailLoadCounts = {};

  @override
  Future<Uint8List?> loadThumbnail(String boxId, String itemId) async {
    thumbnailLoadCounts[itemId] = (thumbnailLoadCounts[itemId] ?? 0) + 1;
    // 1x1 transparent PNG
    return base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );
  }
}

Uint8List _syncSafeBytes(int value) => Uint8List.fromList([
  (value >> 21) & 0x7F,
  (value >> 14) & 0x7F,
  (value >> 7) & 0x7F,
  value & 0x7F,
]);

Uint8List _u32Be(int value) {
  final out = Uint8List(4);
  ByteData.sublistView(out).setUint32(0, value, Endian.big);
  return out;
}

Uint8List _u32Le(int value) {
  final out = Uint8List(4);
  ByteData.sublistView(out).setUint32(0, value, Endian.little);
  return out;
}

Uint8List _buildId3v23WithExtendedHeader({required String title}) {
  // ID3v2.3 extended header: 4-byte size (6) + 2-byte flags + 4-byte padding size
  final extHeader = BytesBuilder()
    ..add(_u32Be(6))
    ..add([0x00, 0x00])
    ..add(_u32Be(0));
  final titleBytes = utf8.encode(title);
  final frameBody = BytesBuilder()
    ..addByte(3) // UTF-8
    ..add(titleBytes);
  final frameBodyBytes = frameBody.toBytes();
  final frame = BytesBuilder()
    ..add(ascii.encode('TIT2'))
    ..add(_u32Be(frameBodyBytes.length))
    ..add([0x00, 0x00])
    ..add(frameBodyBytes);

  final payload = BytesBuilder()
    ..add(extHeader.toBytes())
    ..add(frame.toBytes());
  final payloadBytes = payload.toBytes();

  return (BytesBuilder()
        ..add(ascii.encode('ID3'))
        ..addByte(3) // ID3v2.3
        ..addByte(0) // revision
        ..addByte(0x40) // extended header flag
        ..add(_syncSafeBytes(payloadBytes.length))
        ..add(payloadBytes))
      .toBytes();
}

Uint8List _buildOggPage({
  required int headerType,
  required int serial,
  required int pageSeq,
  required Uint8List body,
  required List<int> lacingTable,
}) {
  return (BytesBuilder()
        ..add(ascii.encode('OggS'))
        ..addByte(0) // version
        ..addByte(headerType)
        ..add(Uint8List(8)) // granule position
        ..add(_u32Le(serial))
        ..add(_u32Le(pageSeq))
        ..add(Uint8List(4)) // CRC (not validated by extractor)
        ..addByte(lacingTable.length)
        ..add(lacingTable)
        ..add(body))
      .toBytes();
}

List<int> _buildFlacPictureBlock(Uint8List imageBytes) {
  final mime = ascii.encode('image/png');
  return (BytesBuilder()
        ..add(_u32Be(3)) // front cover
        ..add(_u32Be(mime.length))
        ..add(mime)
        ..add(_u32Be(0)) // empty description
        ..add(_u32Be(1)) // width
        ..add(_u32Be(1)) // height
        ..add(_u32Be(24)) // depth
        ..add(_u32Be(0)) // colors
        ..add(_u32Be(imageBytes.length))
        ..add(imageBytes))
      .toBytes();
}

Uint8List _buildTwoPageOggVorbisWithPicture({
  required String title,
  required Uint8List artworkBytes,
}) {
  final picBlock = Uint8List.fromList(_buildFlacPictureBlock(artworkBytes));
  final picComment = ascii.encode(
    'METADATA_BLOCK_PICTURE=${base64Encode(picBlock)}',
  );
  final titleComment = utf8.encode('TITLE=$title');

  final packet = (BytesBuilder()
        ..add([0x03, 0x76, 0x6F, 0x72, 0x62, 0x69, 0x73]) // "\x03vorbis"
        ..add(_u32Le(0)) // vendor length
        ..add(_u32Le(2)) // 2 comments
        ..add(_u32Le(titleComment.length))
        ..add(titleComment)
        ..add(_u32Le(picComment.length))
        ..add(picComment))
      .toBytes();

  // Force the packet to split across two OggS pages with lacing=255 on page 1.
  expect(packet.length, greaterThan(255));
  final page1Body = Uint8List.sublistView(packet, 0, 255);
  final page2Body = Uint8List.sublistView(packet, 255);

  final page2Lacing = <int>[];
  var remaining = page2Body.length;
  while (remaining >= 255) {
    page2Lacing.add(255);
    remaining -= 255;
  }
  page2Lacing.add(remaining);

  return (BytesBuilder()
        ..add(
          _buildOggPage(
            headerType: 0x02, // BOS
            serial: 0x12345678,
            pageSeq: 0,
            body: page1Body,
            lacingTable: const [255],
          ),
        )
        ..add(
          _buildOggPage(
            headerType: 0x01, // continuation
            serial: 0x12345678,
            pageSeq: 1,
            body: page2Body,
            lacingTable: page2Lacing,
          ),
        ))
      .toBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget wrapGlass(Widget child) => GlassTheme(
    data: const GlassThemeData(),
    child: MaterialApp(theme: AppTheme.darkTheme(), home: child),
  );

  // ---------------------------------------------------------------------------
  // 1. PlatformVaultEnvironment.toCapabilities()
  // ---------------------------------------------------------------------------
  group('PlatformVaultEnvironment.toCapabilities()', () {
    test('resolves configured synced folder even when cloudSyncKind is none', () {
      final env = PlatformVaultEnvironment(
        biometryKind: BiometryKind.none,
        isICloudAvailable: false,
        localBoxesDir: Directory('/tmp/local'),
        deviceId: 'dev-1',
        cloudSyncKind: CloudSyncKind.none,
        supportsSyncedFolderConfig: true,
      );

      final caps = env.toCapabilities(configuredSyncedFolderPath: '/tmp/sync');
      expect(caps.cloudSyncKind, CloudSyncKind.syncedFolder);
      expect(caps.syncedFolderPath, '/tmp/sync');
      expect(caps.hasSyncedStorage, isTrue);
    });

    test('explicit empty configuredSyncedFolderPath overrides auto-detected dir', () {
      final env = PlatformVaultEnvironment(
        biometryKind: BiometryKind.none,
        isICloudAvailable: false,
        localBoxesDir: Directory('/tmp/local'),
        syncedBoxesDir: Directory('/tmp/auto-detected-sync'),
        deviceId: 'dev-1',
        supportsSyncedFolderConfig: true,
      );

      final caps = env.toCapabilities(configuredSyncedFolderPath: '');
      expect(caps.syncedFolderPath, isNull);
      expect(caps.cloudSyncKind, CloudSyncKind.none);
      expect(caps.hasSyncedStorage, isFalse);
    });
  });

  // ---------------------------------------------------------------------------
  // 2. SubtitleParser regressions
  // ---------------------------------------------------------------------------
  group('SubtitleParser Pass 1 regressions', () {
    test('ASS ignores pre-backslash translator comments and {p1} without drawing mode', () {
      const ass = r'''
[Script Info]
ScriptType: v4.00+
PlayResX: 1280
PlayResY: 720

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:01.00,0:00:04.00,Default,,0,0,0,,{redraw note}\NHello
Dialogue: 0,0:00:05.00,0:00:08.00,Default,,0,0,0,,{p1}Visible
Dialogue: 0,0:00:09.00,0:00:12.00,Default,,0,0,0,,{tl note\i1}Styled
''';

      final cues = SubtitleParser.parse(ass, filename: 'sample.ass');
      expect(cues, hasLength(3));
      expect(cues[0].plainText, '\nHello');
      expect(cues[1].plainText, 'Visible');
      expect(cues[2].plainText, 'Styled');
      expect(cues[2].spans.any((s) => s.text == 'Styled' && s.style.italic), isTrue);
    });

    test('HTML entity decoding avoids double unescape, keeps comparisons literal, strips <v Speaker>', () {
      const srt = '''
1
00:00:01,000 --> 00:00:03,000
&amp;lt;b&amp;gt;

2
00:00:04,000 --> 00:00:06,000
If x < 5 and y > 3

3
00:00:07,000 --> 00:00:09,000
<v Speaker>Hi</v>
''';

      final cues = SubtitleParser.parseSrt(srt);
      expect(cues, hasLength(3));
      // Single-pass decode: &amp;lt;b&amp;gt; must NOT double-unescape to <b>.
      expect(cues[0].plainText, '&lt;b&gt;');
      expect(cues[1].plainText, 'If x < 5 and y > 3');
      expect(cues[2].plainText, 'Hi');
    });

    test('WebVTT and SRT split cues separated by whitespace-only blank lines', () {
      const vtt = 'WEBVTT\n\n00:00.000 --> 00:02.000\nFirst\n   \n00:03.000 --> 00:05.000\nSecond\n';
      final vttCues = SubtitleParser.parseWebVtt(vtt);
      expect(vttCues, hasLength(2));
      expect(vttCues[0].plainText, 'First');
      expect(vttCues[1].plainText, 'Second');

      const srt = '1\n00:00:00,000 --> 00:00:02,000\nOne\n   \n2\n00:00:03,000 --> 00:00:05,000\nTwo\n';
      final srtCues = SubtitleParser.parseSrt(srt);
      expect(srtCues, hasLength(2));
      expect(srtCues[0].plainText, 'One');
      expect(srtCues[1].plainText, 'Two');
    });
  });

  // ---------------------------------------------------------------------------
  // 3. AudioMetadataExtractor regressions
  // ---------------------------------------------------------------------------
  group('AudioMetadataExtractor Pass 1 regressions', () {
    test('MP3 ID3v2.3 skips extended header (0x40) and extracts TIT2 title', () {
      final bytes = _buildId3v23WithExtendedHeader(title: 'Extended Title');
      final meta = AudioMetadataExtractor.extract(bytes);
      expect(meta.title, 'Extended Title');
    });

    test('Ogg Vorbis reassembles METADATA_BLOCK_PICTURE across two OggS pages', () {
      final fakePng = Uint8List.fromList(List<int>.generate(220, (i) => i & 0xFF));
      final bytes = _buildTwoPageOggVorbisWithPicture(
        title: 'Two Page Song',
        artworkBytes: fakePng,
      );
      final meta = AudioMetadataExtractor.extract(bytes);
      expect(meta.title, 'Two Page Song');
      expect(meta.artworkBytes, isNotNull);
      expect(meta.artworkBytes, equals(fakePng));
    });
  });

  // ---------------------------------------------------------------------------
  // 4. VaultBlobRepository.writeSubtitle size cap
  // ---------------------------------------------------------------------------
  group('VaultBlobRepository.writeSubtitle', () {
    test('throws invalid_argument when subtitle exceeds maxSubtitleBytes', () async {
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
    });
  });

  // ---------------------------------------------------------------------------
  // 5. CrossBoxTransferUseCase.moveItems with folder + child in targetIds
  // ---------------------------------------------------------------------------
  group('CrossBoxTransferUseCase.moveItems', () {
    test('moving both folder F and child C succeeds and preserves C inside F', () async {
      final tmp = await Directory.systemTemp.createTemp('tamalock_xfer_');
      const channel = MethodChannel('tamalock.test.pass1.xfer');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'listUnlockedSessionBoxIds') return <String>[];
        return null;
      });
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final store = TamalockBundleStore(
        localRootDir: Directory('${tmp.path}/local'),
        deviceId: 'test-dev-xfer',
        defaultArgon2Params: const Argon2idParams(
          memoryKiB: 1024,
          iterations: 1,
          parallelism: 1,
        ),
      );
      final repo = LocalVaultRepository(
        platformBridge: TamalockPlatformBridge(channel: channel),
        storeOverride: store,
      );
      await repo.initialize();
      addTearDown(repo.dispose);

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
      final srcFile = File('${tmp.path}/pic.bin')..writeAsBytesSync([1, 2, 3, 4]);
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

      // Source folder & child removed after move.
      expect(await repo.listItems(boxId: srcBox.id), isEmpty);

      // Destination contains moved folder with child preserved inside it.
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
  });

  // ---------------------------------------------------------------------------
  // 6. CryptoWorker.dispose() recovery
  // ---------------------------------------------------------------------------
  group('CryptoWorker.dispose()', () {
    test('dispose during startup handshake does not permanently disable worker', () async {
      final worker = CryptoWorker(idleTimeout: const Duration(seconds: 5));
      addTearDown(() => worker.dispose());

      final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      final noncePrefix = Uint8List.fromList([1, 2, 3, 4]);
      final uuidBytes = Uint8List.fromList(List<int>.generate(16, (i) => i));
      final plain = Uint8List.fromList(utf8.encode('hello worker'));

      // Fire an async op and immediately dispose before handshake finishes.
      final firstOp = worker.encryptChunks(
        fileKey: Uint8List.fromList(key),
        noncePrefix: Uint8List.fromList(noncePrefix),
        uuidBytes: Uint8List.fromList(uuidBytes),
        plaintext: Uint8List.fromList(plain),
        chunkSize: 64 * 1024,
        startChunkIndex: 0,
        totalChunks: 1,
      );
      await worker.dispose();
      // First op may either succeed via fallback or error due to dispose.
      try {
        await firstOp;
      } catch (_) {}

      // Subsequent encrypt/decrypt must still succeed cleanly on the worker.
      final encrypted = await worker.encryptChunks(
        fileKey: Uint8List.fromList(key),
        noncePrefix: Uint8List.fromList(noncePrefix),
        uuidBytes: Uint8List.fromList(uuidBytes),
        plaintext: Uint8List.fromList(plain),
        chunkSize: 64 * 1024,
        startChunkIndex: 0,
        totalChunks: 1,
      );
      final decrypted = await worker.decryptChunks(
        fileKey: Uint8List.fromList(key),
        noncePrefix: Uint8List.fromList(noncePrefix),
        uuidBytes: Uint8List.fromList(uuidBytes),
        encryptedBlocks: encrypted,
        chunkSize: 64 * 1024,
        plaintextSize: plain.length,
        firstChunk: 0,
        lastChunk: 0,
        totalChunks: 1,
        sliceOffsetInFirstChunk: 0,
        outputLength: plain.length,
      );
      expect(decrypted, equals(plain));
      expect(worker.isRunning, isTrue);
    });
  });

  // ---------------------------------------------------------------------------
  // 7. UnlockBoxViewModel when setBiometricEnabled throws
  // ---------------------------------------------------------------------------
  group('UnlockBoxViewModel', () {
    test('returns unlocked BoxSummary even when biometric enrollment throws', () async {
      final repo = _ThrowingBiometricEnrollRepo(
        capabilities: const VaultCapabilities(
          biometryKind: BiometryKind.faceID,
          isICloudAvailable: false,
        ),
      );
      await repo.initialize();
      final box = repo.boxes.firstWhere(
        (b) => !b.unlockPolicy.usesBiometric,
        orElse: () => repo.boxes.first.copyWith(
          unlockPolicy: UnlockPolicy.passwordOnly,
          isUnlocked: false,
        ),
      );
      final vm = UnlockBoxViewModel(vaultRepository: repo, box: box);
      addTearDown(vm.dispose);

      expect(vm.canEnrollBiometricOnUnlock, isTrue);
      vm.toggleEnrollBiometric();
      expect(vm.state.enableBiometricOnUnlock, isTrue);

      final result = await vm.unlockWithPassword('correct-password');
      expect(result, isNotNull);
      expect(result!.id, box.id);
      expect(result.isUnlocked, isTrue);
    });
  });

  // ---------------------------------------------------------------------------
  // 8. VaultAudioPlaybackController
  // ---------------------------------------------------------------------------
  group('VaultAudioPlaybackController', () {
    testWidgets('setPlaybackRate(1.75) updates directly without looping', (tester) async {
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

      await controller.setPlaybackRate(1.75);
      expect(controller.state.playbackRate, 1.75);
    });

    testWidgets('sleep timer expiring while paused clears remaining seconds and notifies', (tester) async {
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

      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.setSleepTimerMinutes(1);
      expect(controller.state.sleepTimerRemainingSeconds, 60);
      expect(controller.state.isPlaying, isFalse);

      final beforeExpiry = notifications;
      // Advance 60 ticks of 1 second each.
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(seconds: 1));
      }

      expect(controller.state.sleepTimerRemainingSeconds, isNull);
      expect(notifications, greaterThan(beforeExpiry));
    });
  });

  // ---------------------------------------------------------------------------
  // 9. VaultLockoutGuard & BoxDialogLockoutGuard widget tests
  // ---------------------------------------------------------------------------
  group('VaultLockoutGuard & BoxDialogLockoutGuard', () {
    testWidgets('locking box pops both open modal dialog and guarded viewer route', (tester) async {
      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      const boxId = 'box-manga';

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => VaultLockoutGuard(
                        vaultRepository: repo,
                        boxId: boxId,
                        child: const Scaffold(body: Text('VIEWER')),
                      ),
                    ),
                  );
                },
                child: const Text('OPEN_VIEWER'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OPEN_VIEWER'));
      await tester.pumpAndSettle();
      expect(find.text('VIEWER'), findsOneWidget);

      final viewerContext = tester.element(find.text('VIEWER'));
      unawaited(
        showDialog<void>(
          context: viewerContext,
          builder: (_) => const AlertDialog(title: Text('VIEWER_DIALOG')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('VIEWER_DIALOG'), findsOneWidget);

      await repo.lockBox(boxId);
      await tester.pumpAndSettle();

      expect(find.text('VIEWER_DIALOG'), findsNothing);
      expect(find.text('VIEWER'), findsNothing);
      expect(find.text('OPEN_VIEWER'), findsOneWidget);
    });

    testWidgets('VaultLockoutGuard(enabled: false) does NOT pop on lock', (tester) async {
      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      const boxId = 'box-manga';

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => VaultLockoutGuard(
                        vaultRepository: repo,
                        boxId: boxId,
                        enabled: false,
                        child: const Scaffold(body: Text('UNGUARDED')),
                      ),
                    ),
                  );
                },
                child: const Text('OPEN'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OPEN'));
      await tester.pumpAndSettle();
      expect(find.text('UNGUARDED'), findsOneWidget);

      await repo.lockBox(boxId);
      await tester.pumpAndSettle();
      expect(find.text('UNGUARDED'), findsOneWidget);
    });

    testWidgets('BoxDialogLockoutGuard removes ONLY its own dialog route on lock', (tester) async {
      final repo = MockVaultRepository(seeded: true);
      await repo.initialize();
      const boxId = 'box-manga';

      await tester.pumpWidget(
        MaterialApp(
          home: const Scaffold(body: Text('ROOT')),
        ),
      );

      final rootContext = tester.element(find.text('ROOT'));
      unawaited(
        showDialog<void>(
          context: rootContext,
          barrierDismissible: false,
          builder: (_) => BoxDialogLockoutGuard(
            vaultRepository: repo,
            boxId: boxId,
            child: const AlertDialog(title: Text('BOX_DIALOG')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open an unrelated sibling route/sheet above the box-owned dialog.
      unawaited(
        showDialog<void>(
          context: rootContext,
          barrierDismissible: false,
          builder: (_) => const AlertDialog(title: Text('UNRELATED_DIALOG')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('BOX_DIALOG'), findsOneWidget);
      expect(find.text('UNRELATED_DIALOG'), findsOneWidget);

      await repo.lockBox(boxId);
      await tester.pumpAndSettle();

      expect(find.text('BOX_DIALOG'), findsNothing);
      expect(find.text('UNRELATED_DIALOG'), findsOneWidget);
      expect(find.text('ROOT'), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------------------
  // 10. BrowserTopBar (_FluidCollectionsControl) narrow inline widths
  // ---------------------------------------------------------------------------
  group('BrowserTopBar inline collections narrow width sweep', () {
    testWidgets('does not throw across widths 540..660 with 4+ overflowing collections', (tester) async {
      final collections = [
        const VaultCollection(id: 'c1', name: 'Favorites', itemCount: 2),
        const VaultCollection(id: 'c2', name: 'Reading List', itemCount: 4),
        const VaultCollection(id: 'c3', name: 'Soundtracks', itemCount: 3),
        const VaultCollection(id: 'c4', name: 'Wallpapers', itemCount: 6),
        const VaultCollection(id: 'c5', name: 'Archives', itemCount: 1),
      ];
      final state = BoxBrowserState(collections: collections);

      for (final searchExpanded in [false, true]) {
        for (final width in [540.0, 560.0, 580.0, 600.0, 620.0, 640.0, 660.0]) {
          await tester.pumpWidget(
            wrapGlass(
              Scaffold(
                body: Center(
                  child: SizedBox(
                    width: width,
                    height: 60,
                    child: BrowserTopBar(
                      state: state.copyWith(searchExpanded: searchExpanded),
                      boxId: 'box-1',
                      showSidebarButton: true,
                      onShowSidebar: () {},
                      onPopFolder: () {},
                      onPopToFolderDepth: (_) {},
                      onDropItemsToFolder: (_, _) {},
                      onDropItemsToCollection: (_, _) {},
                      onSelectCollection: (_) {},
                      onCreateCollection: () {},
                      onSortChanged: (_) {},
                      onTypeFilterChanged: (_) {},
                      onSearchExpandedChanged: (_) {},
                      onSearchChanged: (_) {},
                      onOpenBoxSettings: () {},
                      onLockBox: () {},
                      onImportPhotos: () {},
                      onImportFiles: () {},
                      onCreateFolder: () {},
                      onClearSelection: () {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull,
              reason: 'width=$width searchExpanded=$searchExpanded');
        }
      }
    });
  });

  // ---------------------------------------------------------------------------
  // 11. MediaGalleryView & _VideoPosterSlide
  // ---------------------------------------------------------------------------
  group('MediaGalleryView & _VideoPosterSlide', () {
    testWidgets('preserves mounted PhotoViewerView on zoom change and caches video thumbnail future', (tester) async {
      final repo = _CountingThumbnailRepo();
      await repo.initialize();

      final photoItem = VaultItem(
        id: 'photo-1',
        parentFolderId: null,
        kind: VaultItemKind.photo,
        name: 'one.png',
        mimeType: 'image/png',
        sizeBytes: 64,
        createdAt: DateTime.utc(2026, 1, 1),
        hasThumbnail: true,
      );
      final videoItem = VaultItem(
        id: 'video-1',
        parentFolderId: null,
        kind: VaultItemKind.video,
        name: 'two.mp4',
        mimeType: 'video/mp4',
        sizeBytes: 128,
        createdAt: DateTime.utc(2026, 1, 2),
        hasThumbnail: true,
      );

      await tester.pumpWidget(
        wrapGlass(
          MediaGalleryView(
            vaultRepository: repo,
            boxId: 'box-manga',
            items: [photoItem, videoItem],
            initialIndex: 0,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final photoStateBefore = tester.state(find.byType(PhotoViewerView));
      final photoWidget = tester.widget<PhotoViewerView>(find.byType(PhotoViewerView));
      // Simulate zoom state update from PhotoViewerView -> MediaGalleryView setState.
      photoWidget.onZoomChanged?.call(true);
      await tester.pump();
      final photoStateAfterZoom = tester.state(find.byType(PhotoViewerView));
      expect(identical(photoStateBefore, photoStateAfterZoom), isTrue);

      // Step past the photo onto the video poster slide via gallery callback.
      photoWidget.onZoomChanged?.call(false);
      await tester.pump();
      photoWidget.onNavigateNext?.call();
      await tester.pumpAndSettle();

      final loadsAfterFirstShow = repo.thumbnailLoadCounts['video-1'] ?? 0;
      expect(loadsAfterFirstShow, 1);

      // Trigger parent rebuild of MediaGalleryView with same video item.
      await tester.pumpWidget(
        wrapGlass(
          MediaGalleryView(
            vaultRepository: repo,
            boxId: 'box-manga',
            items: [photoItem, videoItem],
            initialIndex: 0,
          ),
        ),
      );
      await tester.pump();
      expect(repo.thumbnailLoadCounts['video-1'], loadsAfterFirstShow);
    });
  });

  // ---------------------------------------------------------------------------
  // 12. EncryptedMediaLoopbackServer 0-byte .tms subtitle
  // ---------------------------------------------------------------------------
  group('EncryptedMediaLoopbackServer', () {
    test('serves 200 OK empty body for valid 0-byte .tms subtitle with no .tmi item', () async {
      final repo = _ZeroByteTmsRepo();
      await repo.initialize();
      const boxId = 'box-manga';
      final videoItem = VaultItem(
        id: 'vid-zero-sub',
        parentFolderId: null,
        kind: VaultItemKind.video,
        name: 'movie.mp4',
        mimeType: 'video/mp4',
        sizeBytes: 16,
        createdAt: DateTime.utc(2026, 1, 1),
        hasThumbnail: false,
      );
      repo.putVideo(videoItem.id, Uint8List(16));

      final subItem = VaultItem(
        id: 'sub-zero-bytes',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'empty.srt',
        mimeType: 'application/x-subrip',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026, 1, 1),
        hasThumbnail: false,
      );

      final server = await EncryptedMediaLoopbackServer.start(
        vaultRepository: repo,
        boxId: boxId,
        videoItem: videoItem,
      );
      addTearDown(() => server.close());

      final uri = server.subtitleUri(subItem);
      await HttpOverrides.runWithHttpOverrides(() async {
        final client = HttpClient();
        try {
          final req = await client.getUrl(uri);
          final res = await req.close();
          final body = await res.fold<List<int>>(
            [],
            (acc, chunk) => acc..addAll(chunk),
          );

          expect(res.statusCode, HttpStatus.ok);
          expect(body, isEmpty);
        } finally {
          client.close(force: true);
        }
      }, _RealLoopbackHttpOverrides());
    });
  });

  // ---------------------------------------------------------------------------
  // 13. LocalVaultRepository.lockBox clears itemCount to null & deleteBox/dispose
  // ---------------------------------------------------------------------------
  group('LocalVaultRepository.lockBox / deleteBox / dispose', () {
    test('lockBox clears itemCount to null and deleteBox/dispose complete cleanly', () async {
      final tmp = await Directory.systemTemp.createTemp('tamalock_repo_lock_');
      const channel = MethodChannel('tamalock.test.pass1.repo');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'listUnlockedSessionBoxIds') return <String>[];
        return null;
      });
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final store = TamalockBundleStore(
        localRootDir: Directory('${tmp.path}/local'),
        deviceId: 'test-dev-lock',
        defaultArgon2Params: const Argon2idParams(
          memoryKiB: 1024,
          iterations: 1,
          parallelism: 1,
        ),
      );
      final repo = LocalVaultRepository(
        platformBridge: TamalockPlatformBridge(channel: channel),
        storeOverride: store,
      );
      await repo.initialize();

      final box = await repo.createBox(
        name: 'Lock Me',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final srcFile = File('${tmp.path}/a.bin')..writeAsBytesSync([9, 8, 7]);
      await repo.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: srcFile.path,
          name: 'a.bin',
          kind: VaultItemKind.file,
          mimeType: 'application/octet-stream',
        ),
      );
      expect(repo.findBox(box.id)?.itemCount, 1);

      int? syncItemCount;
      repo.addListener(() {
        final current = repo.findBox(box.id);
        if (current != null && !current.isUnlocked) {
          syncItemCount ??= current.itemCount;
        }
      });

      await repo.lockBox(box.id);
      expect(syncItemCount, isNull);
      expect(repo.findBox(box.id)?.isUnlocked, isFalse);
      expect(repo.findBox(box.id)?.itemCount, isNull);

      await repo.deleteBox(box.id);
      expect(repo.findBox(box.id), isNull);

      repo.dispose();
    });
  });
}

class _RealLoopbackHttpOverrides extends HttpOverrides {}
