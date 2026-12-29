import CryptoKit
import Foundation
@testable import TamalockCore

/// Test-only admin and key-slot provisioning helpers moved out of the lean
/// extension-facing `TamalockCore` production target.
extension KeySlotManager {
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
}

extension VaultManager {
    func createBox(
        name: String,
        unlockPolicy: UnlockPolicy,
        storageMode: StorageMode = .local,
        password: String? = nil
    ) throws -> BoxSummary {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw TamalockError.invalidArgument("Box name cannot be empty.")
        }
        if storageMode == .icloud && !isICloudAvailable() {
            throw TamalockError.icloudUnavailable
        }

        let needsPassword = unlockPolicy != .biometricOnly
        let needsBiometric = unlockPolicy != .passwordOnly
        if needsPassword && (password ?? "").isEmpty {
            throw TamalockError.missingRequiredFactor("A password is required for this box.")
        }

        let boxId = UUID().uuidString.lowercased()
        let startGlobalEpoch = withLock { globalLockEpoch }
        let masterKey = CryptoPrimitives.generateMasterKey()
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        let header = DecryptedBoxHeaderV2(
            name: trimmedName,
            storageLocation: storageMode.rawValue,
            createdAtMs: nowMs,
            updatedAtMs: nowMs
        )

        var slots: [VaultKeySlotV2] = []
        var createdBioAccount: String?
        var createdBoxDir: URL?

        do {
            if needsPassword, let pw = password {
                slots.append(try keySlots.buildPasswordSlot(boxId: boxId, masterKey: masterKey, password: pw))
            }
            if needsBiometric {
                let (slot, account) = try keySlots.buildBiometricPqSlot(boxId: boxId, masterKey: masterKey)
                createdBioAccount = account
                slots.append(slot)
            }

            let sealedHeader = try VaultManifestV2.sealHeader(header, masterKey: masterKey, boxId: boxId)
            let manifest = VaultManifestV2(boxId: boxId, slots: slots, encryptedHeader: sealedHeader)

            let boxDir = try paths.bundleDirectory(boxId: boxId, storageMode: storageMode)
            if withLock({ globalLockEpoch != startGlobalEpoch }) {
                throw TamalockError.boxLocked(boxId)
            }
            try paths.ensureBundleSubdirectories(boxDir: boxDir, excludeFromBackup: storageMode == .local)
            createdBoxDir = boxDir
            try paths.writeAtomically(try manifest.encode(), to: paths.manifestURL(boxDir: boxDir))
            try metadataStore.writeInitialLog(boxDir: boxDir, boxId: boxId, masterKey: masterKey)

            let session = UnlockedSession(
                boxId: boxId,
                boxDir: boxDir,
                masterKey: masterKey,
                manifest: manifest,
                header: header,
                localOps: [],
                clock: HlcClock(deviceId: deviceId),
                state: MergedVaultState()
            )
            return try withLock {
                guard globalLockEpoch == startGlobalEpoch, (boxLockEpochs[boxId] ?? 0) == 0 else {
                    throw TamalockError.boxLocked(boxId)
                }
                sessions[boxId] = session
                cacheBoxLabelLocked(header.name, forBoxId: boxId)
                return makeSummary(manifest: manifest, session: session, fallbackStorageMode: storageMode)
            }
        } catch {
            if let dir = createdBoxDir { try? fileManager.removeItem(at: dir) }
            if let acct = createdBioAccount { biometricStore.deleteSecret(account: acct) }
            throw error
        }
    }

    /// Instant password rotation without re-encrypting any `.tmi` blobs.
    func changePassword(
        boxId: String,
        currentPassword: String,
        newPassword: String
    ) throws {
        try withLock {
            let session = try requireSessionLocked(boxId: boxId)
            _ = try session.manifest.unlockWithPassword(currentPassword)
            let newSlot = try keySlots.buildPasswordSlot(
                boxId: session.boxId,
                masterKey: session.masterKey,
                password: newPassword
            )
            var updatedSlots = session.manifest.slots.filter { $0.kind != .password }
            updatedSlots.insert(newSlot, at: 0)
            session.header.updatedAtMs = Int64(Date().timeIntervalSince1970 * 1000.0)
            try persistManifestLocked(session, slots: updatedSlots, resealHeader: true)
        }
    }

    func setBiometricEnabled(boxId: String, enabled: Bool) throws {
        try withLock {
            let session = try requireSessionLocked(boxId: boxId)
            var updatedSlots = session.manifest.slots
            if enabled {
                if !session.manifest.hasBiometricPqSlot {
                    let (slot, _) = try keySlots.buildBiometricPqSlot(
                        boxId: session.boxId,
                        masterKey: session.masterKey
                    )
                    updatedSlots.append(slot)
                }
            } else {
                guard session.manifest.hasPasswordSlot else {
                    throw TamalockError.invalidArgument(
                        "Cannot disable biometric unlock on a box with no password slot."
                    )
                }
                keySlots.deleteBiometricSeeds(boxId: session.boxId, for: updatedSlots)
                updatedSlots.removeAll { $0.kind == .hybridPqBiometric }
            }
            try persistManifestLocked(session, slots: updatedSlots, resealHeader: false)
        }
    }

    func deleteBox(boxId: String) throws {
        try withLock {
            let (boxDir, manifest) = try paths.locateBundle(boxId: boxId)
            sessions.removeValue(forKey: manifest.boxId)
            removeBoxLabelLocked(forBoxId: manifest.boxId)
            keySlots.deleteBiometricSeeds(boxId: manifest.boxId, for: manifest.slots)
            try fileManager.removeItem(at: boxDir)
        }
    }

    func importEncryptedArchive(from archiveURL: URL) throws -> BoxSummary {
        guard !BundlePaths.isSymbolicLink(archiveURL) else {
            throw TamalockError.corruptedContainer("Refusing to import symlinked bundle.")
        }
        let mfURL = paths.manifestURL(boxDir: archiveURL)
        guard !BundlePaths.isSymbolicLink(mfURL), fileManager.fileExists(atPath: mfURL.path) else {
            throw TamalockError.corruptedContainer("Missing manifest.tml in .tamalock bundle.")
        }
        let manifestData = try BundlePaths.readBoundedRegularFile(
            at: mfURL,
            maxBytes: VaultManifestV2.maxManifestBytes
        )
        let manifest = try VaultManifestV2.decode(manifestData)
        let dest = try paths.bundleDirectory(boxId: manifest.boxId, storageMode: .local)
        if fileManager.fileExists(atPath: dest.path)
            || (try? paths.locateBundle(boxId: manifest.boxId)) != nil
        {
            throw TamalockError.invalidArgument("A box with ID \(manifest.boxId) already exists.")
        }
        try paths.ensureDirectoryExists(dest.deletingLastPathComponent(), excludeFromBackup: true)
        try BundlePaths.copyBundleWithoutSymlinks(
            from: archiveURL,
            to: dest,
            excludeFromBackup: true
        )
        return makeSummary(manifest: manifest, session: nil, fallbackStorageMode: .local)
    }

    func persistManifestLocked(
        _ session: UnlockedSession,
        slots: [VaultKeySlotV2],
        resealHeader: Bool
    ) throws {
        try keySlots.persistManifest(
            boxDir: session.boxDir,
            manifest: &session.manifest,
            header: session.header,
            masterKey: session.masterKey,
            slots: slots,
            resealHeader: resealHeader
        )
    }

    func removeBoxLabelLocked(forBoxId boxId: String) {
        let key = boxId.lowercased()
        inMemoryLabels.removeValue(forKey: key)
        labelStore?.removeBoxLabel(forBoxId: key)
    }
}
