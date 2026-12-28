import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/chunked_cipher_v2.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/media/audio_metadata_extractor.dart';
import 'package:tamalock/core/storage/biometric_seed_store.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/data/repositories/local_vault_repository.dart';
import 'package:tamalock/data/services/tamalock_platform_bridge.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/reader/encrypted_cbz_reader.dart';
import 'package:tamalock/reader/subtitle_parser.dart';
import 'package:tamalock/data/services/encrypted_media_server.dart';

import 'helpers/zip_test_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Security Regressions (Round 1)', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('tamalock_sec_test_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('Argon2idParams rejects hostile DoS and weak parameters', () {
      expect(
        () => Argon2idParams.fromJson({
          'memoryKiB': 1024 * 1024, // 1 GiB OOM
          'iterations': 1,
          'parallelism': 1,
          'hashLength': 32,
        }),
        throwsA(isA<VaultCryptoException>()),
      );
      expect(
        () => Argon2idParams.fromJson({
          'memoryKiB': 512, // below 1024 KiB floor
          'iterations': 1,
          'parallelism': 1,
          'hashLength': 32,
        }),
        throwsA(isA<VaultCryptoException>()),
      );
      expect(
        () => Argon2idParams.fromJson({
          'memoryKiB': 4096,
          'iterations': 0,
          'parallelism': 1,
          'hashLength': 32,
        }),
        throwsA(isA<VaultCryptoException>()),
      );
      expect(
        () => Argon2idParams.fromJson({
          'memoryKiB': 4096,
          'iterations': 1,
          'parallelism': 32, // > 16
          'hashLength': 32,
        }),
        throwsA(isA<VaultCryptoException>()),
      );
    });

    test('ChunkedCipherV2 authenticates empty files and blocks UUID swaps', () async {
      final mk = PqCrypto.randomBytes(32);
      const uuidA = '11111111-1111-4111-8111-111111111111';
      const uuidB = '22222222-2222-4222-8222-222222222222';

      final emptyEnc = await ChunkedCipherV2.encryptBytes(
        plaintext: Uint8List(0),
        masterKey: mk,
        itemUuid: uuidA,
      );
      expect(
        emptyEnc.length,
        ChunkedHeaderV2.headerSize + ChunkedHeaderV2.tagSize,
      );
      expect(
        await ChunkedCipherV2.decryptBytes(
          encrypted: emptyEnc,
          masterKey: mk,
          expectedItemUuid: uuidA,
        ),
        isEmpty,
      );

      // Tampering the empty-file GCM tag must fail authentication.
      final tampered = Uint8List.fromList(emptyEnc);
      tampered[tampered.length - 1] ^= 0x01;
      await expectLater(
        ChunkedCipherV2.decryptBytes(
          encrypted: tampered,
          masterKey: mk,
          expectedItemUuid: uuidA,
        ),
        throwsA(isA<VaultCryptoException>()),
      );

      // Swapping item UUID must fail expectedItemUuid verification.
      await expectLater(
        ChunkedCipherV2.decryptBytes(
          encrypted: emptyEnc,
          masterKey: mk,
          expectedItemUuid: uuidB,
        ),
        throwsA(isA<VaultCryptoException>()),
      );
    });

    test('Cross-box biometricAccount spoofing is blocked on unlock and delete', () async {
      final bio = InMemoryBiometricPqSeedStore();
      final store = TamalockBundleStore(
        localRootDir: tempRoot,
        deviceId: 'sec-test-device',
        biometricStore: bio,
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

      final victimManifestFile = File('${tempRoot.path}/${victim.boxId}.tamalock/manifest.tml');
      final victimJson = jsonDecode(await victimManifestFile.readAsString()) as Map<String, dynamic>;
      final victimBioSlot = (victimJson['slots'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((s) => s['kind'] == 'hybrid_mlkem1024_x25519');
      final victimBioAccount = victimBioSlot['biometricAccount'] as String;

      // Rewrite attacker's manifest to point at victim's biometric Keychain account.
      final attackerManifestFile = File('${tempRoot.path}/${attacker.boxId}.tamalock/manifest.tml');
      final attackerJson = jsonDecode(await attackerManifestFile.readAsString()) as Map<String, dynamic>;
      for (final slot in (attackerJson['slots'] as List).cast<Map<String, dynamic>>()) {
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

      // Deleting attacker box must NOT wipe victim's biometric seed.
      await store.deleteBox(attacker.boxId);
      final unlockedVictim = await store.unlockWithBiometric(boxId: victim.boxId);
      expect(unlockedVictim.header.name, 'Victim Vault');
    });

    test('openExistingBox rejects boxId collisions and symlink escapes', () async {
      final store = TamalockBundleStore(
        localRootDir: tempRoot,
        deviceId: 'sec-test-device',
        defaultArgon2Params: Argon2idParams.testing,
      );
      final existing = await store.createBox(
        name: 'Original Box',
        password: 'pw',
      );
      final existingBundle = Directory('${tempRoot.path}/${existing.boxId}.tamalock');

      // Re-importing the same boxId must fail instead of overwriting the existing box.
      await expectLater(
        store.openExistingBox(
          sourceBundleDir: existingBundle,
          storageLocation: 'local',
        ),
        throwsA(isA<VaultCryptoException>()),
      );

      // Crafting a bundle with a symlinked `items/` directory must be rejected.
      final evilDir = Directory('${tempRoot.path}/evil.tamalock');
      await evilDir.create();
      final evilManifest = Map<String, dynamic>.from(
        jsonDecode(await File('${existingBundle.path}/manifest.tml').readAsString()) as Map,
      );
      evilManifest['boxId'] = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
      await File('${evilDir.path}/manifest.tml').writeAsString(jsonEncode(evilManifest));
      await Link('${evilDir.path}/items').create(tempRoot.path);

      await expectLater(
        store.openExistingBox(
          sourceBundleDir: evilDir,
          storageLocation: 'local',
        ),
        throwsA(isA<VaultCryptoException>()),
      );
    });

    test('EncryptedCbzReader enforces streaming decompression cap on ZIP bombs', () async {
      // Craft a 65 MiB all-zeros DEFLATE entry (compresses to ~65 KiB), and
      // falsify the Central Directory uncompressedSize header to 100 bytes so
      // the streaming _inflateBounded cap (> 64 MiB) must catch it mid-stream!
      final bombRaw = Uint8List(65 * 1024 * 1024);
      final zipBytes = Uint8List.fromList(
        buildMinimalTestZip({'001.png': bombRaw}, deflate: true),
      );
      // Patch the Central Directory uncompressedSize field (at offset cdOffset + 24).
      final bd = ByteData.sublistView(zipBytes);
      final eocdOffset = zipBytes.length - 22;
      final cdOffset = bd.getUint32(eocdOffset + 16, Endian.little);
      bd.setUint32(cdOffset + 24, 100, Endian.little);

      final reader = await EncryptedCbzReader.open(
        totalSize: zipBytes.length,
        readRange: (offset, length) async {
          final end = (offset + length).clamp(0, zipBytes.length);
          return Uint8List.sublistView(zipBytes, offset, end);
        },
      );
      expect(reader.pages.length, 1);
      await expectLater(
        reader.readPageBytes(0),
        throwsA(isA<FormatException>()),
      );
    });

    test('EncryptedMediaLoopbackServer blocks DNS rebinding, CORS, bad Range, and auto-closes on lock', () async {
      final store = TamalockBundleStore(
        localRootDir: tempRoot,
        deviceId: 'sec-test-device',
        defaultArgon2Params: Argon2idParams.testing,
      );
      final repo = LocalVaultRepository(
        platformBridge: TamalockPlatformBridge(),
        storeOverride: store,
      );
      await repo.initialize();

      final box = await repo.createBox(
        name: 'Media Vault',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final mediaFile = File('${tempRoot.path}/clip.mp4');
      await mediaFile.writeAsBytes(List<int>.generate(4096, (i) => i & 0xFF));
      final item = await repo.importStagedFile(
        boxId: box.id,
        file: StagedImportFile(
          path: mediaFile.path,
          name: 'clip.mp4',
          kind: VaultItemKind.video,
          mimeType: 'video/mp4',
        ),
      );

      final server = await EncryptedMediaLoopbackServer.start(
        vaultRepository: repo,
        boxId: box.id,
        videoItem: item,
      );
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final client = HttpClient();
      try {
        final uri = server.videoUri;

        // 1. Valid request succeeds with hardening headers.
        final okReq = await client.getUrl(uri);
        final okRes = await okReq.close();
        expect(okRes.statusCode, HttpStatus.ok);
        expect(okRes.headers.value('x-content-type-options'), 'nosniff');
        expect(okRes.headers.value('cross-origin-resource-policy'), 'same-origin');
        await okRes.drain<void>();

        // 2. DNS-rebinding Host header is rejected with 403.
        final rebindReq = await client.getUrl(uri);
        rebindReq.headers.set(HttpHeaders.hostHeader, 'evil.attacker.example:${uri.port}');
        final rebindRes = await rebindReq.close();
        expect(rebindRes.statusCode, HttpStatus.forbidden);
        await rebindRes.drain<void>();

        // 3. Cross-origin browser fetch (Origin header) is rejected with 403.
        final corsReq = await client.getUrl(uri);
        corsReq.headers.set('origin', 'https://evil.example');
        final corsRes = await corsReq.close();
        expect(corsRes.statusCode, HttpStatus.forbidden);
        await corsRes.drain<void>();

        // 4. Malformed Range headers are rejected with 416.
        for (final badRange in ['bytes=-', 'bytes=abc-def', 'bytes=99999-100000']) {
          final badReq = await client.getUrl(uri);
          badReq.headers.set(HttpHeaders.rangeHeader, badRange);
          final badRes = await badReq.close();
          expect(badRes.statusCode, HttpStatus.requestedRangeNotSatisfiable);
          await badRes.drain<void>();
        }

        // 5. Locking the vault box automatically closes the loopback server!
        await repo.lockBox(box.id);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await expectLater(
          () async {
            final afterLockReq = await client.getUrl(uri);
            final afterLockRes = await afterLockReq.close();
            await afterLockRes.drain<void>();
            return afterLockRes.statusCode;
          }(),
          throwsA(isA<SocketException>()),
        );
      } finally {
        HttpOverrides.global = prevOverrides;
        client.close(force: true);
        await server.close();
        repo.dispose();
      }
    });

    test('Untrusted subtitle & audio metadata parsers resist crafted DoS inputs', () {
      // ASS: short Format: columns + unclosed `{` flood
      final hostileAss = '''
[Script Info]
Title: Test
[Events]
Format: Start, End
Dialogue: 0:00:01.00,0:00:02.00,${'{' * 20000}Hello
''';
      final assCues = SubtitleParser.parse(hostileAss, filename: 'hostile.ass');
      expect(assCues, isA<List<SubtitleCue>>());

      // LRC: 500 timestamps on one line must be capped (64/line) without quadratic blowup
      final lrcBomb = '${List.filled(500, '[00:01.00]').join()}Lyrics';
      final lrcCues = SubtitleParser.parse(lrcBomb, filename: 'bomb.lrc');
      expect(lrcCues.length, lessThanOrEqualTo(64));

      // MP4: crafted atom with largesize == 1 (invalid < 16) -> must break cleanly
      final mp4 = ByteData(64);
      mp4.setUint32(0, 16);
      mp4.setUint32(4, 0x66747970); // 'ftyp'
      mp4.setUint32(16, 1);
      mp4.setUint32(20, 0x6D6F6F76); // 'moov'
      mp4.setUint64(24, 1);
      final meta = AudioMetadataExtractor.extract(mp4.buffer.asUint8List());
      expect(meta.artworkBytes, isNull);
    });

    test('Round 2: ChunkedCipherV2 readRange authenticates 0-byte files & rejects non-zero reserved bytes', () async {
      final mk = PqCrypto.randomBytes(32);
      const uuid = '33333333-3333-4333-8333-333333333333';
      final emptyEnc = await ChunkedCipherV2.encryptBytes(
        plaintext: Uint8List(0),
        masterKey: mk,
        itemUuid: uuid,
      );
      final forged = Uint8List.fromList(emptyEnc);
      forged[forged.length - 1] ^= 0xFF;
      final forgedFile = File('${tempRoot.path}/forged_empty.tmi');
      await forgedFile.writeAsBytes(forged);

      // Even offset=0, length=0 must verify the empty-file GCM tag!
      await expectLater(
        ChunkedCipherV2.readRangeFromFile(
          encryptedFile: forgedFile,
          masterKey: mk,
          offset: 0,
          length: 0,
          expectedItemUuid: uuid,
        ),
        throwsA(isA<VaultCryptoException>()),
      );

      // Non-zero reserved header byte must be rejected.
      final badReserved = Uint8List.fromList(emptyEnc);
      badReserved[5] = 0x01;
      expect(
        () => ChunkedHeaderV2.deserialize(badReserved),
        throwsA(isA<VaultCryptoException>()),
      );
    });

    test('Round 2: setBiometricEnabled(false) refuses to brick biometricOnly boxes', () async {
      final bio = InMemoryBiometricPqSeedStore();
      final store = TamalockBundleStore(
        localRootDir: tempRoot,
        deviceId: 'sec-test-device',
        biometricStore: bio,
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
    });

    test('Round 2: HTML & ASS subtitle parsers resist quadratic unclosed-tag and wide-Format DoS', () {
      final sw = Stopwatch()..start();
      // 30,000 unclosed `{\` and `<` tokens in SRT must complete in O(N) time.
      final htmlFlood = '1\n00:00:01,000 --> 00:00:05,000\n${r'{\ ' * 15000}${'<b ' * 15000}Hi\n';
      final srtCues = SubtitleParser.parse(htmlFlood, filename: 'flood.srt');
      expect(srtCues.length, 1);

      // 2,000-column Format: line + \shadInfinity must not stall or emit non-finite shadow.
      final wideCols = List.generate(2000, (i) => 'Col$i').join(',');
      final wideAss = '''
[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text, $wideCols
Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,{\\shadInfinity}Hello
''';
      final assCues = SubtitleParser.parse(wideAss, filename: 'wide.ass');
      expect(assCues.length, 1);
      expect(assCues.first.spans.first.style.shadow.isFinite, isTrue);
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });

    test('Round 3: Concurrent lock during unlock or changePassword fails closed without zero-key corruption', () async {
      final store = TamalockBundleStore(
        localRootDir: tempRoot,
        deviceId: 'sec-test-device',
        defaultArgon2Params: Argon2idParams.testing,
      );
      final created = await store.createBox(
        name: 'Race Vault',
        password: 'pw1',
      );
      final boxId = created.boxId;

      // 1. Lock mid-changePassword: must abort instead of wrapping 0x00*32!
      final rotateFuture = store.changePassword(
        boxId: boxId,
        currentPassword: 'pw1',
        newPassword: 'pw2',
        argon2Params: Argon2idParams.testing,
      );
      store.lockBox(boxId);
      await expectLater(rotateFuture, throwsA(isA<VaultCryptoException>()));

      // Original password must still unlock cleanly with intact header!
      final reopened = await store.unlockWithPassword(boxId: boxId, password: 'pw1');
      expect(reopened.header.name, 'Race Vault');
      store.lockBox(boxId);

      // 2. LockAll mid-unlockWithPassword: must abort and leave box locked!
      final unlockFuture = store.unlockWithPassword(boxId: boxId, password: 'pw1');
      store.lockAllBoxes();
      await expectLater(unlockFuture, throwsA(isA<VaultCryptoException>()));
      expect(store.isUnlocked(boxId), isFalse);

      // 3. Round 4: Lock mid-_commitOps (createFolder) must NOT wipe prior metadata!
      await store.unlockWithPassword(boxId: boxId, password: 'pw1');
      final preserved = await store.createFolder(boxId: boxId, name: 'Preserved Folder');
      final raceFolderFuture = store.createFolder(boxId: boxId, name: 'Raced Folder');
      store.lockBox(boxId);
      await expectLater(raceFolderFuture, throwsA(isA<VaultCryptoException>()));

      // Re-unlocking must still succeed and contain 'Preserved Folder' intact!
      final afterRace = await store.unlockWithPassword(boxId: boxId, password: 'pw1');
      expect(
        afterRace.index.allFolders.any((f) => f.id == preserved.id && f.name == 'Preserved Folder'),
        isTrue,
      );
      store.lockBox(boxId);

      // 4. Round 4: LockAll mid-createBox must NOT leave an orphaned bundle on disk!
      final createFuture = store.createBox(name: 'Orphan Check', password: 'pw');
      store.lockAllBoxes();
      await expectLater(createFuture, throwsA(isA<VaultCryptoException>()));
      final manifests = await store.listManifests();
      expect(manifests.length, 1);
      expect(manifests.single.boxId, boxId);
    });
  });
}
