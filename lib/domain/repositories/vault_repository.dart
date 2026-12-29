import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/crypto/pq_crypto.dart';
import '../../core/storage/native_file_handles.dart';
import '../../core/storage/tamalock_bundle_store.dart'
    show VaultItemRangeReader;
import '../../core/models/vault_models.dart';
import '../../platform/encrypted_media_server.dart' show EncryptedMediaSource;
import '../../platform/vault_external_drag_exporter.dart'
    show ExternalDragVaultSource;

export '../../core/storage/tamalock_bundle_store.dart'
    show VaultItemRangeReader;

/// Temporary Pass 2C.1–2C.3 bridge adapting legacy [VaultRepository] to the
/// decoupled platform interfaces; deleted in Pass 2C.4.
final class VaultRepositoryPlatformAdapter
    implements EncryptedMediaSource, ExternalDragVaultSource {
  VaultRepositoryPlatformAdapter(this.repository) {
    repository.addListener(_onChanged);
  }

  final VaultRepository repository;
  final StreamController<String?> _lockController =
      StreamController<String?>.broadcast(sync: true);
  final Set<String> _knownUnlocked = {};

  void _onChanged() {
    final currentUnlocked = {
      for (final b in repository.boxes)
        if (b.isUnlocked) b.id,
    };
    for (final prevId in _knownUnlocked.toList(growable: false)) {
      if (!currentUnlocked.contains(prevId)) {
        _lockController.add(prevId);
      }
    }
    _knownUnlocked
      ..clear()
      ..addAll(currentUnlocked);
  }

  @override
  bool isBoxUnlocked(String boxId) =>
      repository.findBox(boxId)?.isUnlocked == true;

  @override
  Stream<String?> get onBoxLocked => _lockController.stream;

  @override
  VaultItem? findItem(String boxId, String itemId) =>
      repository.findItem(boxId, itemId);

  @override
  Future<List<VaultItem>> listItems({
    required String boxId,
    String? parentFolderId,
  }) => repository.listItems(boxId: boxId, parentFolderId: parentFolderId);

  @override
  Future<void> decryptItemToFile({
    required String boxId,
    required String itemId,
    required File destFile,
    bool Function()? isCancelled,
  }) => repository.decryptItemToFile(
    boxId: boxId,
    itemId: itemId,
    destFile: destFile,
    isCancelled: isCancelled,
  );

  @override
  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) => repository.readItemPlaintextSize(boxId: boxId, itemId: itemId);

  @override
  Future<VaultItemRangeReader> openItemRangeReader({
    required String boxId,
    required String itemId,
  }) => repository.openItemRangeReader(boxId: boxId, itemId: itemId);

  @override
  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) => repository.readItemBytes(
    boxId: boxId,
    itemId: itemId,
    maxPlaintextBytes: maxPlaintextBytes,
  );

  @override
  Future<Uint8List> readSubtitleBytes({
    required String boxId,
    required String subId,
  }) => repository.readSubtitleBytes(boxId: boxId, subId: subId);

  void dispose() {
    repository.removeListener(_onChanged);
    unawaited(_lockController.close());
  }
}

final class _FallbackVaultItemRangeReader implements VaultItemRangeReader {
  _FallbackVaultItemRangeReader({
    required this.repository,
    required this.boxId,
    required this.itemId,
    required this.plaintextSize,
  });

  final VaultRepository repository;
  final String boxId;
  final String itemId;

  @override
  final int plaintextSize;

  @override
  Future<Uint8List> readRange({
    required int offset,
    required int length,
  }) async {
    final raw = await repository.readItemRange(
      boxId: boxId,
      itemId: itemId,
      offset: offset,
      length: length,
    );
    // Return an owned copy so callers (e.g. EncryptedMediaLoopbackServer) can
    // safely zeroize each chunk without mutating in-memory test views.
    return Uint8List.fromList(raw);
  }

  @override
  Future<void> close() async {}
}

/// Single source of truth for all Tamalock vault data, sessions, thumbnails,
/// encrypted folders, and CRDT-persisted collections.
abstract class VaultRepository extends ChangeNotifier {
  VaultCapabilities get capabilities;
  List<BoxSummary> get boxes;
  bool get isInitialized;
  String? get lastError;

  /// Monotonically increasing per-box metadata revision incremented whenever
  /// [boxId]'s CRDT items, folders, collections, bookmarks, or synced `.tmm`
  /// logs change.
  int metadataRevision(String boxId) => 0;

  bool get hasAnyUnlockedBox => boxes.any((b) => b.isUnlocked);
  int get unlockedBoxCount => boxes.where((b) => b.isUnlocked).length;

  BoxSummary? findBox(String boxId) {
    for (final b in boxes) {
      if (b.id == boxId) return b;
    }
    return null;
  }

  /// Looks up a single item or folder inside an unlocked box in O(1) when
  /// backed by an in-memory index, returning `null` if locked or missing.
  VaultItem? findItem(String boxId, String itemId);

  Future<void> initialize({String? initialSyncedFolderPath});
  Future<void> refreshBoxes();
  Future<void> syncUnlockedBoxes();
  Future<String?> pickAndConfigureSyncedFolder() async => null;
  Future<void> setSyncedFolderPath(String? path) async {}

  // Box lifecycle
  Future<BoxSummary> createBox({
    required String name,
    required UnlockPolicy unlockPolicy,
    StorageMode storageMode = StorageMode.local,
    String? password,
  });
  Future<BoxSummary> unlockBox({
    required String boxId,
    String? password,
    bool useBiometric = false,
  });
  Future<void> lockBox(String boxId);
  Future<void> lockAllBoxes();
  Future<BoxSummary> renameBox({required String boxId, required String name});
  Future<BoxSummary> setBoxStorageMode({
    required String boxId,
    required StorageMode storageMode,
  });
  Future<void> changePassword({
    required String boxId,
    required String currentPassword,
    required String newPassword,
  });
  Future<BoxSummary> setBiometricEnabled({
    required String boxId,
    required bool enabled,
  });
  Future<int> boxSizeBytes(String boxId);
  Future<bool> exportBoxArchive({
    required String boxId,
    required String boxName,
  });
  Future<BoxSummary?> importBoxArchive();
  Future<void> deleteBox(String boxId);

  // Items & nested folders
  Future<List<VaultItem>> listItems({
    required String boxId,
    String? parentFolderId,
  });
  Future<List<VaultFolderNode>> listFolderTree(
    String boxId, {
    BrowserSortMode sortMode = BrowserSortMode.newest,
  });
  List<String> manualOrderForFolder(String boxId, String? parentFolderId) =>
      const [];
  Future<void> setManualOrder({
    required String boxId,
    required String? parentFolderId,
    required List<String> orderedIds,
  }) async {}
  Future<VaultItem> createFolder({
    required String boxId,
    required String name,
    String? parentFolderId,
  });
  Future<VaultItem> renameItem({
    required String boxId,
    required String itemId,
    required String name,
  });
  Future<void> moveItems({
    required String boxId,
    required List<String> itemIds,
    required String? targetFolderId,
  });
  Future<void> deleteItem({required String boxId, required String itemId});
  Future<void> deleteItems({
    required String boxId,
    required List<String> itemIds,
  });

  // Encrypted media & thumbnails
  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  });
  Future<Uint8List> readItemRange({
    required String boxId,
    required String itemId,
    required int offset,
    required int length,
  });
  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  });
  Future<VaultItemRangeReader> openItemRangeReader({
    required String boxId,
    required String itemId,
  }) async {
    final size = await readItemPlaintextSize(boxId: boxId, itemId: itemId);
    return _FallbackVaultItemRangeReader(
      repository: this,
      boxId: boxId,
      itemId: itemId,
      plaintextSize: size,
    );
  }

  Future<void> decryptItemToFile({
    required String boxId,
    required String itemId,
    required File destFile,
    bool Function()? isCancelled,
  }) async {
    if (isCancelled?.call() == true) {
      throw StateError('Decryption cancelled.');
    }
    if (await FileSystemEntity.isLink(destFile.path)) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Refusing to overwrite symlinked destination path.',
      );
    }
    final bytes = await readItemBytes(boxId: boxId, itemId: itemId);
    final tmpFile = File('${destFile.path}.tmp.${PqCrypto.generateUuidV4()}');
    ExclusivePrivateFileWriter? writer;
    var committed = false;
    try {
      if (isCancelled?.call() == true) {
        throw StateError('Decryption cancelled.');
      }
      await destFile.parent.create(recursive: true);
      if (isCancelled?.call() == true) {
        throw StateError('Decryption cancelled.');
      }
      writer = await NativeFileHandles.openExclusivePrivateFile(tmpFile.path);
      await writer.writeFrom(bytes);
      await writer.flush();
      await writer.close();
      writer = null;
      if (isCancelled?.call() == true) {
        throw StateError('Decryption cancelled.');
      }
      if (await FileSystemEntity.isLink(destFile.path)) {
        throw const VaultCryptoException(
          'corrupted_container',
          'Refusing to overwrite symlinked destination path.',
        );
      }
      await NativeFileHandles.replaceAtomically(tmpFile, destFile);
      committed = true;
    } finally {
      PqCrypto.zeroize(bytes);
      if (!committed) {
        try {
          await writer?.close();
        } catch (_) {}
        if (await tmpFile.exists()) {
          try {
            await tmpFile.delete();
          } catch (_) {}
        }
      }
    }
  }

  Future<Uint8List?> loadThumbnail(String boxId, String itemId);
  Future<Uint8List?> loadTrickplay(String boxId, String itemId) async => null;
  Future<void> saveTrickplay({
    required String boxId,
    required String itemId,
    required Uint8List trickplayBytes,
  }) async {}

  // Recursive RAM-only box search
  Future<List<VaultSearchHit>> searchBox({
    required String boxId,
    required String query,
  }) async => const [];

  // Encrypted CRDT collections
  List<VaultCollection> collectionsForBox(String boxId);
  Set<String> collectionIdsForItem(String boxId, String itemId);
  Future<VaultCollection> createCollection({
    required String boxId,
    required String name,
  });
  Future<VaultCollection> renameCollection({
    required String boxId,
    required String collectionId,
    required String name,
  }) async => VaultCollection(id: collectionId, name: name.trim());
  Future<void> deleteCollection({
    required String boxId,
    required String collectionId,
  });
  Future<void> setItemsInCollection({
    required String boxId,
    required Iterable<String> itemIds,
    required String collectionId,
    required bool member,
  });

  // Imports & ephemeral share
  Future<List<StagedImportFile>> pickPhotosForImport({
    required bool deleteOriginals,
  });
  Future<List<StagedImportFile>> captureFromCameraForImport();
  Future<List<StagedImportFile>> pickFilesForImport();
  Future<List<StagedImportFile>> readClipboardForImport() async => const [];
  Future<VaultItem> importStagedFile({
    required String boxId,
    required StagedImportFile file,
    String? parentFolderId,
    bool deferRefresh = false,
  });
  Future<({VaultItem item, bool isDuplicate})> importStagedFileDetailed({
    required String boxId,
    required StagedImportFile file,
    String? parentFolderId,
    bool deferRefresh = false,
  }) async => (
    item: await importStagedFile(
      boxId: boxId,
      file: file,
      parentFolderId: parentFolderId,
      deferRefresh: deferRefresh,
    ),
    isDuplicate: false,
  );
  Future<bool> deletePhotoAssets(List<String> assetIds);
  Future<bool> shareItems({
    required String boxId,
    required List<String> itemIds,
  });
  Future<bool> exportDecryptedBytes({
    required String name,
    required Uint8List bytes,
  });

  // Encrypted CRDT page bookmarks, wide-spread overrides & clip bookmarks
  List<VaultPageBookmark> pageBookmarksForItem(String boxId, String itemId);
  Future<VaultPageBookmark> upsertPageBookmark({
    required String boxId,
    required String itemId,
    required int pageIndex,
    String? bookmarkId,
    String? chapterLabel,
    String? note,
  });
  Future<void> deletePageBookmark({
    required String boxId,
    required String itemId,
    required String bookmarkId,
    required int pageIndex,
  });

  Set<int> wideSpreadPagesForItem(String boxId, String itemId);
  Future<void> setWideSpreadOverride({
    required String boxId,
    required String itemId,
    required int pageIndex,
    required bool isWideSpread,
  });

  List<VaultClipBookmark> clipBookmarksForItem(String boxId, String itemId);
  Future<VaultClipBookmark> upsertClipBookmark({
    required String boxId,
    required String itemId,
    required int startMs,
    int? endMs,
    required String label,
    String? clipId,
    bool isLooping = false,
  });
  Future<void> deleteClipBookmark({
    required String boxId,
    required String itemId,
    required String clipId,
  });

  // Encrypted subtitles (video & audio)
  List<VaultSubtitleTrack> subtitleTracksForItem(String boxId, String itemId);
  Future<Uint8List> readSubtitleBytes({
    required String boxId,
    required String subId,
  });
  Future<VaultSubtitleTrack?> importSubtitleForItem({
    required String boxId,
    required String itemId,
  });
  Future<VaultSubtitleTrack?> attachSubtitleBytes({
    required String boxId,
    required String itemId,
    required Uint8List subtitleBytes,
    required String label,
    required String languageCode,
    required String format,
    String source = 'imported',
  }) async => null;

  // Encrypted comic & PDF reader sessions
  Future<ComicSessionManifest> openComicSession({
    required String boxId,
    required String itemId,
  });
  Future<Uint8List> readComicPage({
    required String sessionId,
    required int pageIndex,
  });
  Future<void> closeComicSession(String sessionId);
  Future<VaultItem> updateComicProgress({
    required String boxId,
    required String itemId,
    required int pageIndex,
    required int totalPages,
    required String readingDirection,
    required String layoutMode,
    required bool offsetFirstPage,
  });

  // Encrypted audio/video playback resume progress
  MediaPlaybackProgress? mediaProgressForItem(String boxId, String itemId) =>
      null;
  Future<void> updateMediaProgress({
    required String boxId,
    required String itemId,
    required int positionMilliseconds,
    required int durationMilliseconds,
    double playbackRate = 1.0,
    String? audioTrackId,
    String? primarySubtitleId,
    String? secondarySubtitleId,
    int? lastOpenedAtMilliseconds,
  }) async {}
}
