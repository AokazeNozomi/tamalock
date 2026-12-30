import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../crypto/pq_crypto.dart';
import '../crypto/vault_manifest.dart';
import '../crypto/vault_uuid.dart';
import '../models/vault_models.dart';
import '../vault/metadata_log.dart';
import '../vault/vault_index.dart';
import 'box_lock_coordinator.dart';
import 'bundle_paths.dart';
import 'vault_key_slot_manager.dart';

/// Handles `.tamalock` v2 box discovery, creation, unlock/lock lifecycle,
/// password rotation, biometric slots, renaming, storage relocation, import,
/// and deletion.
final class BoxLifecycleStore {
  BoxLifecycleStore({
    required this.coordinator,
    required this.keySlots,
    this.defaultArgon2Params = const Argon2idParams(),
  });

  final BoxLockCoordinator coordinator;
  final VaultKeySlotManager keySlots;
  final Argon2idParams defaultArgon2Params;

  BundlePaths get _paths => coordinator.paths;

  /// Discovers all valid `.tamalock` v2 manifests across local and synced roots.
  Future<List<VaultManifestV2>> listManifests() async {
    final seen = <String>{};
    final out = <VaultManifestV2>[];
    for (final root in _paths.searchRoots) {
      if (!await root.exists()) continue;
      await for (final entity in root.list(followLinks: false)) {
        if (entity is! Directory || !entity.path.endsWith('.tamalock')) {
          continue;
        }
        final dirName = p
            .basename(entity.path)
            .replaceFirst(RegExp(r'\.tamalock$'), '')
            .toLowerCase();
        final mf = _paths.manifestFile(entity);
        try {
          final manifest = VaultManifestV2.decodeBytes(
            await BundlePaths.readManifestBytesBounded(mf),
          );
          if (manifest.boxId.toLowerCase() != dirName) continue;
          if (seen.add(manifest.boxId)) out.add(manifest);
        } on FormatException {
          // Skip corrupt or partially-synced manifest files.
        } on VaultCryptoException {
          // Skip incompatible, missing, symlinked, or oversized manifest files.
        } on TypeError {
          // Skip structurally malformed manifest files.
        }
      }
    }
    return out;
  }

  Future<UnlockedBoxSession> createBox({
    required String name,
    String? password,
    bool enableBiometricPq = false,
    StorageMode storageLocation = StorageMode.local,
    Argon2idParams? argon2Params,
  }) async {
    if (name.trim().isEmpty) {
      throw const VaultCryptoException(
        'invalid_argument',
        'Box name cannot be empty.',
      );
    }
    final hasPassword = password != null && password.isNotEmpty;
    if (!hasPassword && !enableBiometricPq) {
      throw const VaultCryptoException(
        'invalid_argument',
        'Box must have a password or biometric unlock enabled.',
      );
    }
    final boxId = VaultUuid.generateV4();
    final startGlobalEpoch = coordinator.globalLockEpoch;
    final masterKey = PqCrypto.generateMasterKey();
    final now = DateTime.now().toUtc();
    final header = DecryptedBoxHeader(
      name: name.trim(),
      storageLocation: storageLocation.wireValue,
      createdAt: now,
      updatedAt: now,
    );

    final slots = <VaultKeySlot>[];
    try {
      if (hasPassword) {
        slots.add(
          await keySlots.buildPasswordSlot(
            boxId: boxId,
            masterKey: masterKey,
            password: password,
            params: argon2Params ?? defaultArgon2Params,
          ),
        );
      }
      if (enableBiometricPq) {
        slots.add(
          await keySlots.buildBiometricPqSlot(
            boxId: boxId,
            masterKey: masterKey,
          ),
        );
      }

      final sealedHeader = await VaultManifestV2.sealHeader(
        header: header,
        masterKey: masterKey,
        boxId: boxId,
      );
      final manifest = VaultManifestV2(
        boxId: boxId,
        slots: slots,
        encryptedHeader: sealedHeader,
      );

      final dir = _paths.bundleDir(boxId, storageLocation: storageLocation);
      if (coordinator.globalLockEpoch != startGlobalEpoch ||
          coordinator.boxLockEpoch(boxId) != 0) {
        throw VaultCryptoException(
          'box_locked',
          'Box $boxId locked during creation.',
        );
      }
      var dirCreated = false;
      try {
        await _paths.ensureBundleStructure(dir);
        dirCreated = true;
        await BundlePaths.atomicWrite(
          _paths.manifestFile(dir),
          manifest.encodeBytes(),
        );
        await coordinator.metadataStore.writeInitialLog(
          bundleDir: dir,
          boxId: boxId,
          masterKey: masterKey,
        );

        final session = UnlockedBoxSession(
          boxId: boxId,
          bundleDir: dir,
          masterKey: masterKey,
          manifest: manifest,
          header: header,
          localOps: <VaultMetaOp>[],
          clock: HlcClock(deviceId: coordinator.deviceId),
          index: VaultIndexInMemory(),
          thumbCache: RamThumbnailLruCache(
            maxBytes: coordinator.thumbCacheMaxBytes,
          ),
        );
        if (coordinator.globalLockEpoch != startGlobalEpoch ||
            coordinator.boxLockEpoch(boxId) != 0) {
          session.wipeAndDispose();
          throw VaultCryptoException(
            'box_locked',
            'Box $boxId locked during creation.',
          );
        }
        coordinator.registerUnlockedSession(session);
        return session;
      } catch (_) {
        if (dirCreated && await dir.exists()) {
          try {
            await dir.delete(recursive: true);
          } catch (_) {}
        }
        rethrow;
      }
    } catch (_) {
      PqCrypto.zeroize(masterKey);
      if (slots.isNotEmpty) {
        await keySlots.deleteBiometricSeeds(boxId, slots);
      }
      rethrow;
    }
  }

  Future<UnlockedBoxSession> unlockWithPassword({
    required String boxId,
    required String password,
  }) async {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    final startGlobal = coordinator.globalLockEpoch;
    final startBox = coordinator.boxLockEpoch(safeId);
    final (dir, manifest) = await keySlots.loadManifestOrThrow(safeId);
    final mk = await manifest.unlockWithPassword(password);
    return _openUnlockedSession(
      dir: dir,
      manifest: manifest,
      masterKey: mk,
      expectedGlobalEpoch: startGlobal,
      expectedBoxEpoch: startBox,
    );
  }

  Future<UnlockedBoxSession> unlockWithBiometric({
    required String boxId,
    String reason = 'Unlock Tamalock',
  }) async {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    final startGlobal = coordinator.globalLockEpoch;
    final startBox = coordinator.boxLockEpoch(safeId);
    final (dir, manifest) = await keySlots.loadManifestOrThrow(safeId);
    final mk = await keySlots.unwrapBiometricPqSlot(
      manifest: manifest,
      reason: reason,
    );
    return _openUnlockedSession(
      dir: dir,
      manifest: manifest,
      masterKey: mk,
      expectedGlobalEpoch: startGlobal,
      expectedBoxEpoch: startBox,
    );
  }

  Future<void> syncMetadataLogs(String boxId) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return coordinator.withBoxLock(safeId, () async {
      final session = coordinator.requireUnlocked(safeId);
      coordinator.requireActiveSession(session);
      final keyCopy = Uint8List.fromList(session.masterKey);
      try {
        final syncedOps = await coordinator.metadataStore.syncIntoIndex(
          bundleDir: session.bundleDir,
          boxId: session.boxId,
          masterKey: keyCopy,
          clock: session.clock,
          index: session.index,
        );
        coordinator.requireActiveSession(session);
        session.localOps = syncedOps;
      } finally {
        PqCrypto.zeroize(keyCopy);
      }
    });
  }

  /// Instant password rotation: re-wraps the existing Master Key in a fresh
  /// Argon2id slot without touching `.tmi` media blobs.
  Future<void> changePassword({
    required String boxId,
    required String currentPassword,
    required String newPassword,
    Argon2idParams? argon2Params,
  }) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return coordinator.withBoxLock(safeId, () async {
      final session = coordinator.requireUnlocked(safeId);
      final verifiedMk = await session.manifest.unlockWithPassword(
        currentPassword,
      );
      PqCrypto.zeroize(verifiedMk);
      coordinator.requireActiveSession(session);

      final keyCopy = Uint8List.fromList(session.masterKey);
      final VaultKeySlot newSlot;
      try {
        newSlot = await keySlots.buildPasswordSlot(
          boxId: session.boxId,
          masterKey: keyCopy,
          password: newPassword,
          params: argon2Params ?? defaultArgon2Params,
        );
      } finally {
        PqCrypto.zeroize(keyCopy);
      }
      coordinator.requireActiveSession(session);
      final updatedSlots = [
        newSlot,
        ...session.manifest.slots.where(
          (s) => s.kind != VaultKeySlotKind.password,
        ),
      ];
      await _persistManifestUpdateUnlocked(
        session,
        slots: updatedSlots,
        header: session.header.copyWith(updatedAt: DateTime.now().toUtc()),
      );
    });
  }

  Future<void> setBiometricEnabled({
    required String boxId,
    required bool enabled,
  }) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return coordinator.withBoxLock(safeId, () async {
      final session = coordinator.requireUnlocked(safeId);
      final updatedSlots = List<VaultKeySlot>.from(session.manifest.slots);
      List<VaultKeySlot> removedBiometricSlots = const [];
      if (enabled) {
        if (!session.manifest.hasBiometricPqSlot) {
          coordinator.requireActiveSession(session);
          final keyCopy = Uint8List.fromList(session.masterKey);
          final VaultKeySlot newSlot;
          try {
            newSlot = await keySlots.buildBiometricPqSlot(
              boxId: session.boxId,
              masterKey: keyCopy,
            );
          } finally {
            PqCrypto.zeroize(keyCopy);
          }
          if (!coordinator.isSessionCurrent(session)) {
            await keySlots.deleteBiometricSeeds(session.boxId, [newSlot]);
            throw VaultCryptoException(
              'box_locked',
              'Box ${session.boxId} is locked.',
            );
          }
          updatedSlots.add(newSlot);
        }
      } else {
        if (!session.manifest.hasPasswordSlot) {
          throw const VaultCryptoException(
            'invalid_argument',
            'Cannot disable biometric unlock on a box with no password slot.',
          );
        }
        removedBiometricSlots = updatedSlots
            .where((s) => s.kind == VaultKeySlotKind.hybridPqBiometric)
            .toList(growable: false);
        updatedSlots.removeWhere(
          (s) => s.kind == VaultKeySlotKind.hybridPqBiometric,
        );
      }
      await _persistManifestUpdateUnlocked(session, slots: updatedSlots);
      // Delete hardware Keychain seeds strictly after manifest persistence so
      // a lock/write failure cannot orphan manifest slots without seeds.
      if (removedBiometricSlots.isNotEmpty) {
        await keySlots.deleteBiometricSeeds(
          session.boxId,
          removedBiometricSlots,
        );
      }
    });
  }

  Future<DecryptedBoxHeader> renameBox({
    required String boxId,
    required String newName,
  }) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return coordinator.withBoxLock(safeId, () async {
      final session = coordinator.requireUnlocked(safeId);
      final updated = session.header.copyWith(
        name: newName.trim(),
        updatedAt: DateTime.now().toUtc(),
      );
      await _persistManifestUpdateUnlocked(session, header: updated);
      return updated;
    });
  }

  Future<DecryptedBoxHeader> setBoxStorageLocation({
    required String boxId,
    required StorageMode storageLocation,
  }) {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    return coordinator.withExclusiveBundleDir(
      safeId,
      () => coordinator.withBoxLock(safeId, () async {
        final session = coordinator.requireUnlocked(safeId);
        final destDir = _paths.bundleDir(
          session.boxId,
          storageLocation: storageLocation,
        );
        final updated = session.header.copyWith(
          storageLocation: storageLocation.wireValue,
          updatedAt: DateTime.now().toUtc(),
        );
        if (session.bundleDir.path != destDir.path) {
          if (await destDir.exists() ||
              await FileSystemEntity.isLink(destDir.path)) {
            throw const VaultCryptoException(
              'box_already_exists',
              'Destination box directory already exists.',
            );
          }
          await BundlePaths.copyBundleWithoutSymlinks(
            session.bundleDir,
            destDir,
          );
          if (!coordinator.isSessionCurrent(session)) {
            if (await destDir.exists()) await destDir.delete(recursive: true);
            throw VaultCryptoException(
              'box_locked',
              'Box ${session.boxId} is locked.',
            );
          }
          // Persist updated manifest into destDir before switching bundleDir
          // and deleting oldDir so rollback preserves oldDir intact.
          final VaultManifestV2 persistedManifest;
          try {
            persistedManifest = await keySlots.persistManifest(
              bundleDir: destDir,
              currentManifest: session.manifest,
              masterKey: session.masterKey,
              resealedHeader: updated,
              assertActive: () => coordinator.requireActiveSession(session),
            );
            coordinator.requireActiveSession(session);
          } catch (_) {
            if (await destDir.exists()) {
              try {
                await destDir.delete(recursive: true);
              } catch (_) {}
            }
            rethrow;
          }
          session.revokeRangeReaders();
          final oldDir = session.bundleDir;
          session.bundleDir = destDir;
          session.manifest = persistedManifest;
          session.header = updated;
          if (await oldDir.exists()) {
            await oldDir.delete(recursive: true);
          }
          return updated;
        }
        coordinator.requireActiveSession(session);
        await _persistManifestUpdateUnlocked(session, header: updated);
        return updated;
      }),
    );
  }

  /// Computes total on-disk encrypted size of a `.tamalock` bundle in bytes.
  Future<int> bundleSizeBytes(String boxId) async {
    final dir = await _paths.locateBundleDir(boxId);
    if (dir == null || !await dir.exists()) return 0;
    var total = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }

  Future<VaultManifestV2> openExistingBox({
    required Directory sourceBundleDir,
    StorageMode storageLocation = StorageMode.local,
  }) async {
    if (await FileSystemEntity.isLink(sourceBundleDir.path)) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Refusing to import symlinked bundle.',
      );
    }
    final mf = _paths.manifestFile(sourceBundleDir);
    final manifest = VaultManifestV2.decodeBytes(
      await BundlePaths.readManifestBytesBounded(mf),
    );
    final destDir = _paths.bundleDir(
      manifest.boxId,
      storageLocation: storageLocation,
    );
    if (await destDir.exists() ||
        await _paths.locateBundleDir(manifest.boxId) != null) {
      throw VaultCryptoException(
        'box_already_exists',
        'A box with ID ${manifest.boxId} already exists.',
      );
    }
    await BundlePaths.copyBundleWithoutSymlinks(sourceBundleDir, destDir);
    return manifest;
  }

  Future<void> deleteBox(String boxId) async {
    final safeId = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    coordinator.lockBox(safeId);
    await coordinator.withExclusiveBundleDir(
      safeId,
      () => coordinator.withBoxLock(safeId, () async {
        final dir = await _paths.locateBundleDir(safeId);
        if (dir == null) return;
        final mf = _paths.manifestFile(dir);
        try {
          final manifest = VaultManifestV2.decodeBytes(
            await BundlePaths.readManifestBytesBounded(mf),
          );
          await keySlots.deleteBiometricSeeds(safeId, manifest.slots);
        } on FormatException {
          // Proceed with deleting corrupt directory.
        } on VaultCryptoException {
          // Proceed with deleting incompatible/missing/oversized directory.
        }
        await dir.delete(recursive: true);
      }),
    );
  }

  Future<void> _persistManifestUpdateUnlocked(
    UnlockedBoxSession session, {
    List<VaultKeySlot>? slots,
    DecryptedBoxHeader? header,
  }) async {
    coordinator.requireActiveSession(session);
    final updated = await keySlots.persistManifest(
      bundleDir: session.bundleDir,
      currentManifest: session.manifest,
      masterKey: session.masterKey,
      slots: slots,
      resealedHeader: header,
      assertActive: () => coordinator.requireActiveSession(session),
    );
    coordinator.requireActiveSession(session);
    session.manifest = updated;
    if (header != null) session.header = header;
  }

  Future<UnlockedBoxSession> _openUnlockedSession({
    required Directory dir,
    required VaultManifestV2 manifest,
    required Uint8List masterKey,
    int? expectedGlobalEpoch,
    int? expectedBoxEpoch,
  }) async {
    if ((expectedGlobalEpoch != null &&
            coordinator.globalLockEpoch != expectedGlobalEpoch) ||
        (expectedBoxEpoch != null &&
            coordinator.boxLockEpoch(manifest.boxId) != expectedBoxEpoch)) {
      PqCrypto.zeroize(masterKey);
      throw VaultCryptoException(
        'box_locked',
        'Box ${manifest.boxId} was locked while unlocking.',
      );
    }

    try {
      final header = await manifest.decryptHeader(masterKey);
      final clock = HlcClock(deviceId: coordinator.deviceId);
      final index = VaultIndexInMemory();
      final localOps = await coordinator.metadataStore.syncIntoIndex(
        bundleDir: dir,
        boxId: manifest.boxId,
        masterKey: masterKey,
        clock: clock,
        index: index,
      );
      if ((expectedGlobalEpoch != null &&
              coordinator.globalLockEpoch != expectedGlobalEpoch) ||
          (expectedBoxEpoch != null &&
              coordinator.boxLockEpoch(manifest.boxId) != expectedBoxEpoch)) {
        index.wipe();
        PqCrypto.zeroize(masterKey);
        throw VaultCryptoException(
          'box_locked',
          'Box ${manifest.boxId} was locked while unlocking.',
        );
      }

      final session = UnlockedBoxSession(
        boxId: manifest.boxId,
        bundleDir: dir,
        masterKey: masterKey,
        manifest: manifest,
        header: header,
        localOps: localOps,
        clock: clock,
        index: index,
        thumbCache: RamThumbnailLruCache(
          maxBytes: coordinator.thumbCacheMaxBytes,
        ),
      );
      coordinator.registerUnlockedSession(session);
      return session;
    } catch (_) {
      PqCrypto.zeroize(masterKey);
      rethrow;
    }
  }
}
