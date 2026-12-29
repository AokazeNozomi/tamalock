import AVFoundation
import Flutter
import TamalockAppleBridge
import TamalockCore
import MediaPlayer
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
    private lazy var comicCoordinator = ComicSessionCoordinator(
        biometricStore: biometricStore,
        sessionStore: sessionStore
    )
    private let preferencesStore = AppGroupPreferencesStore(suiteName: appGroupId)
    private let pdfStore = PdfSessionStore()
    private let workQueue = DispatchQueue(label: "com.aokazenozomi.tamalock.platform", qos: .userInitiated)
    private var activePhotoDelegate: PHPickerBridgeDelegate?
    private var activeCameraDelegate: CameraPickerBridgeDelegate?
    private var activeDocDelegate: DocumentBridgeDelegate?
    private var methodChannel: FlutterMethodChannel?
    private var dropChannel: FlutterMethodChannel?
    private var iosDropInteraction: UIDropInteraction?
    private weak var iosDropHostView: UIView?
    private var didBecomeActiveObserver: NSObjectProtocol?
    private let sessionStateLock = NSLock()
    private var lastKnownActiveBoxIds: Set<String> = []
    private static let maxImportBatchCount = 512
    private static let maxClipboardImageBytes = 64 * 1024 * 1024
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

    deinit {
        if let observer = didBecomeActiveObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        let host = iosDropHostView
        let interaction = iosDropInteraction
        if let host, let interaction {
            if Thread.isMainThread {
                host.removeInteraction(interaction)
            } else {
                DispatchQueue.main.async {
                    host.removeInteraction(interaction)
                }
            }
        }
    }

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
        instance.didBecomeActiveObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak instance] _ in
            instance?.ensureDropInteractionInstalled()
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
        DispatchQueue.main.async { [weak instance] in
            instance?.ensureDropInteractionInstalled()
        }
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

    private func handleOsSessionLocked() {
        sessionStateLock.lock()
        lastKnownActiveBoxIds.removeAll()
        sessionStateLock.unlock()
        pdfStore.clearAll()
        comicCoordinator.closeAndLockAll()
        Self.purgeAllTempStaging()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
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
        sessionStateLock.lock()
        let revoked = lastKnownActiveBoxIds.subtracting(activeLower)
        lastKnownActiveBoxIds = activeLower
        sessionStateLock.unlock()
        comicCoordinator.reconcileRevoked(activeBoxIdsLowercased: activeLower)
        if !revoked.isEmpty {
            pdfStore.clearAll()
        }
        if active.isEmpty {
            pdfStore.clearAll()
            comicCoordinator.closeAndLockAll()
            DispatchQueue.main.async { [weak self] in
                self?.handleClearNowPlaying()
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
                self.sessionStateLock.lock()
                self.lastKnownActiveBoxIds.insert(boxId.lowercased())
                self.sessionStateLock.unlock()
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
                self.sessionStateLock.lock()
                self.lastKnownActiveBoxIds.remove(boxId.lowercased())
                self.sessionStateLock.unlock()
                self.pdfStore.clearAll()
                self.comicCoordinator.closeAndLock(boxId: boxId)
                DispatchQueue.main.async { [weak self] in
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
                self.sessionStateLock.lock()
                self.lastKnownActiveBoxIds.removeAll()
                self.sessionStateLock.unlock()
                self.pdfStore.clearAll()
                self.comicCoordinator.closeAndLockAll()
                DispatchQueue.main.async { [weak self] in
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
            result(preferencesStore.readAll())

        case "setPref":
            guard let key = args["key"] as? String else {
                result(flutterError(TamalockError.invalidArgument("Missing pref key.")))
                return
            }
            preferencesStore.write(key: key, value: args["value"])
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

        case "readClipboardForImport":
            handleReadClipboardForImport(result: result)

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
                      let itemId = args["itemId"] as? String else {
                    throw TamalockError.invalidArgument("Missing boxId or itemId.")
                }
                return try self.comicCoordinator.openSession(boxId: boxId, itemId: itemId)
            }

        case "readComicPage":
            runAsync(result) {
                guard let sessionId = args["sessionId"] as? String,
                      let pageIndex = (args["pageIndex"] as? NSNumber)?.intValue else {
                    throw TamalockError.invalidArgument("Missing sessionId or pageIndex.")
                }
                return FlutterStandardTypedData(
                    bytes: try self.comicCoordinator.readPage(sessionId: sessionId, pageIndex: pageIndex)
                )
            }

        case "closeComicSession":
            if let sessionId = args["sessionId"] as? String {
                comicCoordinator.closeSession(sessionId)
            }
            result(nil)

        case "pdfOpenFromBytes":
            runAsync(result) {
                guard let typed = args["bytes"] as? FlutterStandardTypedData else {
                    throw TamalockError.invalidArgument("Missing PDF bytes.")
                }
                return try self.pdfStore.open(data: typed.data)
            }

        case "pdfRenderPage":
            runAsync(result) {
                guard let sessionId = args["sessionId"] as? String,
                      let pageIndex = (args["pageIndex"] as? NSNumber)?.intValue else {
                    throw TamalockError.invalidArgument("Missing PDF render args.")
                }
                let maxDim = (args["maxPixelDimension"] as? NSNumber)?.intValue ?? 2048
                let jpeg = try self.pdfStore.renderPage(sessionId: sessionId, pageIndex: pageIndex, maxDim: maxDim)
                return FlutterStandardTypedData(bytes: jpeg)
            }

        case "pdfClose":
            if let sessionId = args["sessionId"] as? String {
                pdfStore.close(sessionId: sessionId)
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

    // MARK: - Environment

    private func resolveEnvironment() throws -> [String: Any] {
        let supportsCamera: Bool = Thread.isMainThread
            ? UIImagePickerController.isSourceTypeAvailable(.camera)
            : DispatchQueue.main.sync { UIImagePickerController.isSourceTypeAvailable(.camera) }
        return try AppleVaultEnvironmentResolver.resolveEnvironment(
            biometricStore: biometricStore,
            appGroupId: Self.appGroupId,
            supportsCamera: supportsCamera
        )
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
                picker.presentationController?.delegate = delegate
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
            picker.presentationController?.delegate = delegate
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
                        maxThumbnailPixelSize: kind == .comic ? 540 : 720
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
            picker.presentationController?.delegate = delegate
            presenter.present(picker, animated: true)
        }
    }

    private func handleExportBundle(
        sourcePath: String,
        suggestedName: String,
        result: @escaping FlutterResult
    ) {
        workQueue.async {
            let sourceURL = URL(fileURLWithPath: sourcePath)
            guard AppleTempStagingGuard.isAuthorizedBundleSource(sourceURL, appGroupId: Self.appGroupId) else {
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
                    picker.presentationController?.delegate = delegate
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
                    let unique = AppleTempStagingGuard.deduplicateFilename(
                        name,
                        fallback: "item_\(index + 1)",
                        usedLowercased: &usedNames
                    )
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
        AppleTempStagingGuard.purgeAllTempStaging()
    }

    private func handleShareStagedFiles(
        paths: [String],
        cleanupDirPath: String?,
        result: @escaping FlutterResult
    ) {
        // Fail closed: require a validated temporary tamalock_share_* staging directory.
        guard let cleanupURL = AppleTempStagingGuard.validatedShareCleanupURL(cleanupDirPath) else {
            DispatchQueue.main.async {
                result(self.flutterError(TamalockError.invalidArgument("Invalid or missing staged share directory.")))
            }
            return
        }
        let urls = AppleTempStagingGuard.validatedStagedShareURLs(paths: paths, cleanupURL: cleanupURL)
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

    private func flutterError(_ error: Error) -> FlutterError {
        let code: String
        if let bridgeError = error as? TamalockError {
            switch bridgeError {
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

private final class PHPickerBridgeDelegate: NSObject, PHPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate {
    private let completion: ([PHPickerResult]) -> Void
    private var didFinish = false
    init(completion: @escaping ([PHPickerResult]) -> Void) { self.completion = completion }

    private func finish(_ results: [PHPickerResult]) {
        guard !didFinish else { return }
        didFinish = true
        completion(results)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true) { self.finish(results) }
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finish([])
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

private final class DocumentBridgeDelegate: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    private let completion: ([URL]?) -> Void
    private var didFinish = false
    init(completion: @escaping ([URL]?) -> Void) { self.completion = completion }

    private func finish(_ urls: [URL]?) {
        guard !didFinish else { return }
        didFinish = true
        completion(urls)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        finish(urls)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        finish(nil)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finish(nil)
    }
}

// MARK: - iOS / iPadOS Incoming Drop & Clipboard File/Image Import

extension ApplePlatformBridge: UIDropInteractionDelegate {
    private func handleDropChannelCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "setIosDragRegions":
            // In-app drag/drop is owned by Flutter on iOS/iPadOS; ignore stale calls.
            result(nil)
        case "enableIosDropTarget":
            DispatchQueue.main.async { [weak self] in
                self?.ensureDropInteractionInstalled()
                result(nil)
            }
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func ensureDropInteractionInstalled() {
        assert(Thread.isMainThread)
        guard let rootView = PrivacyOverlay.activeKeyWindow()?.rootViewController?.view else { return }
        if iosDropHostView === rootView, iosDropInteraction != nil { return }
        if let oldHost = iosDropHostView, let oldInteraction = iosDropInteraction {
            oldHost.removeInteraction(oldInteraction)
        }
        let interaction = UIDropInteraction(delegate: self)
        rootView.addInteraction(interaction)
        iosDropInteraction = interaction
        iosDropHostView = rootView
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        if session.localDragSession != nil {
            return false
        }
        return session.items.contains {
            Self.chooseImportTypeIdentifier(for: $0.itemProvider, isDrop: true) != nil
                || $0.itemProvider.canLoadObject(ofClass: UIImage.self)
        }
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: UIDropSession) {
        guard session.localDragSession == nil, let view = interaction.view else { return }
        let loc = session.location(in: view)
        dropChannel?.invokeMethod("dragEntered", arguments: ["x": Double(loc.x), "y": Double(loc.y)])
    }

    func dropInteraction(
        _ interaction: UIDropInteraction,
        sessionDidUpdate session: UIDropSession
    ) -> UIDropProposal {
        if session.localDragSession != nil {
            return UIDropProposal(operation: .cancel)
        }
        if let view = interaction.view {
            let loc = session.location(in: view)
            dropChannel?.invokeMethod("dragUpdated", arguments: ["x": Double(loc.x), "y": Double(loc.y)])
        }
        return UIDropProposal(operation: .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: UIDropSession) {
        dropChannel?.invokeMethod("dragExited", arguments: nil)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: UIDropSession) {
        dropChannel?.invokeMethod("dragExited", arguments: nil)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        let loc = interaction.view.map { session.location(in: $0) }
        dropChannel?.invokeMethod("dragExited", arguments: nil)
        guard session.localDragSession == nil else { return }
        let providers = session.items.map(\.itemProvider)
        guard !providers.isEmpty else { return }
        stageItemProviders(providers, isDrop: true) { [weak self] staged in
            guard let self, !staged.isEmpty else { return }
            var args: [String: Any] = ["files": staged]
            if let loc {
                args["x"] = Double(loc.x)
                args["y"] = Double(loc.y)
            }
            self.dropChannel?.invokeMethod("filesDropped", arguments: args)
        }
    }

    private func handleReadClipboardForImport(result: @escaping FlutterResult) {
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                result([[String: Any]]())
                return
            }
            let pasteboard = UIPasteboard.general
            let providers = pasteboard.itemProviders
            if !providers.isEmpty {
                self.stageItemProviders(providers, isDrop: false) { [weak self] staged in
                    guard let self else {
                        result([[String: Any]]())
                        return
                    }
                    if !staged.isEmpty {
                        result(staged)
                        return
                    }
                    self.stagePasteboardFallbackImageIfPresent(result: result)
                }
                return
            }
            self.stagePasteboardFallbackImageIfPresent(result: result)
        }
    }

    private func stagePasteboardFallbackImageIfPresent(result: @escaping FlutterResult) {
        assert(Thread.isMainThread)
        let pasteboard = UIPasteboard.general
        guard pasteboard.hasImages, let image = pasteboard.image else {
            result([[String: Any]]())
            return
        }
        workQueue.async {
            let stagedEntry: [String: Any]? = autoreleasepool {
                guard let data = image.pngData(),
                      !data.isEmpty,
                      data.count <= Self.maxClipboardImageBytes else {
                    return nil
                }
                let stageDir = Self.createProtectedStageDirectory()
                let stamp = Self.makeImportTimestamp()
                let copyURL = stageDir.appendingPathComponent("\(UUID().uuidString).png")
                do {
                    try data.write(to: copyURL, options: [.atomic, .completeFileProtection])
                    BundlePaths.applyFileProtection(to: copyURL)
                    let meta = MediaMetadataExtractor.extract(
                        url: copyURL,
                        kind: .photo,
                        maxThumbnailPixelSize: 720
                    )
                    var entry: [String: Any] = [
                        "path": copyURL.path,
                        "name": "Pasted_\(stamp).png",
                        "kind": VaultItemKind.photo.rawValue,
                        "mimeType": "image/png",
                        "deleteAfterImport": true
                    ]
                    if let w = meta.width { entry["width"] = w }
                    if let h = meta.height { entry["height"] = h }
                    if let d = meta.duration { entry["durationSeconds"] = d }
                    if let t = meta.thumbnail { entry["thumbnailBytes"] = FlutterStandardTypedData(bytes: t) }
                    return entry
                } catch {
                    try? FileManager.default.removeItem(at: stageDir)
                    return nil
                }
            }
            DispatchQueue.main.async {
                if let entry = stagedEntry {
                    result([entry])
                } else {
                    result([[String: Any]]())
                }
            }
        }
    }

    private func stageItemProviders(
        _ providers: [NSItemProvider],
        isDrop: Bool,
        completion: @escaping ([[String: Any]]) -> Void
    ) {
        let capped = Array(providers.prefix(Self.maxImportBatchCount))
        guard !capped.isEmpty else {
            DispatchQueue.main.async { completion([]) }
            return
        }
        let prefix = isDrop ? "Dropped" : "Pasted"
        let stamp = Self.makeImportTimestamp()

        workQueue.async {
            let stageDir = Self.createProtectedStageDirectory()
            let group = DispatchGroup()
            let lock = NSLock()
            var staged: [[String: Any]] = []

            let stageImageFallback: (NSItemProvider) -> Void = { provider in
                provider.loadObject(ofClass: UIImage.self) { object, _ in
                    defer { group.leave() }
                    guard let image = object as? UIImage else { return }
                    let entry: [String: Any]? = autoreleasepool {
                        let encoded: (data: Data, ext: String, mime: String)?
                        if let png = image.pngData() {
                            encoded = (png, "png", "image/png")
                        } else if let jpg = image.jpegData(compressionQuality: 0.92) {
                            encoded = (jpg, "jpg", "image/jpeg")
                        } else {
                            encoded = nil
                        }
                        guard let encoded,
                              !encoded.data.isEmpty,
                              encoded.data.count <= Self.maxClipboardImageBytes else {
                            return nil
                        }
                        let copyURL = stageDir.appendingPathComponent("\(UUID().uuidString).\(encoded.ext)")
                        do {
                            try encoded.data.write(to: copyURL, options: [.atomic, .completeFileProtection])
                            BundlePaths.applyFileProtection(to: copyURL)
                            let meta = MediaMetadataExtractor.extract(
                                url: copyURL,
                                kind: .photo,
                                maxThumbnailPixelSize: 720
                            )
                            let finalName = Self.makeSanitizedImportName(
                                suggestedName: provider.suggestedName,
                                sourceFileName: nil,
                                ext: encoded.ext,
                                prefix: prefix,
                                stamp: stamp
                            )
                            var item: [String: Any] = [
                                "path": copyURL.path,
                                "name": finalName,
                                "kind": VaultItemKind.photo.rawValue,
                                "mimeType": encoded.mime,
                                "deleteAfterImport": true
                            ]
                            if let w = meta.width { item["width"] = w }
                            if let h = meta.height { item["height"] = h }
                            if let d = meta.duration { item["durationSeconds"] = d }
                            if let t = meta.thumbnail { item["thumbnailBytes"] = FlutterStandardTypedData(bytes: t) }
                            return item
                        } catch {
                            try? FileManager.default.removeItem(at: copyURL)
                            return nil
                        }
                    }
                    if let entry {
                        lock.lock()
                        staged.append(entry)
                        lock.unlock()
                    }
                }
            }

            for provider in capped {
                if let chosenType = Self.chooseImportTypeIdentifier(for: provider, isDrop: isDrop) {
                    group.enter()
                    provider.loadFileRepresentation(forTypeIdentifier: chosenType) { tempURL, error in
                        if let tempURL, error == nil {
                            let vals = try? tempURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
                            if vals?.isSymbolicLink != true, vals?.isRegularFile == true {
                                let utExt = UTType(chosenType)?.preferredFilenameExtension
                                let rawExt = tempURL.pathExtension.isEmpty ? (utExt ?? "bin") : tempURL.pathExtension
                                let ext = Self.sanitizeExtension(rawExt, fallback: "bin")
                                let copyURL = stageDir.appendingPathComponent("\(UUID().uuidString).\(ext)")
                                do {
                                    try FileManager.default.copyItem(at: tempURL, to: copyURL)
                                    BundlePaths.applyFileProtection(to: copyURL)
                                    let (kind, mime) = MediaMetadataExtractor.inferKindAndMime(
                                        for: copyURL,
                                        typeIdentifier: chosenType
                                    )
                                    let meta = MediaMetadataExtractor.extract(
                                        url: copyURL,
                                        kind: kind,
                                        maxThumbnailPixelSize: kind == .comic ? 540 : 720
                                    )
                                    let finalName = Self.makeSanitizedImportName(
                                        suggestedName: provider.suggestedName,
                                        sourceFileName: tempURL.lastPathComponent,
                                        ext: ext,
                                        prefix: prefix,
                                        stamp: stamp
                                    )
                                    var entry: [String: Any] = [
                                        "path": copyURL.path,
                                        "name": finalName,
                                        "kind": kind.rawValue,
                                        "mimeType": mime,
                                        "deleteAfterImport": true
                                    ]
                                    if let w = meta.width { entry["width"] = w }
                                    if let h = meta.height { entry["height"] = h }
                                    if let d = meta.duration { entry["durationSeconds"] = d }
                                    if let t = meta.thumbnail { entry["thumbnailBytes"] = FlutterStandardTypedData(bytes: t) }
                                    lock.lock()
                                    staged.append(entry)
                                    lock.unlock()
                                    group.leave()
                                    return
                                } catch {
                                    try? FileManager.default.removeItem(at: copyURL)
                                }
                            }
                        }
                        if provider.canLoadObject(ofClass: UIImage.self) {
                            stageImageFallback(provider)
                        } else {
                            group.leave()
                        }
                    }
                } else if provider.canLoadObject(ofClass: UIImage.self) {
                    group.enter()
                    stageImageFallback(provider)
                }
            }

            group.notify(queue: .main) {
                lock.lock()
                let finalStaged = staged
                lock.unlock()
                if finalStaged.isEmpty {
                    try? FileManager.default.removeItem(at: stageDir)
                }
                completion(finalStaged)
            }
        }
    }

    private static func chooseImportTypeIdentifier(for provider: NSItemProvider, isDrop: Bool) -> String? {
        let registered = provider.registeredTypeIdentifiers
        let hasFileURL = provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        let hasWebURL = provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) && !hasFileURL
        let hasSuggestedName = !(provider.suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let allowTextFile = hasFileURL || (isDrop && hasSuggestedName && !hasWebURL)

        let preferredNonUrlTypes: [String] = [
            "public.heic",
            "public.png",
            "public.jpeg",
            "org.webmproject.webp",
            "com.compuserve.gif",
            "public.tiff",
            "public.image",
            "public.mpeg-4",
            "com.apple.quicktime-movie",
            "public.movie",
            "public.audio",
            "com.adobe.pdf",
            "public.zip-archive",
        ]

        for preferredId in preferredNonUrlTypes {
            if let preferredUT = UTType(preferredId),
               let concrete = registered.first(where: { UTType($0)?.conforms(to: preferredUT) == true }) {
                return concrete
            }
            if provider.hasItemConformingToTypeIdentifier(preferredId) {
                return preferredId
            }
        }

        for id in registered {
            guard let ut = UTType(id),
                  ut.conforms(to: .data) || ut.conforms(to: .item),
                  !ut.conforms(to: .url),
                  !isTextOrUrlType(ut) else {
                continue
            }
            return id
        }

        if allowTextFile {
            for id in registered {
                guard let ut = UTType(id),
                      ut.conforms(to: .data) || ut.conforms(to: .item),
                      !ut.conforms(to: .url) else {
                    continue
                }
                return id
            }
        }

        return nil
    }

    private static func isTextOrUrlType(_ utType: UTType) -> Bool {
        utType.conforms(to: .text)
            || utType.conforms(to: .url)
            || utType.conforms(to: .html)
            || utType.conforms(to: .rtf)
            || utType.conforms(to: .rtfd)
    }

    private static func createProtectedStageDirectory() -> URL {
        let stageDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tamalock_stage_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: stageDir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        var mutableDir = stageDir
        try? mutableDir.setResourceValues(rv)
        return stageDir
    }

    private static func makeImportTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        return formatter.string(from: Date())
    }

    private static func sanitizeExtension(_ raw: String, fallback: String) -> String {
        let cleaned = raw.lowercased().filter { $0.isLetter || $0.isNumber }
        return cleaned.isEmpty ? fallback : cleaned
    }

    private static func makeSanitizedImportName(
        suggestedName: String?,
        sourceFileName: String?,
        ext: String,
        prefix: String,
        stamp: String
    ) -> String {
        let fallback = "\(prefix)_\(stamp).\(ext)"
        let cleanSuggested = suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate: String?
        if let cleanSuggested, !cleanSuggested.isEmpty {
            candidate = cleanSuggested
        } else if let sourceFileName, !sourceFileName.isEmpty {
            candidate = sourceFileName
        } else {
            candidate = nil
        }
        let sanitized = candidate.map { BundlePaths.sanitizeExportFilename($0, fallback: fallback) } ?? fallback
        if (sanitized as NSString).pathExtension.isEmpty {
            return "\(sanitized).\(ext)"
        }
        return sanitized
    }
}
