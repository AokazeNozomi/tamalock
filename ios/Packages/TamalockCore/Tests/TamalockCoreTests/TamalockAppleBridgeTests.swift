import CoreGraphics
import Foundation
import PDFKit
import TamalockAppleBridge
import TamalockCore
import XCTest

final class TamalockAppleBridgeTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("tamalock_apple_bridge_tests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    func testAppGroupPreferencesStorePersistsAllowedKeysAndRejectsUnknown() {
        let suiteName = "com.aokazenozomi.tamalock.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppGroupPreferencesStore(defaults: defaults)
        XCTAssertTrue(store.write(key: "pref.themeMode", value: "dark"))
        XCTAssertFalse(store.write(key: "pref.glassOpticalProfile", value: "clear"))
        XCTAssertFalse(store.write(key: "pref.unknownKey", value: "nope"))

        let snapshot = store.readAll()
        XCTAssertEqual(snapshot.count, 1)
        XCTAssertEqual(snapshot["pref.themeMode"] as? String, "dark")
        XCTAssertNil(snapshot["pref.glassOpticalProfile"])
        XCTAssertNil(snapshot["pref.unknownKey"])
        XCTAssertNil(defaults.object(forKey: "pref.unknownKey"))

        XCTAssertTrue(store.write(key: "pref.themeMode", value: nil))
        XCTAssertNil(store.readAll()["pref.themeMode"])
    }

    func testAppleTempStagingGuardCleanupValidationAndDedup() throws {
        let fm = FileManager.default
        let shareDir = tempRoot.appendingPathComponent("tamalock_share_abc123", isDirectory: true)
        let otherDir = tempRoot.appendingPathComponent("unrelated_dir", isDirectory: true)
        try fm.createDirectory(at: shareDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: otherDir, withIntermediateDirectories: true)

        let validFile = shareDir.appendingPathComponent("photo.jpg")
        try Data([0xFF, 0xD8, 0xFF]).write(to: validFile)
        let outsideFile = otherDir.appendingPathComponent("secret.txt")
        try Data("secret".utf8).write(to: outsideFile)
        let symlinkInShare = shareDir.appendingPathComponent("escape.txt")
        try fm.createSymbolicLink(at: symlinkInShare, withDestinationURL: outsideFile)

        XCTAssertNotNil(
            AppleTempStagingGuard.validatedShareCleanupURL(shareDir.path, tempDirectory: tempRoot)
        )
        XCTAssertNil(
            AppleTempStagingGuard.validatedShareCleanupURL(otherDir.path, tempDirectory: tempRoot)
        )
        XCTAssertNil(
            AppleTempStagingGuard.validatedShareCleanupURL(
                tempRoot.appendingPathComponent("nested/tamalock_share_x").path,
                tempDirectory: tempRoot
            )
        )

        let validated = AppleTempStagingGuard.validatedStagedShareURLs(
            paths: [validFile.path, outsideFile.path, symlinkInShare.path],
            cleanupURL: shareDir
        )
        XCTAssertEqual(validated.map(\.lastPathComponent), ["photo.jpg"])

        var used = Set<String>()
        XCTAssertEqual(
            AppleTempStagingGuard.deduplicateFilename("cover.png", usedLowercased: &used),
            "cover.png"
        )
        XCTAssertEqual(
            AppleTempStagingGuard.deduplicateFilename("COVER.png", usedLowercased: &used),
            "COVER (2).png"
        )
        XCTAssertEqual(
            AppleTempStagingGuard.deduplicateFilename("../dir/cover.png", usedLowercased: &used),
            "_dir_cover.png"
        )

        XCTAssertEqual(AppleTempStagingGuard.sanitizeExtension("MP4"), "mp4")
        XCTAssertEqual(AppleTempStagingGuard.sanitizeExtension("../p.n.g"), "png")
        XCTAssertEqual(AppleTempStagingGuard.sanitizeExtension("éß٢\u{212A}"), "bin")

        AppleTempStagingGuard.purgeAllTempStaging(in: tempRoot)
        XCTAssertFalse(fm.fileExists(atPath: shareDir.path))
        XCTAssertTrue(fm.fileExists(atPath: otherDir.path))
    }

    func testAppleTempStagingGuardAuthorizedBundleSource() throws {
        let fm = FileManager.default
        let boxesRoot = tempRoot.appendingPathComponent("Boxes", isDirectory: true)
        let boxBundle = boxesRoot.appendingPathComponent("box-1.tamalock", isDirectory: true)
        let outsideBundle = tempRoot.appendingPathComponent("evil.tamalock", isDirectory: true)
        let wrongExt = boxesRoot.appendingPathComponent("not-a-box.txt")
        let symlinkBundle = boxesRoot.appendingPathComponent("link.tamalock")
        try fm.createDirectory(at: boxBundle, withIntermediateDirectories: true)
        try fm.createDirectory(at: outsideBundle, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: wrongExt)
        try fm.createSymbolicLink(at: symlinkBundle, withDestinationURL: outsideBundle)

        XCTAssertTrue(
            AppleTempStagingGuard.isAuthorizedBundleSource(boxBundle, allowedRoots: [boxesRoot])
        )
        XCTAssertFalse(
            AppleTempStagingGuard.isAuthorizedBundleSource(outsideBundle, allowedRoots: [boxesRoot])
        )
        XCTAssertFalse(
            AppleTempStagingGuard.isAuthorizedBundleSource(wrongExt, allowedRoots: [boxesRoot])
        )
        XCTAssertFalse(
            AppleTempStagingGuard.isAuthorizedBundleSource(symlinkBundle, allowedRoots: [boxesRoot])
        )
    }

    func testPdfSessionStoreLockEpochInvalidation() throws {
        let pdfData = makeOnePagePdfData()
        let store = PdfSessionStore()

        let epochBefore = store.currentLockEpoch
        let opened = try store.open(data: pdfData)
        let sessionId = opened.sessionId
        XCTAssertEqual(opened.pageCount, 1)
        XCTAssertEqual(opened.pages.count, 1)
        XCTAssertEqual(store.activeSessionCount, 1)

        let rendered = try store.renderPage(sessionId: sessionId, pageIndex: 0, maxDim: 256)
        XCTAssertFalse(rendered.isEmpty)

        store.clearAll()
        XCTAssertEqual(store.activeSessionCount, 0)
        XCTAssertGreaterThan(store.currentLockEpoch, epochBefore)

        XCTAssertThrowsError(
            try store.renderPage(sessionId: sessionId, pageIndex: 0, maxDim: 256)
        )
        XCTAssertThrowsError(
            try store.open(data: pdfData, expectedEpoch: epochBefore)
        ) { error in
            guard case TamalockError.boxLocked("pdf") = error else {
                XCTFail("Expected boxLocked(\"pdf\"), got \(error)")
                return
            }
        }
    }

    func testComicSessionRegistryLockEpochInvalidation() throws {
        let registry = ComicSessionRegistry()
        let epochBefore = registry.currentLockEpoch
        XCTAssertEqual(registry.activeSessionCount, 0)

        registry.closeAll()
        XCTAssertGreaterThan(registry.currentLockEpoch, epochBefore)

        XCTAssertThrowsError(
            try registry.openSession(
                bytes: Data([0x52, 0x61, 0x72, 0x21]),
                fileExtension: "cbr",
                title: "test",
                expectedEpoch: epochBefore
            )
        ) { error in
            guard case TamalockError.boxLocked("comic") = error else {
                XCTFail("Expected boxLocked(\"comic\"), got \(error)")
                return
            }
        }
        XCTAssertEqual(registry.activeSessionCount, 0)
    }

    func testComicArchiveSessionOpensCB7ReadsPageAndCloses() throws {
        let png = Data(Self.onePixelPNGBytes)
        let session = try ComicArchiveSession.open(
            bytes: Data(Self.minimalCB7Bytes),
            fileExtension: "cb7",
            title: "CB7Test"
        )
        defer { session.close() }

        XCTAssertEqual(session.format, "CB7")
        XCTAssertEqual(session.pages.count, 1)
        XCTAssertEqual(session.pages[0].name, "001.png")
        XCTAssertEqual(try session.pageData(at: 0), png)

        session.close()
        XCTAssertThrowsError(try session.pageData(at: 0)) { error in
            guard case TamalockError.boxLocked("comic") = error else {
                XCTFail("Expected boxLocked(\"comic\"), got \(error)")
                return
            }
        }
    }

    func testComicArchiveSessionCorruptRARCleansUpTempDir() {
        let before = comicTempDirNames()
        XCTAssertThrowsError(
            try ComicArchiveSession.open(
                bytes: Data("not-a-valid-rar".utf8),
                fileExtension: "cbr",
                title: "corrupt"
            )
        ) { error in
            guard case TamalockError.corruptedContainer = error else {
                XCTFail("Expected corruptedContainer, got \(error)")
                return
            }
        }
        let leaked = comicTempDirNames().subtracting(before)
        XCTAssertTrue(leaked.isEmpty, "Expected corrupt RAR open to leave no temp dirs, found \(leaked)")
    }

    func testComicArchiveSessionOpensCBROpaqueTempDirPermissionsAndCleansUp() throws {
        let fm = FileManager.default
        let before = comicTempDirNames()
        let png = Data(Self.onePixelPNGBytes)
        let session = try ComicArchiveSession.open(
            bytes: Data(Self.minimalCBRBytes),
            fileExtension: "cbr",
            title: "SecretTitle"
        )
        defer { session.close() }

        XCTAssertEqual(session.format, "CBR")
        XCTAssertEqual(session.pages.count, 1)
        XCTAssertEqual(session.pages[0].name, "001.png")
        XCTAssertEqual(try session.pageData(at: 0), png)

        let created = comicTempDirNames().subtracting(before)
        let expectedDirName = "tamalock_comic_\(session.sessionId)"
        XCTAssertEqual(created, [expectedDirName])
        XCTAssertFalse(expectedDirName.localizedCaseInsensitiveContains("SecretTitle"))

        let tempDir = fm.temporaryDirectory.appendingPathComponent(expectedDirName, isDirectory: true)
        let dirAttrs = try fm.attributesOfItem(atPath: tempDir.path)
        let dirPerms = (dirAttrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(dirPerms, 0o700)

        let dirEntries = try fm.contentsOfDirectory(atPath: tempDir.path)
        XCTAssertEqual(dirEntries.count, 1)
        for entry in dirEntries {
            XCTAssertFalse(entry.localizedCaseInsensitiveContains("SecretTitle"))
            let fileAttrs = try fm.attributesOfItem(atPath: tempDir.appendingPathComponent(entry).path)
            let filePerms = (fileAttrs[.posixPermissions] as? NSNumber)?.intValue
            XCTAssertEqual(filePerms, 0o600)
        }

        session.close()
        XCTAssertFalse(fm.fileExists(atPath: tempDir.path))
        XCTAssertTrue(comicTempDirNames().subtracting(before).isEmpty)
        XCTAssertThrowsError(try session.pageData(at: 0)) { error in
            guard case TamalockError.boxLocked("comic") = error else {
                XCTFail("Expected boxLocked(\"comic\"), got \(error)")
                return
            }
        }
    }

    func testComicArchiveSessionRejectsEmptyBytesAndUnsupportedExtension() {
        XCTAssertThrowsError(
            try ComicArchiveSession.open(
                bytes: Data(),
                fileExtension: "cb7",
                title: "empty"
            )
        ) { error in
            guard case TamalockError.corruptedContainer = error else {
                XCTFail("Expected corruptedContainer, got \(error)")
                return
            }
        }

        XCTAssertThrowsError(
            try ComicArchiveSession.open(
                bytes: Data([0x01, 0x02, 0x03]),
                fileExtension: "tar",
                title: "unsupported"
            )
        ) { error in
            guard case TamalockError.invalidArgument = error else {
                XCTFail("Expected invalidArgument, got \(error)")
                return
            }
        }
    }

    func testResolveEnvironmentMatchesCloudSyncKindToICloudAvailability() throws {
        let suiteName = "com.aokazenozomi.tamalock.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let env = try AppleVaultEnvironmentResolver.resolveEnvironment(
            biometricStore: InMemoryBiometricKeyStore(simulatedBiometry: .faceID),
            appGroupId: suiteName,
            defaults: defaults,
            allowTempFallback: true
        )
        XCTAssertEqual(env.cloudSyncKind, env.isICloudAvailable ? "icloud" : "none")
    }

    private func makeOnePagePdfData() -> Data {
        let mutable = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: 200, height: 300)
        guard let consumer = CGDataConsumer(data: mutable as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return Data()
        }
        ctx.beginPDFPage(nil)
        ctx.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        ctx.fill(CGRect(x: 20, y: 20, width: 160, height: 260))
        ctx.endPDFPage()
        ctx.closePDF()
        return mutable as Data
    }

    private func comicTempDirNames() -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(
            atPath: FileManager.default.temporaryDirectory.path
        )) ?? []
        return Set(names.filter { $0.hasPrefix("tamalock_comic_") })
    }

    private static let onePixelPNGBytes: [UInt8] = [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
        0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE, 0x00, 0x00, 0x00,
        0x0C, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0x00,
        0x00, 0x03, 0x01, 0x01, 0x00, 0xC9, 0xFE, 0x92, 0xEF, 0x00, 0x00, 0x00,
        0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
    ]

    private static let minimalCB7Bytes: [UInt8] = [
        0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C, 0x00, 0x04, 0x06, 0x37, 0xDB, 0xDE,
        0x45, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x32, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x10, 0x1D, 0xB7, 0xA8, 0x89, 0x50, 0x4E, 0x47,
        0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x02, 0x00, 0x00,
        0x00, 0x90, 0x77, 0x53, 0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0x00, 0x00, 0x03, 0x01, 0x01,
        0x00, 0xC9, 0xFE, 0x92, 0xEF, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
        0x44, 0xAE, 0x42, 0x60, 0x82, 0x01, 0x04, 0x06, 0x00, 0x01, 0x09, 0x45,
        0x00, 0x07, 0x0B, 0x01, 0x00, 0x01, 0x01, 0x00, 0x0C, 0x45, 0x00, 0x08,
        0x0A, 0x01, 0x51, 0x0F, 0xDA, 0x02, 0x00, 0x00, 0x05, 0x01, 0x11, 0x11,
        0x00, 0x30, 0x00, 0x30, 0x00, 0x31, 0x00, 0x2E, 0x00, 0x70, 0x00, 0x6E,
        0x00, 0x67, 0x00, 0x00, 0x00, 0x00, 0x00,
    ]

    private static let minimalCBRBytes: [UInt8] = [
        0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00, 0xCF, 0x90, 0x73, 0x00, 0x00,
        0x0D, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xEB, 0x18, 0x74, 0x00,
        0x80, 0x27, 0x00, 0x45, 0x00, 0x00, 0x00, 0x45, 0x00, 0x00, 0x00, 0x03,
        0x51, 0x0F, 0xDA, 0x02, 0x00, 0x00, 0x00, 0x00, 0x1D, 0x30, 0x07, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x30, 0x30, 0x31, 0x2E, 0x70, 0x6E, 0x67, 0x89,
        0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49,
        0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08,
        0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE, 0x00, 0x00, 0x00, 0x0C,
        0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0x00, 0x00,
        0x03, 0x01, 0x01, 0x00, 0xC9, 0xFE, 0x92, 0xEF, 0x00, 0x00, 0x00, 0x00,
        0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82, 0xC4, 0x3D, 0x7B, 0x00,
        0x40, 0x07, 0x00,
    ]
}
