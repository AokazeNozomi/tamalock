import CoreGraphics
import Foundation
import TamalockAppleBridge
import TamalockCore
#if os(iOS)
import Flutter
import UIKit
#elseif os(macOS)
import AppKit
import FlutterMacOS
#endif

/// Shared page context menu action spec used by iOS single-page lift.
struct PageContextMenuActionSpec {
  let index: Int
  let title: String
  let sfSymbol: String
  let destructive: Bool
}

/// Shared page context menu region spec used by iOS single-page lift.
struct PageContextMenuRegion {
  let pageIndex: Int
  let rect: CGRect
  let actions: [PageContextMenuActionSpec]
}

/// Shared Pigeon host bridge base class compiled into both the iOS and macOS
/// Runner targets. Implements `VaultEnvironmentApi`, `BiometricKeystoreApi`,
/// `SystemIntegrationApi`, and `AppleMediaApi`, plus outgoing
/// `NativeHostEventsApi` helpers and session-lock reconciliation.
class ApplePlatformBridgeBase: NSObject,
  VaultEnvironmentApi,
  BiometricKeystoreApi,
  SystemIntegrationApi,
  AppleMediaApi
{
  let core: AppleVaultBridgeCore
  private var hostEvents: NativeHostEventsApi?

  init(queueLabel: String) {
    self.core = AppleVaultBridgeCore(queueLabel: queueLabel)
    super.init()
  }

  static func purgeAllTempStaging() {
    AppleTempStagingGuard.purgeAllTempStaging()
  }

  func registerSharedApis(
    messenger: FlutterBinaryMessenger,
    mediaImportApi: MediaImportApi
  ) {
    hostEvents = NativeHostEventsApi(binaryMessenger: messenger)
    core.nowPlaying.setCommandHandler { [weak self] command, positionSeconds in
      self?.emitRemoteCommand(command, positionSeconds: positionSeconds)
    }

    VaultEnvironmentApiSetup.setUp(binaryMessenger: messenger, api: self)
    BiometricKeystoreApiSetup.setUp(binaryMessenger: messenger, api: self)
    MediaImportApiSetup.setUp(binaryMessenger: messenger, api: mediaImportApi)
    SystemIntegrationApiSetup.setUp(binaryMessenger: messenger, api: self)
    AppleMediaApiSetup.setUp(binaryMessenger: messenger, api: self)

    core.darwinNotifier.startObserving { [weak self] in
      self?.core.workQueue.async {
        guard let self else { return }
        let status = self.core.reconcileRevokedNativeSessions()
        self.handleSessionsReconciled(revoked: status.revoked, active: status.active)
        self.emitVaultStateChanged()
      }
    }
  }

  func handleOsSessionLocked() {
    core.handleOsSessionLocked()
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.handleOsSessionLockedOnMain()
      self.emitOsSessionLocked()
    }
  }

  // MARK: - Subclass Hooks

  func handleSessionDidLock(remainingActiveBoxIds _: Set<String>) {
    Task { @MainActor [weak self] in
      self?.dismissVisionOverlay()
    }
  }

  func handleAllSessionsDidLock() {
    Task { @MainActor [weak self] in
      self?.dismissVisionOverlay()
    }
  }

  func handleSessionsReconciled(revoked _: Set<String>, active: Set<String>) {
    if active.isEmpty {
      Task { @MainActor [weak self] in
        self?.dismissVisionOverlay()
      }
    }
  }

  func handleOsSessionLockedOnMain() {
    Task { @MainActor [weak self] in
      self?.dismissVisionOverlay()
    }
  }

  func applyPageContextMenus(_ _: [PageContextMenuRegion]) {}

  @MainActor
  func dismissVisionOverlay() {}

  @MainActor
  func presentVisionOverlay(
    imageData _: Data,
    rect _: CGRect,
    mode _: String,
    completion: @escaping (String) -> Void
  ) {
    completion("unsupported")
  }

  // MARK: - Outgoing NativeHostEventsApi Helpers

  func emitRemoteCommand(_ command: String, positionSeconds: Double?) {
    Task { @MainActor [weak self] in
      try? await self?.hostEvents?.onRemoteCommand(
        command: command,
        positionSeconds: positionSeconds
      )
    }
  }

  func emitPageContextMenuAction(pageIndex: Int, actionIndex: Int) {
    Task { @MainActor [weak self] in
      try? await self?.hostEvents?.onPageContextMenuAction(
        pageIndex: Int64(pageIndex),
        actionIndex: Int64(actionIndex)
      )
    }
  }

  func emitVaultStateChanged() {
    Task { @MainActor [weak self] in
      try? await self?.hostEvents?.onVaultStateChanged()
    }
  }

  func emitOsSessionLocked() {
    Task { @MainActor [weak self] in
      try? await self?.hostEvents?.onOsSessionLocked()
    }
  }

  // MARK: - Error & DTO Mapping

  static func pigeonError(_ error: Error) -> TamalockPigeonError {
    if let already = error as? TamalockPigeonError {
      return already
    }
    let code = (error as? TamalockError)?.bridgeErrorCode ?? "tamalock_error"
    return TamalockPigeonError(code: code, message: error.localizedDescription, details: nil)
  }

  func runMapped<T>(_ work: @escaping () throws -> T) async throws -> T {
    do {
      return try await core.run(work)
    } catch {
      throw Self.pigeonError(error)
    }
  }

  static func toHostStagedFile(_ desc: AppleStagedImportDescriptor) -> HostStagedImportFile {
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

  static func toHostComicManifest(_ manifest: ComicSessionManifest) -> HostComicSessionManifest {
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
      }
    )
  }

  // MARK: - VaultEnvironmentApi

  func getEnvironment() async throws -> HostVaultEnvironment {
    #if os(iOS)
    let supportsCamera = await MainActor.run {
      UIImagePickerController.isSourceTypeAvailable(.camera)
    }
    let supportsDeletePhotoOriginals = true
    let supportsNativePageLift = true
    let allowTempFallback = false
    #else
    let supportsCamera = false
    let supportsDeletePhotoOriginals = false
    let supportsNativePageLift = false
    let allowTempFallback = true
    #endif
    let supportsVision = AppleVisionCapabilities.isSupported
    let env = try await runMapped {
      try AppleVaultEnvironmentResolver.resolveEnvironment(
        biometricStore: self.core.biometricStore,
        appGroupId: self.core.appGroupId,
        supportsCamera: supportsCamera,
        supportsDeletePhotoOriginals: supportsDeletePhotoOriginals,
        supportsScreenCaptureBlock: false,
        supportsVisionOverlay: supportsVision,
        supportsNativePageLift: supportsNativePageLift,
        allowTempFallback: allowTempFallback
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
      let remaining = self.core.syncSessionLock(boxId: boxId, boxName: boxName)
      self.handleSessionDidLock(remainingActiveBoxIds: remaining)
    }
  }

  func syncSessionLockAll(boxes: [HostBoxDomain]) async throws {
    let descriptors = boxes.map { (id: $0.id, name: $0.name) }
    try await runMapped {
      self.core.syncSessionLockAll(descriptors: descriptors)
      self.handleAllSessionsDidLock()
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

  // MARK: - AppleMediaApi

  func openComicArchive(
    bytes: FlutterStandardTypedData,
    fileExtension: String,
    title: String
  ) async throws -> HostComicSessionManifest {
    let data = bytes.data
    let startEpoch = core.comicSessions.currentLockEpoch
    let manifest = try await runMapped {
      try self.core.comicSessions.openSession(
        bytes: data,
        fileExtension: fileExtension,
        title: title,
        expectedEpoch: startEpoch
      )
    }
    return Self.toHostComicManifest(manifest)
  }

  func readComicPage(sessionId: String, pageIndex: Int64) async throws -> FlutterStandardTypedData {
    try await runMapped {
      FlutterStandardTypedData(
        bytes: try self.core.comicSessions.pageData(
          sessionId: sessionId,
          pageIndex: Int(pageIndex)
        )
      )
    }
  }

  func closeComicSession(sessionId: String) async throws {
    core.comicSessions.closeSession(sessionId)
  }

  func pdfOpenFromBytes(bytes: FlutterStandardTypedData) async throws -> HostPdfDocumentInfo? {
    let data = bytes.data
    let startEpoch = core.pdfStore.currentLockEpoch
    let doc = try await runMapped {
      try self.core.pdfStore.open(data: data, expectedEpoch: startEpoch)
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

  func setPageContextMenus(regions: [HostPageContextMenuRegion]) throws {
    #if os(iOS)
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
    #endif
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
}
