import CArgon2
import CryptoKit
import Foundation
import XCTest
@testable import TamalockCore
import TamalockGlassUI

final class TamalockCoreTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("TamalockCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    private func loadGoldenVectors() throws -> [String: Any] {
        // Resolve test/vectors/pq_vault_vectors.json relative to repo root
        let fileURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // TamalockCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // TamalockCore
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // ios
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("test/vectors/pq_vault_vectors.json")
        let data = try Data(contentsOf: fileURL)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func hexToData(_ hex: String) -> Data {
        var out = Data(capacity: hex.count / 2)
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2)
            out.append(UInt8(hex[idx..<next], radix: 16)!)
            idx = next
        }
        return out
    }

    private func dataToHex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - 1. Cross-Language Golden Vector Parity Gate (Dart <-> Swift)

    func testGoldenVectorMLKEM1024PortableAndNativeParity() throws {
        let vectors = try loadGoldenVectors()
        let v = try XCTUnwrap(vectors["mlKem1024"] as? [String: Any])
        let seed = hexToData(v["seed64Hex"] as! String)
        let m = hexToData(v["randomM32Hex"] as! String)
        let expectedEk = try XCTUnwrap(Data(base64Encoded: v["encapsulationKeyB64"] as! String))
        let expectedDk = try XCTUnwrap(Data(base64Encoded: v["decapsulationKeyB64"] as! String))
        let expectedCt = try XCTUnwrap(Data(base64Encoded: v["ciphertextB64"] as! String))
        let expectedSs = v["sharedSecretHex"] as! String
        let expectedRej = v["implicitRejectSecretHex"] as! String

        // Portable FIPS 203 implementation (iOS 17–25 / macOS 14–25)
        let kp = try MLKEM1024Portable.generateKeyPair(seed64: seed)
        XCTAssertEqual(kp.encapsulationKey, expectedEk)
        XCTAssertEqual(kp.decapsulationKey, expectedDk)

        let enc = try MLKEM1024Portable.encapsulate(
            encapsulationKey: kp.encapsulationKey,
            randomM32: m,
            forcePortable: true
        )
        XCTAssertEqual(enc.ciphertext, expectedCt)
        XCTAssertEqual(dataToHex(enc.sharedSecret), expectedSs)

        let decPortable = try MLKEM1024Portable.decapsulate(
            decapsulationKey: kp.decapsulationKey,
            ciphertext: enc.ciphertext
        )
        XCTAssertEqual(dataToHex(decPortable), expectedSs)

        var tampered = expectedCt
        tampered[v["tamperedCiphertextFlipIndex"] as! Int] ^= UInt8(v["tamperedCiphertextFlipXor"] as! Int)
        let rejPortable = try MLKEM1024Portable.decapsulate(
            decapsulationKey: kp.decapsulationKey,
            ciphertext: tampered
        )
        XCTAssertEqual(dataToHex(rejPortable), expectedRej)

        // Native Apple CryptoKit.MLKEM1024 parity (iOS 26+ / macOS 26+)
        if #available(iOS 26.0, macOS 26.0, *) {
            let decNative = try MLKEM1024Portable.decapsulate(
                seed64: seed,
                ciphertext: expectedCt,
                forcePortable: false
            )
            XCTAssertEqual(dataToHex(decNative), expectedSs)

            let rejNative = try MLKEM1024Portable.decapsulate(
                seed64: seed,
                ciphertext: tampered,
                forcePortable: false
            )
            XCTAssertEqual(dataToHex(rejNative), expectedRej)
        }
    }

    func testGoldenVectorArgon2idSingleAndMultiLaneParity() throws {
        let vectors = try loadGoldenVectors()
        let v = try XCTUnwrap(vectors["argon2id"] as? [String: Any])
        let password = v["password"] as! String
        let salt = hexToData(v["saltHex"] as! String)
        let cases = try XCTUnwrap(v["cases"] as? [[String: Any]])

        for c in cases {
            let params = Argon2idParams(
                memoryKiB: c["memoryKiB"] as! Int,
                iterations: c["iterations"] as! Int,
                parallelism: c["parallelism"] as! Int
            )
            let derived = try CryptoPrimitives.derivePasswordKey(
                password: password,
                salt: salt,
                params: params
            )
            XCTAssertEqual(
                dataToHex(derived.withUnsafeBytes { Data($0) }),
                c["expectedHex"] as! String
            )
        }
    }

    func testGoldenVectorHkdfSubkeysAndHybridPqWrapParity() throws {
        let vectors = try loadGoldenVectors()

        // HKDF-SHA-512 subkeys
        let hk = try XCTUnwrap(vectors["hkdfSha512Subkeys"] as? [String: Any])
        let mk = SymmetricKey(data: hexToData(hk["masterKeyHex"] as! String))
        let itemUuid = hk["itemUuid"] as! String
        let subUuid = hk["subUuid"] as! String
        let devId = hk["deviceId"] as! String

        XCTAssertEqual(
            dataToHex(CryptoPrimitives.deriveItemKey(masterKey: mk, itemUuid: itemUuid).withUnsafeBytes { Data($0) }),
            hk["itemKeyHex"] as! String
        )
        XCTAssertEqual(
            dataToHex(CryptoPrimitives.deriveItemNoncePrefix(masterKey: mk, itemUuid: itemUuid)),
            hk["itemNoncePrefixHex"] as! String
        )
        XCTAssertEqual(
            dataToHex(CryptoPrimitives.deriveThumbKey(masterKey: mk, itemUuid: itemUuid).withUnsafeBytes { Data($0) }),
            hk["thumbKeyHex"] as! String
        )
        XCTAssertEqual(
            dataToHex(CryptoPrimitives.deriveSubtitleKey(masterKey: mk, subUuid: subUuid).withUnsafeBytes { Data($0) }),
            hk["subKeyHex"] as! String
        )
        XCTAssertEqual(
            dataToHex(CryptoPrimitives.deriveMetaKey(masterKey: mk, deviceUuid: devId).withUnsafeBytes { Data($0) }),
            hk["metaKeyHex"] as! String
        )
        XCTAssertEqual(
            dataToHex(CryptoPrimitives.deriveHeaderKey(masterKey: mk).withUnsafeBytes { Data($0) }),
            hk["headerKeyHex"] as! String
        )

        // Hybrid ML-KEM-1024 + X25519 master key wrap & unwrap
        let hv = try XCTUnwrap(vectors["hybridPqWrap"] as? [String: Any])
        let seed96 = hexToData(hv["recipientSeed96Hex"] as! String)
        let kp = try CryptoPrimitives.generateHybridPqKeyPair(seed96: seed96)
        XCTAssertEqual(dataToHex(kp.x25519PublicKey), hv["recipientX25519PubHex"] as! String)

        let wrapped = try CryptoPrimitives.wrapMasterKeyHybridPq(
            masterKey: mk,
            recipientPqEk: kp.mlKem.encapsulationKey,
            recipientX25519Pub: kp.x25519PublicKey,
            boxId: hv["boxId"] as! String,
            slotId: hv["slotId"] as! String,
            saltOverride: hexToData(hv["saltHex"] as! String),
            pqRandomM32Override: hexToData(hv["pqRandomM32Hex"] as! String),
            x25519EphemeralSeed32Override: hexToData(hv["x25519EphemeralSeed32Hex"] as! String),
            wrapNonce: try AES.GCM.Nonce(data: hexToData(hv["wrapNonceHex"] as! String))
        )
        XCTAssertEqual(wrapped.pqCiphertext.base64EncodedString(), hv["pqCiphertextB64"] as! String)
        XCTAssertEqual(dataToHex(wrapped.x25519EphemeralPublicKey), hv["x25519EphemeralPubHex"] as! String)
        XCTAssertEqual(wrapped.wrappedMasterKey.base64EncodedString(), hv["wrappedMasterKeyB64"] as! String)

        // Unwrap via BOTH portable and native paths
        let unwrappedPortable = try CryptoPrimitives.unwrapMasterKeyHybridPq(
            recipientSeed96: seed96,
            pqCiphertext: wrapped.pqCiphertext,
            x25519EphemeralPublicKey: wrapped.x25519EphemeralPublicKey,
            salt: wrapped.salt,
            wrappedMasterKey: wrapped.wrappedMasterKey,
            boxId: hv["boxId"] as! String,
            slotId: hv["slotId"] as! String,
            forcePortable: true
        )
        XCTAssertEqual(unwrappedPortable, mk)

        let unwrappedDefault = try CryptoPrimitives.unwrapMasterKeyHybridPq(
            recipientSeed96: seed96,
            pqCiphertext: wrapped.pqCiphertext,
            x25519EphemeralPublicKey: wrapped.x25519EphemeralPublicKey,
            salt: wrapped.salt,
            wrappedMasterKey: wrapped.wrappedMasterKey,
            boxId: hv["boxId"] as! String,
            slotId: hv["slotId"] as! String,
            forcePortable: false
        )
        XCTAssertEqual(unwrappedDefault, mk)
    }

    func testGoldenVectorChunkedCipherV2ManifestAndCrdtMergeParity() throws {
        let vectors = try loadGoldenVectors()

        // ChunkedCipherV2
        let cv = try XCTUnwrap(vectors["chunkedCipherV2"] as? [String: Any])
        let mk = SymmetricKey(data: hexToData(cv["masterKeyHex"] as! String))
        let itemUUID = try XCTUnwrap(UUID(uuidString: cv["itemUuid"] as! String))
        let plain = try XCTUnwrap(Data(base64Encoded: cv["plaintextB64"] as! String))
        let expectedEnc = try XCTUnwrap(Data(base64Encoded: cv["encryptedB64"] as! String))

        let enc = try ChunkedCipher.encryptData(
            plain,
            masterKey: mk,
            fileId: itemUUID,
            chunkSize: UInt32(cv["chunkSize"] as! Int)
        )
        XCTAssertEqual(enc, expectedEnc)
        XCTAssertEqual(try ChunkedCipher.decryptData(enc, masterKey: mk), plain)

        let encURL = tempRoot.appendingPathComponent("vec.tmi")
        try enc.write(to: encURL)
        let range = try ChunkedCipher.readRange(
            at: encURL,
            masterKey: mk,
            offset: UInt64(cv["rangeOffset"] as! Int),
            length: cv["rangeLength"] as! Int
        )
        XCTAssertEqual(range.base64EncodedString(), cv["rangeExpectedB64"] as! String)

        // ManifestV2
        let mv = try XCTUnwrap(vectors["manifestV2"] as? [String: Any])
        let mfData = try JSONSerialization.data(withJSONObject: mv["manifestJson"]!)
        let manifest = try VaultManifestV2.decode(mfData)
        let mkPw = try manifest.unlockWithPassword(mv["password"] as! String)
        let mkPq = try manifest.unlockWithHybridPqSeed(hexToData(mv["recipientSeed96Hex"] as! String))
        XCTAssertEqual(mkPw, mk)
        XCTAssertEqual(mkPq, mk)
        let header = try manifest.decryptHeader(masterKey: mkPw)
        XCTAssertEqual(header.name, mv["expectedHeaderName"] as! String)
        XCTAssertEqual(header.storageLocation, mv["expectedStorageLocation"] as! String)

        // CRDT multi-device log merge
        let lv = try XCTUnwrap(vectors["crdtMetadataLogs"] as? [String: Any])
        let boxId = lv["boxId"] as! String
        let logA = try EncryptedMetadataLog.open(
            sealedBytes: try XCTUnwrap(Data(base64Encoded: lv["sealedLogAB64"] as! String)),
            masterKey: mk,
            boxId: boxId,
            deviceId: lv["deviceA"] as! String
        )
        let logB = try EncryptedMetadataLog.open(
            sealedBytes: try XCTUnwrap(Data(base64Encoded: lv["sealedLogBB64"] as! String)),
            masterKey: mk,
            boxId: boxId,
            deviceId: lv["deviceB"] as! String
        )
        let merged = MergedVaultState.merge(logs: [logB, logA])
        XCTAssertEqual(
            merged.items.first(where: { $0.id == "folder-kyoto" })?.name,
            lv["expectedFolderName"] as? String
        )
        XCTAssertEqual(
            merged.items.first(where: { $0.id == (cv["itemUuid"] as? String) })?.comicProgress?.pageIndex,
            lv["expectedPageIndex"] as? Int
        )
        XCTAssertEqual(merged.clipLabels["clip-1"], lv["expectedClipLabel"] as? String)
    }

    // MARK: - 2. VaultManager v2 Lifecycle, Change Password & Zero-Plaintext Audit

    func testVaultManagerV2LifecycleAndZeroPlaintextAudit() throws {
        let bio = InMemoryBiometricKeyStore(simulatedBiometry: .faceID)
        let vault = try VaultManager(
            localRoot: tempRoot,
            icloudRootProvider: { nil },
            biometricStore: bio,
            argon2Params: .testing,
            deviceId: "swift-test-device"
        )

        let box = try vault.createBox(
            name: "SWIFT_SECRET_VAULT",
            unlockPolicy: .biometricOrPassword,
            password: "swift-pw-123"
        )
        XCTAssertTrue(box.isUnlocked)
        XCTAssertEqual(box.name, "SWIFT_SECRET_VAULT")

        let folder = try vault.createFolder(boxId: box.id, name: "SWIFT_SECRET_FOLDER")
        let srcFile = tempRoot.appendingPathComponent("input.bin")
        let payload = Data("SWIFT_RAW_SECRET_PAYLOAD_1234567890".utf8)
        try payload.write(to: srcFile)

        let imported = try vault.importFile(
            into: box.id,
            sourceURL: srcFile,
            originalName: "SWIFT_SECRET_FILE.png",
            kind: .photo,
            mimeType: "image/png",
            parentFolderId: folder.id,
            thumbnailData: Data("SWIFT_SECRET_THUMB".utf8)
        )
        XCTAssertEqual(try vault.readItemData(boxId: box.id, itemId: imported.id), payload)
        XCTAssertEqual(
            try vault.readThumbnailData(boxId: box.id, itemId: imported.id),
            Data("SWIFT_SECRET_THUMB".utf8)
        )

        // Instant Change Password
        try vault.changePassword(
            boxId: box.id,
            currentPassword: "swift-pw-123",
            newPassword: "swift-rotated-pw-999"
        )
        vault.lockBox(boxId: box.id)
        XCTAssertThrowsError(try vault.unlockBox(boxId: box.id, password: "swift-pw-123"))

        let unlockedBio = try vault.unlockBox(boxId: box.id, useBiometric: true)
        XCTAssertEqual(unlockedBio.name, "SWIFT_SECRET_VAULT")
        vault.lockBox(boxId: box.id)

        let unlockedNewPw = try vault.unlockBox(boxId: box.id, password: "swift-rotated-pw-999")
        XCTAssertEqual(unlockedNewPw.name, "SWIFT_SECRET_VAULT")
        XCTAssertEqual(try vault.readItemData(boxId: box.id, itemId: imported.id), payload)

        // Zero-plaintext audit across the entire .tamalock bundle
        let bundleURL = tempRoot.appendingPathComponent("\(box.id).tamalock")
        let sentinels = [
            "SWIFT_SECRET_VAULT",
            "SWIFT_SECRET_FOLDER",
            "SWIFT_SECRET_FILE",
            "SWIFT_RAW_SECRET_PAYLOAD",
            "SWIFT_SECRET_THUMB"
        ]
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: bundleURL, includingPropertiesForKeys: nil))
        for case let url as URL in enumerator {
            for s in sentinels {
                XCTAssertFalse(url.path.contains(s), "Sentinel \(s) leaked in path \(url.path)")
            }
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue {
                let raw = try Data(contentsOf: url)
                let text = String(data: raw, encoding: .isoLatin1) ?? ""
                for s in sentinels {
                    XCTAssertFalse(text.contains(s), "Sentinel \(s) leaked in bytes of \(url.lastPathComponent)")
                }
            }
        }
    }

    // MARK: - 3. Live Bidirectional Dart <-> Swift Bundle Interop

    func testCrossLanguageInteropFromEnv() throws {
        guard let rootPath = ProcessInfo.processInfo.environment["TAMALOCK_INTEROP_ROOT"],
              let boxId = ProcessInfo.processInfo.environment["TAMALOCK_INTEROP_BOX_ID"],
              let password = ProcessInfo.processInfo.environment["TAMALOCK_INTEROP_PASSWORD"] else {
            return // Only active when invoked by Dart cross-interop test
        }

        let rootURL = URL(fileURLWithPath: rootPath, isDirectory: true)
        let vault = try VaultManager(
            localRoot: rootURL,
            icloudRootProvider: { nil },
            biometricStore: InMemoryBiometricKeyStore(),
            argon2Params: .testing,
            deviceId: "swift-interop-device"
        )

        let summary = try vault.unlockBox(boxId: boxId, password: password)
        XCTAssertEqual(summary.name, "Dart-Swift Interop Vault")

        let allItems = try vault.listAllItems(boxId: boxId)
        let dartItem = try XCTUnwrap(allItems.first(where: { $0.name == "from_dart.txt" }))
        let decryptedFromDart = try vault.readItemData(boxId: boxId, itemId: dartItem.id)
        XCTAssertEqual(String(data: decryptedFromDart, encoding: .utf8), "Hello from Dart PQ Core!")
        let dartThumb = try vault.readThumbnailData(boxId: boxId, itemId: dartItem.id)
        XCTAssertEqual(String(data: try XCTUnwrap(dartThumb), encoding: .utf8), "DART_THUMB_BYTES")

        // Now Swift imports a brand-new encrypted item into Dart's box!
        let swiftSrc = tempRoot.appendingPathComponent("from_swift.txt")
        try Data("Hello back from Swift TamalockCore!".utf8).write(to: swiftSrc)
        _ = try vault.importFile(
            into: boxId,
            sourceURL: swiftSrc,
            originalName: "from_swift.txt",
            kind: .file,
            mimeType: "text/plain",
            parentFolderId: dartItem.parentFolderId,
            thumbnailData: Data("SWIFT_THUMB_BYTES".utf8)
        )
        vault.lockBox(boxId: boxId)
    }

    // MARK: - 4. Phase 5 Folder Tree, Streaming Importer, Darwin Notifier & TamalockGlassUI

    func testPhase5FolderTreeDarwinNotifierAndGlassTokens() throws {
        let vault = try VaultManager(
            localRoot: tempRoot,
            icloudRootProvider: { nil },
            biometricStore: InMemoryBiometricKeyStore(),
            argon2Params: .testing,
            deviceId: "phase5-test-device"
        )
        let box = try vault.createBox(
            name: "Extensions Vault",
            unlockPolicy: .passwordOnly,
            password: "phase5-password"
        )
        let rootFolder = try vault.createFolder(boxId: box.id, name: "Trips")
        let subFolder = try vault.createFolder(
            boxId: box.id,
            name: "Kyoto 2026",
            parentFolderId: rootFolder.id
        )
        let sample = tempRoot.appendingPathComponent("note.cbz")
        try Data("PK\u{03}\u{04}dummy".utf8).write(to: sample)
        let (kind, mime) = StreamingShareImporter.inferKindAndMime(for: sample, typeIdentifier: nil)
        XCTAssertEqual(kind, .comic)
        XCTAssertEqual(mime, "application/vnd.comicbook+zip")

        let imported = try vault.importFile(
            into: box.id,
            sourceURL: sample,
            originalName: "note.cbz",
            kind: kind,
            mimeType: mime,
            parentFolderId: subFolder.id
        )
        let folders = try vault.listAllFoldersWithCounts(boxId: box.id)
        XCTAssertEqual(folders.count, 2)
        XCTAssertEqual(folders.first(where: { $0.folder.id == subFolder.id })?.itemCount, 1)

        // Verify exportItemToTempFile creates nonexistent nested directory cleanly
        let nestedTempDir = tempRoot.appendingPathComponent("nested/export/dir", isDirectory: true)
        let exportedURL = try vault.exportItemToTempFile(
            boxId: box.id,
            itemId: imported.id,
            in: nestedTempDir
        )
        XCTAssertEqual(try Data(contentsOf: exportedURL), Data("PK\u{03}\u{04}dummy".utf8))
        try? FileManager.default.removeItem(at: exportedURL)

        // Verify ensureUnlockedSession caches session across IPC calls
        let mk = try XCTUnwrap(vault.activeMasterKey(boxId: box.id))
        let firstRead = try vault.ensureUnlockedSession(boxId: box.id, masterKey: mk)
        let secondRead = try vault.ensureUnlockedSession(boxId: box.id, masterKey: mk)
        XCTAssertEqual(firstRead.id, secondRead.id)
        XCTAssertEqual(firstRead.itemCount, secondRead.itemCount)

        // Verify biometric-only box creation and biometric unlock
        let bioStore = InMemoryBiometricKeyStore()
        let bioVault = try VaultManager(
            localRoot: tempRoot.appendingPathComponent("bio_local", isDirectory: true),
            icloudRootProvider: { nil },
            biometricStore: bioStore,
            argon2Params: .testing,
            deviceId: "device-a"
        )
        let bioBox = try bioVault.createBox(
            name: "Bio Vault",
            unlockPolicy: .biometricOnly,
            password: nil
        )
        bioVault.lockBox(boxId: bioBox.id)
        let unlockedBio = try bioVault.unlockBox(boxId: bioBox.id, useBiometric: true)
        XCTAssertTrue(unlockedBio.isUnlocked)

        // Verify Darwin notifier registers, posts, and cleans up cleanly
        let uniqueName = "com.aokazenozomi.tamalock.test.\(UUID().uuidString)"
        let exp = expectation(description: "Darwin notification delivered")
        let notifier = VaultDarwinNotifier(notificationName: uniqueName)
        notifier.startObserving { exp.fulfill() }
        VaultDarwinNotifier.postVaultStateChanged(name: uniqueName)
        wait(for: [exp], timeout: 2.0)
        notifier.stopObserving()
    }

    // MARK: - 5. Security Regression Suite (Round 1)

    func testSecurityRegressionsRound1() throws {
        // 5a. C Argon2id 32-bit integer overflow & parameter bounds
        var out = [UInt8](repeating: 0, count: 32)
        let pwd: [UInt8] = Array("password".utf8)
        let salt: [UInt8] = Array("1234567890abcdef".utf8)

        let rcOverflow1 = tamalock_argon2id_hash_raw(
            1, 1024, 0x40000001, pwd, pwd.count, salt, salt.count, &out, out.count
        )
        XCTAssertNotEqual(rcOverflow1, 0, "C Argon2id must reject parallelism overflow 0x40000001")

        let rcOverflow2 = tamalock_argon2id_hash_raw(
            1, 1024, 0x40000000, pwd, pwd.count, salt, salt.count, &out, out.count
        )
        XCTAssertNotEqual(rcOverflow2, 0, "C Argon2id must reject parallelism overflow 0x40000000")

        let rcHugeMem = tamalock_argon2id_hash_raw(
            1, 600_000, 1, pwd, pwd.count, salt, salt.count, &out, out.count
        )
        XCTAssertNotEqual(rcHugeMem, 0, "C Argon2id must reject excessive m_cost")

        let rcZeroTime = tamalock_argon2id_hash_raw(
            0, 1024, 1, pwd, pwd.count, salt, salt.count, &out, out.count
        )
        XCTAssertNotEqual(rcZeroTime, 0, "C Argon2id must reject t_cost == 0")

        // 5b. Argon2idParams JSON decode rejects hostile DoS/weak params
        let hostileParamsJson = Data(#"{"memoryKiB":1048576,"iterations":1,"parallelism":1,"hashLength":32}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(Argon2idParams.self, from: hostileParamsJson))

        // 5c. ChunkedCipher: empty-file GCM authentication & cross-item UUID swap rejection
        let mk = SymmetricKey(size: .bits256)
        let uuidA = UUID()
        let uuidB = UUID()
        let emptyEnc = try ChunkedCipher.encryptData(Data(), masterKey: mk, fileId: uuidA)
        XCTAssertEqual(emptyEnc.count, ChunkedHeader.headerSize + ChunkedHeader.tagSize)
        XCTAssertEqual(try ChunkedCipher.decryptData(emptyEnc, masterKey: mk, expectedFileId: uuidA), Data())

        var tamperedEmpty = emptyEnc
        tamperedEmpty[tamperedEmpty.count - 1] ^= 0x01
        XCTAssertThrowsError(
            try ChunkedCipher.decryptData(tamperedEmpty, masterKey: mk, expectedFileId: uuidA),
            "Tampered empty-file GCM tag must fail authentication"
        )
        XCTAssertThrowsError(
            try ChunkedCipher.decryptData(emptyEnc, masterKey: mk, expectedFileId: uuidB),
            "Cross-item UUID swap must be rejected"
        )

        // 5d. Cross-box biometricAccount spoofing blocked on unlock & delete
        let bio = InMemoryBiometricKeyStore(simulatedBiometry: .faceID)
        let vault = try VaultManager(
            localRoot: tempRoot.appendingPathComponent("sec_vault", isDirectory: true),
            icloudRootProvider: { nil },
            biometricStore: bio,
            argon2Params: .testing,
            deviceId: "sec-test"
        )
        let victimBox = try vault.createBox(
            name: "Victim",
            unlockPolicy: .biometricOrPassword,
            password: "victim-password"
        )
        let attackerBox = try vault.createBox(
            name: "Attacker",
            unlockPolicy: .biometricOrPassword,
            password: "attacker-password"
        )
        let victimBundle = tempRoot.appendingPathComponent("sec_vault/\(victimBox.id).tamalock")
        let victimManifest = try VaultManifestV2.decode(
            Data(contentsOf: victimBundle.appendingPathComponent("manifest.tml"))
        )
        let victimBioAccount = try XCTUnwrap(
            victimManifest.slots.first(where: { $0.kind == .hybridPqBiometric })?.biometricAccount
        )

        // Rewrite attacker's manifest to reference victim's biometricAccount
        let attackerBundle = tempRoot.appendingPathComponent("sec_vault/\(attackerBox.id).tamalock")
        let attackerManifestURL = attackerBundle.appendingPathComponent("manifest.tml")
        var attackerJson = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: attackerManifestURL)) as? [String: Any]
        )
        var slots = try XCTUnwrap(attackerJson["slots"] as? [[String: Any]])
        for i in slots.indices where (slots[i]["kind"] as? String) == "hybrid_mlkem1024_x25519" {
            slots[i]["biometricAccount"] = victimBioAccount
        }
        attackerJson["slots"] = slots
        try JSONSerialization.data(withJSONObject: attackerJson).write(to: attackerManifestURL)

        vault.lockAllBoxes()
        XCTAssertThrowsError(
            try vault.unlockBox(boxId: attackerBox.id, useBiometric: true),
            "Cross-box biometricAccount spoofing must be rejected on unlock"
        )
        // Deleting attacker box must NOT delete victim's biometric seed!
        try vault.deleteBox(boxId: attackerBox.id)
        let victimUnlocked = try vault.unlockBox(boxId: victimBox.id, useBiometric: true)
        XCTAssertEqual(victimUnlocked.name, "Victim")

        // 5e. Import rejects existing boxId collision & rejects symlinks
        XCTAssertThrowsError(
            try vault.importEncryptedArchive(from: victimBundle),
            "Importing an archive whose boxId already exists must fail closed"
        )

        let maliciousBundle = tempRoot.appendingPathComponent("malicious.tamalock", isDirectory: true)
        try FileManager.default.createDirectory(at: maliciousBundle, withIntermediateDirectories: true)
        try Data(contentsOf: victimBundle.appendingPathComponent("manifest.tml"))
            .write(to: maliciousBundle.appendingPathComponent("manifest.tml"))
        let symlinkItems = maliciousBundle.appendingPathComponent("items")
        try FileManager.default.createSymbolicLink(
            at: symlinkItems,
            withDestinationURL: tempRoot
        )
        XCTAssertThrowsError(
            try BundlePaths.copyBundleWithoutSymlinks(
                from: maliciousBundle,
                to: tempRoot.appendingPathComponent("dest.tamalock"),
                excludeFromBackup: true
            ),
            "Bundle import must reject symlinked subdirectories"
        )

        // 5f. Filename sanitization & safe child containment
        XCTAssertEqual(BundlePaths.sanitizeExportFilename("../../etc/passwd"), "_.._etc_passwd")
        XCTAssertEqual(BundlePaths.sanitizeExportFilename("..."), "item")
        XCTAssertEqual(BundlePaths.sanitizeExportFilename(".."), "item")
        XCTAssertEqual(BundlePaths.sanitizeExportFilename(".zshrc"), "zshrc")
        XCTAssertEqual(BundlePaths.sanitizeExportFilename(".env"), "env")
        XCTAssertEqual(BundlePaths.sanitizeExportFilename("foo:bar.png"), "foo_bar.png")
        XCTAssertEqual(BundlePaths.sanitizeExportFilename("a\0b\nc\u{1F}d\u{7F}.png"), "abcd.png")
        XCTAssertEqual(
            BundlePaths.sanitizeExportFilename(String(repeating: "x", count: 240)).count,
            200
        )
        let child = try BundlePaths.safeChildURL(in: tempRoot, filename: "../escape.txt")
        XCTAssertEqual(
            child.deletingLastPathComponent().standardizedFileURL.path,
            tempRoot.standardizedFileURL.resolvingSymlinksInPath().path
        )

        // 5g. Round 2: ChunkedCipher.readRange authenticates 0-byte empty file & rejects non-zero reserved bytes
        let forgedEmptyURL = tempRoot.appendingPathComponent("forged_empty.tmi")
        try tamperedEmpty.write(to: forgedEmptyURL)
        XCTAssertThrowsError(
            try ChunkedCipher.readRange(
                at: forgedEmptyURL,
                masterKey: mk,
                offset: 0,
                length: 0,
                expectedFileId: uuidA
            ),
            "readRange must authenticate 0-byte file GCM tag even for length == 0"
        )
        var badReserved = emptyEnc
        badReserved[5] = 0x01
        XCTAssertThrowsError(try ChunkedHeader.deserialize(badReserved))

        // 5h. Round 2: biometricOnly box cannot disable biometrics
        let bioOnly = try vault.createBox(
            name: "Bio Only",
            unlockPolicy: .biometricOnly,
            password: nil
        )
        XCTAssertThrowsError(
            try vault.setBiometricEnabled(boxId: bioOnly.id, enabled: false),
            "Disabling biometrics on a passwordless box must fail closed"
        )

        // 5i. Round 2: Uppercase boxId in manifest.tml is canonicalized so lockBox() wipes RAM session
        let upperBundle = tempRoot.appendingPathComponent("sec_vault/\(bioOnly.id).tamalock/manifest.tml")
        var upperJson = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: upperBundle)) as? [String: Any]
        )
        upperJson["boxId"] = bioOnly.id.uppercased()
        let decodedUpper = try VaultManifestV2.decode(JSONSerialization.data(withJSONObject: upperJson))
        XCTAssertEqual(decodedUpper.boxId, bioOnly.id.lowercased())

        // 5j. Round 2: Non-UUID itemId fails closed instead of skipping expectedFileId check
        XCTAssertThrowsError(try vault.readItemData(boxId: bioOnly.id, itemId: "not-a-uuid"))
    }

    func testReadBoundedRegularFileRejectsOversizedSymlinkAndNonRegular() throws {
        let regularURL = tempRoot.appendingPathComponent("bounded.bin")
        let payload = Data(repeating: 0x42, count: 128)
        try payload.write(to: regularURL)

        // Exact boundary succeeds
        let readExact = try BundlePaths.readBoundedRegularFile(at: regularURL, maxBytes: 128)
        XCTAssertEqual(readExact, payload)

        // Exceeding maxBytes by 1 byte fails closed
        XCTAssertThrowsError(
            try BundlePaths.readBoundedRegularFile(at: regularURL, maxBytes: 127),
            "readBoundedRegularFile must reject files exceeding maxBytes"
        )

        // Symbolic link fails closed via O_NOFOLLOW
        let symlinkURL = tempRoot.appendingPathComponent("link.bin")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: regularURL)
        XCTAssertThrowsError(
            try BundlePaths.readBoundedRegularFile(at: symlinkURL, maxBytes: 1024),
            "readBoundedRegularFile must reject symbolic links"
        )

        // Directory (non-regular file) fails closed via fstat S_IFREG check
        let dirURL = tempRoot.appendingPathComponent("subdir", isDirectory: true)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        XCTAssertThrowsError(
            try BundlePaths.readBoundedRegularFile(at: dirURL, maxBytes: 1024),
            "readBoundedRegularFile must reject directories / non-regular files"
        )

        // Oversized manifest.tml is rejected before JSON decoding in copyBundleWithoutSymlinks
        let hugeBundle = tempRoot.appendingPathComponent("huge.tamalock", isDirectory: true)
        try FileManager.default.createDirectory(at: hugeBundle, withIntermediateDirectories: true)
        let hugeManifest = Data(repeating: 0x20, count: VaultManifestV2.maxManifestBytes + 1)
        try hugeManifest.write(to: hugeBundle.appendingPathComponent("manifest.tml"))
        XCTAssertThrowsError(
            try BundlePaths.copyBundleWithoutSymlinks(
                from: hugeBundle,
                to: tempRoot.appendingPathComponent("huge_dest.tamalock"),
                excludeFromBackup: true
            ),
            "copyBundleWithoutSymlinks must reject oversized manifest.tml"
        )
    }

    func testMetadataLogStoreCommitOpsPreservesStateOnWriteFailure() throws {
        let localRoot = tempRoot.appendingPathComponent("crdt_vault", isDirectory: true)
        let paths = BundlePaths(localBoxesRoot: localRoot, icloudBoxesRootProvider: { nil })
        let store = MetadataLogStore(paths: paths, deviceId: "dev-atomic")
        let boxId = UUID().uuidString.lowercased()
        let boxDir = try paths.bundleDirectory(boxId: boxId, storageMode: .local)
        try paths.ensureBundleSubdirectories(boxDir: boxDir, excludeFromBackup: true)
        let masterKey = CryptoPrimitives.generateMasterKey()
        try store.writeInitialLog(boxDir: boxDir, boxId: boxId, masterKey: masterKey)

        // Replace `meta` directory with a regular file so writeAtomically fails deterministically
        // even under elevated/root permissions where chmod 0o500 might be bypassed.
        let metaDir = boxDir.appendingPathComponent("meta", isDirectory: true)
        try FileManager.default.removeItem(at: metaDir)
        try Data("blocker".utf8).write(to: metaDir)

        var localOps: [VaultMetaOp] = []
        var state = MergedVaultState()
        let op = VaultMetaOp(
            ts: HlcTimestamp(wallMs: 1_700_000_000_000, counter: 0, deviceId: "dev-atomic"),
            targetId: UUID().uuidString.lowercased(),
            body: .upsertFolder(UpsertFolderPayload(name: "ShouldNotPersist", parentFolderId: nil, createdAtMs: 1_700_000_000_000))
        )

        XCTAssertThrowsError(
            try store.commitOps(
                [op],
                boxDir: boxDir,
                boxId: boxId,
                masterKey: masterKey,
                localOps: &localOps,
                state: &state
            ),
            "commitOps must throw when durable write fails"
        )
        XCTAssertTrue(localOps.isEmpty, "localOps must remain unchanged after failed commitOps")
        XCTAssertTrue(state.items.isEmpty, "in-memory CRDT state must remain unchanged after failed commitOps")
    }

    func testStreamingShareImporterAbortsWhenAuthorizationRevoked() async throws {
        let vault = try VaultManager(
            localRoot: tempRoot.appendingPathComponent("share_vault", isDirectory: true),
            icloudRootProvider: { nil },
            biometricStore: InMemoryBiometricKeyStore(),
            argon2Params: .testing,
            deviceId: "share-test"
        )
        let box = try vault.createBox(
            name: "Share Box",
            unlockPolicy: .passwordOnly,
            password: "share-password"
        )

        let src1 = tempRoot.appendingPathComponent("file1.txt")
        let src2 = tempRoot.appendingPathComponent("file2.txt")
        try Data("first-secret".utf8).write(to: src1)
        try Data("second-secret".utf8).write(to: src2)

        let p1 = NSItemProvider(contentsOf: src1)!
        let p2 = NSItemProvider(contentsOf: src2)!

        final class FlagBox: @unchecked Sendable {
            private let lock = NSLock()
            private var calls = 0
            func next() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                calls += 1
                // Allow first item's 3 checks (pre-load, post-load, pre-import), then revoke on item 2.
                return calls <= 3
            }
        }
        let flag = FlagBox()

        do {
            _ = try await StreamingShareImporter.importProviders(
                [p1, p2],
                into: box.id,
                parentFolderId: nil,
                vault: vault,
                isAuthorized: { flag.next() },
                onProgress: { _ in }
            )
            XCTFail("Expected importProviders to abort with TamalockError.boxLocked once revoked")
        } catch let error as TamalockError {
            if case .boxLocked(let lockedId) = error {
                XCTAssertEqual(lockedId, box.id)
            } else {
                XCTFail("Unexpected TamalockError: \(error)")
            }
        }

        XCTAssertFalse(vault.isBoxUnlocked(boxId: box.id), "Vault session must be locked on revocation")
        let stageDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tamalock_share_stage", isDirectory: true)
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: stageDir.path),
            "Staging directory must be cleaned up on mid-batch revocation"
        )

        // Re-unlock and confirm only the first file was imported before revocation
        _ = try vault.unlockBox(boxId: box.id, password: "share-password")
        let items = try vault.listAllItems(boxId: box.id)
        XCTAssertEqual(items.count, 1)
    }

    // MARK: - 5. Trickplay Key Separation, Unknown CRDT Op Preservation & .tpt Cleanup

    func testTrickplayKeyDomainSeparationAndDeleteCleanup() throws {
        let master = SymmetricKey(data: Data(1...32))
        let keyA = CryptoPrimitives.deriveTrickplayKey(masterKey: master, itemUuid: "item-aaa")
        let keyB = CryptoPrimitives.deriveTrickplayKey(masterKey: master, itemUuid: "item-bbb")
        let keyAUpper = CryptoPrimitives.deriveTrickplayKey(masterKey: master, itemUuid: "ITEM-AAA")
        let thumbA = CryptoPrimitives.deriveThumbKey(masterKey: master, itemUuid: "item-aaa")

        XCTAssertEqual(
            keyA.withUnsafeBytes { Data($0) },
            keyAUpper.withUnsafeBytes { Data($0) }
        )
        XCTAssertNotEqual(
            keyA.withUnsafeBytes { Data($0) },
            keyB.withUnsafeBytes { Data($0) }
        )
        XCTAssertNotEqual(
            keyA.withUnsafeBytes { Data($0) },
            thumbA.withUnsafeBytes { Data($0) }
        )

        let localRoot = tempRoot.appendingPathComponent("tpt_vault", isDirectory: true)
        let vault = try VaultManager(
            localRoot: localRoot,
            icloudRootProvider: { nil },
            biometricStore: InMemoryBiometricKeyStore(),
            argon2Params: .testing,
            deviceId: "tpt-test"
        )
        let box = try vault.createBox(
            name: "TPT Box",
            unlockPolicy: .passwordOnly,
            password: "pw"
        )
        let src = tempRoot.appendingPathComponent("sample.mp4")
        try Data("video-bytes".utf8).write(to: src)
        let item = try vault.importFile(
            into: box.id,
            sourceURL: src,
            originalName: "sample.mp4",
            kind: .video,
            mimeType: "video/mp4",
            parentFolderId: nil
        )
        let paths = BundlePaths(localBoxesRoot: localRoot, icloudBoxesRootProvider: { nil })
        let (boxDir, _) = try paths.locateBundle(boxId: box.id)
        let tptURL = try paths.trickplayURL(boxDir: boxDir, itemId: item.id)
        try FileManager.default.createDirectory(
            at: tptURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("encrypted-tpt".utf8).write(to: tptURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tptURL.path))

        try vault.deleteItem(boxId: box.id, itemId: item.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tptURL.path))
    }

    func testMetadataLogPreservesUnknownAndUpsertMediaProgressOps() throws {
        let rawJSON = """
        {
          "version": 1,
          "deviceId": "dev-a",
          "ops": [
            {
              "opId": "prog-1",
              "ts": { "wallMs": 1000, "counter": 0, "deviceId": "dev-a" },
              "kind": "upsert_media_progress",
              "targetId": "vid-1",
              "payload": {
                "positionMilliseconds": 12500,
                "durationMilliseconds": 60000,
                "playbackRate": 1.25,
                "lastOpenedAtMilliseconds": 1000
              }
            },
            {
              "opId": "future-1",
              "ts": { "wallMs": 2000, "counter": 1, "deviceId": "dev-a" },
              "kind": "future_sync_marker_v9",
              "targetId": "vid-1",
              "payload": { "tag": "alpha", "count": 7 }
            }
          ]
        }
        """
        let decoded = try JSONDecoder().decode(EncryptedMetadataLog.self, from: Data(rawJSON.utf8))
        XCTAssertEqual(decoded.ops.count, 2)
        let reencoded = try JSONEncoder().encode(decoded)
        let roundTripped = try JSONDecoder().decode(EncryptedMetadataLog.self, from: reencoded)
        XCTAssertEqual(roundTripped.ops.count, 2)

        let compactKeys = Set(roundTripped.ops.map(\.compactionKey))
        XCTAssertTrue(compactKeys.contains("media_progress:vid-1"))
        XCTAssertTrue(compactKeys.contains("unknown:future_sync_marker_v9:vid-1:future-1"))
    }
}
