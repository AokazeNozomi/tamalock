import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/crypto/vault_uuid.dart';
import 'package:tamalock/core/storage/bundle_paths.dart';
import 'package:tamalock/core/storage/vault_metadata_store.dart';
import 'package:tamalock/core/vault/metadata_log.dart';
import 'package:tamalock/core/vault/vault_index.dart';

void main() {
  group('CRDT Forward-Compatibility & Media Progress', () {
    test('UpsertMediaProgressOp and UnknownMetaOp preserve wire data across compaction', () {
      const t1 = HlcTimestamp(wallMs: 1000, counter: 0, deviceId: 'dev-a');
      const t2 = HlcTimestamp(wallMs: 2000, counter: 0, deviceId: 'dev-a');
      final unknownJson = <String, dynamic>{
        'opId': 'op-future-1',
        'ts': t1.toJson(),
        'kind': 'future_reaction_v9',
        'targetId': 'item-1',
        'payload': {
          'emoji': 'star',
          'nested': {'score': 42},
        },
      };
      final unknownOp = VaultMetaOp.fromJson(unknownJson);
      expect(unknownOp, isA<UnknownMetaOp>());
      expect(unknownOp.wireKind, 'future_reaction_v9');

      final log = EncryptedMetadataLog(
        deviceId: 'dev-a',
        ops: [
          const UpsertMediaProgressOp(
            opId: 'prog-1',
            timestamp: t1,
            targetId: 'vid-1',
            positionMilliseconds: 1000,
            durationMilliseconds: 60000,
            lastOpenedAtMilliseconds: 1000,
          ),
          const UpsertMediaProgressOp(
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
      expect(
        (keptUnknown.rawPayload['nested'] as Map<String, dynamic>)['score'],
        42,
      );
    });
  });

  group('VaultIndexInMemory O(N) Collection Counting & Caching', () {
    test('excludes attached sidecars & deleted collections and scales to 1,000 items x 20 collections', () {
      final index = VaultIndexInMemory();
      final clock = HlcClock(deviceId: 'perf-device');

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

      expect(index.collectionIdsForItem('item-0').contains(deletedColId), isFalse);
      expect(index.collectionIdsForItem('item-0'), {colIds[0]});

      final sw = Stopwatch()..start();
      final counts = index.collectionItemCounts();
      sw.stop();

      expect(counts.containsKey(deletedColId), isFalse);
      expect(counts, expectedCounts);
      expect(sw.elapsedMilliseconds, lessThan(200));

      index.applyOp(
        DeleteCollectionOp(
          opId: VaultUuid.generateV4(),
          timestamp: clock.tick(),
          targetId: colIds[0],
        ),
      );
      expect(index.collectionIdsForItem('item-0'), isEmpty);
      expect(index.collectionItemCounts().containsKey(colIds[0]), isFalse);
    });
  });

  group('VaultMetadataStore.loadAllLogs fail-closed checks', () {
    test('fails closed on tampered local .tmm and lone tampered peer .tmm', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_tmm_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final paths = BundlePaths(localRootDir: tempDir);
      final bundleDir = Directory('${tempDir.path}/box.tamalock');
      await paths.ensureBundleStructure(bundleDir);
      final masterKey = Uint8List.fromList(List.generate(32, (i) => i + 9));
      const boxId = '55555555-5555-4555-8555-555555555555';
      const localDev = 'device-local-tmm';
      const peerDev = 'device-peer-tmm';
      final store = VaultMetadataStore(paths: paths, deviceId: localDev);

      await store.writeInitialLog(
        bundleDir: bundleDir,
        boxId: boxId,
        masterKey: masterKey,
      );
      final loaded = await store.loadAllLogs(
        bundleDir: bundleDir,
        boxId: boxId,
        masterKey: masterKey,
      );
      expect(loaded.length, 1);

      final localFile = paths.metaLogFile(bundleDir, localDev);
      final raf = await localFile.open(mode: FileMode.write);
      await raf.truncate(VaultMetadataStore.maxMetadataLogBytes + 1);
      await raf.close();
      await expectLater(
        store.loadAllLogs(
          bundleDir: bundleDir,
          boxId: boxId,
          masterKey: masterKey,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );

      if (Platform.isWindows) {
        markTestSkipped('POSIX symlink checks require non-Windows host.');
        return;
      }

      final victim = File('${tempDir.path}/victim.tmm')
        ..writeAsBytesSync(Uint8List(8));
      await localFile.delete();
      Link(localFile.path).createSync(victim.path);
      await expectLater(
        store.loadAllLogs(
          bundleDir: bundleDir,
          boxId: boxId,
          masterKey: masterKey,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );

      await Link(localFile.path).delete();
      final peerFile = paths.metaLogFile(bundleDir, peerDev);
      Link(peerFile.path).createSync(victim.path);
      await expectLater(
        store.loadAllLogs(
          bundleDir: bundleDir,
          boxId: boxId,
          masterKey: masterKey,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );

      await store.writeInitialLog(
        bundleDir: bundleDir,
        boxId: boxId,
        masterKey: masterKey,
      );
      final withBadPeer = await store.loadAllLogs(
        bundleDir: bundleDir,
        boxId: boxId,
        masterKey: masterKey,
      );
      expect(withBadPeer.length, 1);
      expect(withBadPeer.single.deviceId, localDev);
    });

    test('fails closed on symlinked meta/ and 0-byte truncated .tmm logs', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_tmm_trunc_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final paths = BundlePaths(localRootDir: tempDir);
      final bundleDir = Directory('${tempDir.path}/box.tamalock');
      await paths.ensureBundleStructure(bundleDir);
      final masterKey = Uint8List.fromList(List.generate(32, (i) => i + 11));
      const boxId = '77777777-7777-4777-8777-777777777777';
      const localDev = 'device-local-trunc';
      const peerDev = 'device-peer-trunc';
      final store = VaultMetadataStore(paths: paths, deviceId: localDev);

      final localFile = paths.metaLogFile(bundleDir, localDev)
        ..writeAsBytesSync(Uint8List(0));
      await expectLater(
        store.loadAllLogs(
          bundleDir: bundleDir,
          boxId: boxId,
          masterKey: masterKey,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );

      await localFile.delete();
      paths.metaLogFile(bundleDir, peerDev).writeAsBytesSync(Uint8List(0));
      await expectLater(
        store.loadAllLogs(
          bundleDir: bundleDir,
          boxId: boxId,
          masterKey: masterKey,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );

      await store.writeInitialLog(
        bundleDir: bundleDir,
        boxId: boxId,
        masterKey: masterKey,
      );
      final withBadPeer = await store.loadAllLogs(
        bundleDir: bundleDir,
        boxId: boxId,
        masterKey: masterKey,
      );
      expect(withBadPeer.length, 1);
      expect(withBadPeer.single.deviceId, localDev);

      if (Platform.isWindows) {
        markTestSkipped('POSIX symlink meta/ check requires non-Windows host.');
        return;
      }

      final fakeMeta = Directory('${tempDir.path}/fake_meta')..createSync();
      final mDir = paths.metaDir(bundleDir);
      await mDir.delete(recursive: true);
      Link(mDir.path).createSync(fakeMeta.path);
      await expectLater(
        store.loadAllLogs(
          bundleDir: bundleDir,
          boxId: boxId,
          masterKey: masterKey,
        ),
        throwsA(
          isA<VaultCryptoException>().having(
            (e) => e.code,
            'code',
            'corrupted_container',
          ),
        ),
      );
    });
  });
}
