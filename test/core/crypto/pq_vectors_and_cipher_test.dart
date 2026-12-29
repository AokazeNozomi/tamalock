import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/chunked_cipher_v2.dart';
import 'package:tamalock/core/crypto/ml_kem_1024.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/crypto/vault_manifest.dart';
import 'package:tamalock/core/crypto/vault_uuid.dart';
import 'package:tamalock/core/storage/biometric_seed_store.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/core/vault/metadata_log.dart';
import 'package:tamalock/core/vault/vault_index.dart';
import 'package:tamalock_native_ffi/tamalock_native_ffi.dart';

import '../../fakes/test_media_fixtures.dart';

final class _UnmodifiableBiometricStore implements BiometricPqSeedStore {
  final Map<String, Uint8List> _seeds = {};

  @override
  Future<Uint8List> createSeed96(String account) async {
    final seed = PqCrypto.randomBytes(PqCrypto.hybridSeedLength);
    _seeds[account] = Uint8List.fromList(seed);
    return seed.asUnmodifiableView();
  }

  @override
  Future<Uint8List> fetchSeed96(
    String account, {
    required String reason,
  }) async {
    final seed = _seeds[account];
    if (seed == null) {
      throw const VaultCryptoException('biometric_key_missing', 'Missing');
    }
    return Uint8List.fromList(seed).asUnmodifiableView();
  }

  @override
  Future<void> deleteSeed96(String account) async {
    _seeds.remove(account);
  }
}

void main() {
  late Map<String, dynamic> vectors;

  setUpAll(() {
    final file = File('test/vectors/pq_vault_vectors.json');
    expect(file.existsSync(), isTrue, reason: 'Golden PQ vectors must exist.');
    vectors = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  });

  group('Golden PQ Parity Vectors (test/vectors/pq_vault_vectors.json)', () {
    test('ML-KEM-1024 (FIPS 203) keygen, encaps, decaps & implicit reject', () {
      final v = vectors['mlKem1024'] as Map<String, dynamic>;
      final seed = hexToBytes(v['seed64Hex'] as String);
      final m = hexToBytes(v['randomM32Hex'] as String);

      final kp = MlKem1024.generateKeyPair(seed64: seed);
      expect(base64Encode(kp.encapsulationKey), v['encapsulationKeyB64']);
      expect(base64Encode(kp.decapsulationKey), v['decapsulationKeyB64']);

      final enc = MlKem1024.encapsulate(kp.encapsulationKey, randomM32: m);
      expect(base64Encode(enc.ciphertext), v['ciphertextB64']);
      expect(bytesToHex(enc.sharedSecret), v['sharedSecretHex']);

      final dec = MlKem1024.decapsulate(kp.decapsulationKey, enc.ciphertext);
      expect(bytesToHex(dec), v['sharedSecretHex']);

      final tampered = Uint8List.fromList(enc.ciphertext);
      tampered[v['tamperedCiphertextFlipIndex'] as int] ^=
          v['tamperedCiphertextFlipXor'] as int;
      final rejected = MlKem1024.decapsulate(kp.decapsulationKey, tampered);
      expect(bytesToHex(rejected), v['implicitRejectSecretHex']);
    });

    test(
      'Argon2id (RFC 9106) single-lane and multi-lane (p=4) vectors',
      () async {
        final v = vectors['argon2id'] as Map<String, dynamic>;
        final password = v['password'] as String;
        final salt = hexToBytes(v['saltHex'] as String);
        final cases = (v['cases'] as List).cast<Map<String, dynamic>>();

        for (final c in cases) {
          final derived = await PqCrypto.derivePasswordKey(
            password: password,
            salt: salt,
            params: Argon2idParams(
              memoryKiB: c['memoryKiB'] as int,
              iterations: c['iterations'] as int,
              parallelism: c['parallelism'] as int,
            ),
          );
          expect(bytesToHex(derived), c['expectedHex']);
        }
      },
    );

    test('HKDF-SHA-512 domain-separated subkey hierarchy vectors', () async {
      final v = vectors['hkdfSha512Subkeys'] as Map<String, dynamic>;
      final mk = hexToBytes(v['masterKeyHex'] as String);
      expect(
        bytesToHex(await PqCrypto.deriveItemKey(mk, v['itemUuid'] as String)),
        v['itemKeyHex'],
      );
      expect(
        bytesToHex(
          await PqCrypto.deriveItemNoncePrefix(mk, v['itemUuid'] as String),
        ),
        v['itemNoncePrefixHex'],
      );
      expect(
        bytesToHex(await PqCrypto.deriveThumbKey(mk, v['itemUuid'] as String)),
        v['thumbKeyHex'],
      );
      expect(
        bytesToHex(
          await PqCrypto.deriveSubtitleKey(mk, v['subUuid'] as String),
        ),
        v['subKeyHex'],
      );
      expect(
        bytesToHex(await PqCrypto.deriveMetaKey(mk, v['deviceId'] as String)),
        v['metaKeyHex'],
      );
      expect(bytesToHex(await PqCrypto.deriveHeaderKey(mk)), v['headerKeyHex']);
    });

    test(
      'Hybrid ML-KEM-1024 + X25519 master key wrap & unwrap vector',
      () async {
        final v = vectors['hybridPqWrap'] as Map<String, dynamic>;
        final mk = hexToBytes(v['masterKeyHex'] as String);
        final seed96 = hexToBytes(v['recipientSeed96Hex'] as String);
        final kp = await PqCrypto.generateHybridPqKeyPair(seed96: seed96);
        expect(bytesToHex(kp.x25519PublicKey), v['recipientX25519PubHex']);

        final wrapped = await PqCrypto.wrapMasterKeyHybridPq(
          masterKey: mk,
          recipientPqEk: kp.mlKem.encapsulationKey,
          recipientX25519Pub: kp.x25519PublicKey,
          boxId: v['boxId'] as String,
          slotId: v['slotId'] as String,
          saltOverride: hexToBytes(v['saltHex'] as String),
          pqRandomM32Override: hexToBytes(v['pqRandomM32Hex'] as String),
          x25519EphemeralSeed32Override: hexToBytes(
            v['x25519EphemeralSeed32Hex'] as String,
          ),
          wrapNonceOverride: hexToBytes(v['wrapNonceHex'] as String),
        );
        expect(base64Encode(wrapped.pqCiphertext), v['pqCiphertextB64']);
        expect(
          bytesToHex(wrapped.x25519EphemeralPublicKey),
          v['x25519EphemeralPubHex'],
        );
        expect(
          base64Encode(wrapped.wrappedMasterKey),
          v['wrappedMasterKeyB64'],
        );

        final unwrapped = await PqCrypto.unwrapMasterKeyHybridPq(
          recipientSeed96: seed96,
          pqCiphertext: wrapped.pqCiphertext,
          x25519EphemeralPublicKey: wrapped.x25519EphemeralPublicKey,
          salt: wrapped.salt,
          wrappedMasterKey: wrapped.wrappedMasterKey,
          boxId: v['boxId'] as String,
          slotId: v['slotId'] as String,
        );
        expect(unwrapped, mk);
      },
    );

    test(
      'ChunkedCipherV2 multi-chunk, byte-range & tamper rejection',
      () async {
        final v = vectors['chunkedCipherV2'] as Map<String, dynamic>;
        final mk = hexToBytes(v['masterKeyHex'] as String);
        final itemUuid = v['itemUuid'] as String;
        final plain = base64Decode(v['plaintextB64'] as String);
        final expectedEnc = base64Decode(v['encryptedB64'] as String);

        final enc = await ChunkedCipherV2.encryptBytes(
          plaintext: plain,
          masterKey: mk,
          itemUuid: itemUuid,
          chunkSize: v['chunkSize'] as int,
        );
        expect(enc, expectedEnc);

        final dec = await ChunkedCipherV2.decryptBytes(
          encrypted: enc,
          masterKey: mk,
        );
        expect(dec, plain);

        // Tampering a ciphertext byte must fail authentication.
        final tampered = Uint8List.fromList(enc);
        tampered[ChunkedHeaderV2.headerSize + 10] ^= 0x01;
        await expectLater(
          ChunkedCipherV2.decryptBytes(encrypted: tampered, masterKey: mk),
          throwsA(isA<VaultCryptoException>()),
        );

        // Truncating trailing chunk must fail container validation.
        final truncated = Uint8List.sublistView(enc, 0, enc.length - 10);
        await expectLater(
          ChunkedCipherV2.decryptBytes(encrypted: truncated, masterKey: mk),
          throwsA(isA<VaultCryptoException>()),
        );

        // File random-access byte-range across chunk boundaries.
        final tmpDir = await Directory.systemTemp.createTemp('tml2_vec_');
        addTearDown(() async {
          if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
        });
        final f = File('${tmpDir.path}/item.tmi');
        await f.writeAsBytes(enc);
        final slice = await ChunkedCipherV2.readRangeFromFile(
          encryptedFile: f,
          masterKey: mk,
          offset: v['rangeOffset'] as int,
          length: v['rangeLength'] as int,
        );
        expect(base64Encode(slice), v['rangeExpectedB64']);
      },
    );

    test('ManifestV2 unlocks via password and hybrid PQ & CRDT logs merge', () async {
      final mv = vectors['manifestV2'] as Map<String, dynamic>;
      final manifest = VaultManifestV2.fromJson(
        Map<String, dynamic>.from(mv['manifestJson'] as Map),
      );
      final mkFromPw = await manifest.unlockWithPassword(
        mv['password'] as String,
      );
      final mkFromPq = await manifest.unlockWithHybridPqSeed(
        recipientSeed96: hexToBytes(mv['recipientSeed96Hex'] as String),
      );
      expect(mkFromPw, mkFromPq);

      final header = await manifest.decryptHeader(mkFromPw);
      expect(header.name, mv['expectedHeaderName']);
      expect(header.storageLocation, mv['expectedStorageLocation']);

      // CRDT merge across offline Device A & Device B logs
      final cv = vectors['crdtMetadataLogs'] as Map<String, dynamic>;
      final mk = hexToBytes(cv['masterKeyHex'] as String);
      final logA = await EncryptedMetadataLog.open(
        sealedBytes: base64Decode(cv['sealedLogAB64'] as String),
        masterKey: mk,
        boxId: cv['boxId'] as String,
        deviceId: cv['deviceA'] as String,
      );
      final logB = await EncryptedMetadataLog.open(
        sealedBytes: base64Decode(cv['sealedLogBB64'] as String),
        masterKey: mk,
        boxId: cv['boxId'] as String,
        deviceId: cv['deviceB'] as String,
      );

      final index = VaultIndexInMemory();
      // Order-independent deterministic merge (pass B before A intentionally).
      index.rebuildFromLogs([logB, logA]);
      expect(index.folderById('folder-kyoto')?.name, cv['expectedFolderName']);
      expect(
        index
            .readingProgress(
              (vectors['chunkedCipherV2'] as Map<String, dynamic>)['itemUuid']
                  as String,
            )
            ?.pageIndex,
        cv['expectedPageIndex'],
      );
      final clips = index.clipBookmarksForItem(
        (vectors['chunkedCipherV2'] as Map<String, dynamic>)['itemUuid']
            as String,
      );
      expect(clips.length, 1);
      expect(clips.first.label, cv['expectedClipLabel']);
    });
  });

  group('Argon2id & Native Parity', () {
    test(
      'PqCrypto uses native C11 Argon2id in Isolate and unlocks cleanly',
      () async {
        final salt = PqCrypto.randomBytes(32);
        final key = await PqCrypto.derivePasswordKey(
          password: 'cross-platform-pq-password',
          salt: salt,
          params: Argon2idParams.testing,
        );
        expect(key.length, 32);
        if (TamalockNativeArgon2id.isAvailable) {
          final direct = await TamalockNativeArgon2id.deriveKey(
            password: Uint8List.fromList(
              utf8.encode('cross-platform-pq-password'),
            ),
            salt: salt,
            memoryKiB: Argon2idParams.testing.memoryKiB,
            iterations: Argon2idParams.testing.iterations,
            parallelism: Argon2idParams.testing.parallelism,
          );
          expect(direct, key);
        }
      },
    );

    test('Argon2idParams rejects hostile DoS and weak parameters', () {
      expect(
        () => Argon2idParams.fromJson({
          'memoryKiB': 1024 * 1024,
          'iterations': 1,
          'parallelism': 1,
          'hashLength': 32,
        }),
        throwsA(isA<VaultCryptoException>()),
      );
      expect(
        () => Argon2idParams.fromJson({
          'memoryKiB': 512,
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
          'parallelism': 32,
          'hashLength': 32,
        }),
        throwsA(isA<VaultCryptoException>()),
      );
    });
  });

  group('ChunkedCipherV2 Security & Seeking', () {
    test('authenticates empty files and blocks UUID swaps', () async {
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

      await expectLater(
        ChunkedCipherV2.decryptBytes(
          encrypted: emptyEnc,
          masterKey: mk,
          expectedItemUuid: uuidB,
        ),
        throwsA(isA<VaultCryptoException>()),
      );
    });

    test('readRange authenticates 0-byte files and rejects non-zero reserved bytes', () async {
      final tempRoot = await Directory.systemTemp.createTemp('tamalock_empty_');
      addTearDown(() async {
        if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
      });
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

      final badReserved = Uint8List.fromList(emptyEnc);
      badReserved[5] = 0x01;
      expect(
        () => ChunkedHeaderV2.deserialize(badReserved),
        throwsA(isA<VaultCryptoException>()),
      );
    });

    test(
      'encryptFile aborts on assertActive and deletes temporary files',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'tamalock_enc_abort_',
        );
        addTearDown(() async {
          if (await root.exists()) await root.delete(recursive: true);
        });
        final src = File('${root.path}/source.bin');
        await src.writeAsBytes(Uint8List(200 * 1024));
        final dst = File('${root.path}/out.tmi');
        final mk = PqCrypto.generateMasterKey();
        final itemId = PqCrypto.generateUuidV4();
        var calls = 0;

        await expectLater(
          () => ChunkedCipherV2.encryptFile(
            sourceFile: src,
            destFile: dst,
            masterKey: mk,
            itemUuid: itemId,
            assertActive: () {
              calls++;
              if (calls >= 4) {
                throw const VaultCryptoException(
                  'box_locked',
                  'Box locked mid-encryption.',
                );
              }
            },
          ),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'box_locked',
            ),
          ),
        );
        expect(await dst.exists(), isFalse);
        final leftovers = await root
            .list()
            .where((e) => e.path.contains('.tmp.'))
            .toList();
        expect(leftovers, isEmpty);
      },
    );

    test('encryptFile rejects symlink and POSIX FIFO without blocking and encrypts regular file', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_enc_fd_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final masterKey = Uint8List.fromList(List.generate(32, (i) => i + 17));
      const itemUuid = '88888888-8888-4888-8888-888888888888';

      final plainFile = File('${tempDir.path}/input.bin')
        ..writeAsBytesSync(Uint8List.fromList(utf8.encode('hello-tamalock')));
      final goodDest = File('${tempDir.path}/good.tmi');
      final header = await ChunkedCipherV2.encryptFile(
        sourceFile: plainFile,
        destFile: goodDest,
        masterKey: masterKey,
        itemUuid: itemUuid,
      );
      expect(header.plaintextSize, 14);
      expect(
        utf8.decode(
          await ChunkedCipherV2.decryptFile(
            encryptedFile: goodDest,
            masterKey: masterKey,
            expectedItemUuid: itemUuid,
          ),
        ),
        'hello-tamalock',
      );

      if (Platform.isWindows) {
        markTestSkipped('POSIX symlink/FIFO checks require non-Windows host.');
        return;
      }

      final symSrc = Link('${tempDir.path}/sym.bin')
        ..createSync(plainFile.path);
      final symDest = File('${tempDir.path}/sym.tmi');
      await expectLater(
        ChunkedCipherV2.encryptFile(
          sourceFile: File(symSrc.path),
          destFile: symDest,
          masterKey: masterKey,
          itemUuid: itemUuid,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );
      expect(symDest.existsSync(), isFalse);

      final fifoPath = '${tempDir.path}/pipe.bin';
      expect(Process.runSync('mkfifo', [fifoPath]).exitCode, 0);
      final fifoDest = File('${tempDir.path}/pipe.tmi');
      final sw = Stopwatch()..start();
      await expectLater(
        ChunkedCipherV2.encryptFile(
          sourceFile: File(fifoPath),
          destFile: fifoDest,
          masterKey: masterKey,
          itemUuid: itemUuid,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(500));
      expect(fifoDest.existsSync(), isFalse);
    });

    test(
      'readHeaderFromFile and readRangeFromFile reject POSIX FIFO immediately',
      () async {
        if (Platform.isWindows) {
          markTestSkipped('POSIX FIFO checks require non-Windows host.');
          return;
        }
        final tempDir = await Directory.systemTemp.createTemp(
          'tamalock_fifo_hdr_',
        );
        addTearDown(() async {
          if (await tempDir.exists()) await tempDir.delete(recursive: true);
        });
        final fifoPath = '${tempDir.path}/pipe.tmi';
        expect(Process.runSync('mkfifo', [fifoPath]).exitCode, 0);
        final masterKey = Uint8List.fromList(List.generate(32, (i) => i + 5));
        const itemUuid = '66666666-6666-4666-8666-666666666666';

        final sw = Stopwatch()..start();
        await expectLater(
          ChunkedCipherV2.readHeaderFromFile(
            File(fifoPath),
            expectedItemUuid: itemUuid,
          ),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'corrupted_container',
            ),
          ),
        );
        await expectLater(
          ChunkedCipherV2.readRangeFromFile(
            encryptedFile: File(fifoPath),
            masterKey: masterKey,
            offset: 0,
            length: 16,
            expectedItemUuid: itemUuid,
          ),
          throwsA(
            isA<VaultCryptoException>().having(
              (e) => e.code,
              'code',
              'corrupted_container',
            ),
          ),
        );
        sw.stop();
        expect(sw.elapsedMilliseconds, lessThan(500));
      },
    );

    test(
      'Streaming O(1) random-access seeking across 8 MiB encrypted blob',
      () async {
        final tmp = await Directory.systemTemp.createTemp('tml2_seek_');
        addTearDown(() async {
          if (await tmp.exists()) await tmp.delete(recursive: true);
        });
        const sizeBytes = 8 * 1024 * 1024 + 137;
        final srcFile = File('${tmp.path}/source.bin');
        final encFile = File('${tmp.path}/blob.tmi');
        final pattern = Uint8List(sizeBytes);
        for (var i = 0; i < sizeBytes; i++) {
          pattern[i] = (i * 31 + 17) & 0xFF;
        }
        await srcFile.writeAsBytes(pattern);

        final mk = PqCrypto.generateMasterKey();
        final itemUuid = PqCrypto.generateUuidV4();
        final header = await ChunkedCipherV2.encryptFile(
          sourceFile: srcFile,
          destFile: encFile,
          masterKey: mk,
          itemUuid: itemUuid,
        );
        expect(header.chunkSize, 65536);
        expect(header.chunkCount, 129);

        final probes = [
          (offset: 0, len: 4096),
          (offset: 4 * 1024 * 1024 - 123, len: 5000),
          (offset: sizeBytes - 70000, len: 70000),
        ];
        final rssBefore = ProcessInfo.currentRss;
        for (final p in probes) {
          final slice = await ChunkedCipherV2.readRangeFromFile(
            encryptedFile: encFile,
            masterKey: mk,
            offset: p.offset,
            length: p.len,
          );
          expect(
            slice,
            Uint8List.sublistView(pattern, p.offset, p.offset + p.len),
          );
        }
        final rssDeltaBytes = ProcessInfo.currentRss - rssBefore;
        expect(
          rssDeltaBytes,
          lessThan(16 * 1024 * 1024),
          reason:
              'Random-access seeking should keep delta RAM well under 16 MB',
        );
      },
    );
  });

  group('Unmodifiable Platform Buffer Zeroize Safety', () {
    test('PqCrypto.zeroize and biometric create/unlock succeed on unmodifiable Uint8List views', () async {
      final readonly = Uint8List.fromList([1, 2, 3, 4]).asUnmodifiableView();
      expect(() => PqCrypto.zeroize(readonly), returnsNormally);

      final root = await Directory.systemTemp.createTemp('tamalock_unmod_');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });
      final unmodBio = _UnmodifiableBiometricStore();
      final store = TamalockBundleStore(
        localRootDir: root,
        deviceId: VaultUuid.generateV4(),
        biometricStore: unmodBio,
        defaultArgon2Params: Argon2idParams.testing,
      );
      final session = await store.createBox(
        name: 'Art References',
        password: 'correct-horse-battery',
        enableBiometricPq: true,
      );
      expect(session.manifest.hasBiometricPqSlot, isTrue);

      store.lockBox(session.boxId);
      final unlocked = await store.unlockWithBiometric(boxId: session.boxId);
      expect(unlocked.header.name, 'Art References');
    });
  });

  group('ChunkedCipherV2.encryptFromReaderWithHash', () {
    test('matches encryptFileWithHash, handles 0-byte input, and cleans temp on cancel', () async {
      final dir = await Directory.systemTemp.createTemp('tamalock_reader_enc_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final masterKey = Uint8List.fromList(
        List.generate(32, (i) => (i * 7) & 0xFF),
      );
      final itemUuid = VaultUuid.generateV4();
      final payload = Uint8List.fromList(
        List.generate(200 * 1024 + 13, (i) => i % 251),
      );
      final srcFile = File('${dir.path}/src.bin')
        ..writeAsBytesSync(payload, flush: true);
      final fileEnc = File('${dir.path}/file.tmi');
      final readerEnc = File('${dir.path}/reader.tmi');

      final expected = await ChunkedCipherV2.encryptFileWithHash(
        sourceFile: srcFile,
        destFile: fileEnc,
        masterKey: masterKey,
        itemUuid: itemUuid,
      );

      final actual = await ChunkedCipherV2.encryptFromReaderWithHash(
        plaintextSize: payload.length,
        readRange: (offset, length) async =>
            Uint8List.fromList(payload.sublist(offset, offset + length)),
        destFile: readerEnc,
        masterKey: masterKey,
        itemUuid: itemUuid,
      );
      expect(actual.contentSha256, expected.contentSha256);
      expect(actual.header, expected.header);
      expect(
        await ChunkedCipherV2.decryptFile(
          encryptedFile: readerEnc,
          masterKey: masterKey,
          expectedItemUuid: itemUuid,
        ),
        payload,
      );

      // 0-byte empty file
      final emptyEnc = File('${dir.path}/empty.tmi');
      final emptyResult = await ChunkedCipherV2.encryptFromReaderWithHash(
        plaintextSize: 0,
        readRange: (offset, length) async => Uint8List(0),
        destFile: emptyEnc,
        masterKey: masterKey,
        itemUuid: itemUuid,
      );
      expect(emptyResult.header.plaintextSize, 0);
      expect(
        await ChunkedCipherV2.decryptFile(
          encryptedFile: emptyEnc,
          masterKey: masterKey,
          expectedItemUuid: itemUuid,
        ),
        isEmpty,
      );

      // Cancel mid-stream cleans up temp files and leaves no destination file.
      final cancelEnc = File('${dir.path}/cancel.tmi');
      var calls = 0;
      await expectLater(
        ChunkedCipherV2.encryptFromReaderWithHash(
          plaintextSize: payload.length,
          readRange: (offset, length) async =>
              Uint8List.fromList(payload.sublist(offset, offset + length)),
          destFile: cancelEnc,
          masterKey: masterKey,
          itemUuid: itemUuid,
          assertActive: () {
            calls++;
            if (calls >= 3) {
              throw const VaultCryptoException(
                'operation_cancelled',
                'Cancelled',
              );
            }
          },
        ),
        throwsA(isA<VaultCryptoException>()),
      );
      expect(await cancelEnc.exists(), isFalse);
      final leftovers = dir
          .listSync()
          .where((e) => e.path.contains('cancel.tmi'))
          .toList();
      expect(leftovers, isEmpty);
    });
  });
}
