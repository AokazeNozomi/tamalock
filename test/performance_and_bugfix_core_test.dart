import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/chunked_cipher_v2.dart';
import 'package:tamalock/core/crypto/crypto_worker.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/crypto/vault_uuid.dart';
import 'package:tamalock/core/storage/biometric_seed_store.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/core/vault/metadata_log.dart';
import 'package:tamalock/core/vault/vault_index.dart';

Uint8List _hexToBytes(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

void main() {
  group('CryptoWorker & Golden Vector Parity', () {
    test(
      'ChunkedCipherV2 and EncryptedMetadataLog match golden vectors via worker isolate',
      () async {
        final vectorsFile = File('test/vectors/pq_vault_vectors.json');
        final vectors =
            jsonDecode(await vectorsFile.readAsString())
                as Map<String, dynamic>;

        // 1. ChunkedCipherV2 golden vector parity
        final cv = vectors['chunkedCipherV2'] as Map<String, dynamic>;
        final mk = _hexToBytes(cv['masterKeyHex'] as String);
        final itemUuid = cv['itemUuid'] as String;
        final plain = base64Decode(cv['plaintextB64'] as String);
        final expectedEnc = base64Decode(cv['encryptedB64'] as String);
        final chunkSize = cv['chunkSize'] as int;

        final enc = await ChunkedCipherV2.encryptBytes(
          plaintext: plain,
          masterKey: mk,
          itemUuid: itemUuid,
          chunkSize: chunkSize,
        );
        expect(enc, expectedEnc);
        expect(CryptoWorker.instance.isRunning, isTrue);

        final dec = await ChunkedCipherV2.decryptBytes(
          encrypted: enc,
          masterKey: mk,
          expectedItemUuid: itemUuid,
        );
        expect(dec, plain);

        // File round-trip with encryptFile / decryptFile + assertActive abort
        final tmp = await Directory.systemTemp.createTemp('tml2_worker_');
        try {
          final src = File('${tmp.path}/plain.bin');
          final dst = File('${tmp.path}/enc.tmi');
          await src.writeAsBytes(plain);

          final hdr = await ChunkedCipherV2.encryptFile(
            sourceFile: src,
            destFile: dst,
            masterKey: mk,
            itemUuid: itemUuid,
            chunkSize: chunkSize,
          );
          expect(hdr.plaintextSize, plain.length);
          expect(await dst.readAsBytes(), expectedEnc);
          expect(
            await ChunkedCipherV2.decryptFile(
              encryptedFile: dst,
              masterKey: mk,
              expectedItemUuid: itemUuid,
            ),
            plain,
          );

          // assertActive abort must throw and leave zero temp or dest files.
          final abortDst = File('${tmp.path}/aborted.tmi');
          var checks = 0;
          await expectLater(
            ChunkedCipherV2.encryptFile(
              sourceFile: src,
              destFile: abortDst,
              masterKey: mk,
              itemUuid: itemUuid,
              chunkSize: chunkSize,
              assertActive: () {
                checks++;
                if (checks >= 3) {
                  throw const VaultCryptoException('box_locked', 'Aborted.');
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
          expect(await abortDst.exists(), isFalse);
          final leftovers = await tmp.list().toList();
          expect(
            leftovers.where((e) => e.path.contains('.tmp.')),
            isEmpty,
            reason: 'Aborted encryptFile must delete its temporary file.',
          );
        } finally {
          await tmp.delete(recursive: true);
        }

        // 2. EncryptedMetadataLog golden vector parity + seal/open round-trip
        final mv = vectors['crdtMetadataLogs'] as Map<String, dynamic>;
        final logMk = _hexToBytes(mv['masterKeyHex'] as String);
        final boxId = mv['boxId'] as String;
        final deviceA = mv['deviceA'] as String;
        final logA = await EncryptedMetadataLog.open(
          sealedBytes: base64Decode(mv['sealedLogAB64'] as String),
          masterKey: logMk,
          boxId: boxId,
          deviceId: deviceA,
        );
        expect(logA.deviceId, deviceA);
        expect(logA.ops, isNotEmpty);

        final resealed = await logA.seal(masterKey: logMk, boxId: boxId);
        final reopened = await EncryptedMetadataLog.open(
          sealedBytes: resealed,
          masterKey: logMk,
          boxId: boxId,
          deviceId: deviceA,
        );
        expect(reopened.ops.length, logA.ops.length);
        expect(reopened.toJson(), logA.toJson());
      },
    );

    test('CryptoWorker idle auto-shutdown and transparent respawn', () async {
      final worker = CryptoWorker(
        idleTimeout: const Duration(milliseconds: 120),
      );
      final mk = PqCrypto.generateMasterKey();
      final aad = Uint8List.fromList(utf8.encode('test-aad'));
      final logJson = <String, dynamic>{
        'version': EncryptedMetadataLog.currentVersion,
        'deviceId': 'dev-idle-test',
        'ops': const <Map<String, dynamic>>[],
      };

      final sealed = await worker.sealMetadataLog(
        masterKey: mk,
        canonicalDeviceId: 'dev-idle-test',
        aad: aad,
        logJson: logJson,
      );
      expect(worker.isRunning, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(
        worker.isRunning,
        isFalse,
        reason: 'Worker should shut down cleanly after idleTimeout.',
      );

      // Next operation lazily respawns the worker and succeeds.
      final decoded = await worker.openMetadataLog(
        sealedBytes: sealed,
        masterKey: mk,
        canonicalDeviceId: 'dev-idle-test',
        aad: aad,
      );
      expect(decoded['deviceId'], 'dev-idle-test');
      expect(worker.isRunning, isTrue);

      await worker.dispose();
      expect(worker.isRunning, isFalse);
    });

    test('CryptoWorker forceInIsolate fallback matches worker output', () async {
      final localWorker = CryptoWorker(forceInIsolate: true);
      final mk = PqCrypto.generateMasterKey();
      final itemUuid = PqCrypto.generateUuidV4();
      final ctx = await ItemCipherContext.derive(
        masterKey: mk,
        itemUuid: itemUuid,
      );
      try {
        final data = Uint8List.fromList(List.generate(5000, (i) => i & 0xFF));
        final workerOut = await CryptoWorker.instance.encryptChunks(
          fileKey: ctx.fileKey,
          noncePrefix: ctx.noncePrefix,
          uuidBytes: ctx.uuidBytes,
          plaintext: data,
          chunkSize: 1024,
          startChunkIndex: 0,
          totalChunks: 5,
        );
        final localOut = await localWorker.encryptChunks(
          fileKey: ctx.fileKey,
          noncePrefix: ctx.noncePrefix,
          uuidBytes: ctx.uuidBytes,
          plaintext: data,
          chunkSize: 1024,
          startChunkIndex: 0,
          totalChunks: 5,
        );
        expect(localOut, workerOut);
        expect(localWorker.isRunning, isFalse);
      } finally {
        ctx.dispose();
      }
    });
  });

  group('TamalockItemRangeReader Persistent Streaming & Lock Revocation', () {
    test(
      'Multi-range reads across chunk boundaries and auto-rejection on lockBox()',
      () async {
        final root = await Directory.systemTemp.createTemp('tml2_reader_');
        try {
          final store = TamalockBundleStore(
            localRootDir: root,
            deviceId: 'reader-test-dev',
            defaultArgon2Params: Argon2idParams.testing,
          );
          final session = await store.createBox(
            name: 'Streaming Box',
            password: 'stream-password',
          );

          // 350 KiB payload spanning >5 chunks of 64 KiB
          const payloadLen = 350 * 1024 + 37;
          final payload = Uint8List(payloadLen);
          for (var i = 0; i < payloadLen; i++) {
            payload[i] = (i * 73 + 19) & 0xFF;
          }

          final item = await store.importBytes(
            boxId: session.boxId,
            bytes: payload,
            name: 'movie.mp4',
            kind: 'video',
            mimeType: 'video/mp4',
          );

          final reader = await store.openItemRangeReader(
            boxId: session.boxId,
            itemId: item.id,
          );
          expect(reader.plaintextSize, payloadLen);

          // Sequential and concurrent multi-range probes across chunk edges
          final probes = [
            (offset: 0, len: 1024),
            (offset: 65500, len: 2048),
            (offset: 131072, len: 65536),
            (offset: 200000, len: 90000),
            (offset: payloadLen - 500, len: 1000), // clamped to EOF
            (offset: payloadLen, len: 100), // at EOF -> empty
          ];
          final results = await Future.wait([
            for (final p in probes)
              reader.readRange(offset: p.offset, length: p.len),
          ]);
          for (var i = 0; i < probes.length; i++) {
            final p = probes[i];
            final expectedEnd = (p.offset + p.len) > payloadLen
                ? payloadLen
                : (p.offset + p.len);
            final expected = p.offset >= payloadLen
                ? Uint8List(0)
                : Uint8List.sublistView(payload, p.offset, expectedEnd);
            expect(results[i], expected, reason: 'Probe $i failed');
          }

          // Also verify decryptItemToFile (cached ItemCipherContext path)
          final outFile = File('${root.path}/decrypted.mp4');
          await store.decryptItemToFile(
            boxId: session.boxId,
            itemId: item.id,
            destFile: outFile,
          );
          expect(await outFile.readAsBytes(), payload);

          // Locking the box MUST immediately revoke & close the open reader.
          store.lockBox(session.boxId);
          expect(reader.isClosed, isTrue);
          await expectLater(
            reader.readRange(offset: 0, length: 64),
            throwsA(
              isA<VaultCryptoException>().having(
                (e) => e.code,
                'code',
                'box_locked',
              ),
            ),
          );

          // Calling close() after lock revocation is safe & idempotent.
          await reader.close();

          // Explicit close() while unlocked also rejects subsequent reads.
          await store.unlockWithPassword(
            boxId: session.boxId,
            password: 'stream-password',
          );
          final reader2 = await store.openItemRangeReader(
            boxId: session.boxId,
            itemId: item.id,
          );
          await reader2.close();
          await expectLater(
            reader2.readRange(offset: 0, length: 16),
            throwsA(
              isA<VaultCryptoException>().having(
                (e) => e.code,
                'code',
                'reader_closed',
              ),
            ),
          );
        } finally {
          await root.delete(recursive: true);
        }
      },
    );
  });

  group('VaultBlobRepository.readSubtitle Missing File Fallback', () {
    test('Returns empty Uint8List instead of throwing when .tms is absent', () async {
      final root = await Directory.systemTemp.createTemp('tml2_sub_');
      try {
        final store = TamalockBundleStore(
          localRootDir: root,
          deviceId: 'sub-test-dev',
          defaultArgon2Params: Argon2idParams.testing,
        );
        final session = await store.createBox(
          name: 'Subtitle Box',
          password: 'sub-password',
        );

        final missingSubId = VaultUuid.generateV4();
        final bytes = await store.readSubtitleBytes(
          boxId: session.boxId,
          subId: missingSubId,
        );
        expect(bytes, isEmpty);
      } finally {
        await root.delete(recursive: true);
      }
    });
  });

  group('VaultIndexInMemory O(N) Collection Counting & Caching', () {
    test(
      'collectionItemCounts excludes attached sidecars & deleted collections and scales to 1,000 items x 20 collections',
      () {
        final index = VaultIndexInMemory();
        final clock = HlcClock(deviceId: 'perf-device');

        // Create 20 collections + 1 deleted collection
        final colIds = <String>[];
        for (var c = 0; c < 20; c++) {
          final id = 'col-$c';
          colIds.add(id);
          index.applyOp(
            UpsertCollectionOp(
              opId: VaultUuid.generateV4(),
              timestamp: clock.tick(),
              targetId: id,
              name: 'Collection $c',
            ),
          );
        }
        const deletedColId = 'col-deleted';
        index.applyOp(
          UpsertCollectionOp(
            opId: VaultUuid.generateV4(),
            timestamp: clock.tick(),
            targetId: deletedColId,
            name: 'Deleted Collection',
          ),
        );
        index.applyOp(
          DeleteCollectionOp(
            opId: VaultUuid.generateV4(),
            timestamp: clock.tick(),
            targetId: deletedColId,
          ),
        );

        // Add 1,000 regular items + 100 attached sidecar items
        final expectedCounts = <String, int>{for (final id in colIds) id: 0};
        for (var i = 0; i < 1000; i++) {
          final itemId = 'item-$i';
          final ts = clock.tick();
          index.applyOp(
            UpsertItemOp(
              opId: VaultUuid.generateV4(),
              timestamp: ts,
              targetId: itemId,
              itemKind: 'photo',
              name: 'img_$i.jpg',
              mimeType: 'image/jpeg',
              sizeBytes: 1024,
              createdAtMs: ts.wallMs,
            ),
          );
          final assigned = <String>{
            colIds[i % 20],
            colIds[(i * 7) % 20],
            deletedColId,
          };
          index.applyOp(
            SetItemCollectionsOp(
              opId: VaultUuid.generateV4(),
              timestamp: clock.tick(),
              targetId: itemId,
              collectionIds: assigned,
            ),
          );
          for (final cid in assigned) {
            if (expectedCounts.containsKey(cid)) {
              expectedCounts[cid] = expectedCounts[cid]! + 1;
            }
          }
        }

        // Attached sidecars must NOT be counted even if tagged with collections
        for (var s = 0; s < 100; s++) {
          final sidecarId = 'sidecar-$s';
          final ts = clock.tick();
          index.applyOp(
            UpsertItemOp(
              opId: VaultUuid.generateV4(),
              timestamp: ts,
              targetId: sidecarId,
              itemKind: 'file',
              name: 'sub_$s.vtt',
              mimeType: 'text/vtt',
              sizeBytes: 200,
              createdAtMs: ts.wallMs,
              attachedToItemId: 'item-$s',
            ),
          );
          index.applyOp(
            SetItemCollectionsOp(
              opId: VaultUuid.generateV4(),
              timestamp: clock.tick(),
              targetId: sidecarId,
              collectionIds: {colIds[0], colIds[1]},
            ),
          );
        }

        // Verify collectionIdsForItem filters out deleted collections
        expect(
          index.collectionIdsForItem('item-0').contains(deletedColId),
          isFalse,
        );
        expect(index.collectionIdsForItem('item-0'), {colIds[0]});

        final sw = Stopwatch()..start();
        final counts = index.collectionItemCounts();
        sw.stop();

        expect(counts.containsKey(deletedColId), isFalse);
        expect(counts, expectedCounts);
        // Should finish in a few milliseconds (generous 200ms CI budget)
        expect(sw.elapsedMilliseconds, lessThan(200));

        // Cache invalidation when a collection is deleted later
        index.applyOp(
          DeleteCollectionOp(
            opId: VaultUuid.generateV4(),
            timestamp: clock.tick(),
            targetId: colIds[0],
          ),
        );
        expect(index.collectionIdsForItem('item-0'), isEmpty);
        expect(index.collectionItemCounts().containsKey(colIds[0]), isFalse);
      },
    );
  });

  group('TamalockBundleStore Batched Folder + Item Commits', () {
    test(
      'moveItems/moveFolders and deleteItems/deleteFolders batch folder+item ops cleanly',
      () async {
        final root = await Directory.systemTemp.createTemp('tml2_batch_');
        try {
          final store = TamalockBundleStore(
            localRootDir: root,
            deviceId: 'batch-dev',
            defaultArgon2Params: Argon2idParams.testing,
          );
          final session = await store.createBox(
            name: 'Batch Box',
            password: 'batch-password',
          );
          final target = await store.createFolder(
            boxId: session.boxId,
            name: 'Target',
          );
          final f1 = await store.createFolder(
            boxId: session.boxId,
            name: 'Folder 1',
          );
          final f2 = await store.createFolder(
            boxId: session.boxId,
            name: 'Folder 2',
          );
          final i1 = await store.importBytes(
            boxId: session.boxId,
            bytes: Uint8List.fromList([1, 2, 3]),
            name: 'a.bin',
            kind: 'file',
            mimeType: 'application/octet-stream',
          );
          final nestedItem = await store.importBytes(
            boxId: session.boxId,
            bytes: Uint8List.fromList([4, 5, 6]),
            name: 'nested.bin',
            kind: 'file',
            mimeType: 'application/octet-stream',
            parentFolderId: f1.id,
          );

          await store.moveItems(
            boxId: session.boxId,
            itemIds: [f1.id, f2.id, i1.id],
            newParentFolderId: target.id,
          );
          expect(session.index.folderById(f1.id)?.parentFolderId, target.id);
          expect(session.index.folderById(f2.id)?.parentFolderId, target.id);
          expect(session.index.itemById(i1.id)?.parentFolderId, target.id);

          // Cycle guard: moving target into its own child f1 must be a no-op
          await store.moveFolders(
            boxId: session.boxId,
            folderIds: [target.id],
            newParentFolderId: f1.id,
          );
          expect(session.index.folderById(target.id)?.parentFolderId, isNull);

          // Batch delete mixed folder + item in a single commit
          await store.deleteItems(
            boxId: session.boxId,
            itemIds: [f1.id, i1.id],
          );
          expect(session.index.folderById(f1.id), isNull);
          expect(session.index.itemById(nestedItem.id), isNull);
          expect(session.index.itemById(i1.id), isNull);
          expect(
            await store.paths.itemFile(session.bundleDir, nestedItem.id).exists(),
            isFalse,
          );
          expect(
            await store.paths.itemFile(session.bundleDir, i1.id).exists(),
            isFalse,
          );

          // Batch deleteFolders
          await store.deleteFolders(
            boxId: session.boxId,
            folderIds: [target.id, f2.id],
          );
          expect(session.index.allFolders, isEmpty);
        } finally {
          await root.delete(recursive: true);
        }
      },
    );
  });

  group('Unmodifiable Platform Buffer Zeroize Safety', () {
    test(
      'PqCrypto.zeroize and biometric create/unlock succeed on unmodifiable Uint8List views',
      () async {
        final readonly = Uint8List.fromList([1, 2, 3, 4]).asUnmodifiableView();
        expect(() => PqCrypto.zeroize(readonly), returnsNormally);

        final root = await Directory.systemTemp.createTemp('tamalock_unmod_');
        try {
          final unmodBio = _UnmodifiableBiometricStore();
          final store = TamalockBundleStore(
            localRootDir: root,
            deviceId: VaultUuid.generateV4(),
            biometricStore: unmodBio,
            defaultArgon2Params: const Argon2idParams(
              memoryKiB: 1024,
              iterations: 1,
              parallelism: 1,
            ),
          );
          final session = await store.createBox(
            name: 'Art References',
            password: 'correct-horse-battery',
            enableBiometricPq: true,
          );
          expect(session.manifest.hasBiometricPqSlot, isTrue);

          store.lockBox(session.boxId);
          final unlocked = await store.unlockWithBiometric(
            boxId: session.boxId,
          );
          expect(unlocked.header.name, 'Art References');
        } finally {
          await root.delete(recursive: true);
        }
      },
    );
  });
}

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
