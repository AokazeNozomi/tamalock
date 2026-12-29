import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../app/error_formatter.dart';
import '../../app/i18n/strings.g.dart';
import '../../core/crypto/pq_crypto.dart';
import '../../core/models/vault_models.dart';
import '../../core/storage/export_filename_sanitizer.dart';
import '../../core/storage/tamalock_bundle_store.dart';
import '../../platform/tamalock_platform_bridge.dart';
import 'box_catalog_model.dart';
import 'comic_reader_session_manager.dart';
import 'vault_metadata_sync_coordinator.dart';
import 'vault_providers.dart';
import 'vault_record_mapper.dart';

part 'box_catalog_controller.g.dart';

/// Root Riverpod controller owning the `.tamalock` v2 bundle store, unlocked
/// RAM box sessions, encrypted metadata log sync, comic reader sessions, and
/// synchronous lock-time teardown notifications via [onBoxLocking].
@Riverpod(keepAlive: true)
class BoxCatalogController extends _$BoxCatalogController {
  final StreamController<String?> _boxLockingController =
      StreamController<String?>.broadcast(sync: true);
  final Map<String, String> _cachedBoxLabels = {};

  TamalockBundleStore? _store;
  PlatformVaultEnvironment? _environment;
  late ComicReaderSessionManager _comicSessions;
  late VaultMetadataSyncCoordinator _metaSync;

  /// Synchronous broadcast stream emitting the locked `boxId` (or `null` for
  /// `lockAllBoxes`) **before** master keys and indexes are wiped so media
  /// loopback servers, audio playback, transfers, imports, and drag sessions
  /// abort instantaneously.
  Stream<String?> get onBoxLocking => _boxLockingController.stream;

  TamalockBundleStore? get storeOrNull => _store;

  TamalockBundleStore get requireStore {
    final s = _store;
    if (s == null) {
      throw StateError('BoxCatalogController must be initialized before use.');
    }
    return s;
  }

  ComicReaderSessionManager get comicSessions => _comicSessions;

  @override
  BoxCatalogState build() {
    final bridge = ref.read(platformBridgeProvider);
    final hasStoreOverride = ref.read(vaultStoreOverrideProvider) != null;
    _comicSessions = ComicReaderSessionManager(bridge: bridge);
    _metaSync = VaultMetadataSyncCoordinator(
      getStore: () => _store,
      bridge: bridge,
      getBoxes: () => state.boxes,
      onExternalLock: lockBox,
      onBoxesChanged: refreshBoxes,
      onMetadataRevisionBumped: bumpMetadataRevision,
    );
    ref.onDispose(() {
      _metaSync.dispose();
      _comicSessions.dispose();
      if (!hasStoreOverride) {
        bridge.setVaultStateChangedHandler(null);
      }
      unawaited(_boxLockingController.close());
    });
    return const BoxCatalogState();
  }

  void bumpMetadataRevision(String boxId) {
    if (!ref.mounted) return;
    final key = boxId.toLowerCase();
    final next = Map<String, int>.from(state.metadataRevisions);
    next[key] = (next[key] ?? 0) + 1;
    state = state.copyWith(
      metadataRevisions: Map<String, int>.unmodifiable(next),
    );
  }

  Future<void> initialize({
    String? initialSyncedFolderPath,
    bool syncedFolderDisabled = false,
  }) async {
    final storeOverride = ref.read(vaultStoreOverrideProvider);
    final capsOverride = ref.read(initialCapabilitiesOverrideProvider);
    final bridge = ref.read(platformBridgeProvider);
    final labelStore = ref.read(boxLabelStoreProvider);
    try {
      if (storeOverride != null) {
        _store = storeOverride;
        final caps =
            capsOverride ??
            VaultCapabilities(
              biometryKind: BiometryKind.faceID,
              isICloudAvailable: storeOverride.paths.iCloudRootDir != null,
            );
        if (ref.mounted) {
          state = state.copyWith(capabilities: caps, errorMessage: null);
        }
      } else {
        final env = await bridge.getEnvironment();
        if (!ref.mounted) return;
        _environment = env;
        final isExplicitlyDisabled =
            !env.isICloudAvailable &&
            (syncedFolderDisabled || initialSyncedFolderPath == '');
        final configuredSynced =
            (!isExplicitlyDisabled &&
                initialSyncedFolderPath != null &&
                initialSyncedFolderPath.trim().isNotEmpty)
            ? initialSyncedFolderPath.trim()
            : null;
        final syncedDir = env.isICloudAvailable
            ? env.iCloudBoxesDir
            : (isExplicitlyDisabled
                  ? null
                  : (configuredSynced != null
                        ? Directory(configuredSynced)
                        : env.effectiveSyncedRootDir));
        final caps =
            capsOverride ??
            env.toCapabilities(
              configuredSyncedFolderPath: isExplicitlyDisabled
                  ? ''
                  : syncedDir?.path,
            );
        _store = TamalockBundleStore(
          localRootDir: env.localBoxesDir,
          syncedRootDir: syncedDir,
          deviceId: env.deviceId,
          biometricStore: PlatformBiometricPqSeedStore(bridge),
        );
        state = state.copyWith(capabilities: caps, errorMessage: null);
      }

      if (storeOverride == null) {
        final loadedLabels = await labelStore.load();
        if (!ref.mounted) return;
        _cachedBoxLabels
          ..clear()
          ..addAll(loadedLabels.labels);
      }
      await refreshBoxes();
      if (!ref.mounted) return;
      if (storeOverride == null) {
        bridge.setVaultStateChangedHandler(() {
          unawaited(syncUnlockedBoxes().catchError((Object _) {}));
        });
      }
    } catch (e) {
      if (ref.mounted) {
        state = state.copyWith(errorMessage: VaultErrorFormatter.format(e));
      }
    } finally {
      if (ref.mounted) {
        state = state.copyWith(isInitialized: true);
      }
    }
  }

  Future<void> refreshBoxes() async {
    final store = requireStore;
    final storeOverride = ref.read(vaultStoreOverrideProvider);
    final labelStore = ref.read(boxLabelStoreProvider);
    final bridge = ref.read(platformBridgeProvider);
    final manifests = await store.listManifests();
    if (!ref.mounted) return;

    final out = <BoxSummary>[];
    final caps = state.capabilities;
    for (final manifest in manifests) {
      final unlocked = store.isUnlocked(manifest.boxId)
          ? store.requireUnlocked(manifest.boxId)
          : null;
      if (unlocked != null) {
        final key = manifest.boxId.toLowerCase();
        if (_cachedBoxLabels[key] != unlocked.header.name) {
          _cachedBoxLabels[key] = unlocked.header.name;
          if (storeOverride == null) {
            await labelStore.setLabel(manifest.boxId, unlocked.header.name);
            if (!ref.mounted) return;
          }
        }
      }
      final dir =
          unlocked?.bundleDir ??
          await store.paths.locateBundleDir(manifest.boxId);
      if (!ref.mounted) return;
      final syncedRoot = store.paths.syncedRootDir;
      final isSynced =
          dir != null &&
          syncedRoot != null &&
          ExportFilenameSanitizer.isPathInsideRoot(dir.path, syncedRoot.path);
      final syncedFallbackMode = caps.cloudSyncKind == CloudSyncKind.icloud
          ? StorageMode.icloud
          : StorageMode.syncedFolder;
      out.add(
        VaultRecordMapper.summaryFromManifest(
          manifest,
          session: unlocked,
          fallbackMode: isSynced ? syncedFallbackMode : StorageMode.local,
          cachedBoxLabels: _cachedBoxLabels,
        ),
      );
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    state = state.copyWith(
      boxes: List<BoxSummary>.unmodifiable(out),
      errorMessage: null,
    );
    await bridge.syncDomains([for (final b in out) (id: b.id, name: b.name)]);
  }

  Future<void> syncUnlockedBoxes() => _metaSync.syncAll();

  Future<String?> pickAndConfigureSyncedFolder() async {
    final picked = await ref.read(platformBridgeProvider).pickSyncedFolder();
    if (picked == null || picked.trim().isEmpty) return null;
    await setSyncedFolderPath(picked);
    return picked.trim();
  }

  Future<void> setSyncedFolderPath(String? path) async {
    final store = _store;
    if (store == null) return;
    final caps = state.capabilities;
    if (caps.cloudSyncKind == CloudSyncKind.icloud &&
        !caps.supportsSyncedFolderConfig) {
      return;
    }
    final normalized = (path != null && path.trim().isNotEmpty)
        ? path.trim()
        : null;
    store.updateSyncedRootDir(
      normalized != null ? Directory(normalized) : null,
    );
    final env = _environment;
    final nextCaps = env != null
        ? env.toCapabilities(configuredSyncedFolderPath: normalized ?? '')
        : VaultCapabilities(
            biometryKind: caps.biometryKind,
            isICloudAvailable: caps.isICloudAvailable,
            cloudSyncKind: normalized != null
                ? CloudSyncKind.syncedFolder
                : CloudSyncKind.none,
            syncedFolderPath: normalized,
            supportsSyncedFolderConfig: caps.supportsSyncedFolderConfig,
            supportsPhotoLibrary: caps.supportsPhotoLibrary,
            supportsCamera: caps.supportsCamera,
            supportsDeletePhotoOriginals: caps.supportsDeletePhotoOriginals,
            supportsFoldPostures: caps.supportsFoldPostures,
            supportsScreenCaptureBlock: caps.supportsScreenCaptureBlock,
            supportsVisionOverlay: caps.supportsVisionOverlay,
            supportsNativePageLift: caps.supportsNativePageLift,
          );
    if (ref.mounted) {
      state = state.copyWith(capabilities: nextCaps);
    }
    await refreshBoxes();
  }

  Future<BoxSummary> createBox({
    required String name,
    required UnlockPolicy unlockPolicy,
    StorageMode storageMode = StorageMode.local,
    String? password,
  }) async {
    final store = requireStore;
    final session = await store.createBox(
      name: name,
      password: unlockPolicy.usesPassword ? password : null,
      enableBiometricPq: unlockPolicy.usesBiometric,
      storageLocation: storageMode.wireValue,
    );
    await _syncSessionUnlockSafely(store, session);
    _metaSync.watch(session);
    await refreshBoxes();
    return state.findBox(session.boxId) ??
        VaultRecordMapper.summaryFromManifest(
          session.manifest,
          session: session,
          fallbackMode: storageMode,
          cachedBoxLabels: _cachedBoxLabels,
        );
  }

  Future<BoxSummary> unlockBox({
    required String boxId,
    String? password,
    bool useBiometric = false,
  }) async {
    final store = requireStore;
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
    final updated = state.findBox(session.boxId);
    if (updated == null) {
      throw VaultCryptoException(
        'not_found',
        t.vault.errors.boxRemovedDuringUnlock(boxId: session.boxId),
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
    final bridge = ref.read(platformBridgeProvider);
    final keyCopy = Uint8List.fromList(session.masterKey);
    final boxName = session.header.name;
    try {
      await bridge.syncSessionUnlock(
        boxId: session.boxId,
        boxName: boxName,
        masterKeyBytes: keyCopy,
      );
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
    if (session.isDisposed || !store.isUnlocked(session.boxId)) {
      await bridge.syncSessionLock(boxId: session.boxId, boxName: boxName);
      throw VaultCryptoException(
        'box_locked',
        'Box ${session.boxId} locked during unlock.',
      );
    }
  }

  /// Synchronously aborts active work/media/drags, evicts render caches, wipes
  /// RAM keys/indexes, and flips catalog state **before** any async disk or
  /// native IPC work.
  Future<void> lockBox(String boxId) async {
    final store = requireStore;
    final name = state.findBox(boxId)?.name ?? t.app.common.boxFallback;
    _boxLockingController.add(boxId);
    ref.read(renderCacheEvictorProvider)();
    store.lockBox(boxId);
    if (ref.mounted) {
      state = state.copyWith(
        boxes: List<BoxSummary>.unmodifiable([
          for (final b in state.boxes)
            if (b.id == boxId)
              b.copyWith(isUnlocked: false, itemCount: null)
            else
              b,
        ]),
      );
    }
    _metaSync.stop(boxId);
    await _comicSessions.closeForBox(boxId);
    await ref
        .read(platformBridgeProvider)
        .syncSessionLock(boxId: boxId, boxName: name);
    if (ref.mounted) {
      await refreshBoxes();
    }
  }

  /// Synchronously aborts all active work/media/drags, evicts render caches,
  /// wipes all RAM keys/indexes, and flips catalog state **before** any async
  /// disk or native IPC work.
  Future<void> lockAllBoxes() async {
    final store = requireStore;
    final descriptors = [for (final b in state.boxes) (id: b.id, name: b.name)];
    _boxLockingController.add(null);
    ref.read(renderCacheEvictorProvider)();
    store.lockAllBoxes();
    if (ref.mounted) {
      state = state.copyWith(
        boxes: List<BoxSummary>.unmodifiable([
          for (final b in state.boxes)
            b.copyWith(isUnlocked: false, itemCount: null),
        ]),
      );
    }
    _metaSync.stopAll();
    await _comicSessions.closeAll();
    await ref.read(platformBridgeProvider).syncSessionLockAll(descriptors);
    if (ref.mounted) {
      await refreshBoxes();
    }
  }

  Future<BoxSummary> renameBox({
    required String boxId,
    required String name,
  }) async {
    await requireStore.renameBox(boxId: boxId, newName: name);
    await refreshBoxes();
    final updated = state.findBox(boxId);
    if (updated == null) {
      throw VaultCryptoException(
        'not_found',
        t.vault.errors.boxNotFound(boxId: boxId),
      );
    }
    return updated;
  }

  Future<BoxSummary> setBoxStorageMode({
    required String boxId,
    required StorageMode storageMode,
  }) async {
    final store = requireStore;
    await store.setBoxStorageLocation(
      boxId: boxId,
      storageLocation: storageMode.wireValue,
    );
    if (store.isUnlocked(boxId)) {
      _metaSync.watch(store.requireUnlocked(boxId));
    }
    await refreshBoxes();
    final updated = state.findBox(boxId);
    if (updated == null) {
      throw VaultCryptoException(
        'not_found',
        t.vault.errors.boxNotFound(boxId: boxId),
      );
    }
    return updated;
  }

  Future<void> changePassword({
    required String boxId,
    required String currentPassword,
    required String newPassword,
  }) async {
    await requireStore.changePassword(
      boxId: boxId,
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
    await refreshBoxes();
  }

  Future<BoxSummary> setBiometricEnabled({
    required String boxId,
    required bool enabled,
  }) async {
    await requireStore.setBiometricEnabled(boxId: boxId, enabled: enabled);
    await refreshBoxes();
    final updated = state.findBox(boxId);
    if (updated == null) {
      throw VaultCryptoException(
        'not_found',
        t.vault.errors.boxNotFound(boxId: boxId),
      );
    }
    return updated;
  }

  Future<int> boxSizeBytes(String boxId) => requireStore.bundleSizeBytes(boxId);

  Future<bool> exportBoxArchive({
    required String boxId,
    required String boxName,
  }) async {
    final store = requireStore;
    final dir = await store.paths.locateBundleDir(boxId);
    if (dir == null) return false;
    return ref
        .read(platformBridgeProvider)
        .exportBundle(
          sourcePath: dir.path,
          suggestedName: boxName,
          authorizedSyncedRoot: store.paths.syncedRootDir?.path,
        );
  }

  Future<BoxSummary?> importBoxArchive() async {
    final bridge = ref.read(platformBridgeProvider);
    final pickedPath = await bridge.pickBundle();
    if (pickedPath == null) return null;
    final pickedDir = Directory(pickedPath);
    try {
      final manifest = await requireStore.openExistingBox(
        sourceBundleDir: pickedDir,
      );
      await refreshBoxes();
      return state.findBox(manifest.boxId);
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

  Future<void> deleteBox(String boxId) async {
    final storeOverride = ref.read(vaultStoreOverrideProvider);
    final labelStore = ref.read(boxLabelStoreProvider);
    final name = state.findBox(boxId)?.name ?? t.app.common.boxFallback;
    _boxLockingController.add(boxId);
    ref.read(renderCacheEvictorProvider)();
    _metaSync.stop(boxId);
    await _comicSessions.closeForBox(boxId);
    await requireStore.deleteBox(boxId);
    _cachedBoxLabels.remove(boxId.toLowerCase());
    if (storeOverride == null) {
      await labelStore.deleteLabel(boxId);
    }
    await ref
        .read(platformBridgeProvider)
        .syncSessionLock(boxId: boxId, boxName: name);
    if (ref.mounted) {
      await refreshBoxes();
    }
  }
}

@riverpod
VaultCapabilities vaultCapabilities(Ref ref) =>
    ref.watch(boxCatalogControllerProvider.select((s) => s.capabilities));

@riverpod
List<BoxSummary> vaultBoxes(Ref ref) =>
    ref.watch(boxCatalogControllerProvider.select((s) => s.boxes));

@riverpod
BoxSummary? boxSummary(Ref ref, String boxId) =>
    ref.watch(boxCatalogControllerProvider.select((s) => s.findBox(boxId)));

@riverpod
bool isBoxUnlocked(Ref ref, String boxId) =>
    ref.watch(boxCatalogControllerProvider.select((s) => s.isUnlocked(boxId)));

@riverpod
bool hasAnyUnlockedBox(Ref ref) =>
    ref.watch(boxCatalogControllerProvider.select((s) => s.hasAnyUnlockedBox));

@riverpod
int boxMetadataRevision(Ref ref, String boxId) => ref.watch(
  boxCatalogControllerProvider.select((s) => s.metadataRevision(boxId)),
);
