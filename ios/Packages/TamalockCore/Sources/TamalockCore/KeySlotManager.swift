import CryptoKit
import Foundation

/// Encapsulates `.tamalock` v2 key-slot wrapping/unwrapping, biometric PQ seed
/// lifecycle, and atomic `manifest.tml` persistence.
internal struct KeySlotManager: @unchecked Sendable {
    let paths: BundlePaths
    let biometricStore: BiometricKeyStoring
    let argon2Params: Argon2idParams

    func buildPasswordSlot(
        boxId: String,
        masterKey: SymmetricKey,
        password: String
    ) throws -> VaultKeySlotV2 {
        let slotId = UUID().uuidString.lowercased()
        let salt = try CryptoPrimitives.randomBytes(count: CryptoPrimitives.saltLength)
        let kek = try CryptoPrimitives.derivePasswordKey(
            password: password,
            salt: salt,
            params: argon2Params
        )
        let wrapped = try CryptoPrimitives.wrapMasterKey(
            masterKey,
            using: kek,
            boxId: boxId,
            slotId: slotId
        )
        return VaultKeySlotV2(
            slotId: slotId,
            kind: .password,
            salt: salt,
            wrappedMasterKey: wrapped,
            argon2: argon2Params
        )
    }

    func buildBiometricPqSlot(
        boxId: String,
        masterKey: SymmetricKey
    ) throws -> (VaultKeySlotV2, String) {
        let slotId = UUID().uuidString.lowercased()
        let account = "box.\(boxId).pq.\(slotId)"
        var seed96 = try biometricStore.createSecret(account: account)
        defer { CryptoPrimitives.secureZero(&seed96) }
        var kp = try CryptoPrimitives.generateHybridPqKeyPair(seed96: seed96)
        defer {
            CryptoPrimitives.secureZero(&kp.x25519PrivateSeed)
            CryptoPrimitives.secureZero(&kp.seed96)
            CryptoPrimitives.secureZero(&kp.mlKem.decapsulationKey)
        }
        let wrapped = try CryptoPrimitives.wrapMasterKeyHybridPq(
            masterKey: masterKey,
            recipientPqEk: kp.mlKem.encapsulationKey,
            recipientX25519Pub: kp.x25519PublicKey,
            boxId: boxId,
            slotId: slotId
        )
        return (
            VaultKeySlotV2(
                slotId: slotId,
                kind: .hybridPqBiometric,
                salt: wrapped.salt,
                wrappedMasterKey: wrapped.wrappedMasterKey,
                biometricAccount: account,
                pqCiphertext: wrapped.pqCiphertext,
                x25519EphemeralPublicKey: wrapped.x25519EphemeralPublicKey
            ),
            account
        )
    }

    static func expectedBiometricAccount(boxId: String, slotId: String) throws -> String {
        let safeBox = try BundlePaths.requireSafeId(boxId, fieldName: "boxId")
        let safeSlot = try BundlePaths.requireSafeId(slotId, fieldName: "slotId")
        return "box.\(safeBox).pq.\(safeSlot)"
    }

    func unwrapBiometricPqSlot(
        manifest: VaultManifestV2,
        reason: String = "Unlock Tamalock"
    ) throws -> SymmetricKey {
        let pqSlots = manifest.slots.filter {
            $0.kind == .hybridPqBiometric && $0.biometricAccount != nil
        }
        guard !pqSlots.isEmpty else {
            throw TamalockError.missingRequiredFactor("biometric")
        }
        for slot in pqSlots {
            guard let expectedAcct = try? Self.expectedBiometricAccount(
                boxId: manifest.boxId,
                slotId: slot.slotId
            ), slot.biometricAccount == expectedAcct else {
                continue
            }
            var seed96: Data
            do {
                seed96 = try biometricStore.fetchSecret(account: expectedAcct, reason: reason)
            } catch TamalockError.biometricKeyMissing {
                continue
            }
            defer { CryptoPrimitives.secureZero(&seed96) }
            do {
                return try manifest.unlockWithHybridPqSeed(seed96, biometricAccount: expectedAcct)
            } catch TamalockError.invalidCredentials, TamalockError.authenticationFailed {
                continue
            }
        }
        throw TamalockError.invalidCredentials
    }

    func deleteBiometricSeeds(boxId: String, for slots: [VaultKeySlotV2]) {
        for slot in slots where slot.kind == .hybridPqBiometric {
            guard let expectedAcct = try? Self.expectedBiometricAccount(
                boxId: boxId,
                slotId: slot.slotId
            ), slot.biometricAccount == expectedAcct else {
                continue
            }
            biometricStore.deleteSecret(account: expectedAcct)
        }
    }

    func persistManifest(
        boxDir: URL,
        manifest: inout VaultManifestV2,
        header: DecryptedBoxHeaderV2,
        masterKey: SymmetricKey,
        slots: [VaultKeySlotV2],
        resealHeader: Bool
    ) throws {
        manifest.slots = slots
        if resealHeader {
            let sealed = try VaultManifestV2.sealHeader(
                header,
                masterKey: masterKey,
                boxId: manifest.boxId
            )
            manifest.encryptedHeaderB64 = sealed.base64EncodedString()
        }
        try paths.writeAtomically(
            try manifest.encode(),
            to: paths.manifestURL(boxDir: boxDir)
        )
    }

    func unlockPolicy(for manifest: VaultManifestV2) -> UnlockPolicy {
        if manifest.hasPasswordSlot && manifest.hasBiometricPqSlot { return .biometricOrPassword }
        if manifest.hasBiometricPqSlot { return .biometricOnly }
        return .passwordOnly
    }
}
