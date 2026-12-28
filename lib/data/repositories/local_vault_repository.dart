import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:tamalock_native_ffi/tamalock_native_ffi.dart';

import '../../core/crypto/pq_crypto.dart';
import '../../core/crypto/vault_manifest.dart';
import '../../core/media/audio_metadata_extractor.dart';
import '../../core/media/cross_platform_image_decoder.dart';
import '../../core/storage/atomic_file_io.dart';
import '../../core/storage/tamalock_bundle_store.dart';
import '../../core/vault/vault_index.dart';
import '../../domain/models/vault_models.dart';
import '../../reader/cross_platform_pdf_reader.dart';
import '../../reader/encrypted_cbz_reader.dart';
import '../../reader/subtitle_parser.dart';
import '../services/tamalock_platform_bridge.dart';
import 'vault_repository.dart';

/// Production [VaultRepository] backed directly by Dart's PQ v2
/// [TamalockBundleStore] and the thin [TamalockPlatformBridge] across all 6 OSes.
class LocalVaultRepository extends VaultRepository {
  LocalVaultRepository({
    required TamalockPlatformBridge platformBridge,
    this.storeOverride,
    this.initialSyncedFolderPath,
    this.onBoxLocked,
  }) : _bridge = platformBridge;

  final TamalockPlatformBridge _bridge;
  final TamalockBundleStore? storeOverride;
  final String? initialSyncedFolderPath;
  final VoidCallback? onBoxLocked;

  final Map<String, ({String boxId, EncryptedCbzReader reader})> _cbzSessions =
      {};
  final Map<String, ({String boxId, CrossPlatformPdfReader reader})>
  _pdfiumSessions = {};
  final Map<String, ({String boxId, List<InMemoryArchivePage> pages})>
  _ffiArchiveSessions = {};
  final Map<String, String> _pdfSessionBoxIds = {};
  final Map<String, String> _nativeComicSessionBoxIds = {};
  final Map<String, String> _cachedBoxLabels = {};
  final Map<String, StreamSubscription<FileSystemEvent>> _metaWatchers = {};
  final Map<String, Timer> _metaSyncDebouncers = {};
  final Map<String, int> _metaWatcherGenerations = {};
  final Map<String, int> _metadataRevisions = {};
  final Map<String, Map<String, ({int modifiedMs, int size})>>
  _metaFileSnapshots = {};
  Future<void>? _syncInFlight;
  bool _syncDirty = false;
  final Set<String> _boxSyncInFlight = {};
  final Set<String> _boxSyncDirty = {};
  PlatformVaultEnvironment? _environment;
  int _cbzSeq = 0;
  int _pdfiumSeq = 0;
  int _ffiArchiveSeq = 0;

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
  int metadataRevision(String boxId) =>
      _metadataRevisions[boxId.toLowerCase()] ?? 0;

  void _bumpMetadataRevision(String boxId) {
    final key = boxId.toLowerCase();
    _metadataRevisions[key] = (_metadataRevisions[key] ?? 0) + 1;
  }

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
        _cachedBoxLabels
          ..clear()
          ..addAll(await _bridge.getBoxLabels());
      }
      await refreshBoxes();
      if (storeOverride == null) {
        _bridge.setVaultStateChangedHandler(() {
          syncUnlockedBoxes();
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
            await _bridge.setBoxLabel(
              boxId: manifest.boxId,
              name: unlocked.header.name,
            );
          }
        }
      }
      final dir =
          unlocked?.bundleDir ?? await store.paths.locateBundleDir(manifest.boxId);
      final syncedRoot = store.paths.syncedRootDir;
      final isSynced =
          dir != null &&
          syncedRoot != null &&
          AtomicFileIo.isPathInsideRoot(dir.path, syncedRoot.path);
      final syncedFallbackMode = _capabilities.cloudSyncKind == CloudSyncKind.icloud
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
    await _bridge.syncDomains([
      for (final b in out) (id: b.id, name: b.name),
    ]);
  }

  @override
  Future<void> syncUnlockedBoxes() {
    if (_syncInFlight != null) {
      _syncDirty = true;
      return _syncInFlight!;
    }
    final future = _runCoalescedSync();
    _syncInFlight = future;
    return future;
  }

  Future<void> _runCoalescedSync() async {
    try {
      do {
        _syncDirty = false;
        await _syncUnlockedBoxesOnce();
      } while (_syncDirty);
    } finally {
      _syncInFlight = null;
    }
  }

  Future<Map<String, ({int modifiedMs, int size})>> _readMetaSnapshot(
    UnlockedBoxSession session,
  ) async {
    final store = _store;
    if (store == null) return const {};
    final metaDir = store.paths.metaDir(session.bundleDir);
    if (!await metaDir.exists()) return const {};
    final snapshot = <String, ({int modifiedMs, int size})>{};
    await for (final entity in metaDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final normalized = entity.path.replaceAll('\\', '/');
      if (!normalized.endsWith('.tmm')) continue;
      try {
        final st = await entity.stat();
        snapshot[normalized] = (
          modifiedMs: st.modified.millisecondsSinceEpoch,
          size: st.size,
        );
      } catch (_) {}
    }
    return snapshot;
  }

  static bool _snapshotsEqual(
    Map<String, ({int modifiedMs, int size})>? a,
    Map<String, ({int modifiedMs, int size})> b,
  ) {
    if (a == null || a.length != b.length) return false;
    for (final entry in b.entries) {
      final prev = a[entry.key];
      if (prev == null ||
          prev.modifiedMs != entry.value.modifiedMs ||
          prev.size != entry.value.size) {
        return false;
      }
    }
    return true;
  }

  Future<bool> _syncBoxMetaIfChanged(
    TamalockBundleStore store,
    String boxId,
  ) async {
    if (!store.isUnlocked(boxId)) return false;
    final session = store.requireUnlocked(boxId);
    final key = boxId.toLowerCase();
    final current = await _readMetaSnapshot(session);
    final previous = _metaFileSnapshots[key];
    if (_snapshotsEqual(previous, current)) {
      return false;
    }
    if (!store.isUnlocked(boxId)) return false;
    await store.syncMetadataLogs(boxId);
    if (store.isUnlocked(boxId)) {
      _metaFileSnapshots[key] = await _readMetaSnapshot(
        store.requireUnlocked(boxId),
      );
      _bumpMetadataRevision(boxId);
    }
    return true;
  }

  Future<void> _syncUnlockedBoxesOnce() async {
    final store = _store;
    if (store == null) return;
    final activeSharedIds = await _bridge.listUnlockedSessionBoxIds();
    var changed = false;
    for (final box in List<BoxSummary>.from(_boxes)) {
      if (!store.isUnlocked(box.id)) continue;
      if (activeSharedIds != null &&
          !activeSharedIds.contains(box.id.toLowerCase())) {
        // Box was locked externally (e.g. from iOS Files or macOS Finder):
        // revoke the in-process RAM session immediately.
        await lockBox(box.id);
        changed = true;
        continue;
      }
      if (await _syncBoxMetaIfChanged(store, box.id)) {
        changed = true;
      }
    }
    if (changed) {
      await refreshBoxes();
    }
  }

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
    store.updateSyncedRootDir(normalized != null ? Directory(normalized) : null);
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
        supportsDeletePhotoOriginals: _capabilities.supportsDeletePhotoOriginals,
        supportsFoldPostures: _capabilities.supportsFoldPostures,
        supportsScreenCaptureBlock: _capabilities.supportsScreenCaptureBlock,
        supportsVisionOverlay: _capabilities.supportsVisionOverlay,
        supportsNativePageLift: _capabilities.supportsNativePageLift,
      );
    }
    await refreshBoxes();
  }

  void _startMetaWatcher(UnlockedBoxSession session) {
    _stopMetaWatcher(session.boxId);
    final generation = _metaWatcherGenerations[session.boxId] ?? 0;
    final store = _store;
    final metaDir = store?.paths.metaDir(session.bundleDir);
    if (store == null || metaDir == null) return;
    unawaited(
      _readMetaSnapshot(session).then((snap) {
        if (_store?.isUnlocked(session.boxId) == true &&
            (_metaWatcherGenerations[session.boxId] ?? 0) == generation) {
          _metaFileSnapshots[session.boxId.toLowerCase()] = snap;
        }
      }),
    );
    if (!FileSystemEntity.isWatchSupported) {
      return;
    }
    unawaited(_attachMetaWatcher(store, session, metaDir, generation));
  }

  Future<void> _attachMetaWatcher(
    TamalockBundleStore store,
    UnlockedBoxSession session,
    Directory metaDir,
    int generation,
  ) async {
    final ownLogSuffix = '${store.deviceId}.tmm';
    try {
      if (!await metaDir.exists()) return;
      if (session.isDisposed ||
          !identical(_store, store) ||
          !store.isUnlocked(session.boxId) ||
          (_metaWatcherGenerations[session.boxId] ?? 0) != generation) {
        return;
      }
      _metaWatchers[session.boxId] = metaDir.watch().listen(
        (event) {
          final normalized = event.path.replaceAll('\\', '/');
          if (!normalized.endsWith('.tmm') ||
              normalized.endsWith('/$ownLogSuffix') ||
              normalized == ownLogSuffix) {
            return;
          }
          _metaSyncDebouncers[session.boxId]?.cancel();
          _metaSyncDebouncers[session.boxId] = Timer(
            const Duration(milliseconds: 350),
            () => unawaited(_coalescedWatcherSync(session.boxId)),
          );
        },
        onError: (_) => _stopMetaWatcher(session.boxId),
      );
    } catch (_) {
      // Directory watching is optional best-effort; resume sync still runs.
    }
  }

  Future<void> _coalescedWatcherSync(String boxId) async {
    final key = boxId.toLowerCase();
    if (_boxSyncInFlight.contains(key)) {
      _boxSyncDirty.add(key);
      return;
    }
    _boxSyncInFlight.add(key);
    try {
      do {
        _boxSyncDirty.remove(key);
        final s = _store;
        if (s == null || !s.isUnlocked(boxId)) break;
        try {
          if (await _syncBoxMetaIfChanged(s, boxId)) {
            await refreshBoxes();
          }
        } catch (_) {}
      } while (_boxSyncDirty.contains(key));
    } finally {
      _boxSyncInFlight.remove(key);
    }
  }

  void _stopMetaWatcher(String boxId) {
    _metaWatcherGenerations[boxId] =
        (_metaWatcherGenerations[boxId] ?? 0) + 1;
    _metaSyncDebouncers.remove(boxId)?.cancel();
    unawaited(_metaWatchers.remove(boxId)?.cancel());
    _metaFileSnapshots.remove(boxId.toLowerCase());
    _boxSyncDirty.remove(boxId.toLowerCase());
  }

  void _stopAllMetaWatchers() {
    for (final key in _metaWatcherGenerations.keys.toList(growable: false)) {
      _metaWatcherGenerations[key] = (_metaWatcherGenerations[key] ?? 0) + 1;
    }
    for (final key in _metaWatchers.keys) {
      _metaWatcherGenerations[key] = (_metaWatcherGenerations[key] ?? 0) + 1;
    }
    for (final t in _metaSyncDebouncers.values) {
      t.cancel();
    }
    _metaSyncDebouncers.clear();
    for (final sub in _metaWatchers.values) {
      unawaited(sub.cancel());
    }
    _metaWatchers.clear();
    _metaFileSnapshots.clear();
    _boxSyncDirty.clear();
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
    _startMetaWatcher(session);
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
    _startMetaWatcher(session);
    await refreshBoxes();
    return findBox(session.boxId)!;
  }

  Future<void> _syncSessionUnlockSafely(
    TamalockBundleStore store,
    UnlockedBoxSession session,
  ) async {
    if (session.isDisposed || !store.isUnlocked(session.boxId)) {
      throw VaultCryptoException('box_locked', 'Box ${session.boxId} is locked.');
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
      throw VaultCryptoException('box_locked', 'Box ${session.boxId} locked during unlock.');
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
          b.copyWith(isUnlocked: false, clearItemCount: true)
        else
          b,
    ];
    notifyListeners();
    _stopMetaWatcher(boxId);
    await _closeReaderSessionsForBox(boxId);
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
      for (final b in _boxes)
        b.copyWith(isUnlocked: false, clearItemCount: true),
    ];
    notifyListeners();
    _stopAllMetaWatchers();
    await _closeAllReaderSessions();
    await _bridge.syncSessionLockAll(descriptors);
    await refreshBoxes();
  }

  void _zeroizeArchivePages(List<InMemoryArchivePage> pages) {
    for (final page in pages) {
      PqCrypto.zeroize(page.bytes);
    }
  }

  Future<void> _closeReaderSessionsForBox(String boxId) async {
    _cbzSessions.removeWhere((_, entry) => entry.boxId == boxId);
    final ffiIds = [
      for (final e in _ffiArchiveSessions.entries)
        if (e.value.boxId == boxId) e.key,
    ];
    for (final sid in ffiIds) {
      final entry = _ffiArchiveSessions.remove(sid);
      if (entry != null) _zeroizeArchivePages(entry.pages);
    }
    final pdfiumIds = [
      for (final e in _pdfiumSessions.entries)
        if (e.value.boxId == boxId) e.key,
    ];
    for (final sid in pdfiumIds) {
      final entry = _pdfiumSessions.remove(sid);
      if (entry != null) await entry.reader.close();
    }
    final pdfIds = [
      for (final e in _pdfSessionBoxIds.entries)
        if (e.value == boxId) e.key,
    ];
    for (final sid in pdfIds) {
      _pdfSessionBoxIds.remove(sid);
      await _bridge.pdfClose(sid);
    }
    final nativeIds = [
      for (final e in _nativeComicSessionBoxIds.entries)
        if (e.value == boxId) e.key,
    ];
    for (final sid in nativeIds) {
      _nativeComicSessionBoxIds.remove(sid);
      await _bridge.closeComicSession(sid);
    }
  }

  Future<void> _closeAllReaderSessions() async {
    _cbzSessions.clear();
    final ffiEntries = _ffiArchiveSessions.values.toList(growable: false);
    _ffiArchiveSessions.clear();
    for (final entry in ffiEntries) {
      _zeroizeArchivePages(entry.pages);
    }
    final pdfiumEntries = _pdfiumSessions.values.toList(growable: false);
    _pdfiumSessions.clear();
    for (final entry in pdfiumEntries) {
      await entry.reader.close();
    }
    final pdfIds = _pdfSessionBoxIds.keys.toList(growable: false);
    _pdfSessionBoxIds.clear();
    for (final sid in pdfIds) {
      await _bridge.pdfClose(sid);
    }
    final nativeIds = _nativeComicSessionBoxIds.keys.toList(growable: false);
    _nativeComicSessionBoxIds.clear();
    for (final sid in nativeIds) {
      await _bridge.closeComicSession(sid);
    }
  }

  @override
  Future<BoxSummary> renameBox({
    required String boxId,
    required String name,
  }) async {
    await _requireStore.renameBox(boxId: boxId, newName: name);
    await refreshBoxes();
    return findBox(boxId)!;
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
      _startMetaWatcher(_requireStore.requireUnlocked(boxId));
    }
    await refreshBoxes();
    return findBox(boxId)!;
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
    return findBox(boxId)!;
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
    return _bridge.exportBundle(sourcePath: dir.path, suggestedName: boxName);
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
          final normalizedTemp = AtomicFileIo.normalizeForCompare(
            canonicalTemp,
          );
          final normalizedParent = AtomicFileIo.normalizeForCompare(
            canonicalParent,
          );
          final segments = canonicalParent
              .replaceAll('\\', '/')
              .split('/')
              .where((s) => s.isNotEmpty)
              .toList();
          final leafName = segments.isEmpty ? '' : segments.last;
          final isStrictChildOfTemp =
              AtomicFileIo.isPathInsideRoot(canonicalParent, canonicalTemp) &&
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
    _stopMetaWatcher(boxId);
    await _closeReaderSessionsForBox(boxId);
    await _requireStore.deleteBox(boxId);
    _cachedBoxLabels.remove(boxId.toLowerCase());
    if (storeOverride == null) {
      await _bridge.deleteBoxLabel(boxId);
    }
    await _bridge.syncSessionLock(boxId: boxId, boxName: name);
    await refreshBoxes();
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
      for (final f in folders)
        VaultItem(
          id: f.id,
          parentFolderId: f.parentFolderId,
          kind: VaultItemKind.folder,
          name: f.name,
          mimeType: 'inode/directory',
          sizeBytes: 0,
          createdAt: DateTime.fromMillisecondsSinceEpoch(f.createdAtMs, isUtc: true),
          hasThumbnail: false,
        ),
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
    _bumpMetadataRevision(boxId);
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
          .add(
            VaultItem(
              id: f.id,
              parentFolderId: f.parentFolderId,
              kind: VaultItemKind.folder,
              name: f.name,
              mimeType: 'inode/directory',
              sizeBytes: 0,
              createdAt: DateTime.fromMillisecondsSinceEpoch(
                f.createdAtMs,
                isUtc: true,
              ),
              hasThumbnail: false,
            ),
          );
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
    _bumpMetadataRevision(boxId);
    await refreshBoxes();
    return VaultItem(
      id: record.id,
      parentFolderId: record.parentFolderId,
      kind: VaultItemKind.folder,
      name: record.name,
      mimeType: 'inode/directory',
      sizeBytes: 0,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        record.createdAtMs,
        isUtc: true,
      ),
      hasThumbnail: false,
    );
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
      _bumpMetadataRevision(boxId);
      notifyListeners();
      return VaultItem(
        id: f.id,
        parentFolderId: f.parentFolderId,
        kind: VaultItemKind.folder,
        name: f.name,
        mimeType: 'inode/directory',
        sizeBytes: 0,
        createdAt: DateTime.fromMillisecondsSinceEpoch(f.createdAtMs, isUtc: true),
        hasThumbnail: false,
      );
    }
    final rec = await _requireStore.renameOrMoveItem(
      boxId: boxId,
      itemId: itemId,
      newName: name,
    );
    _bumpMetadataRevision(boxId);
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
    _bumpMetadataRevision(boxId);
    notifyListeners();
  }

  @override
  Future<void> deleteItem({
    required String boxId,
    required String itemId,
  }) => deleteItems(boxId: boxId, itemIds: [itemId]);

  @override
  Future<void> deleteItems({
    required String boxId,
    required List<String> itemIds,
  }) async {
    final session = _requireStore.requireUnlocked(boxId);
    final regularItemIds = <String>[];
    for (final id in itemIds) {
      if (session.index.folderById(id) != null) {
        await _requireStore.deleteFolder(boxId: boxId, folderId: id);
      } else {
        regularItemIds.add(id);
      }
    }
    if (regularItemIds.isNotEmpty) {
      await _requireStore.deleteItems(boxId: boxId, itemIds: regularItemIds);
    }
    _bumpMetadataRevision(boxId);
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
    _bumpMetadataRevision(boxId);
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
    final lowered = trimmed.toLowerCase();
    final matched = index.search(trimmed);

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

    final matchedCollectionIds = index.allCollections
        .where((c) => c.name.toLowerCase().contains(lowered))
        .map((c) => c.id)
        .toSet();

    final hits = <VaultSearchHit>[];
    for (final folder in matched.folders) {
      hits.add(
        VaultSearchHit(
          item: VaultItem(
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
          ),
          folderPathNames: resolveFolderPath(folder.parentFolderId),
          matchReason: VaultSearchMatchReason.folderName,
        ),
      );
    }
    for (final rec in matched.items) {
      final reason = rec.name.toLowerCase().contains(lowered)
          ? VaultSearchMatchReason.itemName
          : (matchedCollectionIds.isNotEmpty &&
                    index
                        .collectionIdsForItem(rec.id)
                        .intersection(matchedCollectionIds)
                        .isNotEmpty
                ? VaultSearchMatchReason.collection
                : VaultSearchMatchReason.bookmark);
      hits.add(
        VaultSearchHit(
          item: _itemFromRecord(rec, index),
          folderPathNames: resolveFolderPath(rec.parentFolderId),
          matchReason: reason,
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
        VaultCollection(
          id: c.id,
          name: c.name,
          itemCount: counts[c.id] ?? 0,
        ),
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
    _bumpMetadataRevision(boxId);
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
    _bumpMetadataRevision(boxId);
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
    _bumpMetadataRevision(boxId);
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

  Future<Uint8List> _readFilePrefix(File file, int maxBytes) async {
    final reader = await AtomicFileIo.openRegularFileReadOnly(file);
    try {
      final total = await reader.length();
      final toRead = total < maxBytes ? total : maxBytes;
      return await reader.read(toRead);
    } finally {
      await reader.close();
    }
  }

  @override
  Future<VaultItem> importStagedFile({
    required String boxId,
    required StagedImportFile file,
    String? parentFolderId,
    bool deferRefresh = false,
  }) async {
    final source = File(file.path);
    Uint8List? ownedThumb;
    try {
      Uint8List? thumb = file.thumbnailBytes;
      var thumbNormalized = false;
      int? width = file.width;
      int? height = file.height;
      Map<String, dynamic> exif = const {};

      if (file.kind == VaultItemKind.audio && await source.exists()) {
        Uint8List? headerBytes;
        try {
          // Bound metadata/artwork header read to 2 MiB instead of buffering whole audio files.
          headerBytes = await _readFilePrefix(source, 2 * 1024 * 1024);
          final meta = AudioMetadataExtractor.extract(headerBytes);
          if (thumb == null && meta.artworkBytes != null) {
            thumb = meta.artworkBytes;
            ownedThumb = meta.artworkBytes;
          }
          exif = {
            'waveform': meta.waveformBars,
            if (meta.title != null) 'title': meta.title,
            if (meta.artist != null) 'artist': meta.artist,
            if (meta.album != null) 'album': meta.album,
          };
        } catch (_) {
        } finally {
          if (headerBytes != null) {
            PqCrypto.zeroize(headerBytes);
          }
        }
      } else if (file.kind == VaultItemKind.comic &&
          thumb == null &&
          await source.exists()) {
        final lower = file.name.toLowerCase();
        if (lower.endsWith('.cbz') || lower.endsWith('.zip')) {
          RegularFileReader? readerHandle;
          try {
            final opened = await AtomicFileIo.openRegularFileReadOnly(source);
            readerHandle = opened;
            final totalSize = await opened.length();
            final reader = await EncryptedCbzReader.open(
              totalSize: totalSize,
              readRange: (offset, length) async {
                await opened.setPosition(offset);
                return opened.read(length);
              },
            );
            if (reader.pages.isNotEmpty) {
              final coverBytes = await reader.readPageBytes(0);
              var keepCover = false;
              try {
                if (coverBytes.isNotEmpty) {
                  final dims = EncryptedCbzReader.sniffDimensions(coverBytes);
                  width ??= dims?.width;
                  height ??= dims?.height;
                  // Cap raw fallback cover thumbnail size (2 MiB) so huge unresized
                  // manga scans do not bloat encrypted thumbnail blobs or RAM cache.
                  if (coverBytes.length <= 2 * 1024 * 1024) {
                    thumb = coverBytes;
                    ownedThumb = coverBytes;
                    keepCover = true;
                  }
                }
              } finally {
                if (!keepCover) {
                  PqCrypto.zeroize(coverBytes);
                }
              }
            }
          } catch (_) {
            // Leave cover thumbnail absent if archive is malformed.
          } finally {
            await readerHandle?.close();
          }
        } else if (lower.endsWith('.pdf')) {
          try {
            final pdfBytes = await AtomicFileIo.readBoundedRegularFile(
              source,
              maxBytes: 256 * 1024 * 1024,
            );
            if (pdfBytes.isNotEmpty) {
              try {
                final reader = await CrossPlatformPdfReader.openFromBytes(
                  pdfBytes,
                );
                if (reader != null) {
                  try {
                    if (reader.pageCount > 0) {
                      final page = reader.pages.first;
                      width ??= page.width?.round();
                      height ??= page.height?.round();
                      final rendered = await reader.renderPagePng(
                        0,
                        maxPixelDimension: 480,
                      );
                      thumb = rendered;
                      ownedThumb = rendered;
                    }
                  } finally {
                    await reader.close();
                  }
                }
              } finally {
                PqCrypto.zeroize(pdfBytes);
              }
            }
          } catch (_) {
            // Leave cover thumbnail absent if PDFium is unavailable or PDF malformed.
          }
        } else if ((lower.endsWith('.cbr') ||
                lower.endsWith('.rar') ||
                lower.endsWith('.cb7') ||
                lower.endsWith('.7z')) &&
            TamalockArchiveFfi.isAvailable) {
          try {
            final archiveBytes = await AtomicFileIo.readBoundedRegularFile(
              source,
              maxBytes: TamalockArchiveFfi.maxArchiveBytes,
            );
            if (archiveBytes.isNotEmpty) {
              try {
                final pages = await Isolate.run(() {
                  try {
                    return TamalockArchiveFfi.tryLoad()?.extractImagePages(
                      archiveBytes,
                      coverOnly: true,
                    );
                  } finally {
                    PqCrypto.zeroize(archiveBytes);
                  }
                });
                if (pages != null && pages.isNotEmpty) {
                  try {
                    final coverBytes = await CrossPlatformImageDecoder
                        .normalizeForFlutter(pages.first.bytes);
                    try {
                      final dims = EncryptedCbzReader.sniffDimensions(
                        coverBytes,
                      );
                      width ??= dims?.width;
                      height ??= dims?.height;
                      if (coverBytes.length <= 2 * 1024 * 1024) {
                        final copy = Uint8List.fromList(coverBytes);
                        thumb = copy;
                        ownedThumb = copy;
                        thumbNormalized = true;
                      }
                    } finally {
                      if (!identical(coverBytes, pages.first.bytes)) {
                        PqCrypto.zeroize(coverBytes);
                      }
                    }
                  } finally {
                    _zeroizeArchivePages(pages);
                  }
                }
              } finally {
                PqCrypto.zeroize(archiveBytes);
              }
            }
          } catch (_) {
            // Leave cover thumbnail absent if archive is malformed.
          }
        }
      }
      if (thumb != null && !thumbNormalized) {
        final prev = thumb;
        final normalized = await CrossPlatformImageDecoder.normalizeForFlutter(
          prev,
        );
        if (!identical(normalized, prev)) {
          if (identical(ownedThumb, prev)) {
            PqCrypto.zeroize(prev);
          }
          ownedThumb = normalized;
        }
        thumb = normalized;
      }

      final record = await _requireStore.importFile(
        boxId: boxId,
        sourceFile: source,
        name: file.name,
        kind: file.kind.wireValue,
        mimeType: file.mimeType,
        parentFolderId: parentFolderId,
        width: width,
        height: height,
        durationSeconds: file.durationSeconds,
        thumbnailBytes: thumb,
        exif: exif,
      );
      final session = _requireStore.requireUnlocked(boxId);
      _bumpMetadataRevision(boxId);
      if (!deferRefresh) {
        await refreshBoxes();
      }
      return _itemFromRecord(record, session.index);
    } finally {
      if (ownedThumb != null) {
        PqCrypto.zeroize(ownedThumb);
      }
      if (file.deleteStagingFileAfterImport && await source.exists()) {
        try {
          await source.delete();
        } catch (_) {}
      }
    }
  }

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
    AtomicFileIo.setPrivatePermissions(shareDir.path, isDirectory: true);
    final paths = <String>[];
    final usedNames = <String>{};
    final nextSuffixByStem = <String, int>{};
    try {
      for (var idx = 0; idx < itemIds.length; idx++) {
        if (session.isDisposed || !_requireStore.isUnlocked(boxId)) {
          throw VaultCryptoException('box_locked', 'Box $boxId locked during export.');
        }
        final id = itemIds[idx];
        final rec = session.index.itemById(id);
        if (rec == null) continue;
        final unique = AtomicFileIo.uniqueSanitizedExportFilename(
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
          throw VaultCryptoException('box_locked', 'Box $boxId locked during export.');
        }
        paths.add(dest.path);
      }
      if (paths.isEmpty) {
        await shareDir.delete(recursive: true);
        return false;
      }
      if (session.isDisposed || !_requireStore.isUnlocked(boxId)) {
        throw VaultCryptoException('box_locked', 'Box $boxId locked before share sheet.');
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
    final recs = store.requireUnlocked(boxId).index.pageBookmarksForItem(itemId);
    return [
      for (final r in recs)
        VaultPageBookmark(
          id: r.id,
          itemId: r.itemId,
          pageIndex: r.pageIndex,
          chapterLabel: r.chapterLabel,
          note: r.note,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(r.updatedAtMs, isUtc: true),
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
    _bumpMetadataRevision(boxId);
    notifyListeners();
    return VaultPageBookmark(
      id: rec.id,
      itemId: rec.itemId,
      pageIndex: rec.pageIndex,
      chapterLabel: rec.chapterLabel,
      note: rec.note,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(rec.updatedAtMs, isUtc: true),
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
    _bumpMetadataRevision(boxId);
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
    _bumpMetadataRevision(boxId);
    notifyListeners();
  }

  @override
  List<VaultClipBookmark> clipBookmarksForItem(String boxId, String itemId) {
    final store = _store;
    if (store == null || !store.isUnlocked(boxId)) return const [];
    final recs = store.requireUnlocked(boxId).index.clipBookmarksForItem(itemId);
    return [
      for (final r in recs)
        VaultClipBookmark(
          id: r.id,
          itemId: r.itemId,
          startMs: r.startMs,
          endMs: r.endMs,
          label: r.label,
          isLooping: r.isLooping,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(r.updatedAtMs, isUtc: true),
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
    _bumpMetadataRevision(boxId);
    notifyListeners();
    return VaultClipBookmark(
      id: rec.id,
      itemId: rec.itemId,
      startMs: rec.startMs,
      endMs: rec.endMs,
      label: rec.label,
      isLooping: rec.isLooping,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(rec.updatedAtMs, isUtc: true),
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
    _bumpMetadataRevision(boxId);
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
  }) async {
    final bytes = await _requireStore.readSubtitleBytes(
      boxId: boxId,
      subId: subId,
    );
    if (bytes.length > maxSubtitleBytes) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Subtitle track exceeds maximum allowed size (10 MiB).',
      );
    }
    return bytes;
  }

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
        bytes = await AtomicFileIo.readBoundedRegularFile(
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
        final ext = dot > 0 ? picked.name.substring(dot + 1).toLowerCase() : 'srt';
        final itemRec = _requireStore.requireUnlocked(boxId).index.itemById(itemId);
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
        _bumpMetadataRevision(boxId);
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
    _bumpMetadataRevision(boxId);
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
  }) async {
    final session = _requireStore.requireUnlocked(boxId);
    final rec = session.index.itemById(itemId);
    final ext = rec == null
        ? ''
        : (rec.name.contains('.') ? rec.name.split('.').last.toLowerCase() : '');

    // 1. Pure-Dart random-access encrypted CBZ / ZIP (all platforms, zero temp files)
    if (ext == 'cbz' || ext == 'zip') {
      final totalSize = await _requireStore.readItemPlaintextSize(
        boxId: boxId,
        itemId: itemId,
      );
      final reader = await EncryptedCbzReader.open(
        totalSize: totalSize,
        readRange: (offset, length) => _requireStore.readItemRange(
          boxId: boxId,
          itemId: itemId,
          offset: offset,
          length: length,
        ),
      );
      final sid = 'cbz-${++_cbzSeq}';
      if (!_requireStore.isUnlocked(boxId)) {
        throw VaultCryptoException('box_locked', 'Box $boxId is locked.');
      }
      _cbzSessions[sid] = (boxId: boxId, reader: reader);
      return ComicSessionManifest(
        sessionId: sid,
        title: reader.comicTitle ?? rec!.name.replaceAll(RegExp(r'\.[^.]+$'), ''),
        format: 'CBZ',
        pageCount: reader.pages.length,
        pages: [
          for (final p in reader.pages)
            ComicPageEntry(index: p.index, name: p.displayName),
        ],
        chapters: [
          for (final c in reader.chapters)
            ComicChapterEntry(
              title: c.title,
              startPageIndex: c.startPageIndex,
            ),
        ],
      );
    }

    // 2. Native Apple PDFKit on iOS/macOS, or cross-platform RAM PDFium (`pdfrx_engine`)
    if (ext == 'pdf') {
      const maxPdfBytes = 256 * 1024 * 1024;
      final pdfSize = await _requireStore.readItemPlaintextSize(
        boxId: boxId,
        itemId: itemId,
      );
      if (pdfSize > maxPdfBytes) {
        throw const VaultCryptoException(
          'corrupted_container',
          'PDF document exceeds maximum safe size (256 MiB).',
        );
      }
      final bytes = await _requireStore.readItemBytes(
        boxId: boxId,
        itemId: itemId,
        maxPlaintextBytes: maxPdfBytes,
      );
      var ownershipTransferred = false;
      try {
        if (!_requireStore.isUnlocked(boxId)) {
          throw VaultCryptoException('box_locked', 'Box $boxId is locked.');
        }
        final isAppleHost = Platform.isIOS || Platform.isMacOS;
        if (isAppleHost) {
          final pdfMap = await _bridge.pdfOpenFromBytes(bytes);
          if (pdfMap != null) {
            final sid = pdfMap['sessionId'] as String;
            if (!_requireStore.isUnlocked(boxId)) {
              await _bridge.pdfClose(sid);
              throw VaultCryptoException('box_locked', 'Box $boxId is locked.');
            }
            _pdfSessionBoxIds[sid] = boxId;
            final rawPages = (pdfMap['pages'] as List<dynamic>?) ?? const [];
            return ComicSessionManifest(
              sessionId: sid,
              title: rec?.name.replaceAll(RegExp(r'\.[^.]+$'), '') ?? 'PDF',
              format: 'PDF',
              pageCount:
                  (pdfMap['pageCount'] as num?)?.toInt() ?? rawPages.length,
              pages: rawPages
                  .cast<Map<dynamic, dynamic>>()
                  .map(ComicPageEntry.fromMap)
                  .toList(),
            );
          }
        }
        final pdfium = await CrossPlatformPdfReader.openFromBytes(bytes);
        if (pdfium != null) {
          if (!_requireStore.isUnlocked(boxId)) {
            await pdfium.close();
            throw VaultCryptoException('box_locked', 'Box $boxId is locked.');
          }
          final sid = 'pdfium-${++_pdfiumSeq}';
          _pdfiumSessions[sid] = (boxId: boxId, reader: pdfium);
          ownershipTransferred = true;
          return ComicSessionManifest(
            sessionId: sid,
            title: rec?.name.replaceAll(RegExp(r'\.[^.]+$'), '') ?? 'PDF',
            format: 'PDF',
            pageCount: pdfium.pageCount,
            pages: pdfium.pages,
          );
        }
      } finally {
        if (!ownershipTransferred) {
          PqCrypto.zeroize(bytes);
        }
      }
    }

    // 3. Cross-platform RAM-only CBR (RAR/RAR5) & CB7 (7z) via libarchive FFI
    if (!(Platform.isIOS || Platform.isMacOS) &&
        TamalockArchiveFfi.isAvailable) {
      final totalSize = await _requireStore.readItemPlaintextSize(
        boxId: boxId,
        itemId: itemId,
      );
      if (totalSize > TamalockArchiveFfi.maxArchiveBytes) {
        throw const VaultCryptoException(
          'corrupted_container',
          'Comic archive exceeds maximum safe size (256 MiB).',
        );
      }
      final archiveBytes = await _requireStore.readItemBytes(
        boxId: boxId,
        itemId: itemId,
        maxPlaintextBytes: TamalockArchiveFfi.maxArchiveBytes,
      );
      final List<InMemoryArchivePage>? pages;
      try {
        if (!_requireStore.isUnlocked(boxId)) {
          throw VaultCryptoException('box_locked', 'Box $boxId is locked.');
        }
        pages = await Isolate.run(() {
          try {
            return TamalockArchiveFfi.tryLoad()?.extractImagePages(archiveBytes);
          } finally {
            PqCrypto.zeroize(archiveBytes);
          }
        });
      } finally {
        PqCrypto.zeroize(archiveBytes);
      }
      if (pages != null) {
        if (!_requireStore.isUnlocked(boxId)) {
          _zeroizeArchivePages(pages);
          throw VaultCryptoException('box_locked', 'Box $boxId is locked.');
        }
        final sid = 'ffi-arc-${++_ffiArchiveSeq}';
        _ffiArchiveSessions[sid] = (boxId: boxId, pages: pages);
        return ComicSessionManifest(
          sessionId: sid,
          title: rec?.name.replaceAll(RegExp(r'\.[^.]+$'), '') ?? 'Comic',
          format: ext.toUpperCase(),
          pageCount: pages.length,
          pages: [
            for (var i = 0; i < pages.length; i++)
              ComicPageEntry(index: i, name: pages[i].name),
          ],
        );
      }
    }

    // 4. Fallback to native platform bridge for Apple Swift CBR / CB7
    final manifest = await _bridge.openComicSession(
      boxId: boxId,
      itemId: itemId,
    );
    if (!_requireStore.isUnlocked(boxId)) {
      await _bridge.closeComicSession(manifest.sessionId);
      throw VaultCryptoException('box_locked', 'Box $boxId is locked.');
    }
    _nativeComicSessionBoxIds[manifest.sessionId] = boxId;
    return manifest;
  }

  @override
  Future<Uint8List> readComicPage({
    required String sessionId,
    required int pageIndex,
  }) async {
    final cbz = _cbzSessions[sessionId];
    if (cbz != null) {
      final raw = await cbz.reader.readPageBytes(pageIndex);
      return CrossPlatformImageDecoder.normalizeForFlutter(raw);
    }
    final pdfium = _pdfiumSessions[sessionId];
    if (pdfium != null) {
      final data = await pdfium.reader.renderPagePng(pageIndex);
      if (data == null) {
        throw StateError('Failed to render PDF page $pageIndex.');
      }
      return data;
    }
    final ffiArc = _ffiArchiveSessions[sessionId];
    if (ffiArc != null) {
      if (pageIndex < 0 || pageIndex >= ffiArc.pages.length) {
        throw RangeError.index(pageIndex, ffiArc.pages, 'pageIndex');
      }
      final raw = ffiArc.pages[pageIndex].bytes;
      final normalized = await CrossPlatformImageDecoder.normalizeForFlutter(
        raw,
      );
      return identical(normalized, raw)
          ? Uint8List.fromList(normalized)
          : normalized;
    }
    if (_pdfSessionBoxIds.containsKey(sessionId)) {
      final data = await _bridge.pdfRenderPage(
        sessionId: sessionId,
        pageIndex: pageIndex,
      );
      if (data == null) {
        throw StateError('Failed to render PDF page $pageIndex.');
      }
      return data;
    }
    return _bridge.readComicPage(sessionId: sessionId, pageIndex: pageIndex);
  }

  @override
  Future<void> closeComicSession(String sessionId) async {
    if (_cbzSessions.remove(sessionId) != null) return;
    final pdfium = _pdfiumSessions.remove(sessionId);
    if (pdfium != null) {
      await pdfium.reader.close();
      return;
    }
    final ffiArc = _ffiArchiveSessions.remove(sessionId);
    if (ffiArc != null) {
      _zeroizeArchivePages(ffiArc.pages);
      return;
    }
    if (_pdfSessionBoxIds.remove(sessionId) != null) {
      await _bridge.pdfClose(sessionId);
      return;
    }
    _nativeComicSessionBoxIds.remove(sessionId);
    await _bridge.closeComicSession(sessionId);
  }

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
    final rec = session.index.itemById(itemId)!;
    _bumpMetadataRevision(boxId);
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
    _bumpMetadataRevision(boxId);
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
      createdAt: session?.header.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      updatedAt: session?.header.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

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
      createdAt: DateTime.fromMillisecondsSinceEpoch(rec.createdAtMs, isUtc: true),
      width: rec.width,
      height: rec.height,
      durationSeconds: rec.durationSeconds,
      hasThumbnail: rec.hasThumbnail,
      hasTrickplay: rec.hasTrickplay,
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
    _stopAllMetaWatchers();
    _cbzSessions.clear();
    final ffiEntries = _ffiArchiveSessions.values.toList(growable: false);
    _ffiArchiveSessions.clear();
    for (final entry in ffiEntries) {
      _zeroizeArchivePages(entry.pages);
    }
    final pdfiumEntries = _pdfiumSessions.values.toList(growable: false);
    _pdfiumSessions.clear();
    for (final entry in pdfiumEntries) {
      unawaited(entry.reader.close());
    }
    final pdfIds = _pdfSessionBoxIds.keys.toList(growable: false);
    _pdfSessionBoxIds.clear();
    for (final sid in pdfIds) {
      unawaited(_bridge.pdfClose(sid));
    }
    final nativeIds = _nativeComicSessionBoxIds.keys.toList(growable: false);
    _nativeComicSessionBoxIds.clear();
    for (final sid in nativeIds) {
      unawaited(_bridge.closeComicSession(sid));
    }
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
