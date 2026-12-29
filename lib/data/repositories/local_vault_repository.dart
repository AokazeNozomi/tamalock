import '../../app/error_formatter.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/crypto/pq_crypto.dart';
import '../../core/crypto/vault_manifest.dart';
import '../../core/storage/export_filename_sanitizer.dart';
import '../../core/storage/native_file_handles.dart';
import '../../core/storage/tamalock_bundle_store.dart';
import '../../core/vault/vault_index.dart';
import '../../core/models/vault_models.dart';
import '../../domain/repositories/vault_repository.dart';
import '../../core/media/subtitle_parser.dart';
import '../../platform/box_label_store.dart';
import '../../platform/tamalock_platform_bridge.dart';
import '../../features/vault/comic_reader_session_manager.dart';
import '../../features/vault/staged_media_metadata_enricher.dart';
import '../../features/vault/vault_metadata_sync_coordinator.dart';

/// Production [VaultRepository] backed directly by Dart's PQ v2
/// [TamalockBundleStore] and the thin [TamalockPlatformBridge] across all 6 OSes.
class LocalVaultRepository extends VaultRepository {
  LocalVaultRepository({
    required TamalockPlatformBridge platformBridge,
    BoxLabelStore? labelStore,
    this.storeOverride,
    this.initialSyncedFolderPath,
    this.onBoxLocked,
  }) : _bridge = platformBridge,
       _labelStore =
           labelStore ??
           SecureBoxLabelStore(systemClient: platformBridge.system),
       _comicSessions = ComicReaderSessionManager(bridge: platformBridge) {
    _metaSync = VaultMetadataSyncCoordinator(
      getStore: () => _store,
      bridge: _bridge,
      getBoxes: () => _boxes,
      onExternalLock: lockBox,
      onBoxesChanged: refreshBoxes,
    );
  }

  final TamalockPlatformBridge _bridge;
  final BoxLabelStore _labelStore;
  final TamalockBundleStore? storeOverride;
  final String? initialSyncedFolderPath;
  final VoidCallback? onBoxLocked;

  final ComicReaderSessionManager _comicSessions;
  late final VaultMetadataSyncCoordinator _metaSync;
  final Map<String, String> _cachedBoxLabels = {};
  PlatformVaultEnvironment? _environment;

  TamalockBundleStore? _store;
  VaultCapabilities _capabilities = const VaultCapabilities(
    biometryKind: BiometryKind.none,
    isICloudAvailable: false,
  );
  List<BoxSummary> _boxes = const [];
  bool _isInitialized = false;
  String? _lastError;

  @override
  VaultCapabilities get capabilities => _capabilities;

  @override
  List<BoxSummary> get boxes => List.unmodifiable(_boxes);

  @override
  bool get isInitialized => _isInitialized;

  @override
  String? get lastError => _lastError;

  @override
  int metadataRevision(String boxId) => _metaSync.metadataRevision(boxId);

  TamalockBundleStore get _requireStore {
    final s = _store;
    if (s == null) {
      throw StateError('LocalVaultRepository must be initialized before use.');
    }
    return s;
  }

  @override
  Future<void> initialize({String? initialSyncedFolderPath}) async {
    _lastError = null;
    try {
      if (storeOverride != null) {
        _store = storeOverride;
        _capabilities = VaultCapabilities(
          biometryKind: BiometryKind.faceID,
          isICloudAvailable: storeOverride!.paths.iCloudRootDir != null,
        );
      } else {
        final env = await _bridge.getEnvironment();
        _environment = env;
        final configuredRaw =
            initialSyncedFolderPath ?? this.initialSyncedFolderPath;
        final configuredSynced =
            (configuredRaw != null && configuredRaw.trim().isNotEmpty)
            ? configuredRaw.trim()
            : null;
        final syncedDir = env.isICloudAvailable
            ? env.iCloudBoxesDir
            : (configuredSynced != null
                  ? Directory(configuredSynced)
                  : env.effectiveSyncedRootDir);
        _capabilities = env.toCapabilities(
          configuredSyncedFolderPath: syncedDir?.path,
        );
        _store = TamalockBundleStore(
          localRootDir: env.localBoxesDir,
          syncedRootDir: syncedDir,
          deviceId: env.deviceId,
          biometricStore: PlatformBiometricPqSeedStore(_bridge),
        );
      }
      if (storeOverride == null) {
        final loadedLabels = await _labelStore.load();
        _cachedBoxLabels
          ..clear()
          ..addAll(loadedLabels.labels);
      }
      await refreshBoxes();
      if (storeOverride == null) {
        _bridge.setVaultStateChangedHandler(() {
          unawaited(syncUnlockedBoxes().catchError((Object _) {}));
        });
      }
    } catch (e) {
      _lastError = VaultErrorFormatter.format(e);
    } finally {
      _isInitialized = true;
      notifyListeners();
    }
  }

  @override
  Future<void> refreshBoxes() async {
    final store = _requireStore;
    final manifests = await store.listManifests();
    final out = <BoxSummary>[];
    for (final manifest in manifests) {
      final unlocked = store.isUnlocked(manifest.boxId)
          ? store.requireUnlocked(manifest.boxId)
          : null;
      if (unlocked != null) {
        final key = manifest.boxId.toLowerCase();
        if (_cachedBoxLabels[key] != unlocked.header.name) {
          _cachedBoxLabels[key] = unlocked.header.name;
          if (storeOverride == null) {
            await _labelStore.setLabel(manifest.boxId, unlocked.header.name);
          }
        }
      }
      final dir =
          unlocked?.bundleDir ??
          await store.paths.locateBundleDir(manifest.boxId);
      final syncedRoot = store.paths.syncedRootDir;
      final isSynced =
          dir != null &&
          syncedRoot != null &&
          ExportFilenameSanitizer.isPathInsideRoot(dir.path, syncedRoot.path);
      final syncedFallbackMode =
          _capabilities.cloudSyncKind == CloudSyncKind.icloud
          ? StorageMode.icloud
          : StorageMode.syncedFolder;
      out.add(
        _summaryFromManifest(
          manifest,
          session: unlocked,
          fallbackMode: isSynced ? syncedFallbackMode : StorageMode.local,
        ),
      );
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _boxes = out;
    _lastError = null;
    notifyListeners();
    await _bridge.syncDomains([for (final b in out) (id: b.id, name: b.name)]);
  }

  @override
  Future<void> syncUnlockedBoxes() => _metaSync.syncAll();

  @override
  Future<String?> pickAndConfigureSyncedFolder() async {
    final picked = await _bridge.pickSyncedFolder();
    if (picked == null || picked.trim().isEmpty) return null;
    await setSyncedFolderPath(picked);
    return picked.trim();
  }

  @override
  Future<void> setSyncedFolderPath(String? path) async {
    final store = _store;
    if (store == null) return;
    if (_capabilities.cloudSyncKind == CloudSyncKind.icloud &&
        !_capabilities.supportsSyncedFolderConfig) {
      return;
    }
    final normalized = (path != null && path.trim().isNotEmpty)
        ? path.trim()
        : null;
    store.updateSyncedRootDir(
      normalized != null ? Directory(normalized) : null,
    );
    final env = _environment;
    if (env != null) {
      _capabilities = env.toCapabilities(
        configuredSyncedFolderPath: normalized,
      );
    } else {
      _capabilities = VaultCapabilities(
        biometryKind: _capabilities.biometryKind,
        isICloudAvailable: _capabilities.isICloudAvailable,
        cloudSyncKind: normalized != null
            ? CloudSyncKind.syncedFolder
            : CloudSyncKind.none,
        syncedFolderPath: normalized,
        supportsSyncedFolderConfig: _capabilities.supportsSyncedFolderConfig,
        supportsPhotoLibrary: _capabilities.supportsPhotoLibrary,
        supportsCamera: _capabilities.supportsCamera,
        supportsDeletePhotoOriginals:
            _capabilities.supportsDeletePhotoOriginals,
        supportsFoldPostures: _capabilities.supportsFoldPostures,
        supportsScreenCaptureBlock: _capabilities.supportsScreenCaptureBlock,
        supportsVisionOverlay: _capabilities.supportsVisionOverlay,
        supportsNativePageLift: _capabilities.supportsNativePageLift,
      );
    }
    await refreshBoxes();
  }

  @override
  Future<BoxSummary> createBox({
    required String name,
    required UnlockPolicy unlockPolicy,
    StorageMode storageMode = StorageMode.local,
    String? password,
  }) async {
    final store = _requireStore;
    final session = await store.createBox(
      name: name,
      password: unlockPolicy.usesPassword ? password : null,
      enableBiometricPq: unlockPolicy.usesBiometric,
      storageLocation: storageMode.wireValue,
    );
    await _syncSessionUnlockSafely(store, session);
    _metaSync.watch(session);
    await refreshBoxes();
    return findBox(session.boxId) ??
        _summaryFromManifest(
          session.manifest,
          session: session,
          fallbackMode: storageMode,
        );
  }

  @override
  Future<BoxSummary> unlockBox({
    required String boxId,
    String? password,
    bool useBiometric = false,
  }) async {
    final store = _requireStore;
    final UnlockedBoxSession session;
    if (useBiometric) {
      session = await store.unlockWithBiometric(boxId: boxId);
    } else {
      session = await store.unlockWithPassword(
        boxId: boxId,
        password: password ?? '',
      );
    }
    await _syncSessionUnlockSafely(store, session);
    _metaSync.watch(session);
    await refreshBoxes();
    final updated = findBox(session.boxId);
    if (updated == null) {
      throw VaultCryptoException(
        'not_found',
        'Box ${session.boxId} was removed during unlock.',
      );
    }
    return updated;
  }

  Future<void> _syncSessionUnlockSafely(
    TamalockBundleStore store,
    UnlockedBoxSession session,
  ) async {
    if (session.isDisposed || !store.isUnlocked(session.boxId)) {
      throw VaultCryptoException(
        'box_locked',
        'Box ${session.boxId} is locked.',
      );
    }
    final keyCopy = Uint8List.fromList(session.masterKey);
    final boxName = session.header.name;
    try {
      await _bridge.syncSessionUnlock(
        boxId: session.boxId,
        boxName: boxName,
        masterKeyBytes: keyCopy,
      );
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
    if (session.isDisposed || !store.isUnlocked(session.boxId)) {
      // A lock raced with syncSessionUnlock: immediately revoke the Keychain copy.
      await _bridge.syncSessionLock(boxId: session.boxId, boxName: boxName);
      throw VaultCryptoException(
        'box_locked',
        'Box ${session.boxId} locked during unlock.',
      );
    }
  }

  @override
  Future<void> lockBox(String boxId) async {
    final store = _requireStore;
    final name = findBox(boxId)?.name ?? 'Box';
    store.lockBox(boxId);
    onBoxLocked?.call();
    // Synchronously flip box state and notify listeners immediately so loopback
    // servers, players, and viewers tear down without waiting for disk/iCloud I/O.
    _boxes = [
      for (final b in _boxes)
        if (b.id == boxId)
          b.copyWith(isUnlocked: false, itemCount: null)
        else
          b,
    ];
    notifyListeners();
    _metaSync.stop(boxId);
    await _comicSessions.closeForBox(boxId);
    await _bridge.syncSessionLock(boxId: boxId, boxName: name);
    await refreshBoxes();
  }

  @override
  Future<void> lockAllBoxes() async {
    final store = _requireStore;
    final descriptors = [for (final b in _boxes) (id: b.id, name: b.name)];
    store.lockAllBoxes();
    onBoxLocked?.call();
    _boxes = [
      for (final b in _boxes) b.copyWith(isUnlocked: false, itemCount: null),
    ];
    notifyListeners();
    _metaSync.stopAll();
    await _comicSessions.closeAll();
    await _bridge.syncSessionLockAll(descriptors);
    await refreshBoxes();
  }

  @override
  Future<BoxSummary> renameBox({
    required String boxId,
    required String name,
  }) async {
    await _requireStore.renameBox(boxId: boxId, newName: name);
    await refreshBoxes();
    final updated = findBox(boxId);
    if (updated == null) {
      throw VaultCryptoException('not_found', 'Box $boxId not found.');
    }
    return updated;
  }

  @override
  Future<BoxSummary> setBoxStorageMode({
    required String boxId,
    required StorageMode storageMode,
  }) async {
    await _requireStore.setBoxStorageLocation(
      boxId: boxId,
      storageLocation: storageMode.wireValue,
    );
    if (_requireStore.isUnlocked(boxId)) {
      _metaSync.watch(_requireStore.requireUnlocked(boxId));
    }
    await refreshBoxes();
    final updated = findBox(boxId);
    if (updated == null) {
      throw VaultCryptoException('not_found', 'Box $boxId not found.');
    }
    return updated;
  }

  @override
  Future<void> changePassword({
    required String boxId,
    required String currentPassword,
    required String newPassword,
  }) async {
    await _requireStore.changePassword(
      boxId: boxId,
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
    await refreshBoxes();
  }

  @override
  Future<BoxSummary> setBiometricEnabled({
    required String boxId,
    required bool enabled,
  }) async {
    await _requireStore.setBiometricEnabled(boxId: boxId, enabled: enabled);
    await refreshBoxes();
    final updated = findBox(boxId);
    if (updated == null) {
      throw VaultCryptoException('not_found', 'Box $boxId not found.');
    }
    return updated;
  }

  @override
  Future<int> boxSizeBytes(String boxId) =>
      _requireStore.bundleSizeBytes(boxId);

  @override
  Future<bool> exportBoxArchive({
    required String boxId,
    required String boxName,
  }) async {
    final dir = await _requireStore.paths.locateBundleDir(boxId);
    if (dir == null) return false;
    return _bridge.exportBundle(
      sourcePath: dir.path,
      suggestedName: boxName,
      authorizedSyncedRoot: _requireStore.paths.syncedRootDir?.path,
    );
  }

  @override
  Future<BoxSummary?> importBoxArchive() async {
    final pickedPath = await _bridge.pickBundle();
    if (pickedPath == null) return null;
    final pickedDir = Directory(pickedPath);
    try {
      final manifest = await _requireStore.openExistingBox(
        sourceBundleDir: pickedDir,
      );
      await refreshBoxes();
      return findBox(manifest.boxId);
    } finally {
      final parent = pickedDir.parent;
      try {
        if (!await FileSystemEntity.isLink(parent.path) &&
            await parent.exists()) {
          final canonicalTemp = await Directory.systemTemp
              .resolveSymbolicLinks();
          final canonicalParent = await parent.resolveSymbolicLinks();
          final normalizedTemp = ExportFilenameSanitizer.normalizeForCompare(
            canonicalTemp,
          );
          final normalizedParent = ExportFilenameSanitizer.normalizeForCompare(
            canonicalParent,
          );
          final segments = canonicalParent
              .replaceAll('\\', '/')
              .split('/')
              .where((s) => s.isNotEmpty)
              .toList();
          final leafName = segments.isEmpty ? '' : segments.last;
          final isStrictChildOfTemp =
              ExportFilenameSanitizer.isPathInsideRoot(
                canonicalParent,
                canonicalTemp,
              ) &&
              normalizedParent != normalizedTemp;
          if (isStrictChildOfTemp && leafName.startsWith('tamalock_bundle_')) {
            await parent.delete(recursive: true);
          }
        }
      } catch (_) {}
    }
  }

  @override
  Future<void> deleteBox(String boxId) async {
    final name = findBox(boxId)?.name ?? 'Box';
    _metaSync.stop(boxId);
    await _comicSessions.closeForBox(boxId);
    await _requireStore.deleteBox(boxId);
    _cachedBoxLabels.remove(boxId.toLowerCase());
    if (storeOverride == null) {
      await _labelStore.deleteLabel(boxId);
    }
    await _bridge.syncSessionLock(boxId: boxId, boxName: name);
    await refreshBoxes();
  }

  @override
  VaultItem? findItem(String boxId, String itemId) {
    final store = _store;
    if (store == null || !store.isUnlocked(boxId)) return null;
    final session = store.requireUnlocked(boxId);
    final folder = session.index.folderById(itemId);
    if (folder != null) {
      return _folderToVaultItem(folder);
    }
    final rec = session.index.itemById(itemId);
    if (rec == null) return null;
    return _itemFromRecord(rec, session.index);
  }

  @override
  Future<List<VaultItem>> listItems({
    required String boxId,
    String? parentFolderId,
  }) async {
    final session = _requireStore.requireUnlocked(boxId);
    final folders = session.index.childFolders(parentFolderId);
    final items = session.index.childItems(parentFolderId);
    return [
      for (final f in folders) _folderToVaultItem(f),
      for (final item in items) _itemFromRecord(item, session.index),
    ];
  }

  @override
  List<String> manualOrderForFolder(String boxId, String? parentFolderId) {
    final store = _store;
    if (store == null || !store.isUnlocked(boxId)) return const [];
    return store
        .requireUnlocked(boxId)
        .index
        .manualOrderForFolder(parentFolderId);
  }

  @override
  Future<void> setManualOrder({
    required String boxId,
    required String? parentFolderId,
    required List<String> orderedIds,
  }) async {
    await _requireStore.setManualOrder(
      boxId: boxId,
      parentFolderId: parentFolderId,
      orderedIds: orderedIds,
    );
    _metaSync.bumpMetadataRevision(boxId);
    notifyListeners();
  }

  @override
  Future<List<VaultFolderNode>> listFolderTree(
    String boxId, {
    BrowserSortMode sortMode = BrowserSortMode.newest,
  }) async {
    final session = _requireStore.requireUnlocked(boxId);
    final allFolders = session.index.allFolders;
    final allItems = session.index.allItems;

    final itemsByFolder = <String?, List<VaultItem>>{};
    for (final item in allItems) {
      if (item.attachedToItemId != null) continue;
      itemsByFolder
          .putIfAbsent(item.parentFolderId, () => <VaultItem>[])
          .add(_itemFromRecord(item, session.index));
    }

    final childrenByParent = <String?, List<VaultItem>>{};
    for (final f in allFolders) {
      childrenByParent
          .putIfAbsent(f.parentFolderId, () => <VaultItem>[])
          .add(_folderToVaultItem(f));
    }

    const maxFolderTreeDepth = 64;
    final activePath = <String>{};

    List<VaultFolderNode> buildChildren(String? parentId, int depth) {
      if (depth >= maxFolderTreeDepth) return const [];
      final rawChildren = childrenByParent[parentId];
      if (rawChildren == null || rawChildren.isEmpty) return const [];
      final parentOrder = sortMode == BrowserSortMode.manual
          ? session.index.manualOrderForFolder(parentId)
          : const <String>[];
      final sortedChildren = sortVaultItems(
        rawChildren,
        sortMode: sortMode,
        manualOrder: parentOrder,
        foldersFirst: false,
      );
      final nodes = <VaultFolderNode>[];
      for (final f in sortedChildren) {
        if (!activePath.add(f.id)) continue;
        try {
          final nestedChildren = buildChildren(f.id, depth + 1);
          final folderOrder = sortMode == BrowserSortMode.manual
              ? session.index.manualOrderForFolder(f.id)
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
        } finally {
          activePath.remove(f.id);
        }
      }
      return nodes;
    }

    return buildChildren(null, 0);
  }

  @override
  Future<VaultItem> createFolder({
    required String boxId,
    required String name,
    String? parentFolderId,
  }) async {
    final record = await _requireStore.createFolder(
      boxId: boxId,
      name: name,
      parentFolderId: parentFolderId,
    );
    _metaSync.bumpMetadataRevision(boxId);
    await refreshBoxes();
    return _folderToVaultItem(record);
  }

  @override
  Future<VaultItem> renameItem({
    required String boxId,
    required String itemId,
    required String name,
  }) async {
    final session = _requireStore.requireUnlocked(boxId);
    if (session.index.folderById(itemId) != null) {
      final f = await _requireStore.renameOrMoveFolder(
        boxId: boxId,
        folderId: itemId,
        newName: name,
      );
      _metaSync.bumpMetadataRevision(boxId);
      notifyListeners();
      return _folderToVaultItem(f);
    }
    final rec = await _requireStore.renameOrMoveItem(
      boxId: boxId,
      itemId: itemId,
      newName: name,
    );
    _metaSync.bumpMetadataRevision(boxId);
    notifyListeners();
    return _itemFromRecord(rec, session.index);
  }

  @override
  Future<void> moveItems({
    required String boxId,
    required List<String> itemIds,
    required String? targetFolderId,
  }) async {
    _requireStore.requireUnlocked(boxId);
    if (itemIds.isNotEmpty) {
      await _requireStore.moveItems(
        boxId: boxId,
        itemIds: itemIds,
        newParentFolderId: targetFolderId,
      );
    }
    _metaSync.bumpMetadataRevision(boxId);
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
    _requireStore.requireUnlocked(boxId);
    await _requireStore.deleteItems(boxId: boxId, itemIds: itemIds);
    _metaSync.bumpMetadataRevision(boxId);
    await refreshBoxes();
  }

  @override
  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) => _requireStore.readItemBytes(
    boxId: boxId,
    itemId: itemId,
    maxPlaintextBytes: maxPlaintextBytes,
  );

  @override
  Future<Uint8List> readItemRange({
    required String boxId,
    required String itemId,
    required int offset,
    required int length,
  }) => _requireStore.readItemRange(
    boxId: boxId,
    itemId: itemId,
    offset: offset,
    length: length,
  );

  @override
  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) => _requireStore.readItemPlaintextSize(boxId: boxId, itemId: itemId);

  @override
  Future<VaultItemRangeReader> openItemRangeReader({
    required String boxId,
    required String itemId,
  }) async {
    final reader = await _requireStore.openItemRangeReader(
      boxId: boxId,
      itemId: itemId,
    );
    return _LocalVaultItemRangeReader(reader);
  }

  @override
  Future<void> decryptItemToFile({
    required String boxId,
    required String itemId,
    required File destFile,
    bool Function()? isCancelled,
  }) => _requireStore.decryptItemToFile(
    boxId: boxId,
    itemId: itemId,
    destFile: destFile,
    isCancelled: isCancelled,
  );

  @override
  Future<Uint8List?> loadThumbnail(String boxId, String itemId) =>
      _requireStore.readThumbnail(boxId: boxId, itemId: itemId);

  @override
  Future<Uint8List?> loadTrickplay(String boxId, String itemId) =>
      _requireStore.readTrickplay(boxId: boxId, itemId: itemId);

  @override
  Future<void> saveTrickplay({
    required String boxId,
    required String itemId,
    required Uint8List trickplayBytes,
  }) async {
    await _requireStore.writeTrickplay(
      boxId: boxId,
      itemId: itemId,
      trickplayBytes: trickplayBytes,
    );
    _metaSync.bumpMetadataRevision(boxId);
    notifyListeners();
  }

  @override
  Future<List<VaultSearchHit>> searchBox({
    required String boxId,
    required String query,
  }) async {
    final store = _store;
    if (store == null || !store.isUnlocked(boxId)) return const [];
    final session = store.requireUnlocked(boxId);
    final index = session.index;
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final matched = index.searchWithReasons(trimmed);

    List<String> resolveFolderPath(String? parentFolderId) {
      final path = <String>[];
      final visited = <String>{};
      var cursor = parentFolderId;
      while (cursor != null && visited.add(cursor)) {
        final folder = index.folderById(cursor);
        if (folder == null) break;
        path.add(folder.name);
        cursor = folder.parentFolderId;
      }
      return path.reversed.toList(growable: false);
    }

    VaultSearchMatchReason mapReason(
      VaultIndexSearchMatchReason reason,
    ) => switch (reason) {
      VaultIndexSearchMatchReason.itemName => VaultSearchMatchReason.itemName,
      VaultIndexSearchMatchReason.folderName =>
        VaultSearchMatchReason.folderName,
      VaultIndexSearchMatchReason.collection =>
        VaultSearchMatchReason.collection,
      VaultIndexSearchMatchReason.bookmark => VaultSearchMatchReason.bookmark,
    };

    final hits = <VaultSearchHit>[];
    for (final folder in matched.folders) {
      hits.add(
        VaultSearchHit(
          item: _folderToVaultItem(folder),
          folderPathNames: resolveFolderPath(folder.parentFolderId),
          matchReason: VaultSearchMatchReason.folderName,
        ),
      );
    }
    for (final match in matched.items) {
      hits.add(
        VaultSearchHit(
          item: _itemFromRecord(match.item, index),
          folderPathNames: resolveFolderPath(match.item.parentFolderId),
          matchReason: mapReason(match.reason),
        ),
      );
    }
    return hits;
  }

  @override
  List<VaultCollection> collectionsForBox(String boxId) {
    final store = _store;
    if (store == null || !store.isUnlocked(boxId)) return const [];
    final session = store.requireUnlocked(boxId);
    final cols = session.index.allCollections
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (cols.isEmpty) return const [];
    final counts = session.index.collectionItemCounts();
    return [
      for (final c in cols)
        VaultCollection(id: c.id, name: c.name, itemCount: counts[c.id] ?? 0),
    ];
  }

  @override
  Set<String> collectionIdsForItem(String boxId, String itemId) {
    final store = _store;
    if (store == null || !store.isUnlocked(boxId)) return const {};
    return store.requireUnlocked(boxId).index.collectionIdsForItem(itemId);
  }

  @override
  Future<VaultCollection> createCollection({
    required String boxId,
    required String name,
  }) async {
    final rec = await _requireStore.upsertCollection(
      boxId: boxId,
      name: name.trim(),
    );
    _metaSync.bumpMetadataRevision(boxId);
    notifyListeners();
    return VaultCollection(id: rec.id, name: rec.name);
  }

  @override
  Future<VaultCollection> renameCollection({
    required String boxId,
    required String collectionId,
    required String name,
  }) async {
    final rec = await _requireStore.upsertCollection(
      boxId: boxId,
      collectionId: collectionId,
      name: name.trim(),
    );
    _metaSync.bumpMetadataRevision(boxId);
    notifyListeners();
    final counts = _requireStore
        .requireUnlocked(boxId)
        .index
        .collectionItemCounts();
    return VaultCollection(
      id: rec.id,
      name: rec.name,
      itemCount: counts[rec.id] ?? 0,
    );
  }

  @override
  Future<void> deleteCollection({
    required String boxId,
    required String collectionId,
  }) async {
    await _requireStore.deleteCollection(
      boxId: boxId,
      collectionId: collectionId,
    );
    _metaSync.bumpMetadataRevision(boxId);
    notifyListeners();
  }

  @override
  Future<void> setItemsInCollection({
    required String boxId,
    required Iterable<String> itemIds,
    required String collectionId,
    required bool member,
  }) async {
    final session = _requireStore.requireUnlocked(boxId);
    final updates = <String, Set<String>>{};
    for (final itemId in itemIds) {
      final current = Set<String>.from(
        session.index.collectionIdsForItem(itemId),
      );
      if (member) {
        current.add(collectionId);
      } else {
        current.remove(collectionId);
      }
      updates[itemId] = current;
    }
    await _requireStore.setItemsCollections(
      boxId: boxId,
      itemCollectionIds: updates,
    );
    _metaSync.bumpMetadataRevision(boxId);
    notifyListeners();
  }

  @override
  Future<List<StagedImportFile>> pickPhotosForImport({
    required bool deleteOriginals,
  }) => _bridge.pickPhotos(deleteOriginals: deleteOriginals);

  @override
  Future<List<StagedImportFile>> captureFromCameraForImport() =>
      _bridge.captureFromCamera();

  @override
  Future<List<StagedImportFile>> pickFilesForImport() => _bridge.pickFiles();

  @override
  Future<List<StagedImportFile>> readClipboardForImport() =>
      _bridge.readClipboardForImport();

  @override
  Future<({VaultItem item, bool isDuplicate})> importStagedFileDetailed({
    required String boxId,
    required StagedImportFile file,
    String? parentFolderId,
    bool deferRefresh = false,
  }) async {
    final source = File(file.path);
    EnrichedStagedMedia? enriched;
    try {
      enriched = await StagedMediaMetadataEnricher.enrich(
        file: file,
        source: source,
      );
      final result = await _requireStore.importFileChecked(
        boxId: boxId,
        sourceFile: source,
        name: file.name,
        kind: file.kind.wireValue,
        mimeType: file.mimeType,
        parentFolderId: parentFolderId,
        width: enriched.width,
        height: enriched.height,
        durationSeconds: file.durationSeconds,
        thumbnailBytes: enriched.thumbnailBytes,
        exif: enriched.exif,
      );
      final session = _requireStore.requireUnlocked(boxId);
      if (!result.isDuplicate) {
        _metaSync.bumpMetadataRevision(boxId);
        if (!deferRefresh) {
          await refreshBoxes();
        }
      }
      return (
        item: _itemFromRecord(result.record, session.index),
        isDuplicate: result.isDuplicate,
      );
    } finally {
      enriched?.dispose();
      if (file.deleteStagingFileAfterImport && await source.exists()) {
        try {
          await source.delete();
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
  Future<bool> deletePhotoAssets(List<String> assetIds) =>
      _bridge.deletePhotoAssets(assetIds);

  static const int maxSubtitleBytes = 10 * 1024 * 1024; // 10 MiB

  @override
  Future<bool> shareItems({
    required String boxId,
    required List<String> itemIds,
  }) async {
    final session = _requireStore.requireUnlocked(boxId);
    final shareDir = await Directory.systemTemp.createTemp('tamalock_share_');
    NativeFileHandles.setPrivatePermissions(shareDir.path, isDirectory: true);
    final paths = <String>[];
    final usedNames = <String>{};
    final nextSuffixByStem = <String, int>{};
    try {
      for (var idx = 0; idx < itemIds.length; idx++) {
        if (session.isDisposed || !_requireStore.isUnlocked(boxId)) {
          throw VaultCryptoException(
            'box_locked',
            'Box $boxId locked during export.',
          );
        }
        final id = itemIds[idx];
        final rec = session.index.itemById(id);
        if (rec == null) continue;
        final unique = ExportFilenameSanitizer.uniqueSanitizedExportFilename(
          rec.name,
          usedNames,
          fallback: 'item_${idx + 1}',
          maxUtf8Bytes: 180,
          nextSuffixByStem: nextSuffixByStem,
        );
        final dest = File('${shareDir.path}/$unique');
        await _requireStore.decryptItemToFile(
          boxId: boxId,
          itemId: id,
          destFile: dest,
        );
        if (session.isDisposed || !_requireStore.isUnlocked(boxId)) {
          throw VaultCryptoException(
            'box_locked',
            'Box $boxId locked during export.',
          );
        }
        paths.add(dest.path);
      }
      if (paths.isEmpty) {
        await shareDir.delete(recursive: true);
        return false;
      }
      if (session.isDisposed || !_requireStore.isUnlocked(boxId)) {
        throw VaultCryptoException(
          'box_locked',
          'Box $boxId locked before share sheet.',
        );
      }
      return await _bridge.shareStagedFiles(
        paths: paths,
        cleanupDirPath: shareDir.path,
      );
    } catch (_) {
      if (await shareDir.exists()) {
        try {
          await shareDir.delete(recursive: true);
        } catch (_) {}
      }
      rethrow;
    }
  }

  @override
  Future<bool> exportDecryptedBytes({
    required String name,
    required Uint8List bytes,
  }) => _bridge.shareDecryptedFiles([(name: name, bytes: bytes)]);

  @override
  List<VaultPageBookmark> pageBookmarksForItem(String boxId, String itemId) {
    final store = _store;
    if (store == null || !store.isUnlocked(boxId)) return const [];
    final recs = store
        .requireUnlocked(boxId)
        .index
        .pageBookmarksForItem(itemId);
    return [
      for (final r in recs)
        VaultPageBookmark(
          id: r.id,
          itemId: r.itemId,
          pageIndex: r.pageIndex,
          chapterLabel: r.chapterLabel,
          note: r.note,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(
            r.updatedAtMs,
            isUtc: true,
          ),
        ),
    ];
  }

  @override
  Future<VaultPageBookmark> upsertPageBookmark({
    required String boxId,
    required String itemId,
    required int pageIndex,
    String? bookmarkId,
    String? chapterLabel,
    String? note,
  }) async {
    final rec = await _requireStore.upsertPageBookmark(
      boxId: boxId,
      itemId: itemId,
      pageIndex: pageIndex,
      bookmarkId: bookmarkId,
      chapterLabel: chapterLabel,
      note: note,
    );
    _metaSync.bumpMetadataRevision(boxId);
    notifyListeners();
    return VaultPageBookmark(
      id: rec.id,
      itemId: rec.itemId,
      pageIndex: rec.pageIndex,
      chapterLabel: rec.chapterLabel,
      note: rec.note,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        rec.updatedAtMs,
        isUtc: true,
      ),
    );
  }

  @override
  Future<void> deletePageBookmark({
    required String boxId,
    required String itemId,
    required String bookmarkId,
    required int pageIndex,
  }) async {
    await _requireStore.deletePageBookmark(
      boxId: boxId,
      itemId: itemId,
      pageIndex: pageIndex,
      bookmarkId: bookmarkId,
    );
    _metaSync.bumpMetadataRevision(boxId);
    notifyListeners();
  }

  @override
  Set<int> wideSpreadPagesForItem(String boxId, String itemId) {
    final store = _store;
    if (store == null || !store.isUnlocked(boxId)) return const {};
    return store.requireUnlocked(boxId).index.wideSpreadPagesForItem(itemId);
  }

  @override
  Future<void> setWideSpreadOverride({
    required String boxId,
    required String itemId,
    required int pageIndex,
    required bool isWideSpread,
  }) async {
    await _requireStore.setWideSpreadOverride(
      boxId: boxId,
      itemId: itemId,
      pageIndex: pageIndex,
      isWideSpread: isWideSpread,
    );
    _metaSync.bumpMetadataRevision(boxId);
    notifyListeners();
  }

  @override
  List<VaultClipBookmark> clipBookmarksForItem(String boxId, String itemId) {
    final store = _store;
    if (store == null || !store.isUnlocked(boxId)) return const [];
    final recs = store
        .requireUnlocked(boxId)
        .index
        .clipBookmarksForItem(itemId);
    return [
      for (final r in recs)
        VaultClipBookmark(
          id: r.id,
          itemId: r.itemId,
          startMs: r.startMs,
          endMs: r.endMs,
          label: r.label,
          isLooping: r.isLooping,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(
            r.updatedAtMs,
            isUtc: true,
          ),
        ),
    ];
  }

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
    final rec = await _requireStore.upsertClipBookmark(
      boxId: boxId,
      itemId: itemId,
      startMs: startMs,
      endMs: endMs,
      label: label,
      clipId: clipId,
      isLooping: isLooping,
    );
    _metaSync.bumpMetadataRevision(boxId);
    notifyListeners();
    return VaultClipBookmark(
      id: rec.id,
      itemId: rec.itemId,
      startMs: rec.startMs,
      endMs: rec.endMs,
      label: rec.label,
      isLooping: rec.isLooping,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        rec.updatedAtMs,
        isUtc: true,
      ),
    );
  }

  @override
  Future<void> deleteClipBookmark({
    required String boxId,
    required String itemId,
    required String clipId,
  }) async {
    await _requireStore.deleteClipBookmark(
      boxId: boxId,
      itemId: itemId,
      clipId: clipId,
    );
    _metaSync.bumpMetadataRevision(boxId);
    notifyListeners();
  }

  @override
  List<VaultSubtitleTrack> subtitleTracksForItem(String boxId, String itemId) {
    final store = _store;
    if (store == null || !store.isUnlocked(boxId)) return const [];
    final recs = store.requireUnlocked(boxId).index.subtitlesForItem(itemId);
    return [
      for (final r in recs)
        VaultSubtitleTrack(
          subId: r.subId,
          itemId: r.itemId,
          label: r.label,
          languageCode: r.languageCode,
          format: r.format,
          source: r.source,
        ),
    ];
  }

  @override
  Future<Uint8List> readSubtitleBytes({
    required String boxId,
    required String subId,
  }) => _requireStore.readSubtitleBytes(boxId: boxId, subId: subId);

  @override
  Future<VaultSubtitleTrack?> importSubtitleForItem({
    required String boxId,
    required String itemId,
  }) async {
    final files = await _bridge.pickFiles(allowMultiple: false);
    if (files.isEmpty) return null;
    final picked = files.first;
    final source = File(picked.path);
    try {
      final Uint8List bytes;
      try {
        bytes = await NativeFileHandles.readBoundedRegularFile(
          source,
          maxBytes: maxSubtitleBytes,
        );
      } on BoundedFileReadException catch (e) {
        if (e.kind == BoundedReadErrorKind.tooLarge) {
          throw const VaultCryptoException(
            'invalid_argument',
            'Subtitle file exceeds maximum allowed size (10 MiB).',
          );
        }
        throw VaultCryptoException(
          'corrupted_container',
          'Refusing to read missing, symlinked, or non-regular subtitle file: ${e.message}',
        );
      }
      try {
        final dot = picked.name.lastIndexOf('.');
        final ext = dot > 0
            ? picked.name.substring(dot + 1).toLowerCase()
            : 'srt';
        final itemRec = _requireStore
            .requireUnlocked(boxId)
            .index
            .itemById(itemId);
        final label = SubtitleParser.inferTrackLabel(
          picked.name,
          videoName: itemRec?.name,
        );
        final sub = await _requireStore.attachSubtitle(
          boxId: boxId,
          itemId: itemId,
          subtitleBytes: bytes,
          label: label,
          languageCode: 'und',
          format: ext,
        );
        _metaSync.bumpMetadataRevision(boxId);
        notifyListeners();
        return VaultSubtitleTrack(
          subId: sub.subId,
          itemId: sub.itemId,
          label: sub.label,
          languageCode: sub.languageCode,
          format: sub.format,
          source: sub.source,
        );
      } finally {
        PqCrypto.zeroize(bytes);
      }
    } finally {
      if (picked.deleteStagingFileAfterImport && await source.exists()) {
        try {
          await source.delete();
        } catch (_) {}
      }
    }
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
    final sub = await _requireStore.attachSubtitle(
      boxId: boxId,
      itemId: itemId,
      subtitleBytes: subtitleBytes,
      label: label,
      languageCode: languageCode,
      format: format,
      source: source,
    );
    _metaSync.bumpMetadataRevision(boxId);
    notifyListeners();
    return VaultSubtitleTrack(
      subId: sub.subId,
      itemId: sub.itemId,
      label: sub.label,
      languageCode: sub.languageCode,
      format: sub.format,
      source: sub.source,
    );
  }

  @override
  Future<ComicSessionManifest> openComicSession({
    required String boxId,
    required String itemId,
  }) => _comicSessions.openSession(
    store: _requireStore,
    boxId: boxId,
    itemId: itemId,
  );

  @override
  Future<Uint8List> readComicPage({
    required String sessionId,
    required int pageIndex,
  }) => _comicSessions.readPage(sessionId: sessionId, pageIndex: pageIndex);

  @override
  Future<void> closeComicSession(String sessionId) =>
      _comicSessions.closeSession(sessionId);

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
    await _requireStore.upsertReadingProgress(
      boxId: boxId,
      itemId: itemId,
      pageIndex: pageIndex,
      totalPages: totalPages,
      readingDirection: readingDirection,
      layoutMode: layoutMode,
      offsetFirstPage: offsetFirstPage,
    );
    final session = _requireStore.requireUnlocked(boxId);
    final rec = session.index.itemById(itemId);
    if (rec == null) {
      throw VaultCryptoException('not_found', 'Item $itemId not found.');
    }
    _metaSync.bumpMetadataRevision(boxId);
    return _itemFromRecord(rec, session.index);
  }

  @override
  MediaPlaybackProgress? mediaProgressForItem(String boxId, String itemId) {
    final store = _store;
    if (store == null || !store.isUnlocked(boxId)) return null;
    final rec = store.requireUnlocked(boxId).index.mediaProgress(itemId);
    if (rec == null) return null;
    return MediaPlaybackProgress(
      positionMilliseconds: rec.positionMilliseconds,
      durationMilliseconds: rec.durationMilliseconds,
      playbackRate: rec.playbackRate,
      audioTrackId: rec.audioTrackId,
      primarySubtitleId: rec.primarySubtitleId,
      secondarySubtitleId: rec.secondarySubtitleId,
      lastOpenedAtMilliseconds: rec.lastOpenedAtMilliseconds,
    );
  }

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
    await _requireStore.upsertMediaProgress(
      boxId: boxId,
      itemId: itemId,
      positionMilliseconds: positionMilliseconds,
      durationMilliseconds: durationMilliseconds,
      playbackRate: playbackRate,
      audioTrackId: audioTrackId,
      primarySubtitleId: primarySubtitleId,
      secondarySubtitleId: secondarySubtitleId,
      lastOpenedAtMilliseconds: lastOpenedAtMilliseconds,
    );
    _metaSync.bumpMetadataRevision(boxId);
  }

  BoxSummary _summaryFromManifest(
    VaultManifestV2 manifest, {
    required UnlockedBoxSession? session,
    required StorageMode fallbackMode,
  }) {
    final policy = manifest.hasPasswordSlot && manifest.hasBiometricPqSlot
        ? UnlockPolicy.biometricOrPassword
        : manifest.hasBiometricPqSlot
        ? UnlockPolicy.biometricOnly
        : UnlockPolicy.passwordOnly;
    final storage = session != null
        ? StorageMode.fromWire(session.header.storageLocation)
        : fallbackMode;
    return BoxSummary(
      id: manifest.boxId,
      name:
          session?.header.name ??
          _cachedBoxLabels[manifest.boxId.toLowerCase()] ??
          'Locked Box',
      unlockPolicy: policy,
      storageMode: storage,
      isUnlocked: session != null,
      itemCount: session == null
          ? null
          : session.index.allItems
                    .where((i) => i.attachedToItemId == null)
                    .length +
                session.index.allFolders.length,
      createdAt:
          session?.header.createdAt ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      updatedAt:
          session?.header.updatedAt ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  VaultItem _folderToVaultItem(VaultFolderRecord folder) => VaultItem(
    id: folder.id,
    parentFolderId: folder.parentFolderId,
    kind: VaultItemKind.folder,
    name: folder.name,
    mimeType: 'inode/directory',
    sizeBytes: 0,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      folder.createdAtMs,
      isUtc: true,
    ),
    hasThumbnail: false,
  );

  VaultItem _itemFromRecord(VaultItemRecord rec, VaultIndexInMemory index) {
    final prog = index.readingProgress(rec.id);
    final mediaProg = index.mediaProgress(rec.id);
    return VaultItem(
      id: rec.id,
      parentFolderId: rec.parentFolderId,
      kind: VaultItemKind.fromWire(rec.kind),
      name: rec.name,
      mimeType: rec.mimeType,
      sizeBytes: rec.sizeBytes,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        rec.createdAtMs,
        isUtc: true,
      ),
      width: rec.width,
      height: rec.height,
      durationSeconds: rec.durationSeconds,
      hasThumbnail: rec.hasThumbnail,
      hasTrickplay: rec.hasTrickplay,
      contentSha256: rec.contentSha256,
      exif: rec.exif,
      comicProgress: prog == null
          ? null
          : ComicReadingProgress(
              pageIndex: prog.pageIndex,
              totalPages: prog.totalPages,
              readingDirection: prog.readingDirection,
              layoutMode: prog.layoutMode,
              offsetFirstPage: prog.offsetFirstPage,
            ),
      mediaProgress: mediaProg == null
          ? null
          : MediaPlaybackProgress(
              positionMilliseconds: mediaProg.positionMilliseconds,
              durationMilliseconds: mediaProg.durationMilliseconds,
              playbackRate: mediaProg.playbackRate,
              audioTrackId: mediaProg.audioTrackId,
              primarySubtitleId: mediaProg.primarySubtitleId,
              secondarySubtitleId: mediaProg.secondarySubtitleId,
              lastOpenedAtMilliseconds: mediaProg.lastOpenedAtMilliseconds,
            ),
      lastOpenedAtMilliseconds: index.lastOpenedAtMilliseconds(rec.id),
    );
  }

  @override
  void dispose() {
    _metaSync.dispose();
    _comicSessions.dispose();
    if (storeOverride == null) {
      _bridge.setVaultStateChangedHandler(null);
    }
    super.dispose();
  }
}

final class _LocalVaultItemRangeReader implements VaultItemRangeReader {
  const _LocalVaultItemRangeReader(this._inner);

  final TamalockItemRangeReader _inner;

  @override
  int get plaintextSize => _inner.plaintextSize;

  @override
  Future<Uint8List> readRange({required int offset, required int length}) =>
      _inner.readRange(offset: offset, length: length);

  @override
  Future<void> close() => _inner.close();
}
