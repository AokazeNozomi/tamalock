import AVFoundation
import Flutter
import TamalockCore
import MediaPlayer
import PDFKit
import Photos
import PhotosUI
import UIKit
import UniformTypeIdentifiers
#if canImport(Vision)
import Vision
#endif
#if canImport(VisionKit)
import VisionKit
#endif

/// Thin native Apple OS bridge (`com.aokazenozomi.tamalock/platform`) powering the
/// cross-platform Dart `TamalockBundleStore`:
/// - App Group & iCloud root directory resolution + shared `deviceId`
/// - Keychain biometric 96-byte PQ seed CRUD (`KeychainBiometricKeyStore`)
/// - Live `SharedSessionKeyStore` + `FileProviderDomainSync` unlock/lock sync
/// - Shared App Group `UserDefaults` preferences (`themeMode`, lock flags, etc.)
/// - Thin UIKit pickers & ephemeral share sheets returning file metadata to Dart
final class ApplePlatformBridge: NSObject, FlutterPlugin {
    private static let channelName = "com.aokazenozomi.tamalock/platform"
    private static let appGroupId = VaultManager.appGroupIdentifier
    private static let instanceLock = NSLock()
    private static weak var activeInstance: ApplePlatformBridge?

    private let biometricStore = KeychainBiometricKeyStore()
    private let sessionStore = SharedSessionKeyStore()
    private let darwinNotifier = VaultDarwinNotifier()
    private let comicSessions = ComicSessionRegistry()
    private let comicVaultLock = NSLock()
    private var _comicVault: VaultManager?
    private let workQueue = DispatchQueue(label: "com.aokazenozomi.tamalock.platform", qos: .userInitiated)
    private var activePhotoDelegate: PHPickerBridgeDelegate?
    private var activeCameraDelegate: CameraPickerBridgeDelegate?
    private var activeDocDelegate: DocumentBridgeDelegate?
    private var methodChannel: FlutterMethodChannel?
    private var dropChannel: FlutterMethodChannel?
    private var iosDragRegions: [IosDragRegion] = []
    private var iosDragInteraction: UIDragInteraction?
    private weak var iosDragHostView: UIView?
    private let dragLock = NSLock()
    private var dragLockEpoch: UInt64 = 0
    private var lastKnownActiveBoxIds: Set<String> = []
    private var ephemeralDragDirs: [URL] = []
    private var pdfSessions: [String: PDFDocument] = [:]
    private var pdfLockEpoch: UInt64 = 0
    private let pdfLock = NSLock()
    private var remoteCommandsConfigured = false
    private var pageContextMenus: [PageContextMenuRegion] = []
    private var contextMenuInteraction: UIContextMenuInteraction?
    private weak var contextMenuHostView: UIView?
    private var activePreviewRegion: PageContextMenuRegion?
    private var visionOverlayImageView: UIImageView?
#if canImport(VisionKit)
    private var visionInteraction: ImageAnalysisInteraction?
    private var visionAnalysisTask: Task<Void, Never>?
#endif

    static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(
            name: channelName,
            binaryMessenger: registrar.messenger()
        )
        let dropChannel = FlutterMethodChannel(
            name: "com.aokazenozomi.tamalock/desktop_drop",
            binaryMessenger: registrar.messenger()
        )
        let instance = ApplePlatformBridge()
        instance.methodChannel = channel
        instance.dropChannel = dropChannel
        dropChannel.setMethodCallHandler { [weak instance] call, result in
            instance?.handleDropChannelCall(call, result: result)
        }
        instanceLock.lock()
        activeInstance = instance
        instanceLock.unlock()
        instance.darwinNotifier.startObserving { [weak instance, weak channel] in
            instance?.workQueue.async {
                instance?.reconcileRevokedNativeSessions()
                DispatchQueue.main.async {
                    channel?.invokeMethod("vaultStateChanged", arguments: nil)
                }
            }
        }
        registrar.addMethodCallDelegate(instance, channel: channel)
    }

    /// Thread-safe hook invoked when iOS signals device lock / protected data
    /// becoming unavailable. Tears down all active native sessions and notifies
    /// Flutter via `osSessionLocked` so Dart immediately wipes in-memory keys.
    static func notifyOsSessionLocked() {
        instanceLock.lock()
        let instance = activeInstance
        instanceLock.unlock()
        if let instance {
            instance.handleOsSessionLocked()
        } else {
            purgeAllTempStaging()
        }
    }

    private func comicVault(createIfNeeded: Bool) -> VaultManager? {
        comicVaultLock.lock()
        defer { comicVaultLock.unlock() }
        if _comicVault == nil, createIfNeeded {
            _comicVault = try? VaultManager(biometricStore: biometricStore)
        }
        return _comicVault
    }

    private func handleOsSessionLocked() {
        dragLock.lock()
        lastKnownActiveBoxIds.removeAll()
        dragLock.unlock()
        bumpDragLockEpochAndPurge()
        clearAllPdfSessions()
        comicSessions.closeAll()
        comicVault(createIfNeeded: false)?.lockAllBoxes()
        Self.purgeAllTempStaging()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.clearIosDragRegionsOnMain()
            self.handleClearNowPlaying()
            self.updatePageContextMenus(rawRegions: [])
            Task { @MainActor [weak self] in
                self?.dismissVisionOverlay()
            }
            self.methodChannel?.invokeMethod("osSessionLocked", arguments: nil)
        }
    }

    private func reconcileRevokedNativeSessions() {
        let active = sessionStore.activeUnlockedBoxIds()
        let activeLower = Set(active.map { $0.lowercased() })
        dragLock.lock()
        let revoked = lastKnownActiveBoxIds.subtracting(activeLower)
        lastKnownActiveBoxIds = activeLower
        dragLock.unlock()
        for boxId in comicSessions.activeBoxIds() where !activeLower.contains(boxId.lowercased()) {
            comicSessions.closeSessions(forBoxId: boxId)
            comicVault(createIfNeeded: false)?.lockBox(boxId: boxId)
        }
        DispatchQueue.main.async { [weak self] in
            self?.clearIosDragRegionsOnMain(keepingBoxIds: activeLower)
        }
        if !revoked.isEmpty {
            bumpDragLockEpochAndPurge()
            clearAllPdfSessions()
        }
        if active.isEmpty {
            bumpDragLockEpochAndPurge()
            clearAllPdfSessions()
            comicSessions.closeAll()
            comicVault(createIfNeeded: false)?.lockAllBoxes()
            DispatchQueue.main.async {
                self.handleClearNowPlaying()
            }
            Task { @MainActor in self.dismissVisionOverlay() }
            Self.purgeAllTempStaging()
        }
    }

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]

        switch call.method {
        case "getEnvironment":
            runAsync(result) { try self.resolveEnvironment() }

        case "biometricSeedCreate":
            runAsync(result) {
                guard let account = args["account"] as? String else {
                    throw TamalockError.invalidArgument("Missing account.")
                }
                let seed = try self.biometricStore.createSecret(account: account)
                return FlutterStandardTypedData(bytes: seed)
            }

        case "biometricSeedFetch":
            runAsync(result) {
                guard let account = args["account"] as? String else {
                    throw TamalockError.invalidArgument("Missing account.")
                }
                let reason = (args["reason"] as? String) ?? "Unlock Tamalock"
                let seed = try self.biometricStore.fetchSecret(account: account, reason: reason)
                return FlutterStandardTypedData(bytes: seed)
            }

        case "biometricSeedDelete":
            runAsync(result) {
                guard let account = args["account"] as? String else {
                    throw TamalockError.invalidArgument("Missing account.")
                }
                self.biometricStore.deleteSecret(account: account)
                return nil
            }

        case "syncDomains":
            let raw = (args["boxes"] as? [[String: Any]]) ?? []
            let descriptors = raw.compactMap { entry -> (id: String, name: String)? in
                guard let id = entry["id"] as? String, let name = entry["name"] as? String else {
                    return nil
                }
                return (id: id, name: name)
            }
            FileProviderDomainSync.shared.syncDomainDescriptors(descriptors)
            result(nil)

        case "syncSessionUnlock":
            guard let boxId = args["boxId"] as? String,
                  let boxName = args["boxName"] as? String,
                  let keyData = (args["masterKeyBytes"] as? FlutterStandardTypedData)?.data else {
                result(flutterError(TamalockError.invalidArgument("Missing unlock sync args.")))
                return
            }
            runAsync(result) {
                FileProviderDomainSync.shared.notifyBoxUnlocked(
                    boxId: boxId,
                    boxName: boxName,
                    masterKeyData: keyData
                )
                self.dragLock.lock()
                self.lastKnownActiveBoxIds.insert(boxId.lowercased())
                self.dragLock.unlock()
                return nil
            }

        case "listUnlockedSessionBoxIds":
            runAsync(result) {
                Array(self.sessionStore.activeUnlockedBoxIds())
            }

        case "syncSessionLock":
            guard let boxId = args["boxId"] as? String else {
                result(flutterError(TamalockError.invalidArgument("Missing boxId.")))
                return
            }
            let boxName = (args["boxName"] as? String) ?? "Box"
            runAsync(result) {
                self.dragLock.lock()
                self.lastKnownActiveBoxIds.remove(boxId.lowercased())
                self.dragLock.unlock()
                self.bumpDragLockEpochAndPurge()
                self.clearAllPdfSessions()
                self.comicSessions.closeSessions(forBoxId: boxId)
                self.comicVault(createIfNeeded: false)?.lockBox(boxId: boxId)
                DispatchQueue.main.async { [weak self] in
                    self?.clearIosDragRegionsOnMain(boxId: boxId)
                    self?.handleClearNowPlaying()
                }
                Task { @MainActor in self.dismissVisionOverlay() }
                FileProviderDomainSync.shared.notifyBoxLocked(boxId: boxId, boxName: boxName)
                Self.purgeAllTempStaging()
                return nil
            }

        case "syncSessionLockAll":
            let raw = (args["boxes"] as? [[String: Any]]) ?? []
            let descriptors = raw.compactMap { entry -> (id: String, name: String)? in
                guard let id = entry["id"] as? String, let name = entry["name"] as? String else {
                    return nil
                }
                return (id: id, name: name)
            }
            runAsync(result) {
                self.dragLock.lock()
                self.lastKnownActiveBoxIds.removeAll()
                self.dragLock.unlock()
                self.bumpDragLockEpochAndPurge()
                self.clearAllPdfSessions()
                self.comicSessions.closeAll()
                self.comicVault(createIfNeeded: false)?.lockAllBoxes()
                DispatchQueue.main.async { [weak self] in
                    self?.clearIosDragRegionsOnMain()
                    self?.handleClearNowPlaying()
                }
                Task { @MainActor in self.dismissVisionOverlay() }
                FileProviderDomainSync.shared.notifyAllBoxesLocked(descriptors: descriptors)
                Self.purgeAllTempStaging()
                return nil
            }

        case "getBoxLabels":
            runAsync(result) {
                self.sessionStore.loadAllBoxLabels()
            }

        case "setBoxLabel":
            guard let boxId = args["boxId"] as? String,
                  let name = args["name"] as? String else {
                result(flutterError(TamalockError.invalidArgument("Missing box label args.")))
                return
            }
            runAsync(result) {
                self.sessionStore.storeBoxLabel(name, forBoxId: boxId)
                return nil
            }

        case "deleteBoxLabel":
            guard let boxId = args["boxId"] as? String else {
                result(flutterError(TamalockError.invalidArgument("Missing boxId.")))
                return
            }
            runAsync(result) {
                self.sessionStore.removeBoxLabel(forBoxId: boxId)
                return nil
            }

        case "getPrefs":
            result(readSharedPrefs())

        case "setPref":
            guard let key = args["key"] as? String else {
                result(flutterError(TamalockError.invalidArgument("Missing pref key.")))
                return
            }
            writeSharedPref(key: key, value: args["value"])
            result(nil)

        case "pickPhotos":
            let deleteOriginals = (args["deleteOriginals"] as? Bool) ?? false
            handlePickPhotos(deleteOriginals: deleteOriginals, result: result)

        case "captureFromCamera":
            handleCaptureFromCamera(result: result)

        case "deletePhotoAssets":
            let assetIds = (args["assetIds"] as? [String]) ?? []
            handleDeletePhotoAssets(assetIds: assetIds, result: result)

        case "pickFiles":
            let allowMultiple = (args["allowMultiple"] as? Bool) ?? true
            handlePickFiles(allowMultiple: allowMultiple, result: result)

        case "pickBundle":
            handlePickBundle(result: result)

        case "exportBundle":
            guard let sourcePath = args["sourcePath"] as? String,
                  let suggestedName = args["suggestedName"] as? String else {
                result(flutterError(TamalockError.invalidArgument("Missing exportBundle args.")))
                return
            }
            handleExportBundle(sourcePath: sourcePath, suggestedName: suggestedName, result: result)

        case "shareDecryptedFiles":
            guard let files = args["files"] as? [[String: Any]], !files.isEmpty else {
                result(flutterError(TamalockError.invalidArgument("Missing share files.")))
                return
            }
            handleShareDecryptedFiles(files: files, result: result)

        case "shareStagedFiles":
            guard let paths = args["paths"] as? [String], !paths.isEmpty else {
                result(flutterError(TamalockError.invalidArgument("Missing staged share paths.")))
                return
            }
            let cleanupDir = args["cleanupDirPath"] as? String
            handleShareStagedFiles(paths: paths, cleanupDirPath: cleanupDir, result: result)

        case "openComicSession":
            runAsync(result) {
                guard let boxId = args["boxId"] as? String,
                      let itemId = args["itemId"] as? String,
                      let vault = self.comicVault(createIfNeeded: true) else {
                    throw TamalockError.invalidArgument("Missing boxId or itemId.")
                }
                guard let key = self.sessionStore.loadMasterKey(forBoxId: boxId) else {
                    throw TamalockError.boxLocked(boxId)
                }
                try vault.ensureUnlockedSession(boxId: boxId, masterKey: key)
                let manifest = try self.comicSessions.openSession(vault: vault, boxId: boxId, itemId: itemId)
                let encoder = JSONEncoder()
                let data = try encoder.encode(manifest)
                return try JSONSerialization.jsonObject(with: data)
            }

        case "readComicPage":
            runAsync(result) {
                guard let sessionId = args["sessionId"] as? String,
                      let pageIndex = (args["pageIndex"] as? NSNumber)?.intValue else {
                    throw TamalockError.invalidArgument("Missing sessionId or pageIndex.")
                }
                if let sessionBoxId = self.comicSessions.boxId(forSessionId: sessionId),
                   self.sessionStore.loadMasterKey(forBoxId: sessionBoxId) == nil {
                    self.comicSessions.closeSessions(forBoxId: sessionBoxId)
                    self.comicVault(createIfNeeded: false)?.lockBox(boxId: sessionBoxId)
                    throw TamalockError.boxLocked(sessionBoxId)
                }
                return FlutterStandardTypedData(
                    bytes: try self.comicSessions.pageData(sessionId: sessionId, pageIndex: pageIndex)
                )
            }

        case "closeComicSession":
            if let sessionId = args["sessionId"] as? String {
                comicSessions.closeSession(sessionId)
            }
            result(nil)

        case "pdfOpenFromBytes":
            runAsync(result) {
                guard let typed = args["bytes"] as? FlutterStandardTypedData else {
                    throw TamalockError.invalidArgument("Missing PDF bytes.")
                }
                return try self.openPdfInMemory(data: typed.data)
            }

        case "pdfRenderPage":
            runAsync(result) {
                guard let sessionId = args["sessionId"] as? String,
                      let pageIndex = (args["pageIndex"] as? NSNumber)?.intValue else {
                    throw TamalockError.invalidArgument("Missing PDF render args.")
                }
                let maxDim = (args["maxPixelDimension"] as? NSNumber)?.intValue ?? 2048
                let png = try self.renderPdfPage(sessionId: sessionId, pageIndex: pageIndex, maxDim: maxDim)
                return FlutterStandardTypedData(bytes: png)
            }

        case "pdfClose":
            if let sessionId = args["sessionId"] as? String {
                pdfLock.lock()
                pdfSessions.removeValue(forKey: sessionId)
                pdfLock.unlock()
            }
            result(nil)

        case "updateNowPlaying":
            DispatchQueue.main.async {
                self.handleUpdateNowPlaying(args: args)
                result(nil)
            }

        case "clearNowPlaying":
            DispatchQueue.main.async {
                self.handleClearNowPlaying()
                result(nil)
            }

        case "setPageContextMenus":
            let rawRegions = args["regions"] as? [[String: Any]] ?? []
            DispatchQueue.main.async {
                self.updatePageContextMenus(rawRegions: rawRegions)
                result(nil)
            }

        case "visionIsSupported":
            Task { @MainActor in
                result(self.isVisionKitSupported())
            }

        case "visionDetectCapabilities":
            guard let typed = args["bytes"] as? FlutterStandardTypedData else {
                result(["hasSubject": false, "hasText": false])
                return
            }
            Task { @MainActor in
                let caps = await self.detectVisionCapabilities(imageData: typed.data)
                result(["hasSubject": caps.hasSubject, "hasText": caps.hasText])
            }

        case "visionPresentOverlay":
            guard let typed = args["bytes"] as? FlutterStandardTypedData,
                  let x = (args["x"] as? NSNumber)?.doubleValue,
                  let y = (args["y"] as? NSNumber)?.doubleValue,
                  let width = (args["width"] as? NSNumber)?.doubleValue,
                  let height = (args["height"] as? NSNumber)?.doubleValue,
                  let mode = args["mode"] as? String else {
                result("error")
                return
            }
            let rect = CGRect(x: x, y: y, width: width, height: height)
            Task { @MainActor in
                self.presentVisionOverlay(imageData: typed.data, rect: rect, mode: mode, result: result)
            }

        case "visionDismissOverlay":
            Task { @MainActor in
                self.dismissVisionOverlay()
                result(nil)
            }

        case "showDictionaryLookup":
            let term = (args["term"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            Task { @MainActor in
                result(self.presentNativeDictionary(term: term))
            }

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Environment & App Group Preferences

    private func sharedDefaults() -> UserDefaults {
        UserDefaults(suiteName: Self.appGroupId) ?? .standard
    }

    private func resolveEnvironment() throws -> [String: Any] {
        let fm = FileManager.default
        let localRoot: URL
        if let groupURL = fm.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupId) {
            localRoot = groupURL.appendingPathComponent("TamalockVault/Boxes", isDirectory: true)
        } else {
            let appSupport = try fm.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            localRoot = appSupport.appendingPathComponent("TamalockVault/Boxes", isDirectory: true)
        }
        try fm.createDirectory(
            at: localRoot,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        var mutableLocal = localRoot
        var localRv = URLResourceValues()
        localRv.isExcludedFromBackup = true
        try? mutableLocal.setResourceValues(localRv)

        let icloudRoot = fm
            .url(forUbiquityContainerIdentifier: nil)?
            .appendingPathComponent("Documents/TamalockVault/Boxes", isDirectory: true)
        if let icloudRoot {
            try? fm.createDirectory(at: icloudRoot, withIntermediateDirectories: true)
        }

        let defaults = sharedDefaults()
        let devKey = "com.aokazenozomi.tamalock.deviceId.v2"
        let deviceId: String
        if let existing = defaults.string(forKey: devKey), !existing.isEmpty {
            deviceId = existing
        } else {
            deviceId = UUID().uuidString.lowercased()
            defaults.set(deviceId, forKey: devKey)
        }

        let supportsCamera: Bool = Thread.isMainThread
            ? UIImagePickerController.isSourceTypeAvailable(.camera)
            : DispatchQueue.main.sync { UIImagePickerController.isSourceTypeAvailable(.camera) }

        var env: [String: Any] = [
            "biometryKind": biometricStore.availableBiometry().rawValue,
            "isICloudAvailable": icloudRoot != nil,
            "localBoxesPath": localRoot.path,
            "deviceId": deviceId,
            "supportsCamera": supportsCamera
        ]
        if let icloudRoot {
            env["icloudBoxesPath"] = icloudRoot.path
        }
        return env
    }

    private func readSharedPrefs() -> [String: Any] {
        let defaults = sharedDefaults()
        let keys = [
            "pref.themeMode",
            "pref.glassOpticalProfile",
            "pref.autoLockOnBackground",
            "pref.lockOnFold",
            "pref.deleteOriginalsByDefault",
            "pref.mangaPagesGridColumns",
            "pref.showMediaInfoOnLockScreen",
            "pref.readerDefaultsJson"
        ]
        var out: [String: Any] = [:]
        for key in keys {
            if let value = defaults.object(forKey: key) {
                out[key] = value
            }
        }
        return out
    }

    private static let allowedPrefKeys: Set<String> = [
        "pref.themeMode",
        "pref.glassOpticalProfile",
        "pref.autoLockOnBackground",
        "pref.lockOnFold",
        "pref.deleteOriginalsByDefault",
        "pref.mangaPagesGridColumns",
        "pref.showMediaInfoOnLockScreen",
        "pref.readerDefaultsJson"
    ]

    private func writeSharedPref(key: String, value: Any?) {
        guard Self.allowedPrefKeys.contains(key) else { return }
        let defaults = sharedDefaults()
        if let value {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: - In-Memory PDFKit Renderer

    private static let maxPdfSessions = 4
    private static let maxPdfRenderPixels: CGFloat = 16_000_000

    private func openPdfInMemory(data: Data) throws -> [String: Any] {
        pdfLock.lock()
        let startEpoch = pdfLockEpoch
        pdfLock.unlock()

        guard let doc = PDFDocument(data: data), doc.pageCount > 0 else {
            throw TamalockError.storageError("Could not open PDF document.")
        }
        let cappedCount = min(doc.pageCount, 10_000)
        let sessionId = "pdf-\(UUID().uuidString.lowercased())"
        var pages: [[String: Any]] = []
        pages.reserveCapacity(cappedCount)
        for i in 0..<cappedCount {
            let bounds = doc.page(at: i)?.bounds(for: .mediaBox) ?? CGRect(x: 0, y: 0, width: 612, height: 792)
            let w = bounds.width.isFinite && bounds.width > 0 ? Double(bounds.width) : 612.0
            let h = bounds.height.isFinite && bounds.height > 0 ? Double(bounds.height) : 792.0
            pages.append([
                "index": i,
                "name": "Page \(i + 1)",
                "width": w,
                "height": h
            ])
        }
        pdfLock.lock()
        guard pdfLockEpoch == startEpoch else {
            pdfLock.unlock()
            throw TamalockError.boxLocked("pdf")
        }
        if pdfSessions.count >= Self.maxPdfSessions, let oldest = pdfSessions.keys.first {
            pdfSessions.removeValue(forKey: oldest)
        }
        pdfSessions[sessionId] = doc
        pdfLock.unlock()
        return [
            "sessionId": sessionId,
            "pageCount": cappedCount,
            "pages": pages
        ]
    }

    private func renderPdfPage(sessionId: String, pageIndex: Int, maxDim: Int) throws -> Data {
        pdfLock.lock()
        let doc = pdfSessions[sessionId]
        pdfLock.unlock()
        guard let page = doc?.page(at: pageIndex) else {
            throw TamalockError.storageError("PDF page \(pageIndex) unavailable.")
        }
        let clampedMaxDim = min(max(maxDim, 64), 4096)
        let mediaRect = page.bounds(for: .mediaBox)
        guard mediaRect.width.isFinite, mediaRect.height.isFinite,
              mediaRect.origin.x.isFinite, mediaRect.origin.y.isFinite,
              mediaRect.width > 0, mediaRect.height > 0 else {
            throw TamalockError.corruptedContainer("Invalid PDF mediaBox dimensions.")
        }
        var scale = min(2.5, CGFloat(clampedMaxDim) / max(1, max(mediaRect.width, mediaRect.height)))
        let area = mediaRect.width * mediaRect.height
        if !area.isFinite || area * scale * scale > Self.maxPdfRenderPixels {
            scale = sqrt(Self.maxPdfRenderPixels / max(1, area))
        }
        guard scale.isFinite && scale > 0 else {
            throw TamalockError.corruptedContainer("Invalid PDF render scale.")
        }
        let targetSize = CGSize(
            width: max(1, min(4096, (mediaRect.width * scale).rounded())),
            height: max(1, min(4096, (mediaRect.height * scale).rounded()))
        )
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let image = renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: targetSize))
            ctx.cgContext.translateBy(x: 0, y: targetSize.height)
            ctx.cgContext.scaleBy(x: scale, y: -scale)
            ctx.cgContext.translateBy(x: -mediaRect.minX, y: -mediaRect.minY)
            page.draw(with: .mediaBox, to: ctx.cgContext)
        }
        guard let jpeg = image.jpegData(compressionQuality: 0.9) else {
            throw TamalockError.storageError("Failed to encode PDF page.")
        }
        return jpeg
    }

    // MARK: - Background Audio Now Playing & Remote Commands

    private func ensureRemoteCommands() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)

        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            self?.methodChannel?.invokeMethod("remoteCommand", arguments: ["command": "play"])
            return .success
        }
        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            self?.methodChannel?.invokeMethod("remoteCommand", arguments: ["command": "pause"])
            return .success
        }
        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.methodChannel?.invokeMethod("remoteCommand", arguments: ["command": "toggle"])
            return .success
        }
        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            self?.methodChannel?.invokeMethod("remoteCommand", arguments: ["command": "skipBackward"])
            return .success
        }
        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipForwardCommand.addTarget { [weak self] _ in
            self?.methodChannel?.invokeMethod("remoteCommand", arguments: ["command": "skipForward"])
            return .success
        }
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            if let posEvent = event as? MPChangePlaybackPositionCommandEvent {
                self?.methodChannel?.invokeMethod(
                    "remoteCommand",
                    arguments: ["command": "seek", "positionSeconds": posEvent.positionTime]
                )
                return .success
            }
            return .commandFailed
        }
    }

    private func handleUpdateNowPlaying(args: [String: Any]) {
        ensureRemoteCommands()
        let title = (args["title"] as? String) ?? "Tamalock Audio"
        let artist = args["artist"] as? String
        let duration = (args["durationSeconds"] as? NSNumber)?.doubleValue ?? 0
        let position = (args["positionSeconds"] as? NSNumber)?.doubleValue ?? 0
        let isPlaying = (args["isPlaying"] as? Bool) ?? false
        let rate = (args["playbackRate"] as? NSNumber)?.doubleValue ?? 1.0

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? rate : 0.0
        ]
        if let artist, !artist.isEmpty {
            info[MPMediaItemPropertyArtist] = artist
        }
        if let typed = args["artworkBytes"] as? FlutterStandardTypedData,
           let img = UIImage(data: typed.data) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func handleClearNowPlaying() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Native UIContextMenuInteraction Single-Page Lift (Manga Reader)

    private struct PageContextMenuActionSpec {
        let index: Int
        let title: String
        let sfSymbol: String
        let destructive: Bool
    }

    private struct PageContextMenuRegion {
        let pageIndex: Int
        let rect: CGRect
        let actions: [PageContextMenuActionSpec]
    }

    private func updatePageContextMenus(rawRegions: [[String: Any]]) {
        pageContextMenus = rawRegions.compactMap { raw in
            guard let pageIndex = (raw["pageIndex"] as? NSNumber)?.intValue,
                  let x = (raw["x"] as? NSNumber)?.doubleValue,
                  let y = (raw["y"] as? NSNumber)?.doubleValue,
                  let w = (raw["width"] as? NSNumber)?.doubleValue,
                  let h = (raw["height"] as? NSNumber)?.doubleValue,
                  w > 1, h > 1 else { return nil }
            let rawActions = raw["actions"] as? [[String: Any]] ?? []
            let actions = rawActions.enumerated().compactMap { idx, item -> PageContextMenuActionSpec? in
                guard let title = item["title"] as? String else { return nil }
                return PageContextMenuActionSpec(
                    index: idx,
                    title: title,
                    sfSymbol: (item["sfSymbol"] as? String) ?? "ellipsis.circle",
                    destructive: (item["destructive"] as? Bool) ?? false
                )
            }
            guard !actions.isEmpty else { return nil }
            return PageContextMenuRegion(
                pageIndex: pageIndex,
                rect: CGRect(x: x, y: y, width: w, height: h),
                actions: actions
            )
        }

        if pageContextMenus.isEmpty {
            if let host = contextMenuHostView, let interaction = contextMenuInteraction {
                host.removeInteraction(interaction)
            }
            contextMenuInteraction = nil
            contextMenuHostView = nil
            activePreviewRegion = nil
            return
        }

        guard let rootView = Self.topViewController()?.view else { return }
        if contextMenuHostView !== rootView || contextMenuInteraction == nil {
            if let oldHost = contextMenuHostView, let oldInteraction = contextMenuInteraction {
                oldHost.removeInteraction(oldInteraction)
            }
            let interaction = UIContextMenuInteraction(delegate: self)
            rootView.addInteraction(interaction)
            contextMenuInteraction = interaction
            contextMenuHostView = rootView
        }
    }

    // MARK: - Thin Native Pickers & Ephemeral Share Sheet

    private func handlePickPhotos(deleteOriginals: Bool, result: @escaping FlutterResult) {
        let present: () -> Void = {
            DispatchQueue.main.async {
                guard self.activePhotoDelegate == nil else {
                    result(FlutterError(code: "picker_busy", message: "A photo picker is already active.", details: nil))
                    return
                }
                guard let presenter = Self.topViewController() else {
                    result(self.flutterError(TamalockError.storageError("No active view controller.")))
                    return
                }
                var config = PHPickerConfiguration(photoLibrary: .shared())
                config.selectionLimit = 0
                config.preferredAssetRepresentationMode = .current
                config.filter = .any(of: [.images, .videos])

                let delegate = PHPickerBridgeDelegate { [weak self] results in
                    self?.activePhotoDelegate = nil
                    guard let self else { return }
                    if results.isEmpty {
                        result([])
                        return
                    }
                    self.stagePickedPhotos(results, result: result)
                }
                self.activePhotoDelegate = delegate
                let picker = PHPickerViewController(configuration: config)
                picker.delegate = delegate
                presenter.present(picker, animated: true)
            }
        }

        if deleteOriginals {
            DispatchQueue.main.async {
                guard self.activePhotoDelegate == nil else {
                    result(FlutterError(code: "picker_busy", message: "A photo picker is already active.", details: nil))
                    return
                }
                PHPhotoLibrary.requestAuthorization(for: .readWrite) { _ in present() }
            }
        } else {
            present()
        }
    }

    private func handleCaptureFromCamera(result: @escaping FlutterResult) {
        DispatchQueue.main.async {
            guard self.activeCameraDelegate == nil else {
                result(FlutterError(code: "picker_busy", message: "Camera picker is already active.", details: nil))
                return
            }
            guard UIImagePickerController.isSourceTypeAvailable(.camera),
                  let presenter = Self.topViewController() else {
                result([])
                return
            }
            let delegate = CameraPickerBridgeDelegate { [weak self] info in
                self?.activeCameraDelegate = nil
                guard let self, let info else {
                    result([])
                    return
                }
                self.stageCapturedCameraMedia(info, result: result)
            }
            self.activeCameraDelegate = delegate
            let picker = UIImagePickerController()
            picker.sourceType = .camera
            picker.mediaTypes = UIImagePickerController.availableMediaTypes(for: .camera)
                ?? [UTType.image.identifier]
            picker.allowsEditing = false
            picker.delegate = delegate
            presenter.present(picker, animated: true)
        }
    }

    private func stageCapturedCameraMedia(
        _ info: [UIImagePickerController.InfoKey: Any],
        result: @escaping FlutterResult
    ) {
        workQueue.async {
            let stageDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("tamalock_stage_\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(
                at: stageDir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            var stageRv = URLResourceValues()
            stageRv.isExcludedFromBackup = true
            var mutableStageDir = stageDir
            try? mutableStageDir.setResourceValues(stageRv)

            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd_HHmmss"
            let stamp = formatter.string(from: Date())

            do {
                let copyURL: URL
                let name: String
                let isVideo: Bool
                let mime: String

                if let mediaURL = info[.mediaURL] as? URL {
                    let vals = try? mediaURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
                    guard vals?.isSymbolicLink != true, vals?.isRegularFile == true else {
                        try? FileManager.default.removeItem(at: stageDir)
                        DispatchQueue.main.async { result([]) }
                        return
                    }
                    let ext = mediaURL.pathExtension.isEmpty ? "mov" : mediaURL.pathExtension.lowercased()
                    copyURL = stageDir.appendingPathComponent("\(UUID().uuidString).\(ext)")
                    try FileManager.default.copyItem(at: mediaURL, to: copyURL)
                    try? FileManager.default.removeItem(at: mediaURL)
                    name = "Capture_\(stamp).\(ext)"
                    isVideo = true
                    let utType = UTType(filenameExtension: ext) ?? .movie
                    mime = utType.preferredMIMEType ?? "video/quicktime"
                } else if let image = info[.originalImage] as? UIImage,
                          let jpegData = image.jpegData(compressionQuality: 0.92) {
                    copyURL = stageDir.appendingPathComponent("\(UUID().uuidString).jpg")
                    try jpegData.write(to: copyURL, options: [.atomic, .completeFileProtection])
                    name = "Capture_\(stamp).jpg"
                    isVideo = false
                    mime = "image/jpeg"
                } else {
                    try? FileManager.default.removeItem(at: stageDir)
                    DispatchQueue.main.async { result([]) }
                    return
                }

                BundlePaths.applyFileProtection(to: copyURL)
                let meta = MediaMetadataExtractor.extract(url: copyURL, isVideo: isVideo)
                var entry: [String: Any] = [
                    "path": copyURL.path,
                    "name": name,
                    "kind": isVideo ? "video" : "photo",
                    "mimeType": mime,
                    "deleteAfterImport": true
                ]
                if let w = meta.width { entry["width"] = w }
                if let h = meta.height { entry["height"] = h }
                if let d = meta.duration { entry["durationSeconds"] = d }
                if let t = meta.thumbnail { entry["thumbnailBytes"] = FlutterStandardTypedData(bytes: t) }
                DispatchQueue.main.async { result([entry]) }
            } catch {
                try? FileManager.default.removeItem(at: stageDir)
                DispatchQueue.main.async { result([]) }
            }
        }
    }

    private func stagePickedPhotos(_ results: [PHPickerResult], result: @escaping FlutterResult) {
        DispatchQueue.global(qos: .userInitiated).async {
            let stageDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("tamalock_stage_\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(
                at: stageDir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            var stageRv = URLResourceValues()
            stageRv.isExcludedFromBackup = true
            var mutableStageDir = stageDir
            try? mutableStageDir.setResourceValues(stageRv)

            let group = DispatchGroup()
            let lock = NSLock()
            var staged: [[String: Any]] = []

            for pickerResult in results {
                let provider = pickerResult.itemProvider
                let isVideo = provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
                let typeId = isVideo ? UTType.movie.identifier : UTType.image.identifier
                guard provider.hasItemConformingToTypeIdentifier(typeId) else { continue }

                group.enter()
                provider.loadFileRepresentation(forTypeIdentifier: typeId) { tempURL, error in
                    defer { group.leave() }
                    guard let tempURL, error == nil else { return }
                    let ext = tempURL.pathExtension.isEmpty ? (isVideo ? "mov" : "jpg") : tempURL.pathExtension
                    let suggested = provider.suggestedName ?? UUID().uuidString.prefix(8).lowercased()
                    let name = suggested.lowercased().hasSuffix(".\(ext.lowercased())")
                        ? suggested
                        : "\(suggested).\(ext)"
                    let copyURL = stageDir.appendingPathComponent("\(UUID().uuidString).\(ext)")
                    do {
                        let vals = try? tempURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
                        guard vals?.isSymbolicLink != true, vals?.isRegularFile == true else { return }
                        try FileManager.default.copyItem(at: tempURL, to: copyURL)
                        BundlePaths.applyFileProtection(to: copyURL)
                        let utType = UTType(filenameExtension: ext) ?? (isVideo ? .movie : .image)
                        let mime = utType.preferredMIMEType ?? (isVideo ? "video/quicktime" : "image/jpeg")
                        let meta = MediaMetadataExtractor.extract(url: copyURL, isVideo: isVideo)
                        var entry: [String: Any] = [
                            "path": copyURL.path,
                            "name": name,
                            "kind": isVideo ? "video" : "photo",
                            "mimeType": mime,
                            "deleteAfterImport": true
                        ]
                        if let assetId = pickerResult.assetIdentifier { entry["assetId"] = assetId }
                        if let w = meta.width { entry["width"] = w }
                        if let h = meta.height { entry["height"] = h }
                        if let d = meta.duration { entry["durationSeconds"] = d }
                        if let t = meta.thumbnail { entry["thumbnailBytes"] = FlutterStandardTypedData(bytes: t) }
                        lock.lock(); staged.append(entry); lock.unlock()
                    } catch {
                        try? FileManager.default.removeItem(at: copyURL)
                    }
                }
            }

            group.notify(queue: .main) {
                lock.lock()
                let finalStaged = staged
                lock.unlock()
                result(finalStaged)
            }
        }
    }

    private func handleDeletePhotoAssets(assetIds: [String], result: @escaping FlutterResult) {
        guard !assetIds.isEmpty else {
            result(false)
            return
        }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: assetIds, options: nil)
        guard assets.count > 0 else {
            result(false)
            return
        }
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.deleteAssets(assets)
        }, completionHandler: { success, _ in
            DispatchQueue.main.async { result(success) }
        })
    }

    private func handlePickFiles(allowMultiple: Bool, result: @escaping FlutterResult) {
        DispatchQueue.main.async {
            guard self.activeDocDelegate == nil else {
                result(FlutterError(code: "picker_busy", message: "A document picker is already active.", details: nil))
                return
            }
            guard let presenter = Self.topViewController() else {
                result(self.flutterError(TamalockError.storageError("No active view controller.")))
                return
            }
            let delegate = DocumentBridgeDelegate { [weak self] urls in
                self?.activeDocDelegate = nil
                guard let self, let urls, !urls.isEmpty else {
                    result([])
                    return
                }
                self.stagePickedDocuments(urls, result: result)
            }
            self.activeDocDelegate = delegate
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
            picker.allowsMultipleSelection = allowMultiple
            picker.delegate = delegate
            presenter.present(picker, animated: true)
        }
    }

    private func stagePickedDocuments(_ urls: [URL], result: @escaping FlutterResult) {
        workQueue.async {
            let stageDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("tamalock_stage_\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(
                at: stageDir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            var stageRv = URLResourceValues()
            stageRv.isExcludedFromBackup = true
            var mutableStageDir = stageDir
            try? mutableStageDir.setResourceValues(stageRv)

            var staged: [[String: Any]] = []
            for url in urls {
                let granted = url.startAccessingSecurityScopedResource()
                defer { if granted { url.stopAccessingSecurityScopedResource() } }
                let ext = url.pathExtension.lowercased()
                let copyURL = stageDir.appendingPathComponent("\(UUID().uuidString).\(ext.isEmpty ? "bin" : ext)")
                do {
                    let vals = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
                    guard vals?.isSymbolicLink != true, vals?.isRegularFile == true else { continue }
                    try FileManager.default.copyItem(at: url, to: copyURL)
                    BundlePaths.applyFileProtection(to: copyURL)
                    let (kind, mime) = MediaMetadataExtractor.inferKindAndMime(for: copyURL)
                    let meta = MediaMetadataExtractor.extract(
                        url: copyURL,
                        kind: kind,
                        maxThumbnailPixelSize: kind == .comic ? 540 : 480
                    )
                    var entry: [String: Any] = [
                        "path": copyURL.path,
                        "name": url.lastPathComponent,
                        "kind": kind.rawValue,
                        "mimeType": mime,
                        "deleteAfterImport": true
                    ]
                    if let w = meta.width { entry["width"] = w }
                    if let h = meta.height { entry["height"] = h }
                    if let d = meta.duration { entry["durationSeconds"] = d }
                    if let t = meta.thumbnail { entry["thumbnailBytes"] = FlutterStandardTypedData(bytes: t) }
                    staged.append(entry)
                } catch {
                    try? FileManager.default.removeItem(at: copyURL)
                }
            }
            DispatchQueue.main.async { result(staged) }
        }
    }

    private func handlePickBundle(result: @escaping FlutterResult) {
        DispatchQueue.main.async {
            guard self.activeDocDelegate == nil else {
                result(FlutterError(code: "picker_busy", message: "A document picker is already active.", details: nil))
                return
            }
            guard let presenter = Self.topViewController() else {
                result(self.flutterError(TamalockError.storageError("No active view controller.")))
                return
            }
            let delegate = DocumentBridgeDelegate { [weak self] urls in
                self?.activeDocDelegate = nil
                guard let self, let url = urls?.first else {
                    result(nil)
                    return
                }
                DispatchQueue.global(qos: .userInitiated).async {
                    let granted = url.startAccessingSecurityScopedResource()
                    defer { if granted { url.stopAccessingSecurityScopedResource() } }
                    let stageDir = FileManager.default.temporaryDirectory
                        .appendingPathComponent("tamalock_bundle_\(UUID().uuidString)", isDirectory: true)
                    do {
                        try FileManager.default.createDirectory(
                            at: stageDir,
                            withIntermediateDirectories: true,
                            attributes: [.posixPermissions: 0o700]
                        )
                        let safeName = BundlePaths.sanitizeExportFilename(url.lastPathComponent, fallback: "import.tamalock")
                        let dest = try BundlePaths.safeChildURL(in: stageDir, filename: safeName, fallback: "import.tamalock")
                        try BundlePaths.copyBundleWithoutSymlinks(from: url, to: dest, excludeFromBackup: true)
                        DispatchQueue.main.async { result(dest.path) }
                    } catch {
                        try? FileManager.default.removeItem(at: stageDir)
                        let err = self.flutterError(error)
                        DispatchQueue.main.async { result(err) }
                    }
                }
            }
            self.activeDocDelegate = delegate
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder, .package, .item], asCopy: false)
            picker.allowsMultipleSelection = false
            picker.delegate = delegate
            presenter.present(picker, animated: true)
        }
    }

    private func isAuthorizedBundleSource(_ sourceURL: URL) -> Bool {
        guard !BundlePaths.isSymbolicLink(sourceURL) else { return false }
        let std = sourceURL.standardizedFileURL.resolvingSymlinksInPath()
        guard std.pathExtension.lowercased() == "tamalock" else { return false }
        let fm = FileManager.default
        var roots: [URL] = []
        if let groupURL = fm.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupId) {
            roots.append(groupURL.appendingPathComponent("TamalockVault/Boxes", isDirectory: true))
        }
        if let appSupport = try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false) {
            roots.append(appSupport.appendingPathComponent("TamalockVault/Boxes", isDirectory: true))
        }
        if let ubiq = fm.url(forUbiquityContainerIdentifier: nil) {
            roots.append(ubiq.appendingPathComponent("Documents/TamalockVault/Boxes", isDirectory: true))
        }
        return roots.contains { root in
            let r = root.standardizedFileURL.resolvingSymlinksInPath().path
            return std.path.hasPrefix(r + "/")
        }
    }

    private static func validatedShareCleanupURL(_ rawPath: String?) -> URL? {
        guard let rawPath, !rawPath.isEmpty else { return nil }
        let candidate = URL(fileURLWithPath: rawPath).standardizedFileURL
        let vals = try? candidate.resourceValues(forKeys: [.isSymbolicLinkKey])
        guard vals?.isSymbolicLink != true else { return nil }
        let tmpStd = FileManager.default.temporaryDirectory.standardizedFileURL.resolvingSymlinksInPath().path
        let parentStd = candidate.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().path
        guard parentStd == tmpStd, candidate.lastPathComponent.hasPrefix("tamalock_share_") else {
            return nil
        }
        return candidate
    }

    private func handleExportBundle(
        sourcePath: String,
        suggestedName: String,
        result: @escaping FlutterResult
    ) {
        workQueue.async {
            let sourceURL = URL(fileURLWithPath: sourcePath)
            guard self.isAuthorizedBundleSource(sourceURL) else {
                DispatchQueue.main.async {
                    result(self.flutterError(TamalockError.invalidArgument("Unauthorized bundle export path.")))
                }
                return
            }
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("tamalock_export_\(UUID().uuidString)", isDirectory: true)
            let clean = BundlePaths.sanitizeExportFilename(suggestedName, fallback: "vault")
            do {
                try FileManager.default.createDirectory(
                    at: tempDir,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
                let exportName = clean.lowercased().hasSuffix(".tamalock") ? clean : "\(clean).tamalock"
                let target = try BundlePaths.safeChildURL(in: tempDir, filename: exportName, fallback: "vault.tamalock")
                let srcStd = sourceURL.standardizedFileURL.resolvingSymlinksInPath().path
                let dstParentStd = target.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().path
                let dstEffective = (dstParentStd as NSString).appendingPathComponent(target.lastPathComponent)
                guard dstEffective != srcStd, !dstEffective.hasPrefix(srcStd + "/") else {
                    throw TamalockError.invalidArgument("Cannot export a bundle into itself.")
                }
                try BundlePaths.copyBundleWithoutSymlinks(
                    from: sourceURL,
                    to: target,
                    excludeFromBackup: false
                )
                DispatchQueue.main.async {
                    guard self.activeDocDelegate == nil else {
                        try? FileManager.default.removeItem(at: tempDir)
                        result(FlutterError(code: "picker_busy", message: "A document picker is already active.", details: nil))
                        return
                    }
                    guard let presenter = Self.topViewController() else {
                        try? FileManager.default.removeItem(at: tempDir)
                        result(self.flutterError(TamalockError.storageError("No active view controller.")))
                        return
                    }
                    let delegate = DocumentBridgeDelegate { [weak self] urls in
                        self?.activeDocDelegate = nil
                        try? FileManager.default.removeItem(at: tempDir)
                        result(urls != nil && !(urls?.isEmpty ?? true))
                    }
                    self.activeDocDelegate = delegate
                    let picker = UIDocumentPickerViewController(forExporting: [target], asCopy: true)
                    picker.delegate = delegate
                    presenter.present(picker, animated: true)
                }
            } catch {
                try? FileManager.default.removeItem(at: tempDir)
                DispatchQueue.main.async { result(self.flutterError(error)) }
            }
        }
    }

    private func handleShareDecryptedFiles(files: [[String: Any]], result: @escaping FlutterResult) {
        workQueue.async {
            let shareDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("tamalock_share_\(UUID().uuidString)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(
                    at: shareDir,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
                var rv = URLResourceValues()
                rv.isExcludedFromBackup = true
                var mutableShare = shareDir
                try? mutableShare.setResourceValues(rv)

                var urls: [URL] = []
                var usedNames = Set<String>()
                for (index, entry) in files.enumerated() {
                    guard let name = entry["name"] as? String,
                          let data = (entry["bytes"] as? FlutterStandardTypedData)?.data else { continue }
                    let base = BundlePaths.sanitizeExportFilename(name, fallback: "item_\(index + 1)")
                    var unique = base
                    var suffix = 2
                    while usedNames.contains(unique.lowercased()) {
                        let ext = (base as NSString).pathExtension
                        let stem = (base as NSString).deletingPathExtension
                        unique = ext.isEmpty ? "\(stem) (\(suffix))" : "\(stem) (\(suffix)).\(ext)"
                        suffix += 1
                    }
                    usedNames.insert(unique.lowercased())
                    let url = try BundlePaths.safeChildURL(in: shareDir, filename: unique)
                    try data.write(to: url, options: [.atomic, .completeFileProtection])
                    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
                    urls.append(url)
                }
                DispatchQueue.main.async {
                    guard let presenter = Self.topViewController() else {
                        try? FileManager.default.removeItem(at: shareDir)
                        result(self.flutterError(TamalockError.storageError("No active view controller.")))
                        return
                    }
                    let vc = UIActivityViewController(activityItems: urls, applicationActivities: nil)
                    if let pop = vc.popoverPresentationController {
                        pop.sourceView = presenter.view
                        pop.sourceRect = CGRect(
                            x: presenter.view.bounds.midX,
                            y: presenter.view.bounds.midY,
                            width: 1,
                            height: 1
                        )
                        pop.permittedArrowDirections = []
                    }
                    vc.completionWithItemsHandler = { _, completed, _, _ in
                        try? FileManager.default.removeItem(at: shareDir)
                        result(completed)
                    }
                    presenter.present(vc, animated: true)
                }
            } catch {
                try? FileManager.default.removeItem(at: shareDir)
                DispatchQueue.main.async { result(self.flutterError(error)) }
            }
        }
    }

    static func purgeAllTempStaging() {
        let tmp = FileManager.default.temporaryDirectory
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: tmp,
            includingPropertiesForKeys: nil
        ) else { return }
        let prefixes = [
            "tamalock_stage_",
            "tamalock_share_",
            "tamalock_export_",
            "tamalock_bundle_",
            "tamalock_comic_",
            "tamalock_share_stage",
            "tamalock_transfer_",
            "tamalock_drag_",
            "fp_fetch_"
        ]
        for item in items where prefixes.contains(where: { item.lastPathComponent.hasPrefix($0) }) {
            try? FileManager.default.removeItem(at: item)
        }
    }

    private func handleShareStagedFiles(
        paths: [String],
        cleanupDirPath: String?,
        result: @escaping FlutterResult
    ) {
        // Fail closed: require a validated temporary tamalock_share_* staging directory.
        guard let cleanupURL = Self.validatedShareCleanupURL(cleanupDirPath) else {
            DispatchQueue.main.async {
                result(self.flutterError(TamalockError.invalidArgument("Invalid or missing staged share directory.")))
            }
            return
        }
        let allowedParent = cleanupURL.standardizedFileURL.resolvingSymlinksInPath().path
        let urls = paths.compactMap { raw -> URL? in
            let rawURL = URL(fileURLWithPath: raw).standardizedFileURL
            let vals = try? rawURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
            guard vals?.isSymbolicLink != true, vals?.isRegularFile == true else { return nil }
            let u = rawURL.resolvingSymlinksInPath()
            guard u.deletingLastPathComponent().path == allowedParent else { return nil }
            return u
        }
        DispatchQueue.main.async {
            guard !urls.isEmpty, let presenter = Self.topViewController() else {
                try? FileManager.default.removeItem(at: cleanupURL)
                result(self.flutterError(TamalockError.storageError("No active view controller or staged files.")))
                return
            }
            let vc = UIActivityViewController(activityItems: urls, applicationActivities: nil)
            if let pop = vc.popoverPresentationController {
                pop.sourceView = presenter.view
                pop.sourceRect = CGRect(
                    x: presenter.view.bounds.midX,
                    y: presenter.view.bounds.midY,
                    width: 1,
                    height: 1
                )
                pop.permittedArrowDirections = []
            }
            vc.completionWithItemsHandler = { _, completed, _, _ in
                try? FileManager.default.removeItem(at: cleanupURL)
                result(completed)
            }
            presenter.present(vc, animated: true)
        }
    }

    private func runAsync(_ result: @escaping FlutterResult, _ work: @escaping () throws -> Any?) {
        workQueue.async {
            do {
                let value = try work()
                DispatchQueue.main.async { result(value) }
            } catch {
                DispatchQueue.main.async { result(self.flutterError(error)) }
            }
        }
    }

    private func clearAllPdfSessions() {
        pdfLock.lock()
        pdfLockEpoch &+= 1
        pdfSessions.removeAll()
        pdfLock.unlock()
    }

    private func flutterError(_ error: Error) -> FlutterError {
        let code: String
        if let lbError = error as? TamalockError {
            switch lbError {
            case .invalidCredentials: code = "invalid_credentials"
            case .biometricsUnavailable: code = "biometrics_unavailable"
            case .biometricKeyMissing: code = "biometric_key_missing"
            case .biometricAuthFailed: code = "biometric_auth_failed"
            case .icloudUnavailable: code = "icloud_unavailable"
            default: code = "tamalock_error"
            }
        } else {
            code = "tamalock_error"
        }
        return FlutterError(code: code, message: error.localizedDescription, details: nil)
    }

    private static func topViewController() -> UIViewController? {
        guard var top = PrivacyOverlay.activeKeyWindow()?.rootViewController else { return nil }
        while let presented = top.presentedViewController { top = presented }
        return top
    }
}

extension ApplePlatformBridge: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let region = pageContextMenus.first(where: { $0.rect.contains(location) }) else {
            activePreviewRegion = nil
            return nil
        }
        activePreviewRegion = region
        return UIContextMenuConfiguration(
            identifier: NSNumber(value: region.pageIndex),
            previewProvider: nil
        ) { [weak self] _ in
            let menuActions = region.actions.map { spec in
                UIAction(
                    title: spec.title,
                    image: UIImage(systemName: spec.sfSymbol),
                    attributes: spec.destructive ? .destructive : []
                ) { [weak self] _ in
                    self?.methodChannel?.invokeMethod(
                        "pageContextMenuAction",
                        arguments: [
                            "pageIndex": region.pageIndex,
                            "actionIndex": spec.index
                        ]
                    )
                }
            }
            return UIMenu(title: "", children: menuActions)
        }
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        previewForHighlightingMenuWithConfiguration configuration: UIContextMenuConfiguration
    ) -> UITargetedPreview? {
        targetedPreview(for: interaction)
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        previewForDismissingMenuWithConfiguration configuration: UIContextMenuConfiguration
    ) -> UITargetedPreview? {
        targetedPreview(for: interaction)
    }

    private func targetedPreview(for interaction: UIContextMenuInteraction) -> UITargetedPreview? {
        guard let view = interaction.view,
              let region = activePreviewRegion,
              let snapshot = view.resizableSnapshotView(
                from: region.rect,
                afterScreenUpdates: false,
                withCapInsets: .zero
              ) else {
            return nil
        }
        snapshot.frame = CGRect(origin: .zero, size: region.rect.size)
        snapshot.layer.cornerRadius = 12
        snapshot.layer.cornerCurve = .continuous
        snapshot.clipsToBounds = true

        let params = UIPreviewParameters()
        params.backgroundColor = .clear
        params.visiblePath = UIBezierPath(
            roundedRect: snapshot.bounds,
            cornerRadius: 12
        )
        let target = UIPreviewTarget(
            container: view,
            center: CGPoint(x: region.rect.midX, y: region.rect.midY)
        )
        return UITargetedPreview(view: snapshot, parameters: params, target: target)
    }

    // MARK: - Native Apple VisionKit (Subject Lift / Live Text) & Dictionary Look Up

    @MainActor
    private func isVisionKitSupported() -> Bool {
#if canImport(VisionKit)
        return ImageAnalyzer.isSupported
#else
        return false
#endif
    }

    /// Probes decrypted image bytes in RAM to determine whether Subject Lift
    /// and/or Live Text will work on this image so buttons only appear when
    /// relevant (Apple Visual Quiet).
    @MainActor
    private func detectVisionCapabilities(
        imageData: Data
    ) async -> (hasSubject: Bool, hasText: Bool) {
#if canImport(VisionKit)
        guard ImageAnalyzer.isSupported, let image = UIImage(data: imageData) else {
            return (false, false)
        }

        async let textCheck: Bool = {
            let analyzer = ImageAnalyzer()
            let config = ImageAnalyzer.Configuration([.text])
            guard let analysis = try? await analyzer.analyze(image, configuration: config) else {
                return false
            }
            return analysis.hasResults(for: .text)
        }()

        async let subjectCheck: Bool = Task.detached(priority: .userInitiated) {
#if canImport(Vision)
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(data: imageData, options: [:])
            do {
                try handler.perform([request])
                if let observation = request.results?.first {
                    return !observation.allInstances.isEmpty
                }
            } catch {
                return false
            }
#endif
            return false
        }.value

        return await (subjectCheck, textCheck)
#else
        return (false, false)
#endif
    }

    @MainActor
    private func dismissVisionOverlay() {
#if canImport(VisionKit)
        visionAnalysisTask?.cancel()
        visionAnalysisTask = nil
        if let interaction = visionInteraction {
            interaction.analysis = nil
            interaction.view?.removeInteraction(interaction)
            visionInteraction = nil
        }
#endif
        visionOverlayImageView?.image = nil
        visionOverlayImageView?.removeFromSuperview()
        visionOverlayImageView = nil
    }

    @MainActor
    private func presentVisionOverlay(
        imageData: Data,
        rect: CGRect,
        mode: String,
        result: @escaping FlutterResult
    ) {
        dismissVisionOverlay()
#if canImport(VisionKit)
        guard ImageAnalyzer.isSupported,
              let rootView = Self.topViewController()?.view,
              let image = UIImage(data: imageData),
              rect.width > 16,
              rect.height > 16 else {
            result(ImageAnalyzer.isSupported ? "error" : "unsupported")
            return
        }

        let imageView = UIImageView(frame: rect)
        imageView.image = image
        imageView.contentMode = .scaleAspectFit
        imageView.backgroundColor = .clear
        imageView.isUserInteractionEnabled = true
        imageView.clipsToBounds = true
        rootView.addSubview(imageView)

        let interaction = ImageAnalysisInteraction()
        interaction.preferredInteractionTypes = mode == "subjectLift"
            ? [.imageSubject]
            : [.textSelection]
        // Hide Apple's supplementary Visual Look Up / Share bar so decrypted
        // vault media is never sent to cloud lookup services.
        interaction.isSupplementaryInterfaceHidden = true
        imageView.addInteraction(interaction)

        self.visionOverlayImageView = imageView
        self.visionInteraction = interaction

        let analysisTypes: ImageAnalyzer.AnalysisTypes = mode == "subjectLift"
            ? [.visualLookUp]
            : [.text]

        visionAnalysisTask = Task { @MainActor [weak self, weak interaction] in
            let analyzer = ImageAnalyzer()
            let config = ImageAnalyzer.Configuration(analysisTypes)
            do {
                let analysis = try await analyzer.analyze(image, configuration: config)
                guard !Task.isCancelled, let interaction else {
                    result("cancelled")
                    return
                }
                interaction.analysis = analysis
                if mode == "subjectLift" {
                    let subjects = await interaction.subjects
                    if subjects.isEmpty {
                        self?.dismissVisionOverlay()
                        result("no_content")
                        return
                    }
                    interaction.highlightedSubjects = subjects
                    result("active")
                } else {
                    if !analysis.hasResults(for: .text) {
                        self?.dismissVisionOverlay()
                        result("no_content")
                        return
                    }
                    result("active")
                }
            } catch {
                if Task.isCancelled {
                    result("cancelled")
                } else {
                    self?.dismissVisionOverlay()
                    result("error")
                }
            }
        }
#else
        result("unsupported")
#endif
    }

    @MainActor
    private func presentNativeDictionary(term: String) -> Bool {
        guard !term.isEmpty,
              let presenter = Self.topViewController(),
              UIReferenceLibraryViewController.dictionaryHasDefinition(forTerm: term) else {
            return false
        }
        let vc = UIReferenceLibraryViewController(term: term)
        vc.modalPresentationStyle = .formSheet
        presenter.present(vc, animated: true)
        return true
    }
}

private final class PHPickerBridgeDelegate: NSObject, PHPickerViewControllerDelegate {
    private let completion: ([PHPickerResult]) -> Void
    init(completion: @escaping ([PHPickerResult]) -> Void) { self.completion = completion }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true) { self.completion(results) }
    }
}

private final class CameraPickerBridgeDelegate: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    private let completion: ([UIImagePickerController.InfoKey: Any]?) -> Void
    init(completion: @escaping ([UIImagePickerController.InfoKey: Any]?) -> Void) {
        self.completion = completion
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true) { self.completion(nil) }
    }

    func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        picker.dismiss(animated: true) { self.completion(info) }
    }
}

private final class DocumentBridgeDelegate: NSObject, UIDocumentPickerDelegate {
    private let completion: ([URL]?) -> Void
    init(completion: @escaping ([URL]?) -> Void) { self.completion = completion }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        completion(urls)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        completion(nil)
    }
}

// MARK: - iOS / iPadOS Lazy External Drag-Out (UIDragInteraction)

private struct IosDragRegion {
    let boxId: String
    let itemId: String
    let name: String
    let isFolder: Bool
    let rect: CGRect
}

extension ApplePlatformBridge: UIDragInteractionDelegate {
    private func handleDropChannelCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard call.method == "setIosDragRegions" else {
            result(FlutterMethodNotImplemented)
            return
        }
        let args = call.arguments as? [String: Any] ?? [:]
        let rawRegions = args["regions"] as? [[String: Any]] ?? []
        DispatchQueue.main.async {
            self.updateIosDragRegions(rawRegions)
            result(nil)
        }
    }

    @MainActor
    private func updateIosDragRegions(_ rawRegions: [[String: Any]]) {
        let activeBoxes = Set(sessionStore.activeUnlockedBoxIds().map { $0.lowercased() })
        iosDragRegions = rawRegions.compactMap { raw in
            guard let boxId = raw["boxId"] as? String,
                  activeBoxes.contains(boxId.lowercased()),
                  let itemId = raw["itemId"] as? String,
                  let name = raw["name"] as? String,
                  let x = (raw["x"] as? NSNumber)?.doubleValue,
                  let y = (raw["y"] as? NSNumber)?.doubleValue,
                  let w = (raw["width"] as? NSNumber)?.doubleValue,
                  let h = (raw["height"] as? NSNumber)?.doubleValue,
                  w > 1, h > 1 else { return nil }
            let kind = (raw["kind"] as? String) ?? "file"
            return IosDragRegion(
                boxId: boxId,
                itemId: itemId,
                name: BundlePaths.sanitizeExportFilename(name),
                isFolder: kind == "folder",
                rect: CGRect(x: x, y: y, width: w, height: h)
            )
        }

        if iosDragRegions.isEmpty {
            if let host = iosDragHostView, let interaction = iosDragInteraction {
                host.removeInteraction(interaction)
            }
            iosDragInteraction = nil
            iosDragHostView = nil
            return
        }

        guard let rootView = Self.topViewController()?.view else { return }
        if iosDragHostView !== rootView || iosDragInteraction == nil {
            if let oldHost = iosDragHostView, let oldInteraction = iosDragInteraction {
                oldHost.removeInteraction(oldInteraction)
            }
            let interaction = UIDragInteraction(delegate: self)
            interaction.isEnabled = true
            rootView.addInteraction(interaction)
            iosDragInteraction = interaction
            iosDragHostView = rootView
        }
    }

    private func currentDragLockEpoch() -> UInt64 {
        dragLock.lock()
        defer { dragLock.unlock() }
        return dragLockEpoch
    }

    private func registerEphemeralDragDir(_ dir: URL, expectedEpoch: UInt64) -> Bool {
        dragLock.lock()
        defer { dragLock.unlock() }
        guard dragLockEpoch == expectedEpoch else { return false }
        ephemeralDragDirs.append(dir)
        return true
    }

    private func removeAndDeleteEphemeralDragDir(_ dir: URL) {
        dragLock.lock()
        ephemeralDragDirs.removeAll { $0 == dir }
        dragLock.unlock()
        try? FileManager.default.removeItem(at: dir)
    }

    private func bumpDragLockEpochAndPurge() {
        dragLock.lock()
        dragLockEpoch &+= 1
        let dirs = ephemeralDragDirs
        ephemeralDragDirs.removeAll()
        dragLock.unlock()
        let fm = FileManager.default
        for dir in dirs {
            try? fm.removeItem(at: dir)
        }
    }

    private func clearIosDragRegionsOnMain(boxId: String? = nil, keepingBoxIds: Set<String>? = nil) {
        let apply: () -> Void = { [weak self] in
            guard let self else { return }
            if let keepingBoxIds {
                self.iosDragRegions.removeAll { !keepingBoxIds.contains($0.boxId.lowercased()) }
            } else if let boxId {
                let target = boxId.lowercased()
                self.iosDragRegions.removeAll { $0.boxId.lowercased() == target }
            } else {
                self.iosDragRegions.removeAll()
            }
            if self.iosDragRegions.isEmpty {
                if let host = self.iosDragHostView, let interaction = self.iosDragInteraction {
                    host.removeInteraction(interaction)
                }
                self.iosDragInteraction = nil
                self.iosDragHostView = nil
            }
        }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }

    func dragInteraction(
        _ interaction: UIDragInteraction,
        itemsForBeginning session: UIDragSession
    ) -> [UIDragItem] {
        guard let view = interaction.view else { return [] }
        let location = session.location(in: view)
        guard let region = iosDragRegions.first(where: { $0.rect.contains(location) }) else {
            return []
        }
        let boxKey = region.boxId.lowercased()
        guard sessionStore.activeUnlockedBoxIds().contains(boxKey) else {
            return []
        }

        let safeName = BundlePaths.sanitizeExportFilename(region.name)
        let ext = (safeName as NSString).pathExtension
        let utType: UTType = region.isFolder
            ? .folder
            : (UTType(filenameExtension: ext) ?? .data)
        let provider = NSItemProvider()
        provider.suggestedName = safeName
        provider.registerFileRepresentation(
            forTypeIdentifier: utType.identifier,
            fileOptions: [],
            visibility: .all
        ) { [weak self] completion in
            let progress = Progress(totalUnitCount: 100)
            guard let self, let channel = self.dropChannel else {
                completion(nil, false, CocoaError(.userCancelled))
                return progress
            }

            let startEpoch = self.currentDragLockEpoch()
            DispatchQueue.main.async {
                guard self.currentDragLockEpoch() == startEpoch,
                      self.sessionStore.activeUnlockedBoxIds().contains(boxKey) else {
                    completion(nil, false, CocoaError(.userCancelled))
                    return
                }
                channel.invokeMethod(
                    "beginExternalDragSession",
                    arguments: [
                        "boxId": region.boxId,
                        "itemIds": [region.itemId],
                    ]
                ) { rawDragId in
                    guard let dragId = rawDragId as? String, !dragId.isEmpty else {
                        completion(nil, false, CocoaError(.userCancelled))
                        return
                    }
                    guard self.currentDragLockEpoch() == startEpoch,
                          self.sessionStore.activeUnlockedBoxIds().contains(boxKey) else {
                        channel.invokeMethod(
                            "cancelExternalDragSession",
                            arguments: ["dragId": dragId]
                        )
                        completion(nil, false, CocoaError(.userCancelled))
                        return
                    }
                    let tempDir = FileManager.default.temporaryDirectory
                        .appendingPathComponent("tamalock_drag_\(UUID().uuidString)", isDirectory: true)
                    do {
                        try FileManager.default.createDirectory(
                            at: tempDir,
                            withIntermediateDirectories: true,
                            attributes: [.posixPermissions: 0o700]
                        )
                    } catch {
                        channel.invokeMethod(
                            "cancelExternalDragSession",
                            arguments: ["dragId": dragId]
                        )
                        completion(nil, false, CocoaError(.fileWriteUnknown))
                        return
                    }
                    guard self.registerEphemeralDragDir(tempDir, expectedEpoch: startEpoch) else {
                        try? FileManager.default.removeItem(at: tempDir)
                        channel.invokeMethod(
                            "cancelExternalDragSession",
                            arguments: ["dragId": dragId]
                        )
                        completion(nil, false, CocoaError(.userCancelled))
                        return
                    }
                    let destURL = tempDir.appendingPathComponent(safeName, isDirectory: region.isFolder)
                    channel.invokeMethod(
                        "fulfillExternalDragItem",
                        arguments: [
                            "dragId": dragId,
                            "itemId": region.itemId,
                            "destinationPath": destURL.path,
                        ]
                    ) { response in
                        if let ok = response as? Bool, ok {
                            channel.invokeMethod(
                                "commitExternalDragItem",
                                arguments: [
                                    "dragId": dragId,
                                    "itemId": region.itemId,
                                    "destinationPath": destURL.path,
                                ]
                            )
                            channel.invokeMethod(
                                "cancelExternalDragSession",
                                arguments: ["dragId": dragId]
                            )
                            if self.currentDragLockEpoch() == startEpoch,
                               self.sessionStore.activeUnlockedBoxIds().contains(boxKey) {
                                progress.completedUnitCount = 100
                                completion(destURL, false, nil)
                                // UIKit copies synchronously when isInPlace == false.
                                self.removeAndDeleteEphemeralDragDir(tempDir)
                            } else {
                                self.removeAndDeleteEphemeralDragDir(tempDir)
                                completion(nil, false, CocoaError(.userCancelled))
                            }
                        } else {
                            channel.invokeMethod(
                                "cancelExternalDragSession",
                                arguments: ["dragId": dragId]
                            )
                            self.removeAndDeleteEphemeralDragDir(tempDir)
                            completion(nil, false, CocoaError(.userCancelled))
                        }
                    }
                }
            }
            return progress
        }

        let dragItem = UIDragItem(itemProvider: provider)
        dragItem.localObject = [
            "boxId": region.boxId,
            "itemId": region.itemId,
            "name": safeName,
        ]
        return [dragItem]
    }

    func dragInteraction(
        _ interaction: UIDragInteraction,
        session: UIDragSession,
        didEndWith operation: UIDropOperation
    ) {
        if operation == .cancel {
            bumpDragLockEpochAndPurge()
        }
    }
}
