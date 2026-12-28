import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/chunked_cipher_v2.dart';
import 'package:tamalock/core/crypto/ml_kem_1024.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/crypto/vault_manifest.dart';
import 'package:tamalock/core/crypto/vault_uuid.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/core/vault/metadata_log.dart';
import 'package:tamalock/core/vault/vault_index.dart';

Uint8List hexToBytes(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String bytesToHex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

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

    test('Argon2id (RFC 9106) single-lane and multi-lane (p=4) vectors', () async {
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
    });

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
        bytesToHex(await PqCrypto.deriveSubtitleKey(mk, v['subUuid'] as String)),
        v['subKeyHex'],
      );
      expect(
        bytesToHex(await PqCrypto.deriveMetaKey(mk, v['deviceId'] as String)),
        v['metaKeyHex'],
      );
      expect(bytesToHex(await PqCrypto.deriveHeaderKey(mk)), v['headerKeyHex']);
    });

    test('Hybrid ML-KEM-1024 + X25519 master key wrap & unwrap vector', () async {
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
      expect(base64Encode(wrapped.wrappedMasterKey), v['wrappedMasterKeyB64']);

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
    });

    test('ChunkedCipherV2 multi-chunk, byte-range & tamper rejection', () async {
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
      try {
        final f = File('${tmpDir.path}/item.tmi');
        await f.writeAsBytes(enc);
        final slice = await ChunkedCipherV2.readRangeFromFile(
          encryptedFile: f,
          masterKey: mk,
          offset: v['rangeOffset'] as int,
          length: v['rangeLength'] as int,
        );
        expect(base64Encode(slice), v['rangeExpectedB64']);
      } finally {
        await tmpDir.delete(recursive: true);
      }
    });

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
      // Order-independent deterministic merge (pass B before A intentionally!)
      index.rebuildFromLogs([logB, logA]);
      expect(index.folderById('folder-kyoto')?.name, cv['expectedFolderName']);
      expect(
        index.readingProgress(
          (vectors['chunkedCipherV2'] as Map<String, dynamic>)['itemUuid']
              as String,
        )?.pageIndex,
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

  group('TamalockBundleStore Lifecycle, Zero-Plaintext Audit & Seeking', () {
    test('Full lifecycle, instant Change Password, RAM search & wipe', () async {
      final root = await Directory.systemTemp.createTemp('tml2_store_');
      try {
        final store = TamalockBundleStore(
          localRootDir: root,
          deviceId: 'device-test-mac',
          defaultArgon2Params: Argon2idParams.testing,
        );

        final session = await store.createBox(
          name: 'TOP_SECRET_BOX_NAME',
          password: 'initial-password-123',
          enableBiometricPq: true,
        );
        final boxId = session.boxId;

        final parentFolder = await store.createFolder(
          boxId: boxId,
          name: 'SECRET_KYOTO_FOLDER',
        );
        final nestedFolder = await store.createFolder(
          boxId: boxId,
          name: 'NESTED_ARASHIYAMA_SHRINE',
          parentFolderId: parentFolder.id,
        );

        final mediaBytes = Uint8List.fromList(
          utf8.encode('RAW_MEDIA_SENTINEL_BYTES_' * 4000),
        );
        final thumbBytes = Uint8List.fromList(
          utf8.encode('SECRET_THUMB_SENTINEL_PNG_DATA'),
        );
        final item = await store.importBytes(
          boxId: boxId,
          bytes: mediaBytes,
          name: 'MY_SECRET_MANGA_VOL1.cbz',
          kind: 'comic',
          mimeType: 'application/vnd.comicbook+zip',
          parentFolderId: nestedFolder.id,
          thumbnailBytes: thumbBytes,
        );

        final col = await store.upsertCollection(
          boxId: boxId,
          name: 'PRIVATE_COLLECTION_FAVES',
        );
        await store.setItemCollections(
          boxId: boxId,
          itemId: item.id,
          collectionIds: {col.id},
        );
        await store.upsertPageBookmark(
          boxId: boxId,
          itemId: item.id,
          pageIndex: 42,
          chapterLabel: 'Chapter 5',
          note: 'CHAPTER_5_SPOILER_NOTE',
        );
        await store.setWideSpreadOverride(
          boxId: boxId,
          itemId: item.id,
          pageIndex: 43,
          isWideSpread: true,
        );
        await store.upsertClipBookmark(
          boxId: boxId,
          itemId: item.id,
          startMs: 12000,
          endMs: 45000,
          label: 'A_TO_B_SECRET_CLIP',
          isLooping: true,
        );
        final sub = await store.attachSubtitle(
          boxId: boxId,
          itemId: item.id,
          subtitleBytes: Uint8List.fromList(
            utf8.encode('WEBVTT\n\n00:00.000 --> 00:03.000\nSECRET_SUBTITLE_TRACK_TEXT\n'),
          ),
          label: 'Japanese Fansub Track',
          languageCode: 'ja',
          format: 'vtt',
        );

        // Verify RAM search finds items via name, collection, and bookmark notes.
        expect(session.index.search('MANGA_VOL1').items.length, 1);
        expect(session.index.search('COLLECTION_FAVES').items.length, 1);
        expect(session.index.search('SPOILER_NOTE').items.length, 1);
        expect(session.index.search('ARASHIYAMA').folders.length, 1);
        expect(session.index.wideSpreadPagesForItem(item.id), {43});

        // Verify encrypted subtitle + thumbnail decrypt accurately.
        expect(
          await store.readThumbnail(boxId: boxId, itemId: item.id),
          thumbBytes,
        );
        expect(
          utf8.decode(await store.readSubtitleBytes(boxId: boxId, subId: sub.subId)),
          contains('SECRET_SUBTITLE_TRACK_TEXT'),
        );

        // Instant Change Password (does not touch .tmi blob modified time/contents).
        final blobFile = File('${session.bundleDir.path}/items/${item.id}.tmi');
        final blobBefore = await blobFile.readAsBytes();
        await store.changePassword(
          boxId: boxId,
          currentPassword: 'initial-password-123',
          newPassword: 'rotated-pq-password-456',
          argon2Params: Argon2idParams.testing,
        );
        expect(await blobFile.readAsBytes(), blobBefore);

        // Lock wipes RAM index and thumbnail cache.
        final indexRef = session.index;
        final thumbCacheRef = session.thumbCache;
        store.lockBox(boxId);
        expect(store.isUnlocked(boxId), isFalse);
        expect(indexRef.allItems, isEmpty);
        expect(indexRef.allFolders, isEmpty);
        expect(thumbCacheRef.length, 0);

        // Old password must fail; new password & biometric PQ slot both unlock!
        await expectLater(
          store.unlockWithPassword(
            boxId: boxId,
            password: 'initial-password-123',
          ),
          throwsA(isA<VaultCryptoException>()),
        );
        final unlockedByPw = await store.unlockWithPassword(
          boxId: boxId,
          password: 'rotated-pq-password-456',
        );
        expect(unlockedByPw.header.name, 'TOP_SECRET_BOX_NAME');
        expect(
          await store.readItemBytes(boxId: boxId, itemId: item.id),
          mediaBytes,
        );

        store.lockBox(boxId);
        final unlockedByBio = await store.unlockWithBiometric(boxId: boxId);
        expect(unlockedByBio.header.name, 'TOP_SECRET_BOX_NAME');
        expect(unlockedByBio.index.allItems.length, 1);

        // STRICT ZERO-PLAINTEXT SECURITY AUDIT ON DISK:
        const sentinels = [
          'TOP_SECRET_BOX_NAME',
          'SECRET_KYOTO_FOLDER',
          'NESTED_ARASHIYAMA_SHRINE',
          'MY_SECRET_MANGA_VOL1',
          'PRIVATE_COLLECTION_FAVES',
          'CHAPTER_5_SPOILER_NOTE',
          'A_TO_B_SECRET_CLIP',
          'SECRET_SUBTITLE_TRACK_TEXT',
          'SECRET_THUMB_SENTINEL_PNG_DATA',
          'RAW_MEDIA_SENTINEL_BYTES',
          'Japanese Fansub Track',
        ];
        final bundleDir = unlockedByBio.bundleDir;
        await for (final entity in bundleDir.list(recursive: true)) {
          final pathStr = entity.path;
          for (final s in sentinels) {
            expect(
              pathStr.contains(s),
              isFalse,
              reason: 'Plaintext sentinel "$s" leaked in path: $pathStr',
            );
          }
          if (entity is File) {
            final raw = await entity.readAsBytes();
            final latin1Text = latin1.decode(raw);
            for (final s in sentinels) {
              expect(
                latin1Text.contains(s),
                isFalse,
                reason: 'Plaintext sentinel "$s" leaked in file bytes: $pathStr',
              );
            }
          }
        }
      } finally {
        await root.delete(recursive: true);
      }
    });

    test('Streaming O(1) random-access seeking across 8 MiB encrypted blob', () async {
      final tmp = await Directory.systemTemp.createTemp('tml2_seek_');
      try {
        const sizeBytes = 8 * 1024 * 1024 + 137; // ~8 MiB (>128 chunks of 64 KiB)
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

        // Seek near start, across mid-file chunk boundary, and at EOF tail.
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
          reason: 'Random-access seeking should keep delta RAM well under 16 MB',
        );
      } finally {
        await tmp.delete(recursive: true);
      }
    });

    test(
      'Cross-language live interop: Dart creates box -> Swift unlocks & imports -> Dart syncs & decrypts',
      () async {
        if (!Platform.isMacOS) return;
        final root = await Directory.systemTemp.createTemp('tml2_interop_');
        try {
          final store = TamalockBundleStore(
            localRootDir: root,
            deviceId: 'dart-interop-device',
            defaultArgon2Params: Argon2idParams.testing,
          );
          const pw = 'cross-language-pq-secret-2026';
          final session = await store.createBox(
            name: 'Dart-Swift Interop Vault',
            password: pw,
          );
          final folder = await store.createFolder(
            boxId: session.boxId,
            name: 'Shared Interop Folder',
          );
          await store.importBytes(
            boxId: session.boxId,
            bytes: Uint8List.fromList(utf8.encode('Hello from Dart PQ Core!')),
            name: 'from_dart.txt',
            kind: 'file',
            mimeType: 'text/plain',
            parentFolderId: folder.id,
            thumbnailBytes: Uint8List.fromList(utf8.encode('DART_THUMB_BYTES')),
          );

          // Invoke Swift TamalockCore on the exact same directory bundle!
          final proc = await Process.run(
            'swift',
            ['test', '--filter', 'testCrossLanguageInteropFromEnv'],
            workingDirectory: 'ios/Packages/TamalockCore',
            environment: {
              ...Platform.environment,
              'TAMALOCK_INTEROP_ROOT': root.path,
              'TAMALOCK_INTEROP_BOX_ID': session.boxId,
              'TAMALOCK_INTEROP_PASSWORD': pw,
            },
          );
          expect(
            proc.exitCode,
            0,
            reason: 'Swift interop failed:\n${proc.stdout}\n${proc.stderr}',
          );

          // Dart now syncs CRDT metadata logs and decrypts Swift's newly imported item!
          await store.syncMetadataLogs(session.boxId);
          final items = session.index.childItems(folder.id);
          expect(items.map((i) => i.name).toSet(), {'from_dart.txt', 'from_swift.txt'});

          final swiftItem = items.firstWhere((i) => i.name == 'from_swift.txt');
          final decryptedFromSwift = await store.readItemBytes(
            boxId: session.boxId,
            itemId: swiftItem.id,
          );
          expect(
            utf8.decode(decryptedFromSwift),
            'Hello back from Swift TamalockCore!',
          );
          final swiftThumb = await store.readThumbnail(
            boxId: session.boxId,
            itemId: swiftItem.id,
          );
          expect(utf8.decode(swiftThumb!), 'SWIFT_THUMB_BYTES');
        } finally {
          await root.delete(recursive: true);
        }
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test('Blocks path-traversal IDs and cleans descendant blobs on deleteFolder', () async {
      expect(
        () => VaultUuid.requireSafeId('../escape', fieldName: 'boxId'),
        throwsA(isA<VaultCryptoException>()),
      );
      expect(
        () => VaultUuid.requireSafeId('dir/sub', fieldName: 'itemId'),
        throwsA(isA<VaultCryptoException>()),
      );

      final root = await Directory.systemTemp.createTemp('tml2_del_');
      try {
        final store = TamalockBundleStore(
          localRootDir: root,
          deviceId: 'del-test-dev',
          defaultArgon2Params: Argon2idParams.testing,
        );
        final session = await store.createBox(name: 'Cleanup', password: 'pw');
        final parent = await store.createFolder(boxId: session.boxId, name: 'Parent');
        final child = await store.createFolder(
          boxId: session.boxId,
          name: 'Child',
          parentFolderId: parent.id,
        );
        final item = await store.importBytes(
          boxId: session.boxId,
          bytes: Uint8List.fromList([1, 2, 3, 4]),
          name: 'nested.bin',
          kind: 'file',
          mimeType: 'application/octet-stream',
          parentFolderId: child.id,
          thumbnailBytes: Uint8List.fromList([9, 8, 7]),
        );
        final sub = await store.attachSubtitle(
          boxId: session.boxId,
          itemId: item.id,
          subtitleBytes: Uint8List.fromList(utf8.encode('WEBVTT\n')),
          label: 'EN',
          languageCode: 'en',
          format: 'vtt',
        );

        await store.deleteFolder(boxId: session.boxId, folderId: parent.id);
        expect(session.index.allFolders, isEmpty);
        expect(session.index.allItems, isEmpty);
        expect(
          await store.paths.itemFile(session.bundleDir, item.id).exists(),
          isFalse,
        );
        expect(
          await store.paths.thumbFile(session.bundleDir, item.id).exists(),
          isFalse,
        );
        expect(
          await store.paths.subFile(session.bundleDir, sub.subId).exists(),
          isFalse,
        );
      } finally {
        await root.delete(recursive: true);
      }
    });
  });
}
