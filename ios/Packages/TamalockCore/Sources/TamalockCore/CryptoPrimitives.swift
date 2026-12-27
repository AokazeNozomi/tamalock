import CArgon2
import CryptoKit
import Foundation
import Security

/// Configurable RFC 9106 Argon2id parameters stored per password slot.
public struct Argon2idParams: Codable, Equatable, Sendable {
    public static let defaultMemoryKiB: Int = 65_536
    public static let defaultIterations: Int = 3
    public static let defaultParallelism: Int = 4

    public static let testing = Argon2idParams(
        memoryKiB: 1024,
        iterations: 1,
        parallelism: 1,
        hashLength: 32
    )

    public let memoryKiB: Int
    public let iterations: Int
    public let parallelism: Int
    public let hashLength: Int

    public init(
        memoryKiB: Int = defaultMemoryKiB,
        iterations: Int = defaultIterations,
        parallelism: Int = defaultParallelism,
        hashLength: Int = 32
    ) {
        self.memoryKiB = memoryKiB
        self.iterations = iterations
        self.parallelism = parallelism
        self.hashLength = hashLength
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let memoryKiB = try container.decode(Int.self, forKey: .memoryKiB)
        let iterations = try container.decode(Int.self, forKey: .iterations)
        let parallelism = try container.decode(Int.self, forKey: .parallelism)
        let hashLength = try container.decode(Int.self, forKey: .hashLength)
        guard memoryKiB >= 1024, memoryKiB <= 262_144,
              iterations >= 1, iterations <= 16,
              parallelism >= 1, parallelism <= 16,
              hashLength == 32 else {
            throw TamalockError.invalidArgument("Argon2id parameters out of safe bounds.")
        }
        self.memoryKiB = memoryKiB
        self.iterations = iterations
        self.parallelism = parallelism
        self.hashLength = hashLength
    }
}

public struct HybridPqKeyPair: Sendable {
    public var mlKem: MLKEM1024KeyPair
    public let x25519PublicKey: Data
    public var x25519PrivateSeed: Data
    public var seed96: Data
}

public struct HybridPqSlotWrapResult: Sendable {
    public let pqCiphertext: Data
    public let x25519EphemeralPublicKey: Data
    public let salt: Data
    public let wrappedMasterKey: Data
}

/// Post-Quantum `.tamalock` v2 cryptographic primitives — byte-for-byte mirror
/// of `lib/core/crypto/pq_crypto.dart` (zero legacy v1 PBKDF2/key-file paths).
public enum CryptoPrimitives {
    public static let keyLength: Int = 32
    public static let saltLength: Int = 32
    public static let hybridSeedLength: Int = 96
    public static let cipherSuiteId: String = "tamalock-v2-mlkem1024-x25519-argon2id-aes256gcm"

    public static func randomBytes(count: Int) throws -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        guard status == errSecSuccess else {
            throw TamalockError.keyDerivationFailed
        }
        return Data(bytes)
    }

    public static func generateMasterKey() -> SymmetricKey {
        SymmetricKey(size: .bits256)
    }

    // MARK: - HKDF-SHA-512 Subkey Hierarchy

    public static func hkdfSha512(
        ikm: SymmetricKey,
        info: Data,
        salt: Data = Data(),
        outputByteCount: Int = keyLength
    ) -> SymmetricKey {
        HKDF<SHA512>.deriveKey(
            inputKeyMaterial: ikm,
            salt: salt,
            info: info,
            outputByteCount: outputByteCount
        )
    }

    public static func deriveItemKey(masterKey: SymmetricKey, itemUuid: String) -> SymmetricKey {
        hkdfSha512(
            ikm: masterKey,
            info: Data("tamalock.v2.item:\(itemUuid.lowercased())".utf8)
        )
    }

    public static func deriveItemNoncePrefix(masterKey: SymmetricKey, itemUuid: String) -> Data {
        let key = hkdfSha512(
            ikm: masterKey,
            info: Data("tamalock.v2.item-nonce:\(itemUuid.lowercased())".utf8),
            outputByteCount: 4
        )
        return key.withUnsafeBytes { Data($0) }
    }

    public static func deriveThumbKey(masterKey: SymmetricKey, itemUuid: String) -> SymmetricKey {
        hkdfSha512(
            ikm: masterKey,
            info: Data("tamalock.v2.thumb:\(itemUuid.lowercased())".utf8)
        )
    }

    public static func deriveTrickplayKey(masterKey: SymmetricKey, itemUuid: String) -> SymmetricKey {
        hkdfSha512(
            ikm: masterKey,
            info: Data("tamalock.v2.trickplay:\(itemUuid.lowercased())".utf8)
        )
    }

    public static func deriveSubtitleKey(masterKey: SymmetricKey, subUuid: String) -> SymmetricKey {
        hkdfSha512(
            ikm: masterKey,
            info: Data("tamalock.v2.sub:\(subUuid.lowercased())".utf8)
        )
    }

    public static func deriveMetaKey(masterKey: SymmetricKey, deviceUuid: String) -> SymmetricKey {
        hkdfSha512(
            ikm: masterKey,
            info: Data("tamalock.v2.meta:\(deviceUuid.lowercased())".utf8)
        )
    }

    public static func deriveHeaderKey(masterKey: SymmetricKey) -> SymmetricKey {
        hkdfSha512(
            ikm: masterKey,
            info: Data("tamalock.v2.header".utf8)
        )
    }

    // MARK: - Secure Memory Zeroization

    /// Zeroes a byte buffer using C `memset_s` / volatile barrier resistant to
    /// dead-store elimination.
    public static func secureZero(_ bytes: inout [UInt8]) {
        guard !bytes.isEmpty else { return }
        bytes.withUnsafeMutableBufferPointer { buf in
            tamalock_secure_zero(buf.baseAddress, buf.count)
        }
    }

    /// Zeroes a mutable `Data` buffer using C `memset_s` / volatile barrier.
    public static func secureZero(_ data: inout Data) {
        guard !data.isEmpty else { return }
        data.withUnsafeMutableBytes { raw in
            tamalock_secure_zero(raw.baseAddress, raw.count)
        }
    }

    // MARK: - Argon2id Password Key Slot (RFC 9106)

    public static let minArgon2MemoryKiB = 1024
    public static let maxArgon2MemoryKiB = 262_144
    public static let minArgon2Iterations = 1
    public static let maxArgon2Iterations = 16
    public static let minArgon2Parallelism = 1
    public static let maxArgon2Parallelism = 16

    public static func validateArgon2Params(_ params: Argon2idParams, saltCount: Int) throws {
        guard (minArgon2MemoryKiB...maxArgon2MemoryKiB).contains(params.memoryKiB),
              (minArgon2Iterations...maxArgon2Iterations).contains(params.iterations),
              (minArgon2Parallelism...maxArgon2Parallelism).contains(params.parallelism),
              params.hashLength == keyLength,
              (16...64).contains(saltCount),
              params.memoryKiB >= 8 * params.parallelism else {
            throw TamalockError.corruptedContainer("Untrusted or out-of-bounds Argon2id parameters.")
        }
    }

    public static func derivePasswordKey(
        password: String,
        salt: Data,
        params: Argon2idParams = Argon2idParams()
    ) throws -> SymmetricKey {
        guard !password.isEmpty else {
            throw TamalockError.invalidArgument("Password cannot be empty.")
        }
        try validateArgon2Params(params, saltCount: salt.count)
        var pwBytes = [UInt8](password.utf8)
        defer { secureZero(&pwBytes) }
        var out = [UInt8](repeating: 0, count: params.hashLength)
        defer { secureZero(&out) }

        let rc: Int32 = pwBytes.withUnsafeBufferPointer { pwBuf in
            salt.withUnsafeBytes { saltBuf in
                out.withUnsafeMutableBufferPointer { outBuf in
                    tamalock_argon2id_hash_raw(
                        UInt32(params.iterations),
                        UInt32(params.memoryKiB),
                        UInt32(params.parallelism),
                        pwBuf.baseAddress,
                        pwBuf.count,
                        saltBuf.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        outBuf.baseAddress,
                        outBuf.count
                    )
                }
            }
        }
        guard rc == 0 else {
            throw TamalockError.keyDerivationFailed
        }
        return SymmetricKey(data: out)
    }

    public static func slotWrapAad(boxId: String, slotId: String) -> Data {
        Data("tamalock.v2.slot:\(boxId.lowercased()):\(slotId)".utf8)
    }

    public static func wrapMasterKey(
        _ masterKey: SymmetricKey,
        using kek: SymmetricKey,
        boxId: String,
        slotId: String,
        nonce: AES.GCM.Nonce? = nil
    ) throws -> Data {
        var raw = masterKey.withUnsafeBytes { Data($0) }
        defer { secureZero(&raw) }
        return try sealBlob(
            plaintext: raw,
            key: kek,
            aad: slotWrapAad(boxId: boxId, slotId: slotId),
            nonce: nonce
        )
    }

    public static func unwrapMasterKey(
        _ wrappedData: Data,
        using kek: SymmetricKey,
        boxId: String,
        slotId: String
    ) throws -> SymmetricKey {
        do {
            var plain = try openBlob(
                sealedBlob: wrappedData,
                key: kek,
                aad: slotWrapAad(boxId: boxId, slotId: slotId)
            )
            defer { secureZero(&plain) }
            guard plain.count == keyLength else {
                throw TamalockError.invalidCredentials
            }
            return SymmetricKey(data: plain)
        } catch {
            throw TamalockError.invalidCredentials
        }
    }

    // MARK: - Hybrid Post-Quantum Slot (ML-KEM-1024 + X25519)

    public static func generateHybridPqKeyPair(seed96: Data? = nil) throws -> HybridPqKeyPair {
        let seed: Data
        if let provided = seed96 {
            guard provided.count == hybridSeedLength else {
                throw TamalockError.invalidArgument("Hybrid PQ seed must be 96 bytes.")
            }
            seed = provided
        } else {
            seed = try randomBytes(count: hybridSeedLength)
        }
        let mlKemSeed = Data(seed.prefix(64))
        let xSeed = Data(seed.suffix(32))
        let mlKem = try MLKEM1024Portable.generateKeyPair(seed64: mlKemSeed)
        let xPriv = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: xSeed)
        return HybridPqKeyPair(
            mlKem: mlKem,
            x25519PublicKey: xPriv.publicKey.rawRepresentation,
            x25519PrivateSeed: xSeed,
            seed96: seed
        )
    }

    public static func deriveHybridKek(
        pqSharedSecret: Data,
        x25519SharedSecret: Data,
        salt: Data,
        pqCiphertext: Data,
        x25519EphemeralPublicKey: Data
    ) -> SymmetricKey {
        var ikm = Data(capacity: pqSharedSecret.count + x25519SharedSecret.count)
        ikm.append(pqSharedSecret)
        ikm.append(x25519SharedSecret)
        defer { secureZero(&ikm) }

        var info = Data("tamalock.v2.hybrid.mlkem1024+x25519".utf8)
        info.append(pqCiphertext)
        info.append(x25519EphemeralPublicKey)
        return hkdfSha512(ikm: SymmetricKey(data: ikm), info: info, salt: salt)
    }

    public static func wrapMasterKeyHybridPq(
        masterKey: SymmetricKey,
        recipientPqEk: Data,
        recipientX25519Pub: Data,
        boxId: String,
        slotId: String,
        saltOverride: Data? = nil,
        pqRandomM32Override: Data? = nil,
        x25519EphemeralSeed32Override: Data? = nil,
        wrapNonce: AES.GCM.Nonce? = nil
    ) throws -> HybridPqSlotWrapResult {
        let salt = try saltOverride ?? randomBytes(count: saltLength)
        var pqEnc = try MLKEM1024Portable.encapsulate(
            encapsulationKey: recipientPqEk,
            randomM32: pqRandomM32Override
        )
        defer { secureZero(&pqEnc.sharedSecret) }
        let ephemPriv: Curve25519.KeyAgreement.PrivateKey
        if let seed = x25519EphemeralSeed32Override {
            ephemPriv = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: seed)
        } else {
            ephemPriv = Curve25519.KeyAgreement.PrivateKey()
        }
        let remotePub = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: recipientX25519Pub)
        let xShared = try ephemPriv.sharedSecretFromKeyAgreement(with: remotePub)
        var xSs = xShared.withUnsafeBytes { Data($0) }
        defer { secureZero(&xSs) }

        let epkX = ephemPriv.publicKey.rawRepresentation
        let kek = deriveHybridKek(
            pqSharedSecret: pqEnc.sharedSecret,
            x25519SharedSecret: xSs,
            salt: salt,
            pqCiphertext: pqEnc.ciphertext,
            x25519EphemeralPublicKey: epkX
        )
        let wrapped = try wrapMasterKey(
            masterKey,
            using: kek,
            boxId: boxId,
            slotId: slotId,
            nonce: wrapNonce
        )
        return HybridPqSlotWrapResult(
            pqCiphertext: pqEnc.ciphertext,
            x25519EphemeralPublicKey: epkX,
            salt: salt,
            wrappedMasterKey: wrapped
        )
    }

    public static func unwrapMasterKeyHybridPq(
        recipientSeed96: Data,
        pqCiphertext: Data,
        x25519EphemeralPublicKey: Data,
        salt: Data,
        wrappedMasterKey: Data,
        boxId: String,
        slotId: String,
        forcePortable: Bool = false
    ) throws -> SymmetricKey {
        guard recipientSeed96.count == hybridSeedLength else {
            throw TamalockError.invalidCredentials
        }
        var mlKemSeed = Data(recipientSeed96.prefix(64))
        defer { secureZero(&mlKemSeed) }
        var xSeed = Data(recipientSeed96.suffix(32))
        defer { secureZero(&xSeed) }

        var pqSs = try MLKEM1024Portable.decapsulate(
            seed64: mlKemSeed,
            ciphertext: pqCiphertext,
            forcePortable: forcePortable
        )
        defer { secureZero(&pqSs) }

        let xPriv = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: xSeed)
        let epkX = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: x25519EphemeralPublicKey)
        let xShared = try xPriv.sharedSecretFromKeyAgreement(with: epkX)
        var xSs = xShared.withUnsafeBytes { Data($0) }
        defer { secureZero(&xSs) }

        let kek = deriveHybridKek(
            pqSharedSecret: pqSs,
            x25519SharedSecret: xSs,
            salt: salt,
            pqCiphertext: pqCiphertext,
            x25519EphemeralPublicKey: x25519EphemeralPublicKey
        )
        return try unwrapMasterKey(wrappedMasterKey, using: kek, boxId: boxId, slotId: slotId)
    }

    // MARK: - Authenticated Sealed Blobs (`nonce(12) || ciphertext || tag(16)`)

    public static func sealBlob(
        plaintext: Data,
        key: SymmetricKey,
        aad: Data,
        nonce: AES.GCM.Nonce? = nil
    ) throws -> Data {
        let sealed = try AES.GCM.seal(plaintext, using: key, nonce: nonce, authenticating: aad)
        guard let combined = sealed.combined else {
            throw TamalockError.keyDerivationFailed
        }
        return combined
    }

    public static func openBlob(
        sealedBlob: Data,
        key: SymmetricKey,
        aad: Data
    ) throws -> Data {
        do {
            let box = try AES.GCM.SealedBox(combined: sealedBlob)
            return try AES.GCM.open(box, using: key, authenticating: aad)
        } catch {
            throw TamalockError.authenticationFailed
        }
    }
}
