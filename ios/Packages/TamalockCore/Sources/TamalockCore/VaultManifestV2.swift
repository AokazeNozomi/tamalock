import CryptoKit
import Foundation

public enum VaultKeySlotKindV2: String, Codable, Sendable {
    case password = "password_argon2id"
    case hybridPqBiometric = "hybrid_mlkem1024_x25519"
}

public struct VaultKeySlotV2: Codable, Equatable, Sendable {
    public let slotId: String
    public let kind: VaultKeySlotKindV2
    public let saltB64: String
    public let wrappedMasterKeyB64: String
    public let argon2: Argon2idParams?
    public let biometricAccount: String?
    public let pqCiphertextB64: String?
    public let x25519EphemeralPublicKeyB64: String?

    public init(
        slotId: String,
        kind: VaultKeySlotKindV2,
        salt: Data,
        wrappedMasterKey: Data,
        argon2: Argon2idParams? = nil,
        biometricAccount: String? = nil,
        pqCiphertext: Data? = nil,
        x25519EphemeralPublicKey: Data? = nil
    ) {
        self.slotId = slotId
        self.kind = kind
        self.saltB64 = salt.base64EncodedString()
        self.wrappedMasterKeyB64 = wrappedMasterKey.base64EncodedString()
        self.argon2 = argon2
        self.biometricAccount = biometricAccount
        self.pqCiphertextB64 = pqCiphertext?.base64EncodedString()
        self.x25519EphemeralPublicKeyB64 = x25519EphemeralPublicKey?.base64EncodedString()
    }

    public var saltData: Data? { Data(base64Encoded: saltB64) }
    public var wrappedMasterKeyData: Data? { Data(base64Encoded: wrappedMasterKeyB64) }
    public var pqCiphertextData: Data? { pqCiphertextB64.flatMap { Data(base64Encoded: $0) } }
    public var x25519EphemeralPublicKeyData: Data? {
        x25519EphemeralPublicKeyB64.flatMap { Data(base64Encoded: $0) }
    }
}

public struct DecryptedBoxHeaderV2: Codable, Equatable, Sendable {
    public var name: String
    public var storageLocation: String
    public let createdAtMs: Int64
    public var updatedAtMs: Int64

    public init(
        name: String,
        storageLocation: String,
        createdAtMs: Int64,
        updatedAtMs: Int64
    ) {
        self.name = name
        self.storageLocation = storageLocation
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs
    }

    public var createdAt: Date { Date(timeIntervalSince1970: Double(createdAtMs) / 1000.0) }
    public var updatedAt: Date { Date(timeIntervalSince1970: Double(updatedAtMs) / 1000.0) }
}

/// Public `.tamalock/manifest.tml` v2 document (zero plaintext user strings).
public struct VaultManifestV2: Codable, Equatable, Sendable {
    public static let currentVersion: Int = 2

    public let version: Int
    public let boxId: String
    public let cipherSuite: String
    public var slots: [VaultKeySlotV2]
    public var encryptedHeaderB64: String

    public init(
        boxId: String,
        slots: [VaultKeySlotV2],
        encryptedHeader: Data,
        version: Int = currentVersion,
        cipherSuite: String = CryptoPrimitives.cipherSuiteId
    ) {
        self.version = version
        self.boxId = boxId.lowercased()
        self.cipherSuite = cipherSuite
        self.slots = slots
        self.encryptedHeaderB64 = encryptedHeader.base64EncodedString()
    }

    public var hasPasswordSlot: Bool { slots.contains { $0.kind == .password } }
    public var hasBiometricPqSlot: Bool { slots.contains { $0.kind == .hybridPqBiometric } }

    public static func headerAad(boxId: String) -> Data {
        Data("tamalock.v2.header:\(boxId.lowercased())".utf8)
    }

    public static func sealHeader(
        _ header: DecryptedBoxHeaderV2,
        masterKey: SymmetricKey,
        boxId: String
    ) throws -> Data {
        let key = CryptoPrimitives.deriveHeaderKey(masterKey: masterKey)
        var plain = try JSONEncoder().encode(header)
        defer { CryptoPrimitives.secureZero(&plain) }
        return try CryptoPrimitives.sealBlob(plaintext: plain, key: key, aad: headerAad(boxId: boxId))
    }

    public func decryptHeader(masterKey: SymmetricKey) throws -> DecryptedBoxHeaderV2 {
        guard let sealed = Data(base64Encoded: encryptedHeaderB64) else {
            throw TamalockError.corruptedContainer("Invalid encryptedHeaderB64.")
        }
        let key = CryptoPrimitives.deriveHeaderKey(masterKey: masterKey)
        var plain = try CryptoPrimitives.openBlob(
            sealedBlob: sealed,
            key: key,
            aad: Self.headerAad(boxId: boxId)
        )
        defer { CryptoPrimitives.secureZero(&plain) }
        return try JSONDecoder().decode(DecryptedBoxHeaderV2.self, from: plain)
    }

    public static let maxSlotCount = 16

    public func unlockWithPassword(_ password: String) throws -> SymmetricKey {
        let pwSlots = slots.filter { $0.kind == .password }
        guard !pwSlots.isEmpty else {
            throw TamalockError.missingRequiredFactor("password")
        }
        for slot in pwSlots {
            guard let salt = slot.saltData,
                  let wrapped = slot.wrappedMasterKeyData,
                  wrapped.count == 60 else { continue }
            let kek = try CryptoPrimitives.derivePasswordKey(
                password: password,
                salt: salt,
                params: slot.argon2 ?? Argon2idParams()
            )
            do {
                return try CryptoPrimitives.unwrapMasterKey(
                    wrapped,
                    using: kek,
                    boxId: boxId,
                    slotId: slot.slotId
                )
            } catch TamalockError.invalidCredentials, TamalockError.authenticationFailed {
                continue
            }
        }
        throw TamalockError.invalidCredentials
    }

    public func unlockWithHybridPqSeed(
        _ seed96: Data,
        biometricAccount: String? = nil,
        forcePortable: Bool = false
    ) throws -> SymmetricKey {
        let pqSlots = slots.filter { slot in
            guard slot.kind == .hybridPqBiometric else { return false }
            if let acct = biometricAccount, slot.biometricAccount != acct { return false }
            return true
        }
        guard !pqSlots.isEmpty else {
            throw TamalockError.missingRequiredFactor("biometric")
        }
        for slot in pqSlots {
            guard let salt = slot.saltData,
                  (16...64).contains(salt.count),
                  let wrapped = slot.wrappedMasterKeyData,
                  wrapped.count == 60,
                  let pqCt = slot.pqCiphertextData,
                  pqCt.count == MLKEM1024Portable.ciphertextLength,
                  let epkX = slot.x25519EphemeralPublicKeyData,
                  epkX.count == 32 else { continue }
            do {
                return try CryptoPrimitives.unwrapMasterKeyHybridPq(
                    recipientSeed96: seed96,
                    pqCiphertext: pqCt,
                    x25519EphemeralPublicKey: epkX,
                    salt: salt,
                    wrappedMasterKey: wrapped,
                    boxId: boxId,
                    slotId: slot.slotId,
                    forcePortable: forcePortable
                )
            } catch TamalockError.invalidCredentials, TamalockError.authenticationFailed, TamalockError.invalidArgument {
                continue
            }
        }
        throw TamalockError.invalidCredentials
    }

    public static let maxPasswordSlotCount = 4
    public static let maxManifestBytes = 256 * 1024

    public static func decode(_ data: Data) throws -> VaultManifestV2 {
        guard data.count <= maxManifestBytes else {
            throw TamalockError.corruptedContainer("Manifest exceeds maximum safe size (\(maxManifestBytes) bytes).")
        }
        let decoded = try JSONDecoder().decode(VaultManifestV2.self, from: data)
        guard decoded.version == currentVersion else {
            throw TamalockError.corruptedContainer("Unsupported manifest version \(decoded.version).")
        }
        guard decoded.cipherSuite == CryptoPrimitives.cipherSuiteId else {
            throw TamalockError.corruptedContainer("Unsupported cipherSuite \(decoded.cipherSuite).")
        }
        let canonicalBoxId = try BundlePaths.requireSafeId(decoded.boxId, fieldName: "boxId")
        guard !decoded.slots.isEmpty, decoded.slots.count <= maxSlotCount else {
            throw TamalockError.corruptedContainer("Manifest slot count out of bounds (1...\(maxSlotCount)).")
        }
        var seenSlotIds = Set<String>()
        var passwordSlotCount = 0
        var canonicalSlots: [VaultKeySlotV2] = []
        canonicalSlots.reserveCapacity(decoded.slots.count)
        for slot in decoded.slots {
            let canonicalSlotId = try BundlePaths.requireSafeId(slot.slotId, fieldName: "slotId")
            guard seenSlotIds.insert(canonicalSlotId).inserted else {
                throw TamalockError.corruptedContainer("Duplicate slotId \(canonicalSlotId) in manifest.")
            }
            if slot.kind == .password {
                passwordSlotCount += 1
                guard passwordSlotCount <= maxPasswordSlotCount else {
                    throw TamalockError.corruptedContainer("Manifest exceeds maximum password slot count.")
                }
            }
            guard let salt = slot.saltData, let wrapped = slot.wrappedMasterKeyData else {
                throw TamalockError.corruptedContainer("Malformed base64 in key slot.")
            }
            canonicalSlots.append(
                VaultKeySlotV2(
                    slotId: canonicalSlotId,
                    kind: slot.kind,
                    salt: salt,
                    wrappedMasterKey: wrapped,
                    argon2: slot.argon2,
                    biometricAccount: slot.biometricAccount,
                    pqCiphertext: slot.pqCiphertextData,
                    x25519EphemeralPublicKey: slot.x25519EphemeralPublicKeyData
                )
            )
        }
        guard let headerBytes = Data(base64Encoded: decoded.encryptedHeaderB64) else {
            throw TamalockError.corruptedContainer("Invalid encryptedHeaderB64.")
        }
        return VaultManifestV2(
            boxId: canonicalBoxId,
            slots: canonicalSlots,
            encryptedHeader: headerBytes,
            version: decoded.version,
            cipherSuite: decoded.cipherSuite
        )
    }

    public func encode() throws -> Data {
        try JSONEncoder().encode(self)
    }
}
