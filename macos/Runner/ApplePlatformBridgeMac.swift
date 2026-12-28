import AppKit
import FlutterMacOS
import TamalockCore
import MediaPlayer
import PDFKit
import UniformTypeIdentifiers
#if canImport(Vision)
import Vision
#endif
#if canImport(VisionKit)
import VisionKit
#endif

/// Thin native macOS platform bridge (`com.aokazenozomi.tamalock/platform`)
/// delegating Keychain PQ seeds, session/label custody, Darwin vault sync,
/// FileProvider domain sync, comic archive sessions, and media metadata to
/// shared `TamalockCore` while providing AppKit pickers, PDFKit, Now Playing,
/// and VisionKit overlays.
final class ApplePlatformBridgeMac: NSObject, FlutterPlugin {
  private static let channelName = "com.aokazenozomi.tamalock/platform"
  private static let appGroupId = VaultManager.appGroupIdentifier
  private static let deviceIdKey = "com.aokazenozomi.tamalock.deviceId.v2"
  private static let instanceLock = NSLock()
  private static weak var activeInstance: ApplePlatformBridgeMac?

  private weak var hostWindow: NSWindow?
  private var methodChannel: FlutterMethodChannel?
  private let biometricStore = KeychainBiometricKeyStore()
  private let sessionStore = SharedSessionKeyStore()
  private let darwinNotifier = VaultDarwinNotifier()
  private let comicSessions = ComicSessionRegistry()
  private let comicVaultLock = NSLock()
  private var _comicVault: VaultManager?
  private let workQueue = DispatchQueue(label: "com.aokazenozomi.tamalock.platform.mac", qos: .userInitiated)
  private var pdfSessions: [String: PDFDocument] = [:]
  private var pdfLockEpoch: UInt64 = 0
  private let pdfLock = NSLock()
  private let sessionStateLock = NSLock()
  private var lastKnownActiveBoxIds: Set<String> = []
  private var remoteCommandsConfigured = false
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
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger
    )
    let instance = ApplePlatformBridgeMac(window: window)
    instance.methodChannel = channel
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

  /// Thread-safe hook invoked when macOS sleeps, switches sessions, or locks
  /// the screen. Tears down all active native sessions and notifies Flutter via
  /// `osSessionLocked` so Dart immediately wipes in-memory keys.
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
    sessionStateLock.lock()
    lastKnownActiveBoxIds.removeAll()
    sessionStateLock.unlock()
    clearAllPdfSessions()
    comicSessions.closeAll()
    comicVault(createIfNeeded: false)?.lockAllBoxes()
    Self.purgeAllTempStaging()
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      (self.hostWindow as? MainFlutterWindow)?.cancelAllActiveExternalDrags()
      self.handleClearNowPlaying()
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
    for boxId in comicSessions.activeBoxIds() where !activeLower.contains(boxId.lowercased()) {
      comicSessions.closeSessions(forBoxId: boxId)
      comicVault(createIfNeeded: false)?.lockBox(boxId: boxId)
    }
    if !revoked.isEmpty {
      clearAllPdfSessions()
      DispatchQueue.main.async { [weak self] in
        (self?.hostWindow as? MainFlutterWindow)?.cancelExternalDrags(
          keepingActiveBoxIds: activeLower
        )
      }
    }
    if active.isEmpty {
      clearAllPdfSessions()
      comicSessions.closeAll()
      comicVault(createIfNeeded: false)?.lockAllBoxes()
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        (self.hostWindow as? MainFlutterWindow)?.cancelAllActiveExternalDrags()
        self.handleClearNowPlaying()
      }
      Task { @MainActor in self.dismissVisionOverlay() }
      Self.purgeAllTempStaging()
    }
  }

  private var sharedDefaults: UserDefaults {
    UserDefaults(suiteName: Self.appGroupId) ?? .standard
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]

    switch call.method {
    case "getEnvironment":
      runAsync(result) { self.buildEnvironment() }

    case "biometricSeedCreate":
      runAsync(result) {
        guard let account = args["account"] as? String, !account.isEmpty else {
          throw TamalockError.invalidArgument("Missing account.")
        }
        let seed = try self.biometricStore.createSecret(account: account)
        return FlutterStandardTypedData(bytes: seed)
      }

    case "biometricSeedFetch":
      runAsync(result) {
        guard let account = args["account"] as? String, !account.isEmpty else {
          throw TamalockError.invalidArgument("Missing account.")
        }
        let reason = (args["reason"] as? String) ?? "Unlock Tamalock"
        let seed = try self.biometricStore.fetchSecret(account: account, reason: reason)
        return FlutterStandardTypedData(bytes: seed)
      }

    case "biometricSeedDelete":
      if let account = args["account"] as? String, !account.isEmpty {
        biometricStore.deleteSecret(account: account)
      }
      result(nil)

    case "syncDomains":
      let raw = args["boxes"] as? [[String: Any]] ?? []
      let descriptors: [(id: String, name: String)] = raw.compactMap { entry in
        guard let id = entry["id"] as? String, let name = entry["name"] as? String else { return nil }
        return (id: id, name: name)
      }
      FileProviderDomainSync.shared.syncDomainDescriptors(descriptors)
      result(nil)

    case "syncSessionUnlock":
      guard let boxId = args["boxId"] as? String,
            let boxName = args["boxName"] as? String,
            let typed = (args["masterKeyBytes"] ?? args["masterKey"]) as? FlutterStandardTypedData else {
        result(flutterError(TamalockError.invalidArgument("Missing syncSessionUnlock args.")))
        return
      }
      runAsync(result) {
        FileProviderDomainSync.shared.notifyBoxUnlocked(
          boxId: boxId,
          boxName: boxName,
          masterKeyData: typed.data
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
        let lowerBoxId = boxId.lowercased()
        self.sessionStateLock.lock()
        self.lastKnownActiveBoxIds.remove(lowerBoxId)
        self.sessionStateLock.unlock()
        self.clearAllPdfSessions()
        self.comicSessions.closeSessions(forBoxId: boxId)
        self.comicVault(createIfNeeded: false)?.lockBox(boxId: boxId)
        FileProviderDomainSync.shared.notifyBoxLocked(boxId: boxId, boxName: boxName)
        var activeIds = Set(self.sessionStore.activeUnlockedBoxIds().map { $0.lowercased() })
        activeIds.remove(lowerBoxId)
        DispatchQueue.main.async { [weak self] in
          guard let self else { return }
          (self.hostWindow as? MainFlutterWindow)?.cancelExternalDrags(
            keepingActiveBoxIds: activeIds
          )
          self.handleClearNowPlaying()
        }
        Task { @MainActor in self.dismissVisionOverlay() }
        Self.purgeAllTempStaging()
        return nil
      }

    case "syncSessionLockAll":
      let raw = args["boxes"] as? [[String: Any]] ?? []
      let descriptors: [(id: String, name: String)] = raw.compactMap { entry in
        guard let id = entry["id"] as? String, let name = entry["name"] as? String else { return nil }
        return (id: id, name: name)
      }
      runAsync(result) {
        self.sessionStateLock.lock()
        self.lastKnownActiveBoxIds.removeAll()
        self.sessionStateLock.unlock()
        self.clearAllPdfSessions()
        self.comicSessions.closeAll()
        self.comicVault(createIfNeeded: false)?.lockAllBoxes()
        DispatchQueue.main.async { [weak self] in
          guard let self else { return }
          (self.hostWindow as? MainFlutterWindow)?.cancelAllActiveExternalDrags()
          self.handleClearNowPlaying()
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
            let name = args["name"] as? String,
            !boxId.isEmpty,
            !name.isEmpty else {
        result(flutterError(TamalockError.invalidArgument("Missing box label args.")))
        return
      }
      runAsync(result) {
        self.sessionStore.storeBoxLabel(name, forBoxId: boxId)
        return nil
      }

    case "deleteBoxLabel":
      runAsync(result) {
        if let boxId = args["boxId"] as? String, !boxId.isEmpty {
          self.sessionStore.removeBoxLabel(forBoxId: boxId)
        }
        return nil
      }

    case "getPrefs":
      result(readPreferences())

    case "setPref":
      guard let key = args["key"] as? String else {
        result(flutterError(TamalockError.invalidArgument("Missing pref key.")))
        return
      }
      writePreference(key: key, value: args["value"])
      result(nil)

    case "pickPhotos":
      DispatchQueue.main.async {
        self.presentOpenPanel(
          mediaOnly: true,
          allowMultiple: true,
          canChooseDirectories: false,
          result: result
        )
      }

    case "deletePhotoAssets":
      result(false)

    case "pickFiles":
      let allowMultiple = (args["allowMultiple"] as? Bool) ?? true
      DispatchQueue.main.async {
        self.presentOpenPanel(
          mediaOnly: false,
          allowMultiple: allowMultiple,
          canChooseDirectories: true,
          result: result
        )
      }

    case "pickBundle":
      DispatchQueue.main.async {
        self.presentBundlePicker(result: result)
      }

    case "exportBundle":
      guard let sourcePath = args["sourcePath"] as? String,
            let suggestedName = args["suggestedName"] as? String else {
        result(flutterError(TamalockError.invalidArgument("Missing exportBundle args.")))
        return
      }
      DispatchQueue.main.async {
        self.presentExportBundlePanel(
          sourcePath: sourcePath,
          suggestedName: suggestedName,
          result: result
        )
      }

    case "shareDecryptedFiles":
      let files = args["files"] as? [[String: Any]] ?? []
      DispatchQueue.main.async {
        self.presentSaveDecryptedFiles(files: files, result: result)
      }

    case "shareStagedFiles":
      guard let paths = args["paths"] as? [String], !paths.isEmpty else {
        result(flutterError(TamalockError.invalidArgument("Missing staged share paths.")))
        return
      }
      let cleanupDir = args["cleanupDirPath"] as? String
      DispatchQueue.main.async {
        self.presentSaveStagedFiles(paths: paths, cleanupDirPath: cleanupDir, result: result)
      }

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
        let data = try self.renderPdfPage(sessionId: sessionId, pageIndex: pageIndex, maxDim: maxDim)
        return FlutterStandardTypedData(bytes: data)
      }

    case "pdfClose":
      if let sessionId = args["sessionId"] as? String {
        pdfLock.lock()
        pdfSessions.removeValue(forKey: sessionId)
        pdfLock.unlock()
      }
      result(nil)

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
        let data = try JSONEncoder().encode(manifest)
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
      result(nil)

    case "visionIsSupported":
      Task { @MainActor in
        result(self.isVisionKitSupported())
      }

    case "visionDetectCapabilities":
      guard let typed = (args["bytes"] ?? args["imageBytes"]) as? FlutterStandardTypedData else {
        result(["hasSubject": false, "hasText": false])
        return
      }
      Task { @MainActor in
        let caps = await self.detectVisionCapabilities(imageData: typed.data)
        result(["hasSubject": caps.hasSubject, "hasText": caps.hasText])
      }

    case "visionPresentOverlay":
      guard let typed = (args["bytes"] ?? args["imageBytes"]) as? FlutterStandardTypedData,
            let mode = args["mode"] as? String,
            let left = ((args["x"] ?? args["left"]) as? NSNumber)?.doubleValue,
            let top = ((args["y"] ?? args["top"]) as? NSNumber)?.doubleValue,
            let width = (args["width"] as? NSNumber)?.doubleValue,
            let height = (args["height"] as? NSNumber)?.doubleValue else {
        result("error")
        return
      }
      let rect = CGRect(x: left, y: top, width: width, height: height)
      Task { @MainActor in
        self.presentVisionOverlay(imageData: typed.data, rect: rect, mode: mode, result: result)
      }

    case "visionDismissOverlay":
      Task { @MainActor in
        self.dismissVisionOverlay()
        result(nil)
      }

    case "showDictionaryLookup", "presentDictionary":
      let term = ((args["term"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      Task { @MainActor in
        result(self.presentNativeDictionary(term: term))
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Environment & Shared Preferences (Parity with TamalockCore & iOS)

  private func buildEnvironment() -> [String: Any] {
    let fm = FileManager.default
    let localBoxes: URL
    if let groupURL = fm.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupId) {
      localBoxes = groupURL.appendingPathComponent("TamalockVault/Boxes", isDirectory: true)
    } else {
      let appSupport =
        fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? URL(fileURLWithPath: NSTemporaryDirectory())
      localBoxes = appSupport.appendingPathComponent("TamalockVault/Boxes", isDirectory: true)
    }
    try? fm.createDirectory(
      at: localBoxes,
      withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )
    var mutableLocal = localBoxes
    var localRv = URLResourceValues()
    localRv.isExcludedFromBackup = true
    try? mutableLocal.setResourceValues(localRv)

    var icloudBoxesPath: String?
    if let ubiq = fm.url(forUbiquityContainerIdentifier: nil) {
      let icloudBoxes = ubiq.appendingPathComponent("Documents/TamalockVault/Boxes", isDirectory: true)
      try? fm.createDirectory(at: icloudBoxes, withIntermediateDirectories: true)
      icloudBoxesPath = icloudBoxes.path
    }

    let defs = sharedDefaults
    let deviceId: String
    if let existing = defs.string(forKey: Self.deviceIdKey), !existing.isEmpty {
      deviceId = existing
    } else {
      let created = UUID().uuidString.lowercased()
      defs.set(created, forKey: Self.deviceIdKey)
      deviceId = created
    }

    var env: [String: Any] = [
      "biometryKind": biometricStore.availableBiometry().rawValue,
      "isICloudAvailable": icloudBoxesPath != nil,
      "localBoxesPath": localBoxes.path,
      "deviceId": deviceId,
    ]
    if let icloudBoxesPath {
      env["icloudBoxesPath"] = icloudBoxesPath
    }
    return env
  }

  private func readPreferences() -> [String: Any] {
    let d = sharedDefaults
    let keys = [
      "pref.themeMode",
      "pref.glassOpticalProfile",
      "pref.autoLockOnBackground",
      "pref.lockOnFold",
      "pref.deleteOriginalsByDefault",
      "pref.mangaPagesGridColumns",
      "pref.showMediaInfoOnLockScreen",
      "pref.readerDefaultsJson",
    ]
    var out: [String: Any] = [:]
    for key in keys {
      if let value = d.object(forKey: key) {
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
    "pref.readerDefaultsJson",
  ]

  private func writePreference(key: String, value: Any?) {
    guard Self.allowedPrefKeys.contains(key) else { return }
    let d = sharedDefaults
    if let value {
      d.set(value, forKey: key)
    } else {
      d.removeObject(forKey: key)
    }
  }

  // MARK: - In-Memory PDFKit Renderer

  private static let maxPdfSessions = 4
  private static let maxPdfRenderPixels: CGFloat = 16_000_000

  private func clearAllPdfSessions() {
    pdfLock.lock()
    pdfLockEpoch &+= 1
    pdfSessions.removeAll()
    pdfLock.unlock()
  }

  private func openPdfInMemory(data: Data) throws -> [String: Any] {
    pdfLock.lock()
    let startEpoch = pdfLockEpoch
    pdfLock.unlock()

    guard let doc = PDFDocument(data: data), doc.pageCount > 0 else {
      throw TamalockError.corruptedContainer("Failed to parse PDF document.")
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
        "height": h,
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
      "pages": pages,
    ]
  }

  private func renderPdfPage(sessionId: String, pageIndex: Int, maxDim: Int) throws -> Data {
    pdfLock.lock()
    let doc = pdfSessions[sessionId]
    pdfLock.unlock()
    guard let page = doc?.page(at: pageIndex) else {
      throw TamalockError.itemNotFound("PDF page \(pageIndex)")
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
    let w = max(1, min(4096, Int((mediaRect.width * scale).rounded())))
    let h = max(1, min(4096, Int((mediaRect.height * scale).rounded())))
    guard let ctx = CGContext(
      data: nil,
      width: w,
      height: h,
      bitsPerComponent: 8,
      bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
      throw TamalockError.storageError("Failed to allocate PDF render context.")
    }
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.scaleBy(x: scale, y: scale)
    ctx.translateBy(x: -mediaRect.minX, y: -mediaRect.minY)
    page.draw(with: .mediaBox, to: ctx)
    guard let cgImage = ctx.makeImage(),
          let jpeg = MediaMetadataExtractor.encodeJpeg(cgImage) else {
      throw TamalockError.storageError("Failed to encode rendered PDF page.")
    }
    return jpeg
  }

  // MARK: - macOS Now Playing & Remote Commands

  private func ensureRemoteCommands() {
    guard !remoteCommandsConfigured else { return }
    remoteCommandsConfigured = true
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
      MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? rate : 0.0,
    ]
    if let artist, !artist.isEmpty {
      info[MPMediaItemPropertyArtist] = artist
    }
    if let typed = args["artworkBytes"] as? FlutterStandardTypedData,
       let img = NSImage(data: typed.data)
    {
      info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
    }
    let center = MPNowPlayingInfoCenter.default()
    center.nowPlayingInfo = info
    center.playbackState = isPlaying ? .playing : .paused
  }

  private func handleClearNowPlaying() {
    let center = MPNowPlayingInfoCenter.default()
    center.nowPlayingInfo = nil
    center.playbackState = .stopped
  }

  // MARK: - Native NSOpenPanel / NSSavePanel Pickers & Unified Metadata Extraction

  private func presentOpenPanel(
    mediaOnly: Bool,
    allowMultiple: Bool,
    canChooseDirectories: Bool,
    result: @escaping FlutterResult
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
        result([[String: Any]]())
        return
      }
      let urls = panel.urls
      self.workQueue.async {
        let staged = Self.stageUrlsForImport(urls)
        DispatchQueue.main.async { result(staged) }
      }
    }

    if let win = hostWindow ?? NSApp.keyWindow {
      panel.beginSheetModal(for: win, completionHandler: finish)
    } else {
      finish(panel.runModal())
    }
  }

  private func presentBundlePicker(result: @escaping FlutterResult) {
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
        result(nil)
        return
      }
      result(url.path)
    }
    if let win = hostWindow ?? NSApp.keyWindow {
      panel.beginSheetModal(for: win, completionHandler: finish)
    } else {
      finish(panel.runModal())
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
    if let appSupport = try? fm.url(
      for: .applicationSupportDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: false
    ) {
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

  private func presentExportBundlePanel(
    sourcePath: String,
    suggestedName: String,
    result: @escaping FlutterResult
  ) {
    let sourceURL = URL(fileURLWithPath: sourcePath)
    workQueue.async {
      guard self.isAuthorizedBundleSource(sourceURL) else {
        DispatchQueue.main.async { result(false) }
        return
      }
      DispatchQueue.main.async {
        let clean = BundlePaths.sanitizeExportFilename(suggestedName, fallback: "vault")
        let panel = NSSavePanel()
        panel.nameFieldStringValue = clean.lowercased().hasSuffix(".tamalock") ? clean : "\(clean).tamalock"
        panel.canCreateDirectories = true
        let finish: (NSApplication.ModalResponse) -> Void = { response in
          guard response == .OK, let dest = panel.url else {
            result(false)
            return
          }
          self.workQueue.async {
            do {
              guard self.isAuthorizedBundleSource(sourceURL), !BundlePaths.isSymbolicLink(dest) else {
                DispatchQueue.main.async { result(false) }
                return
              }
              let srcStd = sourceURL.standardizedFileURL.resolvingSymlinksInPath().path
              let dstParentStd = dest.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().path
              let dstEffective = (dstParentStd as NSString).appendingPathComponent(dest.lastPathComponent)
              let dstStd = dest.standardizedFileURL.resolvingSymlinksInPath().path
              guard dstEffective != srcStd,
                    !dstEffective.hasPrefix(srcStd + "/"),
                    dstStd != srcStd,
                    !dstStd.hasPrefix(srcStd + "/") else {
                DispatchQueue.main.async { result(false) }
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
              DispatchQueue.main.async { result(true) }
            } catch {
              DispatchQueue.main.async { result(false) }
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
    files: [[String: Any]],
    result: @escaping FlutterResult
  ) {
    guard !files.isEmpty else {
      result(false)
      return
    }
    if files.count == 1,
       let name = files[0]["name"] as? String,
       let typed = files[0]["bytes"] as? FlutterStandardTypedData
    {
      let panel = NSSavePanel()
      panel.nameFieldStringValue = BundlePaths.sanitizeExportFilename(name, fallback: "item")
      panel.canCreateDirectories = true
      let finish: (NSApplication.ModalResponse) -> Void = { response in
        guard response == .OK, let dest = panel.url else {
          result(false)
          return
        }
        self.workQueue.async {
          let ok: Bool
          do {
            try typed.data.write(to: dest, options: .atomic)
            ok = true
          } catch {
            ok = false
          }
          DispatchQueue.main.async { result(ok) }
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
        result(false)
        return
      }
      self.workQueue.async {
        var allOk = true
        var usedNames = Set<String>()
        for (index, f) in files.enumerated() {
          guard let name = f["name"] as? String,
                let typed = f["bytes"] as? FlutterStandardTypedData
          else { continue }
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
          do {
            let dest = try BundlePaths.safeChildURL(in: folder, filename: unique)
            try typed.data.write(to: dest, options: .atomic)
          } catch {
            allOk = false
          }
        }
        DispatchQueue.main.async { result(allOk) }
      }
    }
    if let win = hostWindow ?? NSApp.keyWindow {
      panel.beginSheetModal(for: win, completionHandler: finish)
    } else {
      finish(panel.runModal())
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
      "fp_fetch_",
    ]
    for item in items where prefixes.contains(where: { item.lastPathComponent.hasPrefix($0) }) {
      try? FileManager.default.removeItem(at: item)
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

  private func presentSaveStagedFiles(
    paths: [String],
    cleanupDirPath: String?,
    result: @escaping FlutterResult
  ) {
    // Fail closed: require a validated temporary tamalock_share_* staging directory.
    guard let cleanupURL = Self.validatedShareCleanupURL(cleanupDirPath) else {
      result(false)
      return
    }
    let allowedParent = cleanupURL.standardizedFileURL.resolvingSymlinksInPath().path
    let safeURLs = paths.compactMap { raw -> URL? in
      let rawURL = URL(fileURLWithPath: raw).standardizedFileURL
      let vals = try? rawURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
      guard vals?.isSymbolicLink != true, vals?.isRegularFile == true else { return nil }
      let u = rawURL.resolvingSymlinksInPath()
      guard u.deletingLastPathComponent().path == allowedParent else { return nil }
      return u
    }
    func finishCleanup() {
      try? FileManager.default.removeItem(at: cleanupURL)
    }
    guard !safeURLs.isEmpty else {
      finishCleanup()
      result(false)
      return
    }

    if safeURLs.count == 1 {
      let src = safeURLs[0]
      let panel = NSSavePanel()
      panel.nameFieldStringValue = BundlePaths.sanitizeExportFilename(src.lastPathComponent)
      panel.canCreateDirectories = true
      let finish: (NSApplication.ModalResponse) -> Void = { response in
        guard response == .OK, let dest = panel.url else {
          self.workQueue.async {
            finishCleanup()
            DispatchQueue.main.async { result(false) }
          }
          return
        }
        self.workQueue.async {
          defer { finishCleanup() }
          let ok: Bool
          do {
            let fm = FileManager.default
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try fm.copyItem(at: src, to: dest)
            ok = true
          } catch {
            ok = false
          }
          DispatchQueue.main.async { result(ok) }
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
        self.workQueue.async {
          finishCleanup()
          DispatchQueue.main.async { result(false) }
        }
        return
      }
      self.workQueue.async {
        defer { finishCleanup() }
        let fm = FileManager.default
        var allOk = true
        var usedNames = Set<String>()
        for (index, src) in safeURLs.enumerated() {
          let base = BundlePaths.sanitizeExportFilename(src.lastPathComponent, fallback: "item_\(index + 1)")
          var unique = base
          var suffix = 2
          while usedNames.contains(unique.lowercased()) {
            let ext = (base as NSString).pathExtension
            let stem = (base as NSString).deletingPathExtension
            unique = ext.isEmpty ? "\(stem) (\(suffix))" : "\(stem) (\(suffix)).\(ext)"
            suffix += 1
          }
          usedNames.insert(unique.lowercased())
          do {
            let dest = try BundlePaths.safeChildURL(in: folder, filename: unique)
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try fm.copyItem(at: src, to: dest)
          } catch {
            allOk = false
          }
        }
        DispatchQueue.main.async { result(allOk) }
      }
    }
    if let win = hostWindow ?? NSApp.keyWindow {
      panel.beginSheetModal(for: win, completionHandler: finish)
    } else {
      finish(panel.runModal())
    }
  }

  /// Recursively expands Finder-dropped or NSOpenPanel-picked URLs into
  /// `StagedImportFile` dictionaries using shared `MediaMetadataExtractor`.
  static func stageUrlsForImport(_ urls: [URL]) -> [[String: Any]] {
    let fm = FileManager.default
    var fileUrls: [URL] = []
    let maxFiles = 512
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
      let (kind, mimeType) = MediaMetadataExtractor.inferKindAndMime(for: url)
      let meta = MediaMetadataExtractor.extract(
        url: url,
        kind: kind,
        maxThumbnailPixelSize: kind == .comic ? 540 : 480
      )
      var map: [String: Any] = [
        "path": url.path,
        "name": url.lastPathComponent,
        "kind": kind.rawValue,
        "mimeType": mimeType,
        "deleteAfterImport": false,
      ]
      if let w = meta.width { map["width"] = w }
      if let h = meta.height { map["height"] = h }
      if let d = meta.duration { map["durationSeconds"] = d }
      if let t = meta.thumbnail { map["thumbnailBytes"] = FlutterStandardTypedData(bytes: t) }
      return map
    }
  }

  // MARK: - Native macOS VisionKit (Subject Lift / Live Text) & Dictionary Look Up

  @MainActor
  private func isVisionKitSupported() -> Bool {
#if canImport(VisionKit)
    return ImageAnalyzer.isSupported
#else
    return false
#endif
  }

  @MainActor
  private func detectVisionCapabilities(
    imageData: Data
  ) async -> (hasSubject: Bool, hasText: Bool) {
#if canImport(VisionKit)
    guard ImageAnalyzer.isSupported, let nsImage = NSImage(data: imageData) else {
      return (false, false)
    }

    async let textCheck: Bool = {
      let analyzer = ImageAnalyzer()
      let config = ImageAnalyzer.Configuration([.text])
      guard let analysis = try? await analyzer.analyze(nsImage, orientation: .up, configuration: config) else {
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
    result: @escaping FlutterResult
  ) {
    dismissVisionOverlay()
#if canImport(VisionKit)
    guard ImageAnalyzer.isSupported,
          let contentView = hostWindow?.contentView ?? NSApp.mainWindow?.contentView,
          let nsImage = NSImage(data: imageData),
          rect.width > 16,
          rect.height > 16
    else {
      result(ImageAnalyzer.isSupported ? "error" : "unsupported")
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
          result("cancelled")
          return
        }
        overlay.analysis = analysis
        if mode == "subjectLift" {
          let subjects = await overlay.subjects
          if subjects.isEmpty {
            self?.dismissVisionOverlay()
            result("no_content")
            return
          }
          overlay.highlightedSubjects = subjects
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
          let contentView = hostWindow?.contentView ?? NSApp.mainWindow?.contentView
    else {
      return false
    }
    let attr = NSAttributedString(string: term)
    let point = NSPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
    contentView.showDefinition(for: attr, at: point)
    return true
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
}
