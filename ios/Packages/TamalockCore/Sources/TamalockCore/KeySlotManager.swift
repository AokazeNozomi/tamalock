import CryptoKit
import Foundation

/// Encapsulates `.tamalock` v2 biometric PQ key-slot unwrapping and unlock
/// policy resolution for Apple app extensions and Runner readers.
internal struct KeySlotManager: @unchecked Sendable {
    let paths: BundlePaths
    let biometricStore: BiometricKeyStoring
    let argon2Params: Argon2idParams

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

    func unlockPolicy(for manifest: VaultManifestV2) -> UnlockPolicy {
        if manifest.hasPasswordSlot && manifest.hasBiometricPqSlot { return .biometricOrPassword }
        if manifest.hasBiometricPqSlot { return .biometricOnly }
        return .passwordOnly
    }
}
