import AppKit
import FlutterMacOS
import TamalockAppleBridge
import TamalockCore
import UniformTypeIdentifiers
#if canImport(VisionKit)
import VisionKit
#endif

/// Native macOS Pigeon host bridge wired to `VaultEnvironmentApi`,
/// `BiometricKeystoreApi`, `MediaImportApi`, `SystemIntegrationApi`, and
/// `AppleMediaApi`, plus outgoing `NativeHostEventsApi`.
/// Also retains the static staging helpers used by `MainFlutterWindow`'s
/// `com.aokazenozomi.tamalock/desktop_drop` handler.
final class ApplePlatformBridgeMac: NSObject,
  VaultEnvironmentApi,
  BiometricKeystoreApi,
  MediaImportApi,
  SystemIntegrationApi,
  AppleMediaApi
{
  private static let instanceLock = NSLock()
  private static var activeInstance: ApplePlatformBridgeMac?

  static let maxImportBatchCount = 512
  static let maxPasteboardImageBytes = 64 * 1024 * 1024

  private weak var hostWindow: NSWindow?
  private let core = AppleVaultBridgeCore(queueLabel: "com.aokazenozomi.tamalock.platform.mac")
  private var hostEvents: NativeHostEventsApi?
  #if canImport(VisionKit)
  private var visionContainerImageView: NSImageView?
  private var visionOverlayView: ImageAnalysisOverlayView?
  private var visionAnalysisTask: Task<Void, Never>?
  #endif

  init(window: NSWindow?) {
    self.hostWindow = window
    super.init()
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    register(with: registrar, window: nil)
  }

  static func register(with registrar: FlutterPluginRegistrar, window: NSWindow?) {
    let messenger = registrar.messenger
    let instance = ApplePlatformBridgeMac(window: window)
    instance.hostEvents = NativeHostEventsApi(binaryMessenger: messenger)
    instance.core.nowPlaying.setCommandHandler { [weak instance] command, positionSeconds in
      instance?.emitRemoteCommand(command, positionSeconds: positionSeconds)
    }

    VaultEnvironmentApiSetup.setUp(binaryMessenger: messenger, api: instance)
    BiometricKeystoreApiSetup.setUp(binaryMessenger: messenger, api: instance)
    MediaImportApiSetup.setUp(binaryMessenger: messenger, api: instance)
    SystemIntegrationApiSetup.setUp(binaryMessenger: messenger, api: instance)
    AppleMediaApiSetup.setUp(binaryMessenger: messenger, api: instance)

    instanceLock.lock()
    activeInstance = instance
    instanceLock.unlock()

    instance.core.darwinNotifier.startObserving { [weak instance] in
      instance?.core.workQueue.async {
        guard let instance else { return }
        let status = instance.core.reconcileRevokedNativeSessions()
        if !status.revoked.isEmpty {
          DispatchQueue.main.async { [weak instance] in
            (instance?.hostWindow as? MainFlutterWindow)?.cancelExternalDrags(
              keepingActiveBoxIds: status.active
            )
          }
        }
        if status.active.isEmpty {
          DispatchQueue.main.async { [weak instance] in
            (instance?.hostWindow as? MainFlutterWindow)?.cancelAllActiveExternalDrags()
          }
          Task { @MainActor [weak instance] in
            instance?.dismissVisionOverlay()
          }
        }
        instance.emitVaultStateChanged()
      }
    }
  }

  /// Thread-safe hook invoked when macOS sleeps, switches sessions, or locks
  /// the screen. Tears down all active native sessions and notifies Flutter via
  /// `onOsSessionLocked` so Dart immediately wipes in-memory keys.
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
      (self.hostWindow as? MainFlutterWindow)?.cancelAllActiveExternalDrags()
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

  private static func toDropDictionary(_ desc: AppleStagedImportDescriptor) -> [String: Any] {
    var map: [String: Any] = [
      "path": desc.path,
      "name": desc.name,
      "kind": desc.kind,
      "mimeType": desc.mimeType,
      "deleteAfterImport": desc.deleteAfterImport,
    ]
    if let assetId = desc.assetId { map["assetId"] = assetId }
    if let w = desc.width { map["width"] = w }
    if let h = desc.height { map["height"] = h }
    if let d = desc.durationSeconds { map["durationSeconds"] = d }
    if let t = desc.thumbnailBytes { map["thumbnailBytes"] = FlutterStandardTypedData(bytes: t) }
    return map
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
    let supportsVision = AppleVisionCapabilities.isSupported
    let env = try await runMapped {
      try AppleVaultEnvironmentResolver.resolveEnvironment(
        biometricStore: self.core.biometricStore,
        appGroupId: self.core.appGroupId,
        supportsCamera: false,
        supportsDeletePhotoOriginals: false,
        supportsScreenCaptureBlock: false,
        supportsVisionOverlay: supportsVision,
        supportsNativePageLift: false,
        allowTempFallback: true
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
      let activeIds = self.core.syncSessionLock(boxId: boxId, boxName: boxName)
      DispatchQueue.main.async { [weak self] in
        (self?.hostWindow as? MainFlutterWindow)?.cancelExternalDrags(
          keepingActiveBoxIds: activeIds
        )
      }
      Task { @MainActor [weak self] in
        self?.dismissVisionOverlay()
      }
    }
  }

  func syncSessionLockAll(boxes: [HostBoxDomain]) async throws {
    let descriptors = boxes.map { (id: $0.id, name: $0.name) }
    try await runMapped {
      self.core.syncSessionLockAll(descriptors: descriptors)
      DispatchQueue.main.async { [weak self] in
        (self?.hostWindow as? MainFlutterWindow)?.cancelAllActiveExternalDrags()
      }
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

  func setBlockScreenCapture(enabled: Bool) async throws {
    // No-op: MainFlutterWindow enforces sharingType = .none unconditionally on
    // macOS for parity with iOS and pre-refactor security posture.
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

  func pickPhotos(deleteOriginals _: Bool) async throws -> [HostStagedImportFile] {
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async {
        self.presentOpenPanel(
          mediaOnly: true,
          allowMultiple: true,
          canChooseDirectories: false
        ) { files in
          continuation.resume(returning: files)
        }
      }
    }
  }

  func captureFromCamera() async throws -> [HostStagedImportFile] {
    []
  }

  func deletePhotoAssets(assetIds _: [String]) async throws -> Bool {
    false
  }

  func pickFiles(allowMultiple: Bool) async throws -> [HostStagedImportFile] {
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async {
        self.presentOpenPanel(
          mediaOnly: false,
          allowMultiple: allowMultiple,
          canChooseDirectories: true
        ) { files in
          continuation.resume(returning: files)
        }
      }
    }
  }

  func readClipboardForImport() async throws -> [HostStagedImportFile] {
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(
          forClasses: [NSURL.self],
          options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
          self.core.workQueue.async {
            let staged = Self.stageUrlsForImportDescriptors(urls, deleteAfterImport: false)
              .map(Self.toHostStagedFile)
            DispatchQueue.main.async { continuation.resume(returning: staged) }
          }
          return
        }
        let payloads = Self.extractPasteboardImagePayloads(from: pb)
        guard !payloads.isEmpty else {
          continuation.resume(returning: [])
          return
        }
        self.core.workQueue.async {
          let staged = Self.stageImagePayloadsForImportDescriptors(payloads, namePrefix: "Pasted")
            .map(Self.toHostStagedFile)
          DispatchQueue.main.async { continuation.resume(returning: staged) }
        }
      }
    }
  }

  func pickBundle() async throws -> String? {
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async {
        self.presentBundlePicker { path in
          continuation.resume(returning: path)
        }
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
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async {
        self.presentExportBundlePanel(
          sourcePath: sourcePath,
          suggestedName: suggestedName
        ) { ok in
          continuation.resume(returning: ok)
        }
      }
    }
  }

  func shareDecryptedFiles(files: [HostDecryptedFile]) async throws -> Bool {
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async {
        self.presentSaveDecryptedFiles(files: files) { ok in
          continuation.resume(returning: ok)
        }
      }
    }
  }

  func shareStagedFiles(paths: [String], cleanupDirPath: String) async throws -> Bool {
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async {
        self.presentSaveStagedFiles(paths: paths, cleanupDirPath: cleanupDirPath) { ok in
          continuation.resume(returning: ok)
        }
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
      let data = try self.core.pdfStore.renderPage(
        sessionId: sessionId,
        pageIndex: Int(pageIndex),
        maxDim: maxDim
      )
      return FlutterStandardTypedData(bytes: data)
    }
  }

  func pdfClose(sessionId: String) async throws {
    core.pdfStore.close(sessionId: sessionId)
  }

  func setPageContextMenus(regions _: [HostPageContextMenuRegion]) throws {
    // Native page-lift context menus are iOS/iPadOS only (`supportsNativePageLift: false`).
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

  // MARK: - Native NSOpenPanel / NSSavePanel Pickers

  private func presentOpenPanel(
    mediaOnly: Bool,
    allowMultiple: Bool,
    canChooseDirectories: Bool,
    completion: @escaping ([HostStagedImportFile]) -> Void
  ) {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = allowMultiple
    panel.canChooseFiles = true
    panel.canChooseDirectories = canChooseDirectories
    panel.resolvesAliases = false
    if mediaOnly {
      panel.allowedContentTypes = [.image, .movie, .video]
    }
    let finish: (NSApplication.ModalResponse) -> Void = { response in
      guard response == .OK else {
        completion([])
        return
      }
      let urls = panel.urls
      self.core.workQueue.async {
        let staged = Self.stageUrlsForImportDescriptors(urls, deleteAfterImport: false)
          .map(Self.toHostStagedFile)
        DispatchQueue.main.async { completion(staged) }
      }
    }

    if let win = hostWindow ?? NSApp.keyWindow {
      panel.beginSheetModal(for: win, completionHandler: finish)
    } else {
      finish(panel.runModal())
    }
  }

  private func presentBundlePicker(completion: @escaping (String?) -> Void) {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = false
    panel.canChooseFiles = true
    panel.canChooseDirectories = true
    panel.treatsFilePackagesAsDirectories = false
    if let tamalockType = UTType(filenameExtension: "tamalock") {
      panel.allowedContentTypes = [tamalockType]
    }
    let finish: (NSApplication.ModalResponse) -> Void = { response in
      guard response == .OK, let url = panel.url else {
        completion(nil)
        return
      }
      completion(url.path)
    }
    if let win = hostWindow ?? NSApp.keyWindow {
      panel.beginSheetModal(for: win, completionHandler: finish)
    } else {
      finish(panel.runModal())
    }
  }

  private func presentExportBundlePanel(
    sourcePath: String,
    suggestedName: String,
    completion: @escaping (Bool) -> Void
  ) {
    let sourceURL = URL(fileURLWithPath: sourcePath)
    core.workQueue.async {
      guard AppleTempStagingGuard.isAuthorizedBundleSource(
        sourceURL,
        appGroupId: self.core.appGroupId
      ) else {
        DispatchQueue.main.async { completion(false) }
        return
      }
      DispatchQueue.main.async {
        let clean = BundlePaths.sanitizeExportFilename(suggestedName, fallback: "vault")
        let panel = NSSavePanel()
        panel.nameFieldStringValue = clean.lowercased().hasSuffix(".tamalock") ? clean : "\(clean).tamalock"
        panel.canCreateDirectories = true
        let finish: (NSApplication.ModalResponse) -> Void = { response in
          guard response == .OK, let dest = panel.url else {
            completion(false)
            return
          }
          self.core.workQueue.async {
            do {
              guard AppleTempStagingGuard.isAuthorizedBundleSource(
                sourceURL,
                appGroupId: self.core.appGroupId
              ),
                AppleTempStagingGuard.validateBundleExportDestination(
                  sourceURL: sourceURL,
                  destURL: dest
                )
              else {
                DispatchQueue.main.async { completion(false) }
                return
              }

              let fm = FileManager.default
              let stagingParent: URL
              if let replacementDir = try? fm.url(
                for: .itemReplacementDirectory,
                in: .userDomainMask,
                appropriateFor: dest,
                create: true
              ) {
                stagingParent = replacementDir
              } else {
                let tmp = fm.temporaryDirectory
                  .appendingPathComponent("tamalock_export_\(UUID().uuidString)", isDirectory: true)
                try fm.createDirectory(
                  at: tmp,
                  withIntermediateDirectories: true,
                  attributes: [.posixPermissions: 0o700]
                )
                stagingParent = tmp
              }
              defer { try? fm.removeItem(at: stagingParent) }

              let stagedBundle = stagingParent.appendingPathComponent("export.tamalock", isDirectory: true)
              try BundlePaths.copyBundleWithoutSymlinks(
                from: sourceURL,
                to: stagedBundle,
                excludeFromBackup: false
              )

              if fm.fileExists(atPath: dest.path) {
                _ = try fm.replaceItemAt(dest, withItemAt: stagedBundle)
              } else {
                try fm.moveItem(at: stagedBundle, to: dest)
              }
              DispatchQueue.main.async { completion(true) }
            } catch {
              DispatchQueue.main.async { completion(false) }
            }
          }
        }
        if let win = self.hostWindow ?? NSApp.keyWindow {
          panel.beginSheetModal(for: win, completionHandler: finish)
        } else {
          finish(panel.runModal())
        }
      }
    }
  }

  private func presentSaveDecryptedFiles(
    files: [HostDecryptedFile],
    completion: @escaping (Bool) -> Void
  ) {
    guard !files.isEmpty else {
      completion(false)
      return
    }
    if files.count == 1 {
      let file = files[0]
      let panel = NSSavePanel()
      panel.nameFieldStringValue = BundlePaths.sanitizeExportFilename(file.name, fallback: "item")
      panel.canCreateDirectories = true
      let finish: (NSApplication.ModalResponse) -> Void = { response in
        guard response == .OK, let dest = panel.url else {
          completion(false)
          return
        }
        self.core.workQueue.async {
          let ok: Bool
          do {
            try file.bytes.data.write(to: dest, options: .atomic)
            ok = true
          } catch {
            ok = false
          }
          DispatchQueue.main.async { completion(ok) }
        }
      }
      if let win = hostWindow ?? NSApp.keyWindow {
        panel.beginSheetModal(for: win, completionHandler: finish)
      } else {
        finish(panel.runModal())
      }
      return
    }

    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.canCreateDirectories = true
    panel.prompt = "Export Here"
    let finish: (NSApplication.ModalResponse) -> Void = { response in
      guard response == .OK, let folder = panel.url else {
        completion(false)
        return
      }
      self.core.workQueue.async {
        var allOk = true
        var usedNames = Set<String>()
        for (index, file) in files.enumerated() {
          let unique = AppleTempStagingGuard.deduplicateFilename(
            file.name,
            fallback: "item_\(index + 1)",
            usedLowercased: &usedNames
          )
          do {
            let dest = try BundlePaths.safeChildURL(in: folder, filename: unique)
            try file.bytes.data.write(to: dest, options: .atomic)
          } catch {
            allOk = false
          }
        }
        DispatchQueue.main.async { completion(allOk) }
      }
    }
    if let win = hostWindow ?? NSApp.keyWindow {
      panel.beginSheetModal(for: win, completionHandler: finish)
    } else {
      finish(panel.runModal())
    }
  }

  private func presentSaveStagedFiles(
    paths: [String],
    cleanupDirPath: String?,
    completion: @escaping (Bool) -> Void
  ) {
    // Fail closed: require a validated temporary tamalock_share_* staging directory.
    guard let cleanupURL = AppleTempStagingGuard.validatedShareCleanupURL(cleanupDirPath) else {
      completion(false)
      return
    }
    let safeURLs = AppleTempStagingGuard.validatedStagedShareURLs(paths: paths, cleanupURL: cleanupURL)
    func finishCleanup() {
      try? FileManager.default.removeItem(at: cleanupURL)
    }
    guard !safeURLs.isEmpty else {
      finishCleanup()
      completion(false)
      return
    }

    if safeURLs.count == 1 {
      let src = safeURLs[0]
      let panel = NSSavePanel()
      panel.nameFieldStringValue = BundlePaths.sanitizeExportFilename(src.lastPathComponent)
      panel.canCreateDirectories = true
      let finish: (NSApplication.ModalResponse) -> Void = { response in
        guard response == .OK, let dest = panel.url else {
          self.core.workQueue.async {
            finishCleanup()
            DispatchQueue.main.async { completion(false) }
          }
          return
        }
        self.core.workQueue.async {
          defer { finishCleanup() }
          let ok: Bool
          do {
            try Self.copyAtomically(from: src, to: dest)
            ok = true
          } catch {
            ok = false
          }
          DispatchQueue.main.async { completion(ok) }
        }
      }
      if let win = hostWindow ?? NSApp.keyWindow {
        panel.beginSheetModal(for: win, completionHandler: finish)
      } else {
        finish(panel.runModal())
      }
      return
    }

    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.canCreateDirectories = true
    panel.prompt = "Export Here"
    let finish: (NSApplication.ModalResponse) -> Void = { response in
      guard response == .OK, let folder = panel.url else {
        self.core.workQueue.async {
          finishCleanup()
          DispatchQueue.main.async { completion(false) }
        }
        return
      }
      self.core.workQueue.async {
        defer { finishCleanup() }
        let fm = FileManager.default
        var allOk = true
        var usedNames = Set<String>()
        for (index, src) in safeURLs.enumerated() {
          let unique = AppleTempStagingGuard.deduplicateFilename(
            src.lastPathComponent,
            fallback: "item_\(index + 1)",
            usedLowercased: &usedNames
          )
          do {
            let dest = try BundlePaths.safeChildURL(in: folder, filename: unique)
            try Self.copyAtomically(from: src, to: dest, using: fm)
          } catch {
            allOk = false
          }
        }
        DispatchQueue.main.async { completion(allOk) }
      }
    }
    if let win = hostWindow ?? NSApp.keyWindow {
      panel.beginSheetModal(for: win, completionHandler: finish)
    } else {
      finish(panel.runModal())
    }
  }

  private static func copyAtomically(
    from src: URL,
    to dest: URL,
    using fm: FileManager = .default
  ) throws {
    let parent = dest.deletingLastPathComponent()
    let tempSibling = parent.appendingPathComponent(".tamalock_tmp_\(UUID().uuidString)")
    var replaced = false
    defer {
      if !replaced {
        try? fm.removeItem(at: tempSibling)
      }
    }
    try fm.copyItem(at: src, to: tempSibling)
    if fm.fileExists(atPath: dest.path) || BundlePaths.isSymbolicLink(dest) {
      _ = try fm.replaceItemAt(dest, withItemAt: tempSibling)
    } else {
      try fm.moveItem(at: tempSibling, to: dest)
    }
    replaced = true
  }

  // MARK: - Staging Helpers (also used by MainFlutterWindow desktop_drop)

  static func stageUrlsForImport(_ urls: [URL], deleteAfterImport: Bool = false) -> [[String: Any]] {
    stageUrlsForImportDescriptors(urls, deleteAfterImport: deleteAfterImport).map(toDropDictionary)
  }

  private static func stageUrlsForImportDescriptors(
    _ urls: [URL],
    deleteAfterImport: Bool = false
  ) -> [AppleStagedImportDescriptor] {
    let fm = FileManager.default
    var fileUrls: [URL] = []
    let maxFiles = maxImportBatchCount
    let maxDepth = 32

    for url in urls {
      if fileUrls.count >= maxFiles { break }
      let topVals = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey])
      guard topVals?.isSymbolicLink != true else { continue }
      if topVals?.isDirectory == true && url.pathExtension.lowercased() != "tamalock" {
        if let enumerator = fm.enumerator(
          at: url,
          includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isHiddenKey],
          options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) {
          for case let child as URL in enumerator {
            if enumerator.level > maxDepth {
              enumerator.skipDescendants()
              continue
            }
            if fileUrls.count >= maxFiles { break }
            if let values = try? child.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
               values.isSymbolicLink != true,
               values.isRegularFile == true
            {
              fileUrls.append(child)
            }
          }
        }
      } else if topVals?.isRegularFile == true {
        fileUrls.append(url)
      }
    }

    return fileUrls.map { url in
      AppleTempStagingGuard.extractStagedImport(
        url: url,
        displayName: url.lastPathComponent,
        deleteAfterImport: deleteAfterImport
      )
    }
  }

  static func extractPasteboardImagePayloads(
    from pasteboard: NSPasteboard
  ) -> [(data: Data, ext: String, mime: String, suggestedName: String?)] {
    guard let items = pasteboard.pasteboardItems, !items.isEmpty else {
      return []
    }
    let preferredTypes: [(type: NSPasteboard.PasteboardType, ext: String, mime: String)] = [
      (NSPasteboard.PasteboardType(UTType.heic.identifier), "heic", "image/heic"),
      (NSPasteboard.PasteboardType(UTType.png.identifier), "png", "image/png"),
      (NSPasteboard.PasteboardType(UTType.jpeg.identifier), "jpg", "image/jpeg"),
      (NSPasteboard.PasteboardType(UTType.webP.identifier), "webp", "image/webp"),
      (NSPasteboard.PasteboardType(UTType.gif.identifier), "gif", "image/gif"),
    ]
    let tiffType = NSPasteboard.PasteboardType(UTType.tiff.identifier)

    var payloads: [(data: Data, ext: String, mime: String, suggestedName: String?)] = []
    for item in items.prefix(maxImportBatchCount) {
      var matched = false
      for candidate in preferredTypes {
        if let data = item.data(forType: candidate.type),
           !data.isEmpty,
           data.count <= maxPasteboardImageBytes {
          payloads.append((data: data, ext: candidate.ext, mime: candidate.mime, suggestedName: nil))
          matched = true
          break
        }
      }
      if !matched,
         let tiffData = item.data(forType: tiffType),
         !tiffData.isEmpty,
         tiffData.count <= maxPasteboardImageBytes {
        let converted: Data? = autoreleasepool {
          NSBitmapImageRep(data: tiffData)?.representation(using: .png, properties: [:])
        }
        if let pngData = converted,
           !pngData.isEmpty,
           pngData.count <= maxPasteboardImageBytes {
          payloads.append((data: pngData, ext: "png", mime: "image/png", suggestedName: nil))
        }
      }
    }
    return payloads
  }

  static func stageImagePayloadsForImport(
    _ payloads: [(data: Data, ext: String, mime: String, suggestedName: String?)],
    namePrefix: String = "Pasted"
  ) -> [[String: Any]] {
    stageImagePayloadsForImportDescriptors(payloads, namePrefix: namePrefix).map(toDropDictionary)
  }

  private static func stageImagePayloadsForImportDescriptors(
    _ payloads: [(data: Data, ext: String, mime: String, suggestedName: String?)],
    namePrefix: String = "Pasted"
  ) -> [AppleStagedImportDescriptor] {
    let capped = Array(payloads.prefix(maxImportBatchCount))
    guard !capped.isEmpty else { return [] }

    let fm = FileManager.default
    let stageDir = AppleTempStagingGuard.createProtectedStageDirectory()
    let stamp = AppleTempStagingGuard.makeImportTimestamp()

    var staged: [AppleStagedImportDescriptor] = []
    for (index, payload) in capped.enumerated() {
      guard !payload.data.isEmpty, payload.data.count <= maxPasteboardImageBytes else { continue }
      let ext = AppleTempStagingGuard.sanitizeExtension(payload.ext, fallback: "png")
      let fileUrl = stageDir.appendingPathComponent("\(UUID().uuidString).\(ext)")
      do {
        try payload.data.write(to: fileUrl, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileUrl.path)
        let prefix = capped.count > 1 ? "\(namePrefix)_\(stamp)_\(index + 1)" : "\(namePrefix)_\(stamp)"
        let fallbackName = "\(prefix).\(ext)"
        let displayName = AppleTempStagingGuard.makeSanitizedImportName(
          suggestedName: payload.suggestedName,
          sourceFileName: nil,
          ext: ext,
          prefix: namePrefix,
          stamp: capped.count > 1 ? "\(stamp)_\(index + 1)" : stamp
        )
        let desc = AppleTempStagingGuard.extractStagedImport(
          url: fileUrl,
          displayName: displayName.isEmpty ? fallbackName : displayName,
          kind: .photo,
          mimeType: payload.mime,
          deleteAfterImport: true
        )
        staged.append(desc)
      } catch {
        try? fm.removeItem(at: fileUrl)
      }
    }

    if staged.isEmpty {
      try? fm.removeItem(at: stageDir)
    }
    return staged
  }

  // MARK: - Native macOS VisionKit Overlay

  @MainActor
  private func dismissVisionOverlay() {
    #if canImport(VisionKit)
    visionAnalysisTask?.cancel()
    visionAnalysisTask = nil
    visionOverlayView?.analysis = nil
    visionOverlayView?.removeFromSuperview()
    visionOverlayView = nil
    visionContainerImageView?.image = nil
    visionContainerImageView?.removeFromSuperview()
    visionContainerImageView = nil
    #endif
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
          let contentView = hostWindow?.contentView ?? NSApp.mainWindow?.contentView,
          let nsImage = NSImage(data: imageData),
          rect.width > 16,
          rect.height > 16
    else {
      completion(ImageAnalyzer.isSupported ? "error" : "unsupported")
      return
    }

    let flippedY = max(0, contentView.bounds.height - rect.origin.y - rect.height)
    let frame = CGRect(x: rect.origin.x, y: flippedY, width: rect.width, height: rect.height)

    let imageView = NSImageView(frame: frame)
    imageView.image = nsImage
    imageView.imageScaling = .scaleProportionallyUpOrDown
    imageView.imageAlignment = .alignCenter
    contentView.addSubview(imageView)

    let overlay = ImageAnalysisOverlayView(frame: imageView.bounds)
    overlay.autoresizingMask = [.width, .height]
    overlay.trackingImageView = imageView
    overlay.preferredInteractionTypes = mode == "subjectLift"
      ? [.imageSubject]
      : [.textSelection]
    overlay.isSupplementaryInterfaceHidden = true
    imageView.addSubview(overlay)

    self.visionContainerImageView = imageView
    self.visionOverlayView = overlay

    let analysisTypes: ImageAnalyzer.AnalysisTypes = mode == "subjectLift"
      ? [.visualLookUp]
      : [.text]

    visionAnalysisTask = Task { @MainActor [weak self, weak overlay] in
      let analyzer = ImageAnalyzer()
      let config = ImageAnalyzer.Configuration(analysisTypes)
      do {
        let analysis = try await analyzer.analyze(nsImage, orientation: .up, configuration: config)
        guard !Task.isCancelled, let overlay else {
          completion("cancelled")
          return
        }
        overlay.analysis = analysis
        if mode == "subjectLift" {
          let subjects = await overlay.subjects
          if subjects.isEmpty {
            self?.dismissVisionOverlay()
            completion("no_content")
            return
          }
          overlay.highlightedSubjects = subjects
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
