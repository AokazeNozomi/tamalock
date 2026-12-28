import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/storage/atomic_file_io.dart';
import 'fakes/mock_vault_repository.dart';
import 'package:tamalock/data/repositories/preferences_repository.dart';
import 'package:tamalock/data/services/vault_external_drag_exporter.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/ui/core/vault_audio_playback_controller.dart';
import 'fakes/in_memory_preferences_service.dart';

class _Pass3Repo extends MockVaultRepository {
  _Pass3Repo() : super(seeded: false);

  final Map<String?, List<VaultItem>> tree = {};
  final Map<String, Uint8List> bytesByItem = {};
  final Map<String, Uint8List> thumbsByItem = {};
  final Set<String> failBeforeCommitIds = {};
  final Map<String, Completer<void>> itemGates = {};
  bool useTree = false;
  bool throwOnReadSubtitle = false;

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
  Future<Uint8List?> loadThumbnail(String boxId, String itemId) async =>
      thumbsByItem[itemId];

  @override
  List<VaultSubtitleTrack> subtitleTracksForItem(String boxId, String itemId) {
    if (throwOnReadSubtitle) {
      return [
        VaultSubtitleTrack(
          subId: 'sub-1',
          itemId: itemId,
          label: 'EN',
          languageCode: 'en',
          format: 'srt',
          source: 'imported',
        ),
      ];
    }
    return super.subtitleTracksForItem(boxId, itemId);
  }

  @override
  Future<Uint8List> readSubtitleBytes({
    required String boxId,
    required String subId,
  }) async {
    if (throwOnReadSubtitle) {
      throw const VaultCryptoException('box_locked', 'Box locked mid-load.');
    }
    return super.readSubtitleBytes(boxId: boxId, subId: subId);
  }

  @override
  Future<void> decryptItemToFile({
    required String boxId,
    required String itemId,
    required File destFile,
    bool Function()? isCancelled,
  }) async {
    final gate = itemGates[itemId];
    if (gate != null) await gate.future;
    if (failBeforeCommitIds.contains(itemId)) {
      throw const VaultCryptoException(
        'operation_cancelled',
        'Cancelled before commit.',
      );
    }
    if (isCancelled?.call() == true) {
      throw const VaultCryptoException(
        'operation_cancelled',
        'Cancelled before commit.',
      );
    }
    await destFile.parent.create(recursive: true);
    await destFile.writeAsBytes(
      bytesByItem[itemId] ?? utf8.encode('secret-$itemId'),
      flush: true,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Finding 2: Post-truncation Windows reserved device name guard', () {
    test('neutralizes reserved DOS names exposed by truncation and leading spaces/dots', () {
      expect(
        AtomicFileIo.sanitizeExportFilename('CON${' ' * 180}a.txt'),
        '_CON.txt',
      );
      expect(
        AtomicFileIo.sanitizeExportFilename('NUL${' ' * 180}a'),
        '_NUL',
      );
      expect(
        AtomicFileIo.sanitizeExportFilename('...   CON.log'),
        '_CON.log',
      );
      final tight = AtomicFileIo.sanitizeExportFilename(
        'COM1${' ' * 10}x.txt',
        maxUtf8Bytes: 8,
      );
      expect(utf8.encode(tight).length, lessThanOrEqualTo(8));
      expect(tight.toUpperCase().startsWith('COM1.'), isFalse);
      expect(tight.toUpperCase() == 'COM1', isFalse);

      // Pass 4 Finding 3: post-prefix re-truncation must not leave trailing dots/spaces.
      final conTrail = AtomicFileIo.sanitizeExportFilename(
        'CON.${' ' * 175}a',
        maxUtf8Bytes: 180,
      );
      expect(conTrail, '_CON');
      expect(utf8.encode(conTrail).length, lessThanOrEqualTo(180));
      final nulTrail = AtomicFileIo.sanitizeExportFilename(
        'NUL.${'.' * 175}x',
        maxUtf8Bytes: 180,
      );
      expect(nulTrail, '_NUL.x');
      expect(utf8.encode(nulTrail).length, lessThanOrEqualTo(180));
    });
  });

  group('Finding 3: Preserve untouched pre-existing files on pre-commit cancel/error', () {
    test('keeps pre-existing single file and folder child when decrypt fails pre-commit, deletes overwritten file on later lock', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p3_f3_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final repo = _Pass3Repo();
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'Drag',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );

      final singleItem = VaultItem(
        id: 'item-single',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'keep.txt',
        mimeType: 'text/plain',
        sizeBytes: 6,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final folder = VaultItem(
        id: 'folder-root',
        parentFolderId: null,
        kind: VaultItemKind.folder,
        name: 'Root',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final overwritten = VaultItem(
        id: 'item-over',
        parentFolderId: folder.id,
        kind: VaultItemKind.file,
        name: 'overwritten.txt',
        mimeType: 'text/plain',
        sizeBytes: 9,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final preCommitFail = VaultItem(
        id: 'item-fail',
        parentFolderId: folder.id,
        kind: VaultItemKind.file,
        name: 'untouched.txt',
        mimeType: 'text/plain',
        sizeBytes: 9,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo
        ..useTree = true
        ..tree[null] = [singleItem, folder]
        ..tree[folder.id] = [overwritten, preCommitFail]
        ..bytesByItem[overwritten.id] = Uint8List.fromList(utf8.encode('PLAINTEXT'))
        ..failBeforeCommitIds.addAll([singleItem.id, preCommitFail.id]);

      final existingSingle = File('${tempDir.path}/keep.txt')
        ..writeAsStringSync('user-data');
      final destDir = Directory('${tempDir.path}/dest')..createSync();
      final existingOver = File('${destDir.path}/overwritten.txt')
        ..writeAsStringSync('old-over');
      final existingUntouched = File('${destDir.path}/untouched.txt')
        ..writeAsStringSync('user-untouched');

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(
        boxId: box.id,
        itemIds: [singleItem.id, folder.id],
      );

      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: singleItem.id,
          destinationPath: existingSingle.path,
        ),
        isFalse,
      );
      expect(existingSingle.readAsStringSync(), 'user-data');

      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: folder.id,
          destinationPath: destDir.path,
        ),
        isFalse,
      );
      // Already-overwritten plaintext file MUST be deleted on rollback.
      expect(existingOver.existsSync(), isFalse);
      // Untouched pre-existing file that failed pre-commit MUST survive.
      expect(existingUntouched.readAsStringSync(), 'user-untouched');
    });

    test('cancelSession(rollback: true) after successful folder export removes only exported files and new dirs', () async {
      final tempDir = await Directory.systemTemp.createTemp('tamalock_p4_f1_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final repo = _Pass3Repo();
      await repo.initialize();
      addTearDown(repo.dispose);
      final box = await repo.createBox(
        name: 'DragRollback',
        unlockPolicy: UnlockPolicy.passwordOnly,
        password: 'pw',
      );
      final root = VaultItem(
        id: 'folder-rb',
        parentFolderId: null,
        kind: VaultItemKind.folder,
        name: 'Root',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final newSub = VaultItem(
        id: 'folder-newsub',
        parentFolderId: root.id,
        kind: VaultItemKind.folder,
        name: 'NewSub',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      final exportedFile = VaultItem(
        id: 'item-rb-file',
        parentFolderId: newSub.id,
        kind: VaultItemKind.file,
        name: 'secret.txt',
        mimeType: 'text/plain',
        sizeBytes: 6,
        createdAt: DateTime.utc(2026),
        hasThumbnail: false,
      );
      repo
        ..useTree = true
        ..tree[null] = [root]
        ..tree[root.id] = [newSub]
        ..tree[newSub.id] = [exportedFile]
        ..bytesByItem[exportedFile.id] = Uint8List.fromList(utf8.encode('secret'));

      final preExistingDir = Directory('${tempDir.path}/existing_target')
        ..createSync();
      final unrelatedUserFile = File('${preExistingDir.path}/keep_me.txt')
        ..writeAsStringSync('unrelated');

      final exporter = VaultExternalDragExporter(vaultRepository: repo);
      addTearDown(exporter.dispose);
      final dragId = exporter.registerSession(boxId: box.id, itemIds: [root.id]);

      expect(
        await exporter.fulfillItem(
          dragId: dragId,
          itemId: root.id,
          destinationPath: preExistingDir.path,
        ),
        isTrue,
      );
      expect(File('${preExistingDir.path}/NewSub/secret.txt').existsSync(), isTrue);

      exporter.cancelSession(dragId, rollback: true);
      expect(File('${preExistingDir.path}/NewSub/secret.txt').existsSync(), isFalse);
      expect(Directory('${preExistingDir.path}/NewSub').existsSync(), isFalse);
      expect(preExistingDir.existsSync(), isTrue);
      expect(unrelatedUserFile.readAsStringSync(), 'unrelated');
    });
  });

  group('Finding 4: Zeroize pendingThumb when cue reload throws', () {
    test('VaultAudioPlaybackController zeroizes artwork when _reloadMergedCues throws', () async {
      final repo = _Pass3Repo();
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
      final thumb = Uint8List.fromList([0xAA, 0xBB, 0xCC, 0xDD]);
      final track = VaultItem(
        id: 'audio-err',
        parentFolderId: null,
        kind: VaultItemKind.audio,
        name: 'song.mp3',
        mimeType: 'audio/mpeg',
        sizeBytes: 32,
        durationSeconds: 60,
        createdAt: DateTime.utc(2026),
        hasThumbnail: true,
      );
      repo
        ..thumbsByItem[track.id] = thumb
        ..throwOnReadSubtitle = true;

      final controller = VaultAudioPlaybackController(
        vaultRepository: repo,
        preferencesRepository: prefs,
        enableNativePlayback: false,
      );
      addTearDown(controller.dispose);

      await controller.playQueue(
        boxId: box.id,
        items: [track],
        initialIndex: 0,
      );
      expect(thumb.every((b) => b == 0), isTrue);
    });
  });
}
