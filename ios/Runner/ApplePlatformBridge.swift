import Flutter
import Photos
import PhotosUI
import TamalockAppleBridge
import TamalockCore
import UIKit
import UniformTypeIdentifiers
#if canImport(VisionKit)
import VisionKit
#endif

/// Native iOS/iPadOS Pigeon host bridge wired to `VaultEnvironmentApi`,
/// `BiometricKeystoreApi`, `MediaImportApi`, `SystemIntegrationApi`, and
/// `AppleMediaApi`, plus outgoing `NativeHostEventsApi`.
/// Also owns the iOS incoming `UIDropInteraction` channel
/// (`com.aokazenozomi.tamalock/desktop_drop`).
final class ApplePlatformBridge: NSObject,
    VaultEnvironmentApi,
    BiometricKeystoreApi,
    MediaImportApi,
    SystemIntegrationApi,
    AppleMediaApi
{
    private static let instanceLock = NSLock()
    private static var activeInstance: ApplePlatformBridge?
    private static let maxImportBatchCount = 512
    private static let maxClipboardImageBytes = 64 * 1024 * 1024

    private let core = AppleVaultBridgeCore(queueLabel: "com.aokazenozomi.tamalock.platform")
    private var hostEvents: NativeHostEventsApi?
    private var dropChannel: FlutterMethodChannel?
    private var iosDropInteraction: UIDropInteraction?
    private weak var iosDropHostView: UIView?
    private var didBecomeActiveObserver: NSObjectProtocol?

    private var activePhotoDelegate: PHPickerBridgeDelegate?
    private var activeCameraDelegate: CameraPickerBridgeDelegate?
    private var activeDocDelegate: DocumentBridgeDelegate?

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
        let messenger = registrar.messenger()
        let instance = ApplePlatformBridge()
        instance.hostEvents = NativeHostEventsApi(binaryMessenger: messenger)
        instance.core.nowPlaying.setCommandHandler { [weak instance] command, positionSeconds in
            instance?.emitRemoteCommand(command, positionSeconds: positionSeconds)
        }

        VaultEnvironmentApiSetup.setUp(binaryMessenger: messenger, api: instance)
        BiometricKeystoreApiSetup.setUp(binaryMessenger: messenger, api: instance)
        MediaImportApiSetup.setUp(binaryMessenger: messenger, api: instance)
        SystemIntegrationApiSetup.setUp(binaryMessenger: messenger, api: instance)
        AppleMediaApiSetup.setUp(binaryMessenger: messenger, api: instance)

        let dropChannel = FlutterMethodChannel(
            name: "com.aokazenozomi.tamalock/desktop_drop",
            binaryMessenger: messenger
        )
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

        instance.core.darwinNotifier.startObserving { [weak instance] in
            instance?.core.workQueue.async {
                guard let instance else { return }
                let status = instance.core.reconcileRevokedNativeSessions()
                if status.active.isEmpty {
                    Task { @MainActor [weak instance] in
                        instance?.dismissVisionOverlay()
                    }
                }
                instance.emitVaultStateChanged()
            }
        }

        DispatchQueue.main.async { [weak instance] in
            instance?.ensureDropInteractionInstalled()
        }
    }

    /// Thread-safe hook invoked when iOS signals device lock / protected data
    /// becoming unavailable. Tears down all active native sessions and notifies
    /// Flutter via `onOsSessionLocked` so Dart immediately wipes in-memory keys.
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

    static func purgeAllTempStaging() {
        AppleTempStagingGuard.purgeAllTempStaging()
    }

    private func handleOsSessionLocked() {
        core.handleOsSessionLocked()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.applyPageContextMenus([])
            Task { @MainActor [weak self] in
                self?.dismissVisionOverlay()
            }
            self.emitOsSessionLocked()
        }
    }

    // MARK: - Outgoing NativeHostEventsApi Helpers

    private func emitRemoteCommand(_ command: String, positionSeconds: Double?) {
        Task { @MainActor [weak self] in
            try? await self?.hostEvents?.onRemoteCommand(
                command: command,
                positionSeconds: positionSeconds
            )
        }
    }

    private func emitPageContextMenuAction(pageIndex: Int, actionIndex: Int) {
        Task { @MainActor [weak self] in
            try? await self?.hostEvents?.onPageContextMenuAction(
                pageIndex: Int64(pageIndex),
                actionIndex: Int64(actionIndex)
            )
        }
    }

    private func emitVaultStateChanged() {
        Task { @MainActor [weak self] in
            try? await self?.hostEvents?.onVaultStateChanged()
        }
    }

    private func emitOsSessionLocked() {
        Task { @MainActor [weak self] in
            try? await self?.hostEvents?.onOsSessionLocked()
        }
    }

    // MARK: - Error & DTO Mapping

    private static func pigeonError(_ error: Error) -> TamalockPigeonError {
        if let already = error as? TamalockPigeonError {
            return already
        }
        let code = (error as? TamalockError)?.bridgeErrorCode ?? "tamalock_error"
        return TamalockPigeonError(code: code, message: error.localizedDescription, details: nil)
    }

    private func runMapped<T>(_ work: @escaping () throws -> T) async throws -> T {
        do {
            return try await core.run(work)
        } catch {
            throw Self.pigeonError(error)
        }
    }

    private static func toHostStagedFile(_ desc: AppleStagedImportDescriptor) -> HostStagedImportFile {
        HostStagedImportFile(
            path: desc.path,
            name: desc.name,
            kind: desc.kind,
            mimeType: desc.mimeType,
            assetId: desc.assetId,
            width: desc.width.map(Int64.init),
            height: desc.height.map(Int64.init),
            durationSeconds: desc.durationSeconds,
            thumbnailBytes: desc.thumbnailBytes.map { FlutterStandardTypedData(bytes: $0) },
            deleteAfterImport: desc.deleteAfterImport
        )
    }

    private static func toHostComicManifest(_ manifest: ComicSessionManifest) -> HostComicSessionManifest {
        HostComicSessionManifest(
            sessionId: manifest.sessionId,
            title: manifest.title,
            format: manifest.format,
            pageCount: Int64(manifest.pageCount),
            pages: manifest.pages.map {
                HostComicPageEntry(
                    index: Int64($0.index),
                    name: $0.name,
                    width: $0.width,
                    height: $0.height
                )
            },
            chapters: manifest.chapters.map {
                HostComicChapterEntry(
                    title: $0.title,
                    startPageIndex: Int64($0.startPageIndex)
                )
            }
        )
    }

    // MARK: - VaultEnvironmentApi

    func getEnvironment() async throws -> HostVaultEnvironment {
        let supportsCamera = await MainActor.run {
            UIImagePickerController.isSourceTypeAvailable(.camera)
        }
        let supportsVision = AppleVisionCapabilities.isSupported
        let env = try await runMapped {
            try AppleVaultEnvironmentResolver.resolveEnvironment(
                biometricStore: self.core.biometricStore,
                appGroupId: self.core.appGroupId,
                supportsCamera: supportsCamera,
                supportsDeletePhotoOriginals: true,
                supportsScreenCaptureBlock: false,
                supportsVisionOverlay: supportsVision,
                supportsNativePageLift: true
            )
        }
        return HostVaultEnvironment(
            biometryKind: env.biometryKind,
            isICloudAvailable: env.isICloudAvailable,
            localBoxesPath: env.localBoxesPath,
            icloudBoxesPath: env.icloudBoxesPath,
            syncedBoxesPath: nil,
            deviceId: env.deviceId,
            cloudSyncKind: env.cloudSyncKind,
            supportsSyncedFolderConfig: env.supportsSyncedFolderConfig,
            supportsPhotoLibrary: env.supportsPhotoLibrary,
            supportsCamera: env.supportsCamera,
            supportsDeletePhotoOriginals: env.supportsDeletePhotoOriginals,
            supportsFoldPostures: env.supportsFoldPostures,
            supportsScreenCaptureBlock: env.supportsScreenCaptureBlock,
            supportsVisionOverlay: env.supportsVisionOverlay,
            supportsNativePageLift: env.supportsNativePageLift
        )
    }

    // MARK: - BiometricKeystoreApi

    func createSeed96(account: String) async throws -> FlutterStandardTypedData {
        // Do NOT zeroize the Data wrapped in FlutterStandardTypedData before Pigeon encodes the reply.
        try await runMapped {
            FlutterStandardTypedData(bytes: try self.core.createSeed96(account: account))
        }
    }

    func fetchSeed96(account: String, reason: String) async throws -> FlutterStandardTypedData {
        // Do NOT zeroize the Data wrapped in FlutterStandardTypedData before Pigeon encodes the reply.
        try await runMapped {
            FlutterStandardTypedData(bytes: try self.core.fetchSeed96(account: account, reason: reason))
        }
    }

    func deleteSeed96(account: String) async throws {
        try await runMapped {
            try self.core.deleteSeed96(account: account)
        }
    }

    // MARK: - SystemIntegrationApi

    func syncDomains(boxes: [HostBoxDomain]) async throws {
        core.syncDomains(boxes.map { (id: $0.id, name: $0.name) })
    }

    func listUnlockedSessionBoxIds() async throws -> [String]? {
        try await runMapped {
            self.core.listUnlockedSessionBoxIds()
        }
    }

    func syncSessionUnlock(
        boxId: String,
        boxName: String,
        masterKeyBytes: FlutterStandardTypedData
    ) async throws {
        let keyData = masterKeyBytes.data
        try await runMapped {
            self.core.syncSessionUnlock(boxId: boxId, boxName: boxName, masterKeyData: keyData)
        }
    }

    func syncSessionLock(boxId: String, boxName: String) async throws {
        try await runMapped {
            self.core.syncSessionLock(boxId: boxId, boxName: boxName)
            Task { @MainActor [weak self] in
                self?.dismissVisionOverlay()
            }
        }
    }

    func syncSessionLockAll(boxes: [HostBoxDomain]) async throws {
        let descriptors = boxes.map { (id: $0.id, name: $0.name) }
        try await runMapped {
            self.core.syncSessionLockAll(descriptors: descriptors)
            Task { @MainActor [weak self] in
                self?.dismissVisionOverlay()
            }
        }
    }

    func getBoxLabels() async throws -> [String: String] {
        try await runMapped {
            self.core.getBoxLabels()
        }
    }

    func readLegacyBoxLabelsJson() async throws -> String? {
        nil
    }

    func setBoxLabel(boxId: String, name: String) async throws {
        try await runMapped {
            try self.core.setBoxLabel(boxId: boxId, name: name)
        }
    }

    func deleteBoxLabel(boxId: String) async throws {
        try await runMapped {
            try self.core.deleteBoxLabel(boxId: boxId)
        }
    }

    func syncHostPreferences(prefs: HostSyncedPreferences) async throws {
        core.syncHostPreferences(
            themeMode: prefs.themeMode,
            blockScreenCapture: prefs.blockScreenCapture,
            syncedFolderPath: prefs.syncedFolderPath
        )
    }

    func setBlockScreenCapture(enabled _: Bool) async throws {
        // iOS privacy curtain is enforced unconditionally by PrivacyOverlay.
    }

    func updateNowPlaying(metadata: HostNowPlayingMetadata) async throws {
        await MainActor.run {
            core.nowPlaying.update(
                title: metadata.title,
                artist: metadata.artist,
                durationSeconds: metadata.durationSeconds,
                positionSeconds: metadata.positionSeconds,
                isPlaying: metadata.isPlaying,
                playbackRate: metadata.playbackRate,
                artworkBytes: metadata.artworkBytes?.data
            )
        }
    }

    func clearNowPlaying() async throws {
        await MainActor.run {
            core.nowPlaying.clear()
        }
    }

    // MARK: - MediaImportApi

    func pickPhotos(deleteOriginals: Bool) async throws -> [HostStagedImportFile] {
        try await withCheckedThrowingContinuation { continuation in
            let present: () -> Void = {
                DispatchQueue.main.async {
                    guard self.activePhotoDelegate == nil else {
                        continuation.resume(
                            throwing: TamalockPigeonError(
                                code: "picker_busy",
                                message: "A photo picker is already active.",
                                details: nil
                            )
                        )
                        return
                    }
                    guard let presenter = Self.topViewController() else {
                        continuation.resume(
                            throwing: Self.pigeonError(TamalockError.storageError("No active view controller."))
                        )
                        return
                    }
                    var config = PHPickerConfiguration(photoLibrary: .shared())
                    config.selectionLimit = 0
                    config.preferredAssetRepresentationMode = .current
                    config.filter = .any(of: [.images, .videos])

                    let delegate = PHPickerBridgeDelegate { [weak self] results in
                        self?.activePhotoDelegate = nil
                        guard let self, !results.isEmpty else {
                            continuation.resume(returning: [])
                            return
                        }
                        self.stagePickedPhotos(results) { staged in
                            continuation.resume(returning: staged)
                        }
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
                        continuation.resume(
                            throwing: TamalockPigeonError(
                                code: "picker_busy",
                                message: "A photo picker is already active.",
                                details: nil
                            )
                        )
                        return
                    }
                    PHPhotoLibrary.requestAuthorization(for: .readWrite) { _ in present() }
                }
            } else {
                present()
            }
        }
    }

    func captureFromCamera() async throws -> [HostStagedImportFile] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.main.async {
                guard self.activeCameraDelegate == nil else {
                    continuation.resume(
                        throwing: TamalockPigeonError(
                            code: "picker_busy",
                            message: "Camera picker is already active.",
                            details: nil
                        )
                    )
                    return
                }
                guard UIImagePickerController.isSourceTypeAvailable(.camera),
                      let presenter = Self.topViewController() else {
                    continuation.resume(returning: [])
                    return
                }
                let delegate = CameraPickerBridgeDelegate { [weak self] info in
                    self?.activeCameraDelegate = nil
                    guard let self, let info else {
                        continuation.resume(returning: [])
                        return
                    }
                    self.stageCapturedCameraMedia(info) { staged in
                        continuation.resume(returning: staged)
                    }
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
    }

    func deletePhotoAssets(assetIds: [String]) async throws -> Bool {
        guard !assetIds.isEmpty else { return false }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: assetIds, options: nil)
        guard assets.count > 0 else { return false }
        return await withCheckedContinuation { continuation in
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.deleteAssets(assets)
            }, completionHandler: { success, _ in
                continuation.resume(returning: success)
            })
        }
    }

    func pickFiles(allowMultiple: Bool) async throws -> [HostStagedImportFile] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.main.async {
                guard self.activeDocDelegate == nil else {
                    continuation.resume(
                        throwing: TamalockPigeonError(
                            code: "picker_busy",
                            message: "A document picker is already active.",
                            details: nil
                        )
                    )
                    return
                }
                guard let presenter = Self.topViewController() else {
                    continuation.resume(
                        throwing: Self.pigeonError(TamalockError.storageError("No active view controller."))
                    )
                    return
                }
                let delegate = DocumentBridgeDelegate { [weak self] urls in
                    self?.activeDocDelegate = nil
                    guard let self, let urls, !urls.isEmpty else {
                        continuation.resume(returning: [])
                        return
                    }
                    self.stagePickedDocuments(urls) { staged in
                        continuation.resume(returning: staged)
                    }
                }
                self.activeDocDelegate = delegate
                let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
                picker.allowsMultipleSelection = allowMultiple
                picker.delegate = delegate
                picker.presentationController?.delegate = delegate
                presenter.present(picker, animated: true)
            }
        }
    }

    func readClipboardForImport() async throws -> [HostStagedImportFile] {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { [weak self] in
                guard let self else {
                    continuation.resume(returning: [])
                    return
                }
                let pasteboard = UIPasteboard.general
                let providers = pasteboard.itemProviders
                if !providers.isEmpty {
                    self.stageItemProviders(providers, isDrop: false) { [weak self] staged in
                        guard let self else {
                            continuation.resume(returning: [])
                            return
                        }
                        if !staged.isEmpty {
                            continuation.resume(returning: staged)
                            return
                        }
                        self.stagePasteboardFallbackImageIfPresent { fallback in
                            continuation.resume(returning: fallback)
                        }
                    }
                    return
                }
                self.stagePasteboardFallbackImageIfPresent { fallback in
                    continuation.resume(returning: fallback)
                }
            }
        }
    }

    func pickBundle() async throws -> String? {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.main.async {
                guard self.activeDocDelegate == nil else {
                    continuation.resume(
                        throwing: TamalockPigeonError(
                            code: "picker_busy",
                            message: "A document picker is already active.",
                            details: nil
                        )
                    )
                    return
                }
                guard let presenter = Self.topViewController() else {
                    continuation.resume(
                        throwing: Self.pigeonError(TamalockError.storageError("No active view controller."))
                    )
                    return
                }
                let delegate = DocumentBridgeDelegate { [weak self] urls in
                    self?.activeDocDelegate = nil
                    guard let self, let url = urls?.first else {
                        continuation.resume(returning: nil)
                        return
                    }
                    self.core.workQueue.async {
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
                            let safeName = BundlePaths.sanitizeExportFilename(
                                url.lastPathComponent,
                                fallback: "import.tamalock"
                            )
                            let dest = try BundlePaths.safeChildURL(
                                in: stageDir,
                                filename: safeName,
                                fallback: "import.tamalock"
                            )
                            try BundlePaths.copyBundleWithoutSymlinks(
                                from: url,
                                to: dest,
                                excludeFromBackup: true
                            )
                            continuation.resume(returning: dest.path)
                        } catch {
                            try? FileManager.default.removeItem(at: stageDir)
                            continuation.resume(throwing: Self.pigeonError(error))
                        }
                    }
                }
                self.activeDocDelegate = delegate
                let picker = UIDocumentPickerViewController(
                    forOpeningContentTypes: [.folder, .package, .item],
                    asCopy: false
                )
                picker.allowsMultipleSelection = false
                picker.delegate = delegate
                picker.presentationController?.delegate = delegate
                presenter.present(picker, animated: true)
            }
        }
    }

    func pickSyncedFolder() async throws -> String? {
        nil
    }

    func exportBundle(
        sourcePath: String,
        suggestedName: String,
        authorizedSyncedRoot _: String?
    ) async throws -> Bool {
        try await withCheckedThrowingContinuation { continuation in
            core.workQueue.async {
                let sourceURL = URL(fileURLWithPath: sourcePath)
                guard AppleTempStagingGuard.isAuthorizedBundleSource(
                    sourceURL,
                    appGroupId: self.core.appGroupId
                ) else {
                    continuation.resume(
                        throwing: Self.pigeonError(
                            TamalockError.invalidArgument("Unauthorized bundle export path.")
                        )
                    )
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
                    let exportName = clean.lowercased().hasSuffix(".tamalock")
                        ? clean
                        : "\(clean).tamalock"
                    let target = try BundlePaths.safeChildURL(
                        in: tempDir,
                        filename: exportName,
                        fallback: "vault.tamalock"
                    )
                    guard AppleTempStagingGuard.validateBundleExportDestination(
                        sourceURL: sourceURL,
                        destURL: target
                    ) else {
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
                            continuation.resume(
                                throwing: TamalockPigeonError(
                                    code: "picker_busy",
                                    message: "A document picker is already active.",
                                    details: nil
                                )
                            )
                            return
                        }
                        guard let presenter = Self.topViewController() else {
                            try? FileManager.default.removeItem(at: tempDir)
                            continuation.resume(
                                throwing: Self.pigeonError(
                                    TamalockError.storageError("No active view controller.")
                                )
                            )
                            return
                        }
                        let delegate = DocumentBridgeDelegate { [weak self] urls in
                            self?.activeDocDelegate = nil
                            try? FileManager.default.removeItem(at: tempDir)
                            continuation.resume(returning: urls != nil && !(urls?.isEmpty ?? true))
                        }
                        self.activeDocDelegate = delegate
                        let picker = UIDocumentPickerViewController(forExporting: [target], asCopy: true)
                        picker.delegate = delegate
                        picker.presentationController?.delegate = delegate
                        presenter.present(picker, animated: true)
                    }
                } catch {
                    try? FileManager.default.removeItem(at: tempDir)
                    continuation.resume(throwing: Self.pigeonError(error))
                }
            }
        }
    }

    func shareDecryptedFiles(files: [HostDecryptedFile]) async throws -> Bool {
        guard !files.isEmpty else {
            throw Self.pigeonError(TamalockError.invalidArgument("Missing share files."))
        }
        return try await withCheckedThrowingContinuation { continuation in
            core.workQueue.async {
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
                        let unique = AppleTempStagingGuard.deduplicateFilename(
                            entry.name,
                            fallback: "item_\(index + 1)",
                            usedLowercased: &usedNames
                        )
                        let url = try BundlePaths.safeChildURL(in: shareDir, filename: unique)
                        try entry.bytes.data.write(to: url, options: [.atomic, .completeFileProtection])
                        try? FileManager.default.setAttributes(
                            [.posixPermissions: 0o600],
                            ofItemAtPath: url.path
                        )
                        urls.append(url)
                    }
                    DispatchQueue.main.async {
                        guard let presenter = Self.topViewController() else {
                            try? FileManager.default.removeItem(at: shareDir)
                            continuation.resume(
                                throwing: Self.pigeonError(
                                    TamalockError.storageError("No active view controller.")
                                )
                            )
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
                            continuation.resume(returning: completed)
                        }
                        presenter.present(vc, animated: true)
                    }
                } catch {
                    try? FileManager.default.removeItem(at: shareDir)
                    continuation.resume(throwing: Self.pigeonError(error))
                }
            }
        }
    }

    func shareStagedFiles(paths: [String], cleanupDirPath: String) async throws -> Bool {
        // Fail closed: require a validated temporary tamalock_share_* staging directory.
        guard let cleanupURL = AppleTempStagingGuard.validatedShareCleanupURL(cleanupDirPath) else {
            throw Self.pigeonError(
                TamalockError.invalidArgument("Invalid or missing staged share directory.")
            )
        }
        let urls = AppleTempStagingGuard.validatedStagedShareURLs(paths: paths, cleanupURL: cleanupURL)
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.main.async {
                guard !urls.isEmpty, let presenter = Self.topViewController() else {
                    try? FileManager.default.removeItem(at: cleanupURL)
                    continuation.resume(
                        throwing: Self.pigeonError(
                            TamalockError.storageError("No active view controller or staged files.")
                        )
                    )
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
                    continuation.resume(returning: completed)
                }
                presenter.present(vc, animated: true)
            }
        }
    }

    // MARK: - AppleMediaApi

    func openComicSession(boxId: String, itemId: String) async throws -> HostComicSessionManifest {
        let manifest = try await runMapped {
            try self.core.comicCoordinator.openSession(boxId: boxId, itemId: itemId)
        }
        return Self.toHostComicManifest(manifest)
    }

    func readComicPage(sessionId: String, pageIndex: Int64) async throws -> FlutterStandardTypedData {
        try await runMapped {
            FlutterStandardTypedData(
                bytes: try self.core.comicCoordinator.readPage(
                    sessionId: sessionId,
                    pageIndex: Int(pageIndex)
                )
            )
        }
    }

    func closeComicSession(sessionId: String) async throws {
        core.comicCoordinator.closeSession(sessionId)
    }

    func pdfOpenFromBytes(bytes: FlutterStandardTypedData) async throws -> HostPdfDocumentInfo? {
        let data = bytes.data
        let doc = try await runMapped {
            try self.core.pdfStore.open(data: data)
        }
        return HostPdfDocumentInfo(
            sessionId: doc.sessionId,
            pageCount: Int64(doc.pageCount),
            pages: doc.pages.map { HostPdfPageInfo(width: $0.width, height: $0.height) }
        )
    }

    func pdfRenderPage(
        sessionId: String,
        pageIndex: Int64,
        maxPixelDimension: Int64
    ) async throws -> FlutterStandardTypedData? {
        let maxDim = Int(maxPixelDimension > 0 ? maxPixelDimension : 2048)
        return try await runMapped {
            let jpeg = try self.core.pdfStore.renderPage(
                sessionId: sessionId,
                pageIndex: Int(pageIndex),
                maxDim: maxDim
            )
            return FlutterStandardTypedData(bytes: jpeg)
        }
    }

    func pdfClose(sessionId: String) async throws {
        core.pdfStore.close(sessionId: sessionId)
    }

    func setPageContextMenus(regions: [HostPageContextMenuRegion]) throws {
        let parsed: [PageContextMenuRegion] = regions.compactMap { region in
            guard region.width > 1, region.height > 1 else { return nil }
            let actions = region.actions.enumerated().map { idx, spec in
                PageContextMenuActionSpec(
                    index: idx,
                    title: spec.title,
                    sfSymbol: spec.sfSymbol.isEmpty ? "ellipsis.circle" : spec.sfSymbol,
                    destructive: spec.destructive
                )
            }
            guard !actions.isEmpty else { return nil }
            return PageContextMenuRegion(
                pageIndex: Int(region.pageIndex),
                rect: CGRect(x: region.x, y: region.y, width: region.width, height: region.height),
                actions: actions
            )
        }
        if Thread.isMainThread {
            applyPageContextMenus(parsed)
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.applyPageContextMenus(parsed)
            }
        }
    }

    func visionDetectCapabilities(bytes: FlutterStandardTypedData) async throws -> HostVisionCapabilities {
        guard !bytes.data.isEmpty else {
            return HostVisionCapabilities(hasSubject: false, hasText: false)
        }
        let result = await MainActor.run {
            Task { @MainActor in
                await AppleVisionCapabilities.detect(imageData: bytes.data)
            }
        }.value
        return HostVisionCapabilities(hasSubject: result.hasSubject, hasText: result.hasText)
    }

    func visionPresentOverlay(
        bytes: FlutterStandardTypedData,
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        mode: String
    ) async throws -> String {
        let rect = CGRect(x: x, y: y, width: width, height: height)
        return await withCheckedContinuation { continuation in
            Task { @MainActor [weak self] in
                guard let self else {
                    continuation.resume(returning: "error")
                    return
                }
                self.presentVisionOverlay(imageData: bytes.data, rect: rect, mode: mode) { status in
                    continuation.resume(returning: status)
                }
            }
        }
    }

    func visionDismissOverlay() throws {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                self.dismissVisionOverlay()
            }
        } else {
            DispatchQueue.main.sync {
                MainActor.assumeIsolated {
                    self.dismissVisionOverlay()
                }
            }
        }
    }

    // MARK: - Staging Helpers

    private func stageCapturedCameraMedia(
        _ info: [UIImagePickerController.InfoKey: Any],
        completion: @escaping ([HostStagedImportFile]) -> Void
    ) {
        core.workQueue.async {
            let stageDir = AppleTempStagingGuard.createProtectedStageDirectory()
            let stamp = AppleTempStagingGuard.makeImportTimestamp()

            do {
                let copyURL: URL
                let name: String
                let kind: VaultItemKind
                let mime: String

                if let mediaURL = info[.mediaURL] as? URL {
                    let vals = try? mediaURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
                    guard vals?.isSymbolicLink != true, vals?.isRegularFile == true else {
                        try? FileManager.default.removeItem(at: stageDir)
                        DispatchQueue.main.async { completion([]) }
                        return
                    }
                    let ext = mediaURL.pathExtension.isEmpty
                        ? "mov"
                        : AppleTempStagingGuard.sanitizeExtension(mediaURL.pathExtension, fallback: "mov")
                    copyURL = stageDir.appendingPathComponent("\(UUID().uuidString).\(ext)")
                    try FileManager.default.copyItem(at: mediaURL, to: copyURL)
                    try? FileManager.default.removeItem(at: mediaURL)
                    name = "Capture_\(stamp).\(ext)"
                    kind = .video
                    let utType = UTType(filenameExtension: ext) ?? .movie
                    mime = utType.preferredMIMEType ?? "video/quicktime"
                } else if let image = info[.originalImage] as? UIImage,
                          let jpegData = image.jpegData(compressionQuality: 0.92) {
                    copyURL = stageDir.appendingPathComponent("\(UUID().uuidString).jpg")
                    try jpegData.write(to: copyURL, options: [.atomic, .completeFileProtection])
                    name = "Capture_\(stamp).jpg"
                    kind = .photo
                    mime = "image/jpeg"
                } else {
                    try? FileManager.default.removeItem(at: stageDir)
                    DispatchQueue.main.async { completion([]) }
                    return
                }

                BundlePaths.applyFileProtection(to: copyURL)
                let desc = AppleTempStagingGuard.extractStagedImport(
                    url: copyURL,
                    displayName: name,
                    kind: kind,
                    mimeType: mime,
                    deleteAfterImport: true
                )
                let hostFile = Self.toHostStagedFile(desc)
                DispatchQueue.main.async { completion([hostFile]) }
            } catch {
                try? FileManager.default.removeItem(at: stageDir)
                DispatchQueue.main.async { completion([]) }
            }
        }
    }

    private func stagePickedPhotos(
        _ results: [PHPickerResult],
        completion: @escaping ([HostStagedImportFile]) -> Void
    ) {
        core.workQueue.async {
            let stageDir = AppleTempStagingGuard.createProtectedStageDirectory()
            let group = DispatchGroup()
            let lock = NSLock()
            var staged: [HostStagedImportFile] = []

            for pickerResult in results {
                let provider = pickerResult.itemProvider
                let isVideo = provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
                let typeId = isVideo ? UTType.movie.identifier : UTType.image.identifier
                guard provider.hasItemConformingToTypeIdentifier(typeId) else { continue }

                group.enter()
                provider.loadFileRepresentation(forTypeIdentifier: typeId) { tempURL, error in
                    defer { group.leave() }
                    guard let tempURL, error == nil else { return }
                    let rawExt = tempURL.pathExtension.isEmpty ? (isVideo ? "mov" : "jpg") : tempURL.pathExtension
                    let ext = AppleTempStagingGuard.sanitizeExtension(rawExt, fallback: isVideo ? "mov" : "jpg")
                    let suggested = provider.suggestedName ?? String(UUID().uuidString.prefix(8)).lowercased()
                    let name = suggested.lowercased().hasSuffix(".\(ext)")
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
                        let desc = AppleTempStagingGuard.extractStagedImport(
                            url: copyURL,
                            displayName: name,
                            kind: isVideo ? .video : .photo,
                            mimeType: mime,
                            assetId: pickerResult.assetIdentifier,
                            deleteAfterImport: true
                        )
                        lock.lock()
                        staged.append(Self.toHostStagedFile(desc))
                        lock.unlock()
                    } catch {
                        try? FileManager.default.removeItem(at: copyURL)
                    }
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

    private func stagePickedDocuments(
        _ urls: [URL],
        completion: @escaping ([HostStagedImportFile]) -> Void
    ) {
        core.workQueue.async {
            let stageDir = AppleTempStagingGuard.createProtectedStageDirectory()
            var staged: [HostStagedImportFile] = []
            for url in urls {
                let granted = url.startAccessingSecurityScopedResource()
                defer { if granted { url.stopAccessingSecurityScopedResource() } }
                let ext = AppleTempStagingGuard.sanitizeExtension(url.pathExtension, fallback: "bin")
                let copyURL = stageDir.appendingPathComponent("\(UUID().uuidString).\(ext)")
                do {
                    let vals = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
                    guard vals?.isSymbolicLink != true, vals?.isRegularFile == true else { continue }
                    try FileManager.default.copyItem(at: url, to: copyURL)
                    BundlePaths.applyFileProtection(to: copyURL)
                    let desc = AppleTempStagingGuard.extractStagedImport(
                        url: copyURL,
                        displayName: url.lastPathComponent,
                        deleteAfterImport: true
                    )
                    staged.append(Self.toHostStagedFile(desc))
                } catch {
                    try? FileManager.default.removeItem(at: copyURL)
                }
            }
            if staged.isEmpty {
                try? FileManager.default.removeItem(at: stageDir)
            }
            DispatchQueue.main.async { completion(staged) }
        }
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

    private func applyPageContextMenus(_ regions: [PageContextMenuRegion]) {
        pageContextMenus = regions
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
                    self?.emitPageContextMenuAction(pageIndex: region.pageIndex, actionIndex: spec.index)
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

    // MARK: - Native Apple VisionKit Overlay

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
        completion: @escaping (String) -> Void
    ) {
        dismissVisionOverlay()
        #if canImport(VisionKit)
        guard ImageAnalyzer.isSupported,
              let rootView = Self.topViewController()?.view,
              let image = UIImage(data: imageData),
              rect.width > 16,
              rect.height > 16 else {
            completion(ImageAnalyzer.isSupported ? "error" : "unsupported")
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
                    completion("cancelled")
                    return
                }
                interaction.analysis = analysis
                if mode == "subjectLift" {
                    let subjects = await interaction.subjects
                    if subjects.isEmpty {
                        self?.dismissVisionOverlay()
                        completion("no_content")
                        return
                    }
                    interaction.highlightedSubjects = subjects
                    completion("active")
                } else {
                    if !analysis.hasResults(for: .text) {
                        self?.dismissVisionOverlay()
                        completion("no_content")
                        return
                    }
                    completion("active")
                }
            } catch {
                if Task.isCancelled {
                    completion("cancelled")
                } else {
                    self?.dismissVisionOverlay()
                    completion("error")
                }
            }
        }
        #else
        completion("unsupported")
        #endif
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
    private var didFinish = false
    init(completion: @escaping ([UIImagePickerController.InfoKey: Any]?) -> Void) {
        self.completion = completion
    }

    private func finish(_ info: [UIImagePickerController.InfoKey: Any]?) {
        guard !didFinish else { return }
        didFinish = true
        completion(info)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true) { self.finish(nil) }
    }

    func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        picker.dismiss(animated: true) { self.finish(info) }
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
            let fileMaps = staged.map(Self.toDropDictionary)
            var args: [String: Any] = ["files": fileMaps]
            if let loc {
                args["x"] = Double(loc.x)
                args["y"] = Double(loc.y)
            }
            self.dropChannel?.invokeMethod("filesDropped", arguments: args)
        }
    }

    private static func toDropDictionary(_ file: HostStagedImportFile) -> [String: Any] {
        var map: [String: Any] = [
            "path": file.path,
            "name": file.name,
            "kind": file.kind,
            "mimeType": file.mimeType,
            "deleteAfterImport": file.deleteAfterImport,
        ]
        if let assetId = file.assetId { map["assetId"] = assetId }
        if let w = file.width { map["width"] = Int(w) }
        if let h = file.height { map["height"] = Int(h) }
        if let d = file.durationSeconds { map["durationSeconds"] = d }
        if let t = file.thumbnailBytes { map["thumbnailBytes"] = t }
        return map
    }

    private func stagePasteboardFallbackImageIfPresent(
        completion: @escaping ([HostStagedImportFile]) -> Void
    ) {
        assert(Thread.isMainThread)
        let pasteboard = UIPasteboard.general
        guard pasteboard.hasImages, let image = pasteboard.image else {
            completion([])
            return
        }
        core.workQueue.async {
            let stagedEntry: HostStagedImportFile? = autoreleasepool {
                guard let data = image.pngData(),
                      !data.isEmpty,
                      data.count <= Self.maxClipboardImageBytes else {
                    return nil
                }
                let stageDir = AppleTempStagingGuard.createProtectedStageDirectory()
                let stamp = AppleTempStagingGuard.makeImportTimestamp()
                let copyURL = stageDir.appendingPathComponent("\(UUID().uuidString).png")
                do {
                    try data.write(to: copyURL, options: [.atomic, .completeFileProtection])
                    BundlePaths.applyFileProtection(to: copyURL)
                    let desc = AppleTempStagingGuard.extractStagedImport(
                        url: copyURL,
                        displayName: "Pasted_\(stamp).png",
                        kind: .photo,
                        mimeType: "image/png",
                        deleteAfterImport: true
                    )
                    return Self.toHostStagedFile(desc)
                } catch {
                    try? FileManager.default.removeItem(at: stageDir)
                    return nil
                }
            }
            DispatchQueue.main.async {
                if let entry = stagedEntry {
                    completion([entry])
                } else {
                    completion([])
                }
            }
        }
    }

    private func stageItemProviders(
        _ providers: [NSItemProvider],
        isDrop: Bool,
        completion: @escaping ([HostStagedImportFile]) -> Void
    ) {
        let capped = Array(providers.prefix(Self.maxImportBatchCount))
        guard !capped.isEmpty else {
            DispatchQueue.main.async { completion([]) }
            return
        }
        let prefix = isDrop ? "Dropped" : "Pasted"
        let stamp = AppleTempStagingGuard.makeImportTimestamp()

        core.workQueue.async {
            let stageDir = AppleTempStagingGuard.createProtectedStageDirectory()
            let group = DispatchGroup()
            let lock = NSLock()
            var staged: [HostStagedImportFile] = []

            let stageImageFallback: (NSItemProvider) -> Void = { provider in
                provider.loadObject(ofClass: UIImage.self) { object, _ in
                    defer { group.leave() }
                    guard let image = object as? UIImage else { return }
                    let entry: HostStagedImportFile? = autoreleasepool {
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
                            let finalName = AppleTempStagingGuard.makeSanitizedImportName(
                                suggestedName: provider.suggestedName,
                                sourceFileName: nil,
                                ext: encoded.ext,
                                prefix: prefix,
                                stamp: stamp
                            )
                            let desc = AppleTempStagingGuard.extractStagedImport(
                                url: copyURL,
                                displayName: finalName,
                                kind: .photo,
                                mimeType: encoded.mime,
                                deleteAfterImport: true
                            )
                            return Self.toHostStagedFile(desc)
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
                                let ext = AppleTempStagingGuard.sanitizeExtension(rawExt, fallback: "bin")
                                let copyURL = stageDir.appendingPathComponent("\(UUID().uuidString).\(ext)")
                                do {
                                    try FileManager.default.copyItem(at: tempURL, to: copyURL)
                                    BundlePaths.applyFileProtection(to: copyURL)
                                    let finalName = AppleTempStagingGuard.makeSanitizedImportName(
                                        suggestedName: provider.suggestedName,
                                        sourceFileName: tempURL.lastPathComponent,
                                        ext: ext,
                                        prefix: prefix,
                                        stamp: stamp
                                    )
                                    let desc = AppleTempStagingGuard.extractStagedImport(
                                        url: copyURL,
                                        displayName: finalName,
                                        typeIdentifier: chosenType,
                                        deleteAfterImport: true
                                    )
                                    lock.lock()
                                    staged.append(Self.toHostStagedFile(desc))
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
}
