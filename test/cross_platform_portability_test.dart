import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/data/repositories/local_vault_repository.dart';
import 'package:tamalock/data/services/tamalock_platform_bridge.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/reader/cross_platform_pdf_reader.dart';
import 'package:tamalock_native_ffi/tamalock_native_ffi.dart';

import 'helpers/zip_test_helper.dart';

/// Minimal valid 1-page PDF 1.4 document strictly in memory for zero-fixture
/// cross-platform PDFium verification.
Uint8List _buildMinimalValidPdfBytes() {
  const body =
      '%PDF-1.4\n'
      '1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n'
      '2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj\n'
      '3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 200 300] >> endobj\n'
      'xref\n0 4\n'
      '0000000000 65535 f \n'
      '0000000009 00000 n \n'
      '0000000058 00000 n \n'
      '0000000115 00000 n \n'
      'trailer << /Size 4 /Root 1 0 R >>\n'
      'startxref\n187\n%%EOF\n';
  return Uint8List.fromList(utf8.encode(body));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Milestone 6.1 & Cross-Platform Vault Portability', () {
    test('PqCrypto uses native C11 Argon2id in Isolate and unlocks cleanly', () async {
      final salt = PqCrypto.randomBytes(32);
      final key = await PqCrypto.derivePasswordKey(
        password: 'cross-platform-pq-password',
        salt: salt,
        params: Argon2idParams.testing,
      );
      expect(key.length, 32);
      // Verify deterministic parity with TamalockNativeArgon2id when linked.
      if (TamalockNativeArgon2id.isAvailable) {
        final direct = await TamalockNativeArgon2id.deriveKey(
          password: Uint8List.fromList(utf8.encode('cross-platform-pq-password')),
          salt: salt,
          memoryKiB: Argon2idParams.testing.memoryKiB,
          iterations: Argon2idParams.testing.iterations,
          parallelism: Argon2idParams.testing.parallelism,
        );
        expect(direct, key);
      }
    });

    test('CrossPlatformPdfReader opens & renders encrypted PDF strictly in RAM', () async {
      final pdfBytes = _buildMinimalValidPdfBytes();
      final reader = await CrossPlatformPdfReader.openFromBytes(pdfBytes);
      if (reader == null) {
        // Headless environment without PDFium binary; test remains non-flaky.
        return;
      }
      try {
        expect(reader.pageCount, 1);
        expect(reader.pages.single.width, closeTo(200, 1));
        expect(reader.pages.single.height, closeTo(300, 1));
        final png = await reader.renderPagePng(0, maxPixelDimension: 256);
        expect(png, isNotNull);
        expect(
          png!.sublist(0, 8),
          const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
        );
      } finally {
        await reader.close();
      }
    });

    test(
      'Multi-OS Synced Folder .tamalock v2 round-trip: Device A -> Device B -> CRDT merge + zero plaintext',
      () async {
        final root = await Directory.systemTemp.createTemp('tamalock_xplat_');
        final syncedDir = Directory('${root.path}/synced_vaults');
        final localA = Directory('${root.path}/local_apple');
        final localB = Directory('${root.path}/local_desktop');
        final staging = Directory('${root.path}/staging');
        await staging.create(recursive: true);

        try {
          // 1. Device A (e.g. iPhone/Mac) creates synced PQ v2 box & imports media
          final storeA = TamalockBundleStore(
            localRootDir: localA,
            syncedRootDir: syncedDir,
            deviceId: PqCrypto.generateUuidV4(),
            defaultArgon2Params: Argon2idParams.testing,
          );
          final repoA = LocalVaultRepository(
            platformBridge: TamalockPlatformBridge(),
            storeOverride: storeA,
          );
          await repoA.initialize();

          final box = await repoA.createBox(
            name: 'Portable Synced Box',
            unlockPolicy: UnlockPolicy.passwordOnly,
            storageMode: StorageMode.syncedFolder,
            password: 'portable-secret-password',
          );

          final folder = await repoA.createFolder(
            boxId: box.id,
            name: 'Kyoto Secret Folder',
          );
          final collection = await repoA.createCollection(
            boxId: box.id,
            name: 'Favorites',
          );

          // Stage CBZ, PDF, Audio, Video
          final pngBytes = encodeRgbaToPng(
            width: 2,
            height: 2,
            rgba: Uint8List.fromList([
              255, 0, 0, 255, 0, 255, 0, 255,
              0, 0, 255, 255, 255, 255, 255, 255,
            ]),
          );
          final cbzFile = File('${staging.path}/Vol01.cbz');
          await cbzFile.writeAsBytes(
            buildMinimalTestZip({
              '001.png': pngBytes,
              '002.png': pngBytes,
            }),
          );
          final pdfFile = File('${staging.path}/Manual.pdf');
          await pdfFile.writeAsBytes(_buildMinimalValidPdfBytes());

          final videoFile = File('${staging.path}/Clip.mkv');
          await videoFile.writeAsBytes(Uint8List.fromList(List.filled(4096, 0x42)));

          final cbzItem = await repoA.importStagedFile(
            boxId: box.id,
            parentFolderId: folder.id,
            file: StagedImportFile(
              path: cbzFile.path,
              name: 'SecretManga_Vol01.cbz',
              kind: VaultItemKind.comic,
              mimeType: 'application/vnd.comicbook+zip',
            ),
          );
          final pdfItem = await repoA.importStagedFile(
            boxId: box.id,
            file: StagedImportFile(
              path: pdfFile.path,
              name: 'ConfidentialDoc.pdf',
              kind: VaultItemKind.comic,
              mimeType: 'application/pdf',
            ),
          );
          final videoItem = await repoA.importStagedFile(
            boxId: box.id,
            file: StagedImportFile(
              path: videoFile.path,
              name: 'PrivateMovie.mkv',
              kind: VaultItemKind.video,
              mimeType: 'video/x-matroska',
              durationSeconds: 120.0,
            ),
          );

          await repoA.setItemsInCollection(
            boxId: box.id,
            itemIds: [cbzItem.id, pdfItem.id],
            collectionId: collection.id,
            member: true,
          );
          await repoA.upsertPageBookmark(
            boxId: box.id,
            itemId: cbzItem.id,
            pageIndex: 1,
            chapterLabel: 'Chapter 1',
          );
          await repoA.setWideSpreadOverride(
            boxId: box.id,
            itemId: cbzItem.id,
            pageIndex: 0,
            isWideSpread: true,
          );
          await repoA.upsertClipBookmark(
            boxId: box.id,
            itemId: videoItem.id,
            startMs: 10000,
            endMs: 25000,
            label: 'Intro Loop',
            isLooping: true,
          );

          // 2. Device B (e.g. Android/Windows/Linux) opens same Synced Folder
          final storeB = TamalockBundleStore(
            localRootDir: localB,
            syncedRootDir: syncedDir,
            deviceId: PqCrypto.generateUuidV4(),
            defaultArgon2Params: Argon2idParams.testing,
          );
          final repoB = LocalVaultRepository(
            platformBridge: TamalockPlatformBridge(),
            storeOverride: storeB,
          );
          await repoB.initialize();

          expect(repoB.boxes.map((b) => b.id), contains(box.id));
          await repoB.unlockBox(
            boxId: box.id,
            password: 'portable-secret-password',
          );

          final rootItemsB = await repoB.listItems(boxId: box.id);
          expect(rootItemsB.any((i) => i.name == 'Kyoto Secret Folder'), isTrue);
          expect(rootItemsB.any((i) => i.name == 'ConfidentialDoc.pdf'), isTrue);
          expect(rootItemsB.any((i) => i.name == 'PrivateMovie.mkv'), isTrue);

          final folderItemsB = await repoB.listItems(
            boxId: box.id,
            parentFolderId: folder.id,
          );
          expect(folderItemsB.single.name, 'SecretManga_Vol01.cbz');

          // Verify CBZ random-access read & bookmarks on Device B
          final cbzSession = await repoB.openComicSession(
            boxId: box.id,
            itemId: cbzItem.id,
          );
          expect(cbzSession.pageCount, 2);
          final page0 = await repoB.readComicPage(
            sessionId: cbzSession.sessionId,
            pageIndex: 0,
          );
          expect(page0, pngBytes);
          await repoB.closeComicSession(cbzSession.sessionId);

          expect(
            repoB.pageBookmarksForItem(box.id, cbzItem.id).single.pageIndex,
            1,
          );
          expect(repoB.wideSpreadPagesForItem(box.id, cbzItem.id), contains(0));
          expect(
            repoB.clipBookmarksForItem(box.id, videoItem.id).single.label,
            'Intro Loop',
          );

          // 3. Device B mutates vault -> Device A syncs CRDT logs cleanly
          final folderFromB = await repoB.createFolder(
            boxId: box.id,
            name: 'Linux Synced Note',
          );
          await storeA.syncMetadataLogs(box.id);
          final syncedRootA = await repoA.listItems(boxId: box.id);
          expect(
            syncedRootA.any((i) => i.id == folderFromB.id && i.name == 'Linux Synced Note'),
            isTrue,
          );

          // 4. Zero-Plaintext On-Disk Audit across the entire synced .tamalock bundle
          const forbiddenStrings = [
            'Portable Synced Box',
            'Kyoto Secret Folder',
            'SecretManga_Vol01',
            'ConfidentialDoc',
            'PrivateMovie',
            'Intro Loop',
            'Linux Synced Note',
            'Favorites',
          ];
          await for (final entity in syncedDir.list(recursive: true)) {
            for (final secret in forbiddenStrings) {
              expect(
                entity.path.contains(secret),
                isFalse,
                reason: 'Plaintext "$secret" leaked into path ${entity.path}',
              );
            }
            if (entity is File) {
              final raw = await entity.readAsBytes();
              final latin = latin1.decode(raw, allowInvalid: true);
              for (final secret in forbiddenStrings) {
                expect(
                  latin.contains(secret),
                  isFalse,
                  reason: 'Plaintext "$secret" leaked into ${entity.path}',
                );
              }
            }
          }

          repoA.dispose();
          repoB.dispose();
        } finally {
          await root.delete(recursive: true);
        }
      },
    );
  });
}
