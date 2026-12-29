import 'dart:io';
import 'dart:typed_data';

import '../crypto/pq_crypto.dart';
import '../crypto/vault_manifest.dart';
import '../crypto/vault_uuid.dart';
import 'biometric_seed_store.dart';
import 'bundle_paths.dart';

/// Encapsulates `.tamalock` v2 key-slot cryptographic wrapping/unwrapping,
/// biometric PQ seed lifecycle, and atomic `manifest.tml` persistence.
final class VaultKeySlotManager {
  const VaultKeySlotManager({
    required this.paths,
    required this.biometricStore,
  });

  final BundlePaths paths;
  final BiometricPqSeedStore biometricStore;

  Future<(Directory, VaultManifestV2)> loadManifestOrThrow(String boxId) async {
    final safeBox = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    final dir = await paths.locateBundleDir(safeBox);
    if (dir == null) {
      throw VaultCryptoException('box_not_found', 'Box $safeBox not found.');
    }
    final manifest = VaultManifestV2.decodeBytes(
      await BundlePaths.readManifestBytesBounded(paths.manifestFile(dir)),
    );
    if (manifest.boxId.toLowerCase() != safeBox) {
      throw const VaultCryptoException(
        'corrupted_container',
        'Manifest boxId does not match bundle directory.',
      );
    }
    return (dir, manifest);
  }

  static String expectedBiometricAccount(String boxId, String slotId) {
    final safeBox = VaultUuid.requireSafeId(boxId, fieldName: 'boxId');
    final safeSlot = VaultUuid.requireSafeId(slotId, fieldName: 'slotId');
    return 'box.$safeBox.pq.$safeSlot';
  }

  Future<VaultKeySlot> buildPasswordSlot({
    required String boxId,
    required Uint8List masterKey,
    required String password,
    required Argon2idParams params,
  }) async {
    final slotId = VaultUuid.generateV4();
    final salt = PqCrypto.randomBytes(PqCrypto.saltLength);
    final kek = await PqCrypto.derivePasswordKey(
      password: password,
      salt: salt,
      params: params,
    );
    try {
      final wrapped = await PqCrypto.wrapMasterKey(
        masterKey: masterKey,
        kek: kek,
        boxId: boxId,
        slotId: slotId,
      );
      return VaultKeySlot(
        slotId: slotId,
        kind: VaultKeySlotKind.password,
        salt: salt,
        wrappedMasterKey: wrapped,
        argon2Params: params,
      );
    } finally {
      PqCrypto.zeroize(kek);
    }
  }

  Future<VaultKeySlot> buildBiometricPqSlot({
    required String boxId,
    required Uint8List masterKey,
  }) async {
    final slotId = VaultUuid.generateV4();
    final account = 'box.$boxId.pq.$slotId';
    final seed96 = await biometricStore.createSeed96(account);
    HybridPqKeyPair? kp;
    try {
      kp = await PqCrypto.generateHybridPqKeyPair(seed96: seed96);
      final wrapped = await PqCrypto.wrapMasterKeyHybridPq(
        masterKey: masterKey,
        recipientPqEk: kp.mlKem.encapsulationKey,
        recipientX25519Pub: kp.x25519PublicKey,
        boxId: boxId,
        slotId: slotId,
      );
      return VaultKeySlot(
        slotId: slotId,
        kind: VaultKeySlotKind.hybridPqBiometric,
        salt: wrapped.salt,
        wrappedMasterKey: wrapped.wrappedMasterKey,
        biometricAccount: account,
        pqCiphertext: wrapped.pqCiphertext,
        x25519EphemeralPublicKey: wrapped.x25519EphemeralPublicKey,
      );
    } catch (_) {
      try {
        await biometricStore.deleteSeed96(account);
      } catch (_) {}
      rethrow;
    } finally {
      kp?.zeroize();
      PqCrypto.zeroize(seed96);
    }
  }

  Future<Uint8List> unwrapBiometricPqSlot({
    required VaultManifestV2 manifest,
    required String reason,
  }) async {
    final pqSlots = manifest.slots.where(
      (s) =>
          s.kind == VaultKeySlotKind.hybridPqBiometric &&
          s.biometricAccount != null,
    );
    if (pqSlots.isEmpty) {
      throw const VaultCryptoException(
        'missing_slot',
        'Box does not have a biometric PQ slot.',
      );
    }
    for (final slot in pqSlots) {
      final expectedAcct = expectedBiometricAccount(
        manifest.boxId,
        slot.slotId,
      );
      if (slot.biometricAccount != expectedAcct) {
        // Reject untrusted cross-box Keychain account references.
        continue;
      }
      Uint8List? seed96;
      try {
        seed96 = await biometricStore.fetchSeed96(expectedAcct, reason: reason);
        return await manifest.unlockWithHybridPqSeed(
          recipientSeed96: seed96,
          biometricAccount: expectedAcct,
        );
      } on VaultCryptoException catch (e) {
        if (e.code != 'invalid_credentials' &&
            e.code != 'biometric_key_missing') {
          rethrow;
        }
      } finally {
        if (seed96 != null) PqCrypto.zeroize(seed96);
      }
    }
    throw const VaultCryptoException(
      'biometric_auth_failed',
      'Unable to unlock box with biometrics on this device.',
    );
  }

  Future<void> deleteBiometricSeeds(
    String boxId,
    List<VaultKeySlot> slots,
  ) async {
    for (final slot in slots) {
      if (slot.kind == VaultKeySlotKind.hybridPqBiometric &&
          slot.biometricAccount != null) {
        final expectedAcct = expectedBiometricAccount(boxId, slot.slotId);
        if (slot.biometricAccount == expectedAcct) {
          await biometricStore.deleteSeed96(expectedAcct);
        }
      }
    }
  }

  Future<VaultManifestV2> persistManifest({
    required Directory bundleDir,
    required VaultManifestV2 currentManifest,
    required Uint8List masterKey,
    List<VaultKeySlot>? slots,
    DecryptedBoxHeader? resealedHeader,
    void Function()? assertActive,
  }) async {
    assertActive?.call();
    final keyCopy = Uint8List.fromList(masterKey);
    try {
      final sealedHeader = resealedHeader != null
          ? await VaultManifestV2.sealHeader(
              header: resealedHeader,
              masterKey: keyCopy,
              boxId: currentManifest.boxId,
            )
          : null;
      assertActive?.call();
      final updated = currentManifest.copyWith(
        slots: slots,
        encryptedHeader: sealedHeader,
      );
      await BundlePaths.atomicWrite(
        paths.manifestFile(bundleDir),
        updated.encodeBytes(),
      );
      return updated;
    } finally {
      PqCrypto.zeroize(keyCopy);
    }
  }
}
