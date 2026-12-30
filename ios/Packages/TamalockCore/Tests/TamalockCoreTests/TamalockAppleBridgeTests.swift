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
}
