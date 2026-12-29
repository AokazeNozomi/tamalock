import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/models/vault_models.dart';
import 'package:tamalock/domain/repositories/vault_repository.dart';

/// In-memory [VaultItemRangeReader] for loopback streaming tests.
final class MemoryVaultItemRangeReader implements VaultItemRangeReader {
  MemoryVaultItemRangeReader(this._data, {this.onClose});

  final Uint8List _data;
  final VoidCallback? onClose;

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
  Future<void> close() async => onClose?.call();
}

/// In-memory [VaultRepository] for deterministic unit tests, widget tests, and
/// live UI previews (zero filesystem or native channel dependencies).
///
/// Supports optional scenario hooks (`treeByFolder`, `bytesByItem`,
/// `thumbsByItem`, `reportedSizeByItem`, `actualSizeByItem`, `itemGates`,
/// `pageGates`, `failDecryptBeforeCommitIds`, callbacks, and counters) so
/// tests can inject faults without multiplying subclasses.
class MockVaultRepository extends VaultRepository {
  MockVaultRepository({bool seeded = true, VaultCapabilities? capabilities})
    : _capabilities =
          capabilities ??
          const VaultCapabilities(
            biometryKind: BiometryKind.faceID,
            isICloudAvailable: true,
            supportsPhotoLibrary: true,
            supportsCamera: true,
          ) {
    if (seeded) _seedDemoVault();
  }

  // Optional test-double overrides & counters.
  String? lastErrorOverride;
  Future<List<VaultItem>> Function(String boxId, String? parentFolderId)?
  onListItems;
  Future<Uint8List?> Function(String boxId, String itemId)? onLoadThumbnail;
  bool useTreeOverride = false;
  final Map<String?, List<VaultItem>> treeByFolder = {};
  final Map<String, Uint8List> bytesByItem = {};
  final Map<String, Uint8List> thumbsByItem = {};
  final Map<int, Uint8List> comicPagesByIndex = {};
  final Map<String, int> reportedSizeByItem = {};
  final Map<String, int> actualSizeByItem = {};
  final Map<String, Completer<void>> itemGates = {};
  final Map<int, Completer<void>> pageGates = {};
  final Set<String> failDecryptBeforeCommitIds = {};
  final List<String> deletedItemIds = [];
  final List<String> deletedPhotoAssetIds = [];
  final Map<String, int> thumbnailLoadCounts = {};
  Future<List<StagedImportFile>> Function(bool deleteOriginals)? onPickPhotos;
  Uint8List? defaultThumbnailBytes;
  Uint8List? defaultTrickplayBytes;
  bool copyBytesOnRead = false;
  bool returnEmptyPickerResults = false;
  VoidCallback? onDecryptStart;
  Future<void> Function(int index)? onBeforeImport;
  Future<BoxSummary> Function(
    String boxId,
    String? password,
    bool useBiometric,
  )?
  onUnlockBox;
  Future<BoxSummary> Function(String boxId, bool enabled)?
  onSetBiometricEnabled;
  Future<bool> Function(String boxId, String boxName)? onExportBoxArchive;
  BoxSummary? Function(String boxId)? onFindBox;
  Future<int> Function(String boxId, String itemId)? onReadItemPlaintextSize;
  Future<Uint8List> Function(
    String boxId,
    String itemId,
    int? maxPlaintextBytes,
  )?
  onReadItemBytes;
  Future<Uint8List> Function(
    String boxId,
    String itemId,
    int offset,
    int length,
  )?
  onReadItemRange;
  Future<Uint8List> Function(String boxId, String subId)? onReadSubtitleBytes;
  List<VaultSubtitleTrack> Function(String boxId, String itemId)?
  onSubtitleTracksForItem;
  Future<VaultItemRangeReader> Function(String boxId, String itemId)?
  onOpenItemRangeReader;
  int listItemsCalls = 0;
  int refreshBoxesCalls = 0;
  int rangeReaderOpenedCount = 0;
  int rangeReaderClosedCount = 0;
  int pickPhotosCalls = 0;
  int captureCameraCalls = 0;
  int pickFilesCalls = 0;
  int readClipboardCalls = 0;
  Future<List<StagedImportFile>> Function()? onReadClipboard;
  int _importCallCount = 0;

  void resetImportCounter() => _importCallCount = 0;

  void putUtf8(String itemId, String content) {
    bytesByItem[itemId] = Uint8List.fromList(utf8.encode(content));
  }

  void seedFolderWithPreviews({
    required String boxId,
    required VaultItem folder,
    required List<VaultItem> children,
  }) {
    _itemsByBox[boxId] = [folder, ...children];
  }

  final VaultCapabilities _capabilities;
  final List<BoxSummary> _boxes = [];
  final Map<String, List<VaultItem>> _itemsByBox = {};
  final Map<String, String> _passwords = {};
  final Map<String, List<VaultCollection>> _collectionsByBox = {};
  final Map<String, Set<String>> _itemCollections = {};
  final Map<String, List<VaultPageBookmark>> _pageBookmarksByKey = {};
  final Map<String, Set<int>> _wideSpreadsByKey = {};
  final Map<String, List<VaultClipBookmark>> _clipBookmarksByKey = {};
  final Map<String, List<VaultSubtitleTrack>> _subtitlesByKey = {};
  final Map<String, Uint8List> _subtitleBytesById = {};
  final Map<String, Uint8List> _trickplayByKey = {};
  final Map<String, MediaPlaybackProgress> _mediaProgressByKey = {};
  final Map<String, List<String>> _manualOrdersByKey = {};
  final Map<String, int> _metadataRevisions = {};
  bool _isInitialized = false;
  int _idSeq = 1;

  String _nextId(String prefix) => '$prefix-${_idSeq++}';

  @override
  int metadataRevision(String boxId) =>
      _metadataRevisions[boxId.toLowerCase()] ?? 0;

  void _bumpMetadataRevision(String boxId) {
    final key = boxId.toLowerCase();
    _metadataRevisions[key] = (_metadataRevisions[key] ?? 0) + 1;
  }

  @override
  VaultCapabilities get capabilities => _capabilities;

  @override
  List<BoxSummary> get boxes => List.unmodifiable(_boxes);

  @override
  bool get isInitialized => _isInitialized;

  void notifyListenersForTesting() => notifyListeners();

  @override
  String? get lastError => lastErrorOverride;

  void _seedDemoVault() {
    final now = DateTime.now();
    _boxes.addAll([
      BoxSummary(
        id: 'box-manga',
        name: 'Manga Library',
        unlockPolicy: UnlockPolicy.biometricOrPassword,
        storageMode: StorageMode.icloud,
        isUnlocked: true,
        itemCount: 7,
        createdAt: now.subtract(const Duration(days: 14)),
        updatedAt: now,
      ),
      BoxSummary(
        id: 'box-private',
        name: 'Private Roll',
        unlockPolicy: UnlockPolicy.biometricOrPassword,
        storageMode: StorageMode.local,
        isUnlocked: false,
        itemCount: null,
        createdAt: now.subtract(const Duration(days: 7)),
        updatedAt: now,
      ),
      BoxSummary(
        id: 'box-archive',
        name: 'Documents',
        unlockPolicy: UnlockPolicy.passwordOnly,
        storageMode: StorageMode.icloud,
        isUnlocked: false,
        itemCount: null,
        createdAt: now.subtract(const Duration(days: 2)),
        updatedAt: now,
      ),
    ]);
    _passwords['box-manga'] = 'demo123';
    _passwords['box-private'] = 'demo123';
    _passwords['box-archive'] = 'demo123';

    _collectionsByBox['box-manga'] = [
      const VaultCollection(id: 'col-reading', name: 'Reading'),
      const VaultCollection(id: 'col-favorites', name: 'Favorites'),
    ];

    _itemsByBox['box-manga'] = [
      VaultItem(
        id: 'folder-trips',
        parentFolderId: null,
        kind: VaultItemKind.folder,
        name: 'Trips',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: now.subtract(const Duration(days: 10)),
        hasThumbnail: false,
      ),
      VaultItem(
        id: 'folder-kyoto',
        parentFolderId: 'folder-trips',
        kind: VaultItemKind.folder,
        name: 'Kyoto 2026',
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: now.subtract(const Duration(days: 9)),
        hasThumbnail: false,
      ),
      VaultItem(
        id: 'item-cbz-1',
        parentFolderId: null,
        kind: VaultItemKind.comic,
        name: 'Blame_Vol01.cbz',
        mimeType: 'application/vnd.comicbook+zip',
        sizeBytes: 142_000_000,
        width: 1200,
        height: 1760,
        createdAt: now.subtract(const Duration(days: 5)),
        hasThumbnail: false,
        comicProgress: const ComicReadingProgress(
          pageIndex: 42,
          totalPages: 214,
        ),
      ),
      VaultItem(
        id: 'item-photo-1',
        parentFolderId: null,
        kind: VaultItemKind.photo,
        name: 'IMG_4021.HEIC',
        mimeType: 'image/heic',
        sizeBytes: 4_200_000,
        width: 3024,
        height: 4032,
        createdAt: now.subtract(const Duration(days: 3)),
        hasThumbnail: false,
      ),
      VaultItem(
        id: 'item-video-1',
        parentFolderId: null,
        kind: VaultItemKind.video,
        name: 'Shibuya_Rain.mp4',
        mimeType: 'video/mp4',
        sizeBytes: 84_500_000,
        width: 1920,
        height: 1080,
        durationSeconds: 185,
        createdAt: now.subtract(const Duration(days: 2)),
        hasThumbnail: false,
      ),
      VaultItem(
        id: 'item-audio-1',
        parentFolderId: null,
        kind: VaultItemKind.audio,
        name: 'Midnight_Vinyl.flac',
        mimeType: 'audio/flac',
        sizeBytes: 38_400_000,
        durationSeconds: 264,
        createdAt: now.subtract(const Duration(days: 1)),
        hasThumbnail: false,
      ),
      VaultItem(
        id: 'item-photo-kyoto',
        parentFolderId: 'folder-kyoto',
        kind: VaultItemKind.photo,
        name: 'Arashiyama.HEIC',
        mimeType: 'image/heic',
        sizeBytes: 3_800_000,
        width: 4032,
        height: 3024,
        createdAt: now.subtract(const Duration(hours: 12)),
        hasThumbnail: false,
      ),
    ];
    _itemsByBox['box-private'] = [];
    _itemsByBox['box-archive'] = [];

    _itemCollections['box-manga:item-cbz-1'] = {'col-reading', 'col-favorites'};
    _itemCollections['box-manga:item-photo-1'] = {'col-favorites'};
    _itemCollections['box-manga:item-video-1'] = {'col-favorites'};

    // Seed realistic bookmarks, clips & encrypted dual-subtitle tracks
    _pageBookmarksByKey['box-manga::item-cbz-1'] = [
      VaultPageBookmark(
        id: 'pbm-1',
        itemId: 'item-cbz-1',
        pageIndex: 4,
        chapterLabel: 'Log 01 · Net Terminal',
        note: 'Megastructure bridge panel',
        updatedAt: now.subtract(const Duration(hours: 6)),
      ),
      VaultPageBookmark(
        id: 'pbm-2',
        itemId: 'item-cbz-1',
        pageIndex: 11,
        chapterLabel: 'Log 02 · Safeguard',
        updatedAt: now.subtract(const Duration(hours: 2)),
      ),
    ];

    _clipBookmarksByKey['box-manga::item-audio-1'] = [
      VaultClipBookmark(
        id: 'clip-a1',
        itemId: 'item-audio-1',
        startMs: 18000,
        endMs: 42000,
        label: 'Opening Chorus',
        updatedAt: now.subtract(const Duration(hours: 4)),
      ),
      VaultClipBookmark(
        id: 'clip-a2',
        itemId: 'item-audio-1',
        startMs: 74000,
        endMs: 96000,
        label: 'Piano Bridge',
        updatedAt: now.subtract(const Duration(hours: 1)),
      ),
    ];

    _clipBookmarksByKey['box-manga::item-video-1'] = [
      VaultClipBookmark(
        id: 'clip-v1',
        itemId: 'item-video-1',
        startMs: 24000,
        endMs: 52000,
        label: 'Rooftop Reveal',
        updatedAt: now.subtract(const Duration(hours: 5)),
      ),
      VaultClipBookmark(
        id: 'clip-v2',
        itemId: 'item-video-1',
        startMs: 114000,
        label: 'Ending Motif',
        updatedAt: now.subtract(const Duration(hours: 1)),
      ),
    ];

    _subtitlesByKey['box-manga::item-audio-1'] = const [
      VaultSubtitleTrack(
        subId: 'sub-audio-ja',
        itemId: 'item-audio-1',
        label: 'Japanese',
        languageCode: 'ja',
        format: 'lrc',
        source: 'sidecar',
      ),
      VaultSubtitleTrack(
        subId: 'sub-audio-en',
        itemId: 'item-audio-1',
        label: 'English',
        languageCode: 'en',
        format: 'lrc',
        source: 'sidecar',
      ),
    ];
    _subtitleBytesById['sub-audio-ja'] = Uint8List.fromList(
      utf8.encode(
        '[00:00.00]夜霧のホームで列車を待つ\n'
        '[00:18.00]遠くの灯りが静かに揺れる\n'
        '[00:34.00]ガラスの向こうに星が流れる\n'
        '[00:52.00]忘れない記憶を鍵に閉じ込めて\n'
        '[01:14.00]静かな旋律が夜を越えていく\n',
      ),
    );
    _subtitleBytesById['sub-audio-en'] = Uint8List.fromList(
      utf8.encode(
        '[00:00.00]Waiting for the midnight train in the mist\n'
        '[00:18.00]Distant station lights sway quietly\n'
        '[00:34.00]Stars drift slowly past the glass\n'
        '[00:52.00]Keeping every memory sealed behind the lock\n'
        '[01:14.00]A calm melody carries through the night\n',
      ),
    );

    _subtitlesByKey['box-manga::item-video-1'] = const [
      VaultSubtitleTrack(
        subId: 'sub-vid-en',
        itemId: 'item-video-1',
        label: 'English',
        languageCode: 'en',
        format: 'srt',
        source: 'sidecar',
      ),
      VaultSubtitleTrack(
        subId: 'sub-vid-ja',
        itemId: 'item-video-1',
        label: 'Japanese',
        languageCode: 'ja',
        format: 'srt',
        source: 'sidecar',
      ),
    ];
    _subtitleBytesById['sub-vid-en'] = Uint8List.fromList(
      utf8.encode(
        '1\n00:00:02,000 --> 00:00:18,000\nThe skyline clears after the rain.\n\n'
        '2\n00:00:24,000 --> 00:00:52,000\nLook at the tower lights from the roof.\n\n'
        '3\n00:01:00,000 --> 00:01:30,000\nEvery frame stays encrypted in memory.\n',
      ),
    );
    _subtitleBytesById['sub-vid-ja'] = Uint8List.fromList(
      utf8.encode(
        '1\n00:00:02,000 --> 00:00:18,000\n雨上がりの空が澄み渡る。\n\n'
        '2\n00:00:24,000 --> 00:00:52,000\n屋上からタワーの光を見て。\n\n'
        '3\n00:01:00,000 --> 00:01:30,000\nすべての映像はメモリ上で復号される。\n',
      ),
    );
  }

  @override
  Future<void> initialize({String? initialSyncedFolderPath}) async {
    _isInitialized = true;
    notifyListeners();
  }

  @override
  Future<void> refreshBoxes() async {
    refreshBoxesCalls++;
    notifyListeners();
  }

  @override
  Future<void> syncUnlockedBoxes() async {}

  @override
  Future<BoxSummary> createBox({
    required String name,
    required UnlockPolicy unlockPolicy,
    StorageMode storageMode = StorageMode.local,
    String? password,
  }) async {
    final now = DateTime.now();
    final box = BoxSummary(
      id: _nextId('box'),
      name: name.trim(),
      unlockPolicy: unlockPolicy,
      storageMode: storageMode,
      isUnlocked: true,
      itemCount: 0,
      createdAt: now,
      updatedAt: now,
    );
    _boxes.insert(0, box);
    _itemsByBox[box.id] = [];
    if (password != null && password.isNotEmpty) _passwords[box.id] = password;
    notifyListeners();
    return box;
  }

  @override
  BoxSummary? findBox(String boxId) =>
      onFindBox != null ? onFindBox!(boxId) : super.findBox(boxId);

  @override
  Future<BoxSummary> unlockBox({
    required String boxId,
    String? password,
    bool useBiometric = false,
  }) async {
    if (onUnlockBox != null) {
      return onUnlockBox!(boxId, password, useBiometric);
    }
    final idx = _boxes.indexWhere((b) => b.id == boxId);
    if (idx < 0) throw Exception('Box not found.');
    final box = _boxes[idx];
    if (!useBiometric) {
      final expected = _passwords[boxId];
      if (expected != null && password != expected && password != 'demo123') {
        throw Exception('Incorrect password.');
      }
    }
    final unlocked = box.copyWith(
      isUnlocked: true,
      itemCount: _itemsByBox[boxId]?.length ?? 0,
      updatedAt: DateTime.now(),
    );
    _boxes[idx] = unlocked;
    notifyListeners();
    return unlocked;
  }

  @override
  Future<void> lockBox(String boxId) async {
    final idx = _boxes.indexWhere((b) => b.id == boxId);
    if (idx < 0) return;
    _boxes[idx] = _boxes[idx].copyWith(isUnlocked: false, itemCount: null);
    notifyListeners();
  }

  @override
  Future<void> lockAllBoxes() async {
    for (var i = 0; i < _boxes.length; i++) {
      _boxes[i] = _boxes[i].copyWith(isUnlocked: false, itemCount: null);
    }
    notifyListeners();
  }

  @override
  Future<BoxSummary> renameBox({
    required String boxId,
    required String name,
  }) async {
    final idx = _boxes.indexWhere((b) => b.id == boxId);
    final updated = _boxes[idx].copyWith(
      name: name.trim(),
      updatedAt: DateTime.now(),
    );
    _boxes[idx] = updated;
    notifyListeners();
    return updated;
  }

  @override
  Future<BoxSummary> setBoxStorageMode({
    required String boxId,
    required StorageMode storageMode,
  }) async {
    final idx = _boxes.indexWhere((b) => b.id == boxId);
    final updated = _boxes[idx].copyWith(
      storageMode: storageMode,
      updatedAt: DateTime.now(),
    );
    _boxes[idx] = updated;
    notifyListeners();
    return updated;
  }

  @override
  Future<void> changePassword({
    required String boxId,
    required String currentPassword,
    required String newPassword,
  }) async {
    final expected = _passwords[boxId];
    if (expected != null &&
        currentPassword != expected &&
        currentPassword != 'demo123') {
      throw Exception('Incorrect password.');
    }
    _passwords[boxId] = newPassword;
    final idx = _boxes.indexWhere((b) => b.id == boxId);
    if (idx >= 0) {
      _boxes[idx] = _boxes[idx].copyWith(updatedAt: DateTime.now());
      notifyListeners();
    }
  }

  @override
  Future<BoxSummary> setBiometricEnabled({
    required String boxId,
    required bool enabled,
  }) async {
    if (onSetBiometricEnabled != null) {
      return onSetBiometricEnabled!(boxId, enabled);
    }
    final idx = _boxes.indexWhere((b) => b.id == boxId);
    final updated = _boxes[idx].copyWith(
      unlockPolicy: enabled
          ? UnlockPolicy.biometricOrPassword
          : UnlockPolicy.passwordOnly,
      updatedAt: DateTime.now(),
    );
    _boxes[idx] = updated;
    notifyListeners();
    return updated;
  }

  @override
  Future<int> boxSizeBytes(String boxId) async {
    final items = _itemsByBox[boxId] ?? const [];
    return items.fold<int>(0, (sum, item) => sum + item.sizeBytes);
  }

  @override
  Future<bool> exportBoxArchive({
    required String boxId,
    required String boxName,
  }) async {
    if (onExportBoxArchive != null) {
      return onExportBoxArchive!(boxId, boxName);
    }
    return true;
  }

  @override
  Future<BoxSummary?> importBoxArchive() async => null;

  @override
  Future<void> deleteBox(String boxId) async {
    _boxes.removeWhere((b) => b.id == boxId);
    _itemsByBox.remove(boxId);
    _passwords.remove(boxId);
    notifyListeners();
  }

  @override
  VaultItem? findItem(String boxId, String itemId) {
    if (useTreeOverride) {
      for (final items in treeByFolder.values) {
        for (final item in items) {
          if (item.id == itemId) return item;
        }
      }
      return null;
    }
    final box = findBox(boxId);
    if (box == null || !box.isUnlocked) return null;
    final items = _itemsByBox[boxId];
    if (items == null) return null;
    for (final item in items) {
      if (item.id == itemId) return item;
    }
    return null;
  }

  @override
  Future<List<VaultItem>> listItems({
    required String boxId,
    String? parentFolderId,
  }) async {
    listItemsCalls++;
    final override = onListItems;
    if (override != null) {
      return override(boxId, parentFolderId);
    }
    if (useTreeOverride) {
      return treeByFolder[parentFolderId] ?? const [];
    }
    final all = _itemsByBox[boxId] ?? const [];
    return all
        .where(
          (i) =>
              i.parentFolderId == parentFolderId && i.attachedToItemId == null,
        )
        .toList();
  }

  String _manualOrderKey(String boxId, String? parentFolderId) =>
      '${boxId.toLowerCase()}::${parentFolderId?.toLowerCase() ?? '__root__'}';

  @override
  List<String> manualOrderForFolder(String boxId, String? parentFolderId) =>
      _manualOrdersByKey[_manualOrderKey(boxId, parentFolderId)] ?? const [];

  @override
  Future<void> setManualOrder({
    required String boxId,
    required String? parentFolderId,
    required List<String> orderedIds,
  }) async {
    final seen = <String>{};
    final deduped = List<String>.unmodifiable([
      for (final id in orderedIds)
        if (seen.add(id)) id,
    ]);
    _manualOrdersByKey[_manualOrderKey(boxId, parentFolderId)] = deduped;
    _bumpMetadataRevision(boxId);
    notifyListeners();
  }

  @override
  Future<List<VaultFolderNode>> listFolderTree(
    String boxId, {
    BrowserSortMode sortMode = BrowserSortMode.newest,
  }) async {
    final all = _itemsByBox[boxId] ?? const [];
    final folders = all.where((i) => i.isFolder).toList();
    final itemsByFolder = <String?, List<VaultItem>>{};
    for (final item in all) {
      if (item.isFolder || item.attachedToItemId != null) continue;
      itemsByFolder
          .putIfAbsent(item.parentFolderId, () => <VaultItem>[])
          .add(item);
    }

    List<VaultFolderNode> build(String? parentId) {
      final matches = folders
          .where((f) => f.parentFolderId == parentId)
          .toList();
      final parentOrder = sortMode == BrowserSortMode.manual
          ? manualOrderForFolder(boxId, parentId)
          : const <String>[];
      final sortedFolders = sortVaultItems(
        matches,
        sortMode: sortMode,
        manualOrder: parentOrder,
        foldersFirst: false,
      );
      final nodes = <VaultFolderNode>[];
      for (final f in sortedFolders) {
        final nestedChildren = build(f.id);
        final folderOrder = sortMode == BrowserSortMode.manual
            ? manualOrderForFolder(boxId, f.id)
            : const <String>[];
        final directItems = itemsByFolder[f.id] ?? const <VaultItem>[];
        final sortedDirect = sortVaultItems(
          directItems,
          sortMode: sortMode,
          manualOrder: folderOrder,
          foldersFirst: false,
        );
        final previews = <String>[];
        for (final item in sortedDirect) {
          if (item.hasThumbnail) {
            previews.add(item.id);
            if (previews.length == 4) break;
          }
        }
        if (previews.length < 4) {
          for (final child in nestedChildren) {
            for (final id in child.previewItemIds) {
              previews.add(id);
              if (previews.length == 4) break;
            }
            if (previews.length == 4) break;
          }
        }
        nodes.add(
          VaultFolderNode(
            id: f.id,
            name: f.name,
            parentFolderId: f.parentFolderId,
            itemCount: directItems.length,
            previewItemIds: List<String>.unmodifiable(previews),
            children: nestedChildren,
          ),
        );
      }
      return nodes;
    }

    return build(null);
  }

  @override
  Future<VaultItem> createFolder({
    required String boxId,
    required String name,
    String? parentFolderId,
  }) async {
    final folder = VaultItem(
      id: _nextId('folder'),
      parentFolderId: parentFolderId,
      kind: VaultItemKind.folder,
      name: name.trim(),
      mimeType: 'inode/directory',
      sizeBytes: 0,
      createdAt: DateTime.now(),
      hasThumbnail: false,
    );
    _itemsByBox.putIfAbsent(boxId, () => []).insert(0, folder);
    _updateCount(boxId);
    _bumpMetadataRevision(boxId);
    notifyListeners();
    return folder;
  }

  @override
  Future<VaultItem> renameItem({
    required String boxId,
    required String itemId,
    required String name,
  }) async {
    final list = _itemsByBox[boxId]!;
    final idx = list.indexWhere((i) => i.id == itemId);
    final updated = list[idx].copyWith(name: name.trim());
    list[idx] = updated;
    _bumpMetadataRevision(boxId);
    notifyListeners();
    return updated;
  }

  @override
  Future<void> moveItems({
    required String boxId,
    required List<String> itemIds,
    required String? targetFolderId,
  }) async {
    final list = _itemsByBox[boxId] ?? const [];
    final idSet = itemIds.toSet();
    for (var i = 0; i < list.length; i++) {
      if (idSet.contains(list[i].id)) {
        list[i] = targetFolderId == null
            ? list[i].copyWith(parentFolderId: null)
            : list[i].copyWith(parentFolderId: targetFolderId);
      }
    }
    _bumpMetadataRevision(boxId);
    notifyListeners();
  }

  @override
  Future<void> deleteItem({required String boxId, required String itemId}) =>
      deleteItems(boxId: boxId, itemIds: [itemId]);

  @override
  Future<void> deleteItems({
    required String boxId,
    required List<String> itemIds,
  }) async {
    deletedItemIds.addAll(itemIds);
    final list = _itemsByBox[boxId];
    if (list == null) return;
    final toRemove = <String>{...itemIds};
    // Recursively collect folder descendants.
    var added = true;
    while (added) {
      added = false;
      for (final item in list) {
        if (item.parentFolderId != null &&
            toRemove.contains(item.parentFolderId) &&
            toRemove.add(item.id)) {
          added = true;
        }
      }
    }
    list.removeWhere((i) => toRemove.contains(i.id));
    _updateCount(boxId);
    _bumpMetadataRevision(boxId);
    notifyListeners();
  }

  @override
  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) async {
    if (onReadItemBytes != null) {
      return onReadItemBytes!(boxId, itemId, maxPlaintextBytes);
    }
    final gate = itemGates[itemId];
    if (gate != null) await gate.future;
    final actualSize = actualSizeByItem[itemId];
    if (actualSize != null &&
        maxPlaintextBytes != null &&
        actualSize > maxPlaintextBytes) {
      throw const VaultCryptoException(
        'size_limit_exceeded',
        'Item grew between size check and read.',
      );
    }
    final data = bytesByItem[itemId];
    if (data != null) {
      if (maxPlaintextBytes != null && data.length > maxPlaintextBytes) {
        throw const VaultCryptoException(
          'size_limit_exceeded',
          'Item exceeds size limit.',
        );
      }
      return copyBytesOnRead ? Uint8List.fromList(data) : data;
    }
    final bytes = Uint8List(0);
    if (maxPlaintextBytes != null && bytes.length > maxPlaintextBytes) {
      throw const VaultCryptoException(
        'size_limit_exceeded',
        'Item exceeds size limit.',
      );
    }
    return bytes;
  }

  @override
  Future<Uint8List> readItemRange({
    required String boxId,
    required String itemId,
    required int offset,
    required int length,
  }) async {
    if (onReadItemRange != null) {
      return onReadItemRange!(boxId, itemId, offset, length);
    }
    final data = bytesByItem[itemId];
    if (data != null) {
      if (offset >= data.length) return Uint8List(0);
      final end = (offset + length).clamp(offset, data.length);
      return Uint8List.sublistView(data, offset, end);
    }
    return Uint8List(0);
  }

  @override
  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) async {
    if (onReadItemPlaintextSize != null) {
      return onReadItemPlaintextSize!(boxId, itemId);
    }
    final reported = reportedSizeByItem[itemId];
    if (reported != null) return reported;
    final data = bytesByItem[itemId];
    if (data != null) return data.length;
    return 0;
  }

  @override
  Future<VaultItemRangeReader> openItemRangeReader({
    required String boxId,
    required String itemId,
  }) async {
    if (onOpenItemRangeReader != null) {
      return onOpenItemRangeReader!(boxId, itemId);
    }
    rangeReaderOpenedCount++;
    final data = bytesByItem[itemId] ?? Uint8List(0);
    return MemoryVaultItemRangeReader(
      Uint8List.fromList(data),
      onClose: () => rangeReaderClosedCount++,
    );
  }

  @override
  Future<void> decryptItemToFile({
    required String boxId,
    required String itemId,
    required File destFile,
    bool Function()? isCancelled,
  }) async {
    onDecryptStart?.call();
    final gate = itemGates[itemId];
    if (gate != null) await gate.future;
    if (failDecryptBeforeCommitIds.contains(itemId) ||
        isCancelled?.call() == true) {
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

  @override
  Future<Uint8List?> loadThumbnail(String boxId, String itemId) async {
    thumbnailLoadCounts[itemId] = (thumbnailLoadCounts[itemId] ?? 0) + 1;
    final override = onLoadThumbnail;
    if (override != null) {
      return override(boxId, itemId);
    }
    final itemThumb = thumbsByItem[itemId];
    if (itemThumb != null) return itemThumb;
    return defaultThumbnailBytes;
  }

  @override
  Future<Uint8List?> loadTrickplay(String boxId, String itemId) async =>
      _trickplayByKey[_itemKey(boxId, itemId)] ?? defaultTrickplayBytes;

  @override
  Future<void> saveTrickplay({
    required String boxId,
    required String itemId,
    required Uint8List trickplayBytes,
  }) async {
    _trickplayByKey[_itemKey(boxId, itemId)] = Uint8List.fromList(
      trickplayBytes,
    );
    final list = _itemsByBox[boxId];
    if (list != null) {
      final idx = list.indexWhere((i) => i.id == itemId);
      if (idx >= 0) list[idx] = list[idx].copyWith(hasTrickplay: true);
    }
    _bumpMetadataRevision(boxId);
    notifyListeners();
  }

  @override
  Future<List<VaultSearchHit>> searchBox({
    required String boxId,
    required String query,
  }) async {
    final trimmed = query.trim().toLowerCase();
    if (trimmed.isEmpty) return const [];
    final all = _itemsByBox[boxId] ?? const [];
    final byId = {for (final item in all) item.id: item};
    List<String> resolvePath(String? parentId) {
      final out = <String>[];
      final seen = <String>{};
      var cursor = parentId;
      while (cursor != null && seen.add(cursor)) {
        final f = byId[cursor];
        if (f == null) break;
        out.add(f.name);
        cursor = f.parentFolderId;
      }
      return out.reversed.toList(growable: false);
    }

    final matchedColIds = (_collectionsByBox[boxId] ?? const [])
        .where((c) => c.name.toLowerCase().contains(trimmed))
        .map((c) => c.id)
        .toSet();

    final hits = <VaultSearchHit>[];
    for (final item in all) {
      final nameMatch = item.name.toLowerCase().contains(trimmed);
      final colMatch =
          matchedColIds.isNotEmpty &&
          collectionIdsForItem(
            boxId,
            item.id,
          ).intersection(matchedColIds).isNotEmpty;
      final bmMatch =
          pageBookmarksForItem(boxId, item.id).any(
            (b) =>
                (b.note?.toLowerCase().contains(trimmed) ?? false) ||
                (b.chapterLabel?.toLowerCase().contains(trimmed) ?? false),
          ) ||
          clipBookmarksForItem(
            boxId,
            item.id,
          ).any((c) => c.label.toLowerCase().contains(trimmed));
      if (!nameMatch && !colMatch && !bmMatch) continue;
      hits.add(
        VaultSearchHit(
          item: item,
          folderPathNames: resolvePath(item.parentFolderId),
          matchReason: item.isFolder
              ? VaultSearchMatchReason.folderName
              : nameMatch
              ? VaultSearchMatchReason.itemName
              : colMatch
              ? VaultSearchMatchReason.collection
              : VaultSearchMatchReason.bookmark,
        ),
      );
    }
    return hits;
  }

  @override
  List<VaultCollection> collectionsForBox(String boxId) {
    final cols = _collectionsByBox[boxId] ?? const [];
    return [
      for (final c in cols)
        VaultCollection(
          id: c.id,
          name: c.name,
          itemCount: _itemCollections.entries
              .where(
                (e) => e.key.startsWith('$boxId:') && e.value.contains(c.id),
              )
              .length,
        ),
    ];
  }

  @override
  Set<String> collectionIdsForItem(String boxId, String itemId) =>
      Set.unmodifiable(_itemCollections['$boxId:$itemId'] ?? const {});

  @override
  Future<VaultCollection> createCollection({
    required String boxId,
    required String name,
  }) async {
    final col = VaultCollection(id: _nextId('col'), name: name.trim());
    _collectionsByBox.putIfAbsent(boxId, () => []).add(col);
    _bumpMetadataRevision(boxId);
    notifyListeners();
    return col;
  }

  @override
  Future<VaultCollection> renameCollection({
    required String boxId,
    required String collectionId,
    required String name,
  }) async {
    final cols = _collectionsByBox.putIfAbsent(boxId, () => []);
    final idx = cols.indexWhere((c) => c.id == collectionId);
    final updated = VaultCollection(
      id: collectionId,
      name: name.trim(),
      itemCount: _itemCollections.entries
          .where(
            (e) =>
                e.key.startsWith('$boxId:') && e.value.contains(collectionId),
          )
          .length,
    );
    if (idx >= 0) {
      cols[idx] = updated;
    } else {
      cols.add(updated);
    }
    _bumpMetadataRevision(boxId);
    notifyListeners();
    return updated;
  }

  @override
  Future<void> deleteCollection({
    required String boxId,
    required String collectionId,
  }) async {
    _collectionsByBox[boxId]?.removeWhere((c) => c.id == collectionId);
    for (final entry in _itemCollections.entries) {
      if (entry.key.startsWith('$boxId:')) entry.value.remove(collectionId);
    }
    _bumpMetadataRevision(boxId);
    notifyListeners();
  }

  @override
  Future<void> setItemsInCollection({
    required String boxId,
    required Iterable<String> itemIds,
    required String collectionId,
    required bool member,
  }) async {
    for (final id in itemIds) {
      final set = _itemCollections.putIfAbsent('$boxId:$id', () => <String>{});
      if (member) {
        set.add(collectionId);
      } else {
        set.remove(collectionId);
      }
    }
    _bumpMetadataRevision(boxId);
    notifyListeners();
  }

  @override
  Future<List<StagedImportFile>> pickPhotosForImport({
    required bool deleteOriginals,
  }) async {
    pickPhotosCalls++;
    if (onPickPhotos != null) return onPickPhotos!(deleteOriginals);
    if (returnEmptyPickerResults) return const [];
    return [
      StagedImportFile(
        path: '/mock/IMG_$_idSeq.HEIC',
        name: 'IMG_$_idSeq.HEIC',
        kind: VaultItemKind.photo,
        mimeType: 'image/heic',
        width: 4032,
        height: 3024,
      ),
    ];
  }

  @override
  Future<List<StagedImportFile>> captureFromCameraForImport() async {
    captureCameraCalls++;
    return const [];
  }

  @override
  Future<List<StagedImportFile>> pickFilesForImport() async {
    pickFilesCalls++;
    if (returnEmptyPickerResults) return const [];
    return [
      StagedImportFile(
        path: '/mock/Archive_$_idSeq.cbz',
        name: 'Archive_$_idSeq.cbz',
        kind: VaultItemKind.comic,
        mimeType: 'application/vnd.comicbook+zip',
        width: 1200,
        height: 1760,
      ),
    ];
  }

  @override
  Future<List<StagedImportFile>> readClipboardForImport() async {
    readClipboardCalls++;
    if (onReadClipboard != null) return onReadClipboard!();
    return const [];
  }

  @override
  Future<({VaultItem item, bool isDuplicate})> importStagedFileDetailed({
    required String boxId,
    required StagedImportFile file,
    String? parentFolderId,
    bool deferRefresh = false,
  }) async {
    final idx = _importCallCount++;
    final source = File(file.path);
    try {
      if (onBeforeImport != null) {
        await onBeforeImport!(idx);
      }
      String? contentSha256;
      if (source.existsSync()) {
        final bytes = source.readAsBytesSync();
        final digest = Sha256().toSync().hashSync(bytes);
        contentSha256 = [
          for (final b in digest.bytes) b.toRadixString(16).padLeft(2, '0'),
        ].join();
        final existingList = _itemsByBox[boxId] ?? const [];
        for (final existing in existingList) {
          if (existing.attachedToItemId == null &&
              existing.contentSha256 != null &&
              existing.contentSha256!.toLowerCase() ==
                  contentSha256.toLowerCase()) {
            return (item: existing, isDuplicate: true);
          }
        }
      }
      final item = VaultItem(
        id: _nextId('item'),
        parentFolderId: parentFolderId,
        kind: file.kind,
        name: file.name,
        mimeType: file.mimeType,
        sizeBytes: 2_400_000,
        width: file.width,
        height: file.height,
        durationSeconds: file.durationSeconds,
        createdAt: DateTime.now(),
        hasThumbnail: false,
        contentSha256: contentSha256,
      );
      _itemsByBox.putIfAbsent(boxId, () => []).insert(0, item);
      _updateCount(boxId);
      _bumpMetadataRevision(boxId);
      if (!deferRefresh) {
        notifyListeners();
      }
      return (item: item, isDuplicate: false);
    } finally {
      if (file.deleteStagingFileAfterImport && source.existsSync()) {
        try {
          source.deleteSync();
        } catch (_) {}
      }
    }
  }

  @override
  Future<VaultItem> importStagedFile({
    required String boxId,
    required StagedImportFile file,
    String? parentFolderId,
    bool deferRefresh = false,
  }) async => (await importStagedFileDetailed(
    boxId: boxId,
    file: file,
    parentFolderId: parentFolderId,
    deferRefresh: deferRefresh,
  )).item;

  @override
  Future<bool> deletePhotoAssets(List<String> assetIds) async {
    deletedPhotoAssetIds.addAll(assetIds);
    return assetIds.isNotEmpty;
  }

  @override
  Future<bool> shareItems({
    required String boxId,
    required List<String> itemIds,
  }) async => true;

  @override
  Future<bool> exportDecryptedBytes({
    required String name,
    required Uint8List bytes,
  }) async => bytes.isNotEmpty;

  String _itemKey(String boxId, String itemId) => '$boxId::$itemId';

  @override
  List<VaultPageBookmark> pageBookmarksForItem(String boxId, String itemId) =>
      List.unmodifiable(
        _pageBookmarksByKey[_itemKey(boxId, itemId)] ?? const [],
      );

  @override
  Future<VaultPageBookmark> upsertPageBookmark({
    required String boxId,
    required String itemId,
    required int pageIndex,
    String? bookmarkId,
    String? chapterLabel,
    String? note,
  }) async {
    final key = _itemKey(boxId, itemId);
    final list = _pageBookmarksByKey.putIfAbsent(key, () => []);
    final id = bookmarkId ?? _nextId('pbm');
    list.removeWhere((b) => b.id == id || b.pageIndex == pageIndex);
    final bm = VaultPageBookmark(
      id: id,
      itemId: itemId,
      pageIndex: pageIndex,
      chapterLabel: chapterLabel,
      note: note,
      updatedAt: DateTime.now(),
    );
    list.add(bm);
    list.sort((a, b) => a.pageIndex.compareTo(b.pageIndex));
    notifyListeners();
    return bm;
  }

  @override
  Future<void> deletePageBookmark({
    required String boxId,
    required String itemId,
    required String bookmarkId,
    required int pageIndex,
  }) async {
    final list = _pageBookmarksByKey[_itemKey(boxId, itemId)];
    list?.removeWhere((b) => b.id == bookmarkId || b.pageIndex == pageIndex);
    notifyListeners();
  }

  @override
  Set<int> wideSpreadPagesForItem(String boxId, String itemId) =>
      Set.unmodifiable(_wideSpreadsByKey[_itemKey(boxId, itemId)] ?? const {});

  @override
  Future<void> setWideSpreadOverride({
    required String boxId,
    required String itemId,
    required int pageIndex,
    required bool isWideSpread,
  }) async {
    final set = _wideSpreadsByKey.putIfAbsent(
      _itemKey(boxId, itemId),
      () => <int>{},
    );
    if (isWideSpread) {
      set.add(pageIndex);
    } else {
      set.remove(pageIndex);
    }
    notifyListeners();
  }

  @override
  List<VaultClipBookmark> clipBookmarksForItem(String boxId, String itemId) =>
      List.unmodifiable(
        _clipBookmarksByKey[_itemKey(boxId, itemId)] ?? const [],
      );

  @override
  Future<VaultClipBookmark> upsertClipBookmark({
    required String boxId,
    required String itemId,
    required int startMs,
    int? endMs,
    required String label,
    String? clipId,
    bool isLooping = false,
  }) async {
    final key = _itemKey(boxId, itemId);
    final list = _clipBookmarksByKey.putIfAbsent(key, () => []);
    final id = clipId ?? _nextId('clip');
    list.removeWhere((c) => c.id == id);
    final clip = VaultClipBookmark(
      id: id,
      itemId: itemId,
      startMs: startMs,
      endMs: endMs,
      label: label,
      isLooping: isLooping,
      updatedAt: DateTime.now(),
    );
    list.add(clip);
    list.sort((a, b) => a.startMs.compareTo(b.startMs));
    notifyListeners();
    return clip;
  }

  @override
  Future<void> deleteClipBookmark({
    required String boxId,
    required String itemId,
    required String clipId,
  }) async {
    _clipBookmarksByKey[_itemKey(boxId, itemId)]?.removeWhere(
      (c) => c.id == clipId,
    );
    notifyListeners();
  }

  @override
  List<VaultSubtitleTrack> subtitleTracksForItem(String boxId, String itemId) {
    if (onSubtitleTracksForItem != null) {
      return onSubtitleTracksForItem!(boxId, itemId);
    }
    return List.unmodifiable(
      _subtitlesByKey[_itemKey(boxId, itemId)] ?? const [],
    );
  }

  @override
  Future<Uint8List> readSubtitleBytes({
    required String boxId,
    required String subId,
  }) async {
    if (onReadSubtitleBytes != null) {
      return onReadSubtitleBytes!(boxId, subId);
    }
    return _subtitleBytesById[subId] ?? Uint8List(0);
  }

  @override
  Future<VaultSubtitleTrack?> importSubtitleForItem({
    required String boxId,
    required String itemId,
  }) async {
    final id = _nextId('sub');
    final track = VaultSubtitleTrack(
      subId: id,
      itemId: itemId,
      label: 'Imported English',
      languageCode: 'en',
      format: 'srt',
      source: 'imported',
    );
    _subtitlesByKey.putIfAbsent(_itemKey(boxId, itemId), () => []).add(track);
    _subtitleBytesById[id] = Uint8List.fromList(
      utf8.encode(
        '1\n00:00:01,000 --> 00:00:06,000\nImported encrypted caption line\n',
      ),
    );
    notifyListeners();
    return track;
  }

  @override
  Future<VaultSubtitleTrack?> attachSubtitleBytes({
    required String boxId,
    required String itemId,
    required Uint8List subtitleBytes,
    required String label,
    required String languageCode,
    required String format,
    String source = 'imported',
  }) async {
    final id = _nextId('sub');
    final track = VaultSubtitleTrack(
      subId: id,
      itemId: itemId,
      label: label,
      languageCode: languageCode,
      format: format,
      source: source,
    );
    _subtitlesByKey.putIfAbsent(_itemKey(boxId, itemId), () => []).add(track);
    _subtitleBytesById[id] = Uint8List.fromList(subtitleBytes);
    notifyListeners();
    return track;
  }

  @override
  Future<ComicSessionManifest> openComicSession({
    required String boxId,
    required String itemId,
  }) async {
    const count = 24;
    return ComicSessionManifest(
      sessionId: 'mock-session-$itemId',
      title: 'Blame! Vol. 01',
      format: 'CBZ',
      pageCount: count,
      pages: [
        for (var i = 0; i < count; i++)
          ComicPageEntry(
            index: i,
            name: 'Page_${(i + 1).toString().padLeft(3, '0')}.jpg',
            width: i == 5 ? 2400 : 1200,
            height: 1760,
          ),
      ],
      chapters: const [
        ComicChapterEntry(title: 'Log 01 · Net Terminal', startPageIndex: 0),
        ComicChapterEntry(title: 'Log 02 · Safeguard', startPageIndex: 8),
        ComicChapterEntry(
          title: 'Log 03 · Electro-Fishers',
          startPageIndex: 16,
        ),
      ],
    );
  }

  @override
  Future<Uint8List> readComicPage({
    required String sessionId,
    required int pageIndex,
  }) async {
    final gate = pageGates[pageIndex];
    if (gate != null) await gate.future;
    return comicPagesByIndex[pageIndex] ?? Uint8List(0);
  }

  @override
  Future<void> closeComicSession(String sessionId) async {}

  @override
  Future<VaultItem> updateComicProgress({
    required String boxId,
    required String itemId,
    required int pageIndex,
    required int totalPages,
    required String readingDirection,
    required String layoutMode,
    required bool offsetFirstPage,
  }) async {
    final list = _itemsByBox[boxId]!;
    final idx = list.indexWhere((i) => i.id == itemId);
    final updated = list[idx].copyWith(
      comicProgress: ComicReadingProgress(
        pageIndex: pageIndex,
        totalPages: totalPages,
        readingDirection: readingDirection,
        layoutMode: layoutMode,
        offsetFirstPage: offsetFirstPage,
      ),
      lastOpenedAtMilliseconds: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    list[idx] = updated;
    _bumpMetadataRevision(boxId);
    return updated;
  }

  @override
  MediaPlaybackProgress? mediaProgressForItem(String boxId, String itemId) =>
      _mediaProgressByKey[_itemKey(boxId, itemId)];

  @override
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
  }) async {
    final openedAt =
        lastOpenedAtMilliseconds ??
        DateTime.now().toUtc().millisecondsSinceEpoch;
    final progress = MediaPlaybackProgress(
      positionMilliseconds: positionMilliseconds,
      durationMilliseconds: durationMilliseconds,
      playbackRate: playbackRate,
      audioTrackId: audioTrackId,
      primarySubtitleId: primarySubtitleId,
      secondarySubtitleId: secondarySubtitleId,
      lastOpenedAtMilliseconds: openedAt,
    );
    _mediaProgressByKey[_itemKey(boxId, itemId)] = progress;
    final list = _itemsByBox[boxId];
    if (list != null) {
      final idx = list.indexWhere((i) => i.id == itemId);
      if (idx >= 0) {
        list[idx] = list[idx].copyWith(
          mediaProgress: progress,
          lastOpenedAtMilliseconds: openedAt,
        );
      }
    }
    _bumpMetadataRevision(boxId);
  }

  void _updateCount(String boxId) {
    final idx = _boxes.indexWhere((b) => b.id == boxId);
    if (idx < 0 || !_boxes[idx].isUnlocked) return;
    _boxes[idx] = _boxes[idx].copyWith(
      itemCount: _itemsByBox[boxId]?.length ?? 0,
      updatedAt: DateTime.now(),
    );
  }
}
