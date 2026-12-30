import Foundation
import UniformTypeIdentifiers
import XCTest
@testable import TamalockCore

final class ExtensionIntegrationTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("TamalockExtTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        StreamingShareImporter.purgeStagingDirectory()
        try? FileManager.default.removeItem(at: tempRoot)
    }

    private func makeCmsWrappedProvision(entitlements: [String: Any]) throws -> Data {
        let plist: [String: Any] = ["Entitlements": entitlements]
        let xml = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        var wrapped = Data([0x30, 0x82, 0x01, 0x00, 0x06, 0x09])
        wrapped.append(xml)
        wrapped.append(Data([0xA0, 0x03, 0x02, 0x01, 0x00]))
        return wrapped
    }

    func testAppleContainerIdentityAppGroupPriorityAndParentFallback() throws {
        let provision = try makeCmsWrappedProvision(entitlements: [
            "com.apple.security.application-groups": ["group.com.sideload.fromprovision"],
            "keychain-access-groups": ["TEAM123.*", "TEAM123.com.aokazenozomi.tamalock.shared"]
        ])

        // 1. Direct ALTAppGroups wins over embedded.mobileprovision and NSExtension
        XCTAssertEqual(
            AppleContainerIdentity.resolveAppGroupIdentifier(
                infoDictionary: [
                    "ALTAppGroups": ["group.com.altstore.direct"],
                    "NSExtension": ["NSExtensionFileProviderDocumentGroup": "group.com.ext"]
                ],
                parentInfoDictionary: ["ALTAppGroups": ["group.com.altstore.parent"]],
                provisionData: provision
            ),
            "group.com.altstore.direct"
        )

        // 2. Parent ALTAppGroups wins over embedded.mobileprovision
        XCTAssertEqual(
            AppleContainerIdentity.resolveAppGroupIdentifier(
                infoDictionary: ["NSExtension": ["NSExtensionFileProviderDocumentGroup": "group.com.ext"]],
                parentInfoDictionary: ["ALTAppGroups": ["group.com.altstore.parent"]],
                provisionData: provision
            ),
            "group.com.altstore.parent"
        )

        // 3. embedded.mobileprovision wins when ALTAppGroups absent
        XCTAssertEqual(
            AppleContainerIdentity.resolveAppGroupIdentifier(
                infoDictionary: ["NSExtension": ["NSExtensionFileProviderDocumentGroup": "group.com.ext"]],
                parentInfoDictionary: nil,
                provisionData: provision
            ),
            "group.com.sideload.fromprovision"
        )

        // 4. NSExtensionFileProviderDocumentGroup used when neither ALTAppGroups nor provision present
        XCTAssertEqual(
            AppleContainerIdentity.resolveAppGroupIdentifier(
                infoDictionary: ["NSExtension": ["NSExtensionFileProviderDocumentGroup": "group.com.ext"]],
                parentInfoDictionary: nil,
                provisionData: nil
            ),
            "group.com.ext"
        )

        // 5. Default fallback
        XCTAssertEqual(
            AppleContainerIdentity.resolveAppGroupIdentifier(
                infoDictionary: [:],
                parentInfoDictionary: nil,
                provisionData: nil
            ),
            AppleContainerIdentity.defaultAppGroupIdentifier
        )

        // 6. Parent .app lookup from an embedded .appex bundle
        let appURL = tempRoot.appendingPathComponent("Runner.app", isDirectory: true)
        let appexURL = appURL.appendingPathComponent("PlugIns/Share.appex", isDirectory: true)
        try FileManager.default.createDirectory(at: appexURL, withIntermediateDirectories: true)
        let parentPlist: [String: Any] = [
            "CFBundleIdentifier": "com.example.runner",
            "ALTAppGroups": ["group.com.parent.bundle"]
        ]
        try PropertyListSerialization.data(fromPropertyList: parentPlist, format: .xml, options: 0)
            .write(to: appURL.appendingPathComponent("Info.plist"))
        let extPlist: [String: Any] = ["CFBundleIdentifier": "com.example.runner.share"]
        try PropertyListSerialization.data(fromPropertyList: extPlist, format: .xml, options: 0)
            .write(to: appexURL.appendingPathComponent("Info.plist"))
        try provision.write(to: appURL.appendingPathComponent("embedded.mobileprovision"))

        let extBundle = try XCTUnwrap(Bundle(url: appexURL))
        XCTAssertEqual(
            AppleContainerIdentity.resolveAppGroupIdentifier(bundle: extBundle),
            "group.com.parent.bundle"
        )
        XCTAssertEqual(
            AppleContainerIdentity.resolveKeychainAccessGroup(bundle: extBundle),
            "TEAM123.com.aokazenozomi.tamalock.shared"
        )
    }

    func testAppleContainerIdentityKeychainGroupSkipsWildcardsAndUnexpandedVars() throws {
        let wildcardOnly = try makeCmsWrappedProvision(entitlements: [
            "keychain-access-groups": ["TEAM999.*", "$(AppIdentifierPrefix)com.foo"]
        ])
        XCTAssertEqual(
            AppleContainerIdentity.resolveKeychainAccessGroup(
                infoDictionary: ["AppIdentifierPrefix": "TEAM999."],
                provisionData: wildcardOnly
            ),
            "TEAM999.\(AppleContainerIdentity.sharedKeychainAccessGroupSuffix)"
        )
        XCTAssertNil(
            AppleContainerIdentity.resolveKeychainAccessGroup(
                infoDictionary: ["AppIdentifierPrefix": "$(AppIdentifierPrefix)"],
                provisionData: wildcardOnly
            )
        )
        XCTAssertNil(
            AppleContainerIdentity.resolveKeychainAccessGroup(
                infoDictionary: ["AppIdentifierPrefix": ""],
                provisionData: nil
            )
        )

        let concrete = try makeCmsWrappedProvision(entitlements: [
            "keychain-access-groups": ["ABCDE12345.*", "ABCDE12345.custom.group"]
        ])
        XCTAssertEqual(
            AppleContainerIdentity.resolveKeychainAccessGroup(
                infoDictionary: ["AppIdentifierPrefix": "TEAM999."],
                provisionData: concrete
            ),
            "ABCDE12345.custom.group"
        )
    }

    func testFileProviderDomainSyncShouldEvictAndReAddDomain() {
        let boxId = "4068f8cf-1527-4415-9c9c-8cbac75171a2"

        // Already locked, redacted, and present on disk -> do NOT remove/re-add!
        XCTAssertFalse(
            FileProviderDomainSync.shouldEvictAndReAddDomain(
                boxId: boxId,
                displayName: "Locked Box",
                previouslyUnlockedBoxIds: [],
                bundleExists: true
            )
        )

        // Was unlocked -> must evict and redact
        XCTAssertTrue(
            FileProviderDomainSync.shouldEvictAndReAddDomain(
                boxId: boxId,
                displayName: "Locked Box",
                previouslyUnlockedBoxIds: [boxId],
                bundleExists: true
            )
        )
        XCTAssertTrue(
            FileProviderDomainSync.shouldEvictAndReAddDomain(
                boxId: boxId.uppercased(),
                displayName: "Locked Box",
                previouslyUnlockedBoxIds: [boxId],
                bundleExists: true
            )
        )

        // Display name still exposed -> must evict and redact
        XCTAssertTrue(
            FileProviderDomainSync.shouldEvictAndReAddDomain(
                boxId: boxId,
                displayName: "Private Vault",
                previouslyUnlockedBoxIds: [],
                bundleExists: true
            )
        )

        // Bundle deleted -> must evict
        XCTAssertTrue(
            FileProviderDomainSync.shouldEvictAndReAddDomain(
                boxId: boxId,
                displayName: "Locked Box",
                previouslyUnlockedBoxIds: [],
                bundleExists: false
            )
        )
    }

    func testStreamingShareImporterStagesPlainTextAndImportsUrlProvider() async throws {
        let stageDir = tempRoot.appendingPathComponent("stage", isDirectory: true)
        let staged = try StreamingShareImporter.stagePlainText(
            "Hello encrypted world",
            suggestedName: "../My Note.txt",
            in: stageDir
        )
        XCTAssertEqual(staged.filename, "_My Note.txt")
        XCTAssertEqual(staged.mimeType, "text/plain")
        XCTAssertEqual(staged.kind, .file)
        XCTAssertEqual(try String(contentsOf: staged.url, encoding: .utf8), "Hello encrypted world")

        let vault = try VaultManager(
            localRoot: tempRoot.appendingPathComponent("vault_root", isDirectory: true),
            icloudRootProvider: { nil },
            biometricStore: InMemoryBiometricKeyStore(),
            argon2Params: .testing,
            deviceId: "ext-test-device"
        )
        let box = try vault.createBox(
            name: "Share Box",
            unlockPolicy: .passwordOnly,
            password: "test-password"
        )
        let provider = NSItemProvider(object: "https://example.com" as NSString)
        let count = try await StreamingShareImporter.importProviders(
            [provider],
            into: box.id,
            parentFolderId: nil,
            vault: vault,
            onProgress: { _ in }
        )
        XCTAssertEqual(count, 1)
        let items = try vault.listAllItems(boxId: box.id)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].mimeType, "text/plain")
        XCTAssertEqual(items[0].kind, .file)
        XCTAssertTrue(items[0].name.hasSuffix(".txt"))
        let saved = try vault.readItemData(boxId: box.id, itemId: items[0].id)
        XCTAssertEqual(String(data: saved, encoding: .utf8), "https://example.com")

        let globalStageDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tamalock_share_stage", isDirectory: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: globalStageDir.path))
    }

    func testAppleContainerIdentityMacOSAppexAndProvisionProfile() throws {
        let provision = try makeCmsWrappedProvision(entitlements: [
            "com.apple.security.application-groups": ["group.com.macos.provision"],
            "keychain-access-groups": ["MACTEAM123.com.aokazenozomi.tamalock.shared"]
        ])
        let appURL = tempRoot.appendingPathComponent("Tamalock.app", isDirectory: true)
        let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
        let appexURL = contentsURL.appendingPathComponent("PlugIns/Share.appex", isDirectory: true)
        let appexContentsURL = appexURL.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: appexContentsURL, withIntermediateDirectories: true)

        let parentPlist: [String: Any] = [
            "CFBundleIdentifier": "com.example.mac.runner",
            "ALTAppGroups": ["group.com.macos.parent"]
        ]
        try PropertyListSerialization.data(fromPropertyList: parentPlist, format: .xml, options: 0)
            .write(to: contentsURL.appendingPathComponent("Info.plist"))
        let extPlist: [String: Any] = ["CFBundleIdentifier": "com.example.mac.runner.share"]
        try PropertyListSerialization.data(fromPropertyList: extPlist, format: .xml, options: 0)
            .write(to: appexContentsURL.appendingPathComponent("Info.plist"))
        try provision.write(to: contentsURL.appendingPathComponent("embedded.provisionprofile"))

        let extBundle = try XCTUnwrap(Bundle(url: appexURL))
        let appBundle = try XCTUnwrap(Bundle(url: appURL))
        XCTAssertEqual(
            AppleContainerIdentity.resolveAppGroupIdentifier(bundle: extBundle),
            "group.com.macos.parent"
        )
        XCTAssertEqual(
            AppleContainerIdentity.resolveKeychainAccessGroup(bundle: extBundle),
            "MACTEAM123.com.aokazenozomi.tamalock.shared"
        )
        XCTAssertEqual(
            AppleContainerIdentity.resolveKeychainAccessGroup(bundle: appBundle),
            "MACTEAM123.com.aokazenozomi.tamalock.shared"
        )
    }

    func testStreamingShareImporterRejectsSymlinkErrorAndFileUrlDataFallback() async throws {
        let vault = try VaultManager(
            localRoot: tempRoot.appendingPathComponent("reject_vault", isDirectory: true),
            icloudRootProvider: { nil },
            biometricStore: InMemoryBiometricKeyStore(),
            argon2Params: .testing,
            deviceId: "ext-reject-device"
        )
        let box = try vault.createBox(
            name: "Reject Box",
            unlockPolicy: .passwordOnly,
            password: "test-password"
        )

        // 1. Symlink returned by loadFileRepresentation must throw TamalockError.corruptedContainer.
        // Note: NSItemProvider overwrites a file representation if registerDataRepresentation
        // is also called for the same UTI, so register only the file representation per case.
        let targetFile = tempRoot.appendingPathComponent("secret.txt")
        try Data("SECRET".utf8).write(to: targetFile)
        let symlinkURL = tempRoot.appendingPathComponent("link.txt")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: targetFile)

        let symlinkProvider = NSItemProvider()
        symlinkProvider.registerFileRepresentation(
            forTypeIdentifier: UTType.data.identifier,
            fileOptions: [],
            visibility: .all
        ) { completion in
            completion(symlinkURL, false, nil)
            return nil
        }
        do {
            _ = try await StreamingShareImporter.importProviders(
                [symlinkProvider],
                into: box.id,
                parentFolderId: nil,
                vault: vault,
                onProgress: { _ in }
            )
            XCTFail("Expected symlinked file representation to throw")
        } catch TamalockError.corruptedContainer {
            // Expected
        } catch {
            XCTFail("Expected TamalockError.corruptedContainer, got \(error)")
        }
        XCTAssertTrue(try vault.listAllItems(boxId: box.id).isEmpty)

        // 2. Real loadFileRepresentation error must propagate (code 42), never import fake data.
        let failingProvider = NSItemProvider()
        failingProvider.registerFileRepresentation(
            forTypeIdentifier: UTType.image.identifier,
            fileOptions: [],
            visibility: .all
        ) { completion in
            completion(nil, false, NSError(domain: "TestError", code: 42))
            return nil
        }
        do {
            _ = try await StreamingShareImporter.importProviders(
                [failingProvider],
                into: box.id,
                parentFolderId: nil,
                vault: vault,
                onProgress: { _ in }
            )
            XCTFail("Expected loadFileRepresentation error to propagate")
        } catch let error as NSError {
            let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
            XCTAssertTrue(
                error.code == 42 || underlying?.code == 42,
                "Expected TestError(42) directly or as NSUnderlyingErrorKey, got \(error)"
            )
        }
        XCTAssertTrue(try vault.listAllItems(boxId: box.id).isEmpty)

        // 3. UTType.fileURL-only data rep pointing to a missing file must return 0 cleanly, never import literal URL bytes.
        let fileUrlProvider = NSItemProvider()
        fileUrlProvider.suggestedName = "photo.jpg"
        fileUrlProvider.registerDataRepresentation(
            forTypeIdentifier: UTType.fileURL.identifier,
            visibility: .all
        ) { completion in
            completion(Data("file:///nonexistent/photo.jpg".utf8), nil)
            return nil
        }
        let fileUrlCount = try await StreamingShareImporter.importProviders(
            [fileUrlProvider],
            into: box.id,
            parentFolderId: nil,
            vault: vault,
            onProgress: { _ in }
        )
        XCTAssertEqual(fileUrlCount, 0)
        XCTAssertTrue(try vault.listAllItems(boxId: box.id).isEmpty)

        // 3b. UTType.fileURL-only pointing to a real regular file imports its exact payload (not "file:///...").
        let fileUrlPayloadURL = tempRoot.appendingPathComponent("file_url_only.bin")
        try Data("FILE_URL_ONLY_BYTES".utf8).write(to: fileUrlPayloadURL)
        let regularFileUrlOnlyProvider = NSItemProvider()
        regularFileUrlOnlyProvider.registerDataRepresentation(
            forTypeIdentifier: UTType.fileURL.identifier,
            visibility: .all
        ) { completion in
            completion(Data(fileUrlPayloadURL.absoluteString.utf8), nil)
            return nil
        }
        let regularFileUrlCount = try await StreamingShareImporter.importProviders(
            [regularFileUrlOnlyProvider],
            into: box.id,
            parentFolderId: nil,
            vault: vault,
            onProgress: { _ in }
        )
        XCTAssertEqual(regularFileUrlCount, 1)
        let regularItems = try vault.listAllItems(boxId: box.id)
        XCTAssertEqual(regularItems.count, 1)
        XCTAssertEqual(
            String(data: try vault.readItemData(boxId: box.id, itemId: regularItems[0].id), encoding: .utf8),
            "FILE_URL_ONLY_BYTES"
        )
        try vault.deleteItem(boxId: box.id, itemId: regularItems[0].id)

        // 3c. UTType.fileURL-only pointing to a live symlink must throw TamalockError.corruptedContainer.
        let symlinkFileUrlOnlyProvider = NSItemProvider()
        symlinkFileUrlOnlyProvider.registerDataRepresentation(
            forTypeIdentifier: UTType.fileURL.identifier,
            visibility: .all
        ) { completion in
            completion(Data(symlinkURL.absoluteString.utf8), nil)
            return nil
        }
        do {
            _ = try await StreamingShareImporter.importProviders(
                [symlinkFileUrlOnlyProvider],
                into: box.id,
                parentFolderId: nil,
                vault: vault,
                onProgress: { _ in }
            )
            XCTFail("Expected UTType.fileURL symlink to throw TamalockError.corruptedContainer")
        } catch TamalockError.corruptedContainer {
            // Expected
        } catch {
            XCTFail("Expected TamalockError.corruptedContainer, got \(error)")
        }
        XCTAssertTrue(try vault.listAllItems(boxId: box.id).isEmpty)

        // 4. Real NSItemProvider(contentsOf:) for a .txt file must import file contents, not "file:///...".
        let realTxtURL = tempRoot.appendingPathComponent("real_note.txt")
        try Data("REAL_TXT_PAYLOAD".utf8).write(to: realTxtURL)
        let realTxtProvider = try XCTUnwrap(NSItemProvider(contentsOf: realTxtURL))
        let realTxtCount = try await StreamingShareImporter.importProviders(
            [realTxtProvider],
            into: box.id,
            parentFolderId: nil,
            vault: vault,
            onProgress: { _ in }
        )
        XCTAssertEqual(realTxtCount, 1)
        let importedItems = try vault.listAllItems(boxId: box.id)
        XCTAssertEqual(importedItems.count, 1)
        XCTAssertEqual(
            String(data: try vault.readItemData(boxId: box.id, itemId: importedItems[0].id), encoding: .utf8),
            "REAL_TXT_PAYLOAD"
        )
    }

    func testStreamingShareImporterSkipsWhitespacePlainTextAndUrl() async throws {
        let vault = try VaultManager(
            localRoot: tempRoot.appendingPathComponent("ws_vault", isDirectory: true),
            icloudRootProvider: { nil },
            biometricStore: InMemoryBiometricKeyStore(),
            argon2Params: .testing,
            deviceId: "ext-ws-device"
        )
        let box = try vault.createBox(
            name: "Whitespace Box",
            unlockPolicy: .passwordOnly,
            password: "test-password"
        )

        let whitespaceText = NSItemProvider(object: "   \n\t  " as NSString)
        let whitespaceUrl = NSItemProvider()
        whitespaceUrl.registerDataRepresentation(
            forTypeIdentifier: UTType.url.identifier,
            visibility: .all
        ) { completion in
            completion(Data("   ".utf8), nil)
            return nil
        }

        let count = try await StreamingShareImporter.importProviders(
            [whitespaceText, whitespaceUrl],
            into: box.id,
            parentFolderId: nil,
            vault: vault,
            onProgress: { _ in }
        )
        XCTAssertEqual(count, 0)
        XCTAssertTrue(try vault.listAllItems(boxId: box.id).isEmpty)
    }

    func testStreamingShareImporterImportsRealUrlProviderAndBoundedDataFallback() async throws {
        let vault = try VaultManager(
            localRoot: tempRoot.appendingPathComponent("url_vault", isDirectory: true),
            icloudRootProvider: { nil },
            biometricStore: InMemoryBiometricKeyStore(),
            argon2Params: .testing,
            deviceId: "ext-url-device"
        )
        let box = try vault.createBox(
            name: "URL Box",
            unlockPolicy: .passwordOnly,
            password: "test-password"
        )

        // Real public.url provider (not public.utf8-plain-text) exercising loadUrlString.
        let realUrlProvider = NSItemProvider(object: NSURL(string: "https://example.com/path")!)
        XCTAssertTrue(realUrlProvider.hasItemConformingToTypeIdentifier(UTType.url.identifier))
        XCTAssertFalse(realUrlProvider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier))

        let urlCount = try await StreamingShareImporter.importProviders(
            [realUrlProvider],
            into: box.id,
            parentFolderId: nil,
            vault: vault,
            onProgress: { _ in }
        )
        XCTAssertEqual(urlCount, 1)
        let urlItems = try vault.listAllItems(boxId: box.id)
        XCTAssertEqual(urlItems.count, 1)
        XCTAssertEqual(urlItems[0].mimeType, "text/plain")
        XCTAssertEqual(
            String(data: try vault.readItemData(boxId: box.id, itemId: urlItems[0].id), encoding: .utf8),
            "https://example.com/path"
        )

        // Genuine unavailable file representation on non-.fileURL data uses bounded fallback.
        let smallBytes = Data("SMALL_FALLBACK_PAYLOAD".utf8)
        let fallbackProvider = NSItemProvider()
        fallbackProvider.suggestedName = "fallback"
        fallbackProvider.registerFileRepresentation(
            forTypeIdentifier: UTType.png.identifier,
            fileOptions: [],
            visibility: .all
        ) { completion in
            completion(nil, false, nil)
            return nil
        }
        fallbackProvider.registerDataRepresentation(
            forTypeIdentifier: UTType.png.identifier,
            visibility: .all
        ) { completion in
            completion(smallBytes, nil)
            return nil
        }
        let fallbackCount = try await StreamingShareImporter.importProviders(
            [fallbackProvider],
            into: box.id,
            parentFolderId: nil,
            vault: vault,
            onProgress: { _ in }
        )
        XCTAssertEqual(fallbackCount, 1)
        let allItems = try vault.listAllItems(boxId: box.id)
        let fallbackItem = try XCTUnwrap(allItems.first { $0.name.hasSuffix(".png") })
        XCTAssertEqual(try vault.readItemData(boxId: box.id, itemId: fallbackItem.id), smallBytes)

        // Oversized data fallback (> maxInMemoryFallbackBytes) fails closed.
        let hugeProvider = NSItemProvider()
        hugeProvider.registerDataRepresentation(
            forTypeIdentifier: UTType.png.identifier,
            visibility: .all
        ) { completion in
            completion(Data(count: StreamingShareImporter.maxInMemoryFallbackBytes + 1), nil)
            return nil
        }
        do {
            _ = try await StreamingShareImporter.loadDataRepresentationFallback(
                from: hugeProvider,
                type: .png,
                fallbackName: "huge"
            )
            XCTFail("Expected oversized data fallback to throw")
        } catch TamalockError.invalidArgument {
            // Expected
        } catch {
            XCTFail("Expected TamalockError.invalidArgument, got \(error)")
        }
    }

    func testDirtyDomainMarkersPersistAndForceEvictionAfterStaleSession() throws {
        let suiteName = "com.aokazenozomi.tamalock.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SharedSessionKeyStore(dirtyDomainsDefaults: defaults)
        let boxId = "4068f8cf-1527-4415-9c9c-8cbac75171a2"

        XCTAssertTrue(store.dirtyDomainBoxIds().isEmpty)
        store.markDomainDirty(boxId: boxId.uppercased())
        XCTAssertEqual(store.dirtyDomainBoxIds(), [boxId])

        // Even when session expired/purged and displayName remained "Locked Box"
        // (TamalockFileProviderUI unlock), dirty marker forces eviction.
        XCTAssertTrue(
            FileProviderDomainSync.shouldEvictAndReAddDomain(
                boxId: boxId,
                displayName: "Locked Box",
                previouslyUnlockedBoxIds: [],
                dirtyDomainBoxIds: store.dirtyDomainBoxIds(),
                bundleExists: true
            )
        )

        store.clearDomainDirty(boxId: boxId)
        XCTAssertTrue(store.dirtyDomainBoxIds().isEmpty)
        XCTAssertFalse(
            FileProviderDomainSync.shouldEvictAndReAddDomain(
                boxId: boxId,
                displayName: "Locked Box",
                previouslyUnlockedBoxIds: [],
                dirtyDomainBoxIds: store.dirtyDomainBoxIds(),
                bundleExists: true
            )
        )
    }
}
