import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/chunked_cipher_v2.dart';
import 'package:tamalock/core/crypto/crypto_worker.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/vault/metadata_log.dart';

void main() {
  group('CryptoWorker', () {
    test('encrypts/decrypts files and seals/opens metadata logs via worker isolate', () async {
      final mk = PqCrypto.generateMasterKey();
      final itemUuid = PqCrypto.generateUuidV4();
      final plain = Uint8List.fromList(
        List.generate(4096, (i) => (i * 19 + 7) & 0xFF),
      );
      const chunkSize = 1024;

      final enc = await ChunkedCipherV2.encryptBytes(
        plaintext: plain,
        masterKey: mk,
        itemUuid: itemUuid,
        chunkSize: chunkSize,
      );
      expect(CryptoWorker.instance.isRunning, isTrue);

      final dec = await ChunkedCipherV2.decryptBytes(
        encrypted: enc,
        masterKey: mk,
        expectedItemUuid: itemUuid,
      );
      expect(dec, plain);

      final tmp = await Directory.systemTemp.createTemp('tml2_worker_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });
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
      expect(await dst.readAsBytes(), enc);
      expect(
        await ChunkedCipherV2.decryptFile(
          encryptedFile: dst,
          masterKey: mk,
          expectedItemUuid: itemUuid,
        ),
        plain,
      );

      final boxId = PqCrypto.generateUuidV4();
      final deviceId = 'device-worker-test';
      final log = EncryptedMetadataLog(
        deviceId: deviceId,
        ops: [
          UpsertFolderOp(
            opId: PqCrypto.generateUuidV4(),
            timestamp: const HlcTimestamp(
              wallMs: 1000,
              counter: 0,
              deviceId: 'device-worker-test',
            ),
            targetId: 'folder-1',
            name: 'Worker Folder',
            createdAtMs: 1000,
          ),
        ],
      );
      final sealed = await log.seal(masterKey: mk, boxId: boxId);
      final reopened = await EncryptedMetadataLog.open(
        sealedBytes: sealed,
        masterKey: mk,
        boxId: boxId,
        deviceId: deviceId,
      );
      expect(reopened.ops.length, 1);
      expect(reopened.toMap(), log.toMap());
    });

    test('idle auto-shutdown and transparent respawn', () async {
      final worker = CryptoWorker(
        idleTimeout: const Duration(milliseconds: 120),
      );
      addTearDown(worker.dispose);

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

    test('forceInIsolate fallback matches worker output', () async {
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

    test(
      'dispose during startup handshake does not permanently disable worker',
      () async {
        final worker = CryptoWorker(idleTimeout: const Duration(seconds: 5));
        addTearDown(worker.dispose);

        final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
        final noncePrefix = Uint8List.fromList([1, 2, 3, 4]);
        final uuidBytes = Uint8List.fromList(List<int>.generate(16, (i) => i));
        final plain = Uint8List.fromList(utf8.encode('hello worker'));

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
        await expectLater(
          firstOp.timeout(const Duration(seconds: 2)),
          throwsA(anything),
        );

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
      },
    );
  });
}
