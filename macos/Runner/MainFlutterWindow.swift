import Cocoa
import FlutterMacOS
import UniformTypeIdentifiers

class MainFlutterWindow: NSWindow, NSDraggingDestination, NSDraggingSource, NSFilePromiseProviderDelegate {
  private static let vaultItemsPasteboardType = NSPasteboard.PasteboardType(
    "com.aokazenozomi.tamalock.vault-items"
  )

  private var privacyOverlay: MacPrivacyOverlay?
  private var dropChannel: FlutterMethodChannel?
  private var mouseMonitor: Any?
  private var lastMouseEvent: NSEvent?
  private var activeDragId: String?
  private var pendingPromiseCountsByDragId: [String: Int] = [:]
  private let filePromiseQueue: OperationQueue = {
    let queue = OperationQueue()
    queue.name = "com.aokazenozomi.tamalock.file-promise"
    queue.maxConcurrentOperationCount = 2
    queue.qualityOfService = .userInitiated
    return queue
  }()

  deinit {
    if let monitor = mouseMonitor {
      NSEvent.removeMonitor(monitor)
    }
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let initialFrame = NSRect(x: self.frame.origin.x, y: self.frame.origin.y, width: 1180, height: 760)
    self.contentViewController = flutterViewController
    self.setFrame(initialFrame, display: true)
    self.minSize = NSSize(width: 720, height: 520)
    self.title = "Tamalock"
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.styleMask.insert(.fullSizeContentView)
    // Prevent macOS screen capture / ScreenCaptureKit / screen sharing from
    // reading unlocked vault contents.
    self.sharingType = .none

    RegisterGeneratedPlugins(registry: flutterViewController)
    ApplePlatformBridgeMac.register(
      with: flutterViewController.registrar(forPlugin: "ApplePlatformBridgeMac"),
      window: self
    )

    let drop = FlutterMethodChannel(
      name: "com.aokazenozomi.tamalock/desktop_drop",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    self.dropChannel = drop
    drop.setMethodCallHandler { [weak self] call, result in
      self?.handleDropMethodCall(call, result: result)
    }
    self.registerForDraggedTypes([.fileURL, Self.vaultItemsPasteboardType])

    mouseMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .leftMouseDragged]
    ) { [weak self] event in
      self?.lastMouseEvent = event
      return event
    }

    let overlay = MacPrivacyOverlay()
    overlay.attach(to: self)
    self.privacyOverlay = overlay

    super.awakeFromNib()
  }

  // MARK: - Method Channel (External Drag-Out Initiation)

  private func handleDropMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "startExternalDrag" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let args = call.arguments as? [String: Any],
          let dragId = args["dragId"] as? String,
          let boxId = args["boxId"] as? String,
          let rawItems = args["items"] as? [[String: Any]],
          !rawItems.isEmpty,
          let hostView = self.contentViewController?.view,
          let event = self.lastMouseEvent,
          (NSEvent.pressedMouseButtons & 1) != 0 else {
      result(false)
      return
    }

    let originX = (args["x"] as? NSNumber)?.doubleValue ?? Double(event.locationInWindow.x)
    let originY = (args["y"] as? NSNumber)?.doubleValue ?? Double(hostView.bounds.height - event.locationInWindow.y)
    let flippedPoint = NSPoint(x: originX, y: max(0, hostView.bounds.height - originY))

    let previewImage: NSImage
    if let previewData = (args["previewPng"] as? FlutterStandardTypedData)?.data,
       let decoded = NSImage(data: previewData) {
      decoded.size = NSSize(width: 96, height: 96)
      previewImage = decoded
    } else {
      previewImage = rawItems.count > 1
        ? (NSImage(named: NSImage.multipleDocumentsName) ?? NSWorkspace.shared.icon(for: .data))
        : NSWorkspace.shared.icon(for: .data)
      previewImage.size = NSSize(width: 64, height: 64)
    }

    activeDragId = dragId

    var draggingItems: [NSDraggingItem] = []
    for (index, item) in rawItems.enumerated() {
      guard let itemId = item["id"] as? String,
            let name = item["name"] as? String else { continue }
      let kind = (item["kind"] as? String) ?? "file"
      let isFolder = (kind == "folder")
      let ext = (name as NSString).pathExtension
      let fileType: UTType = isFolder
        ? .folder
        : (UTType(filenameExtension: ext) ?? .data)

      let provider = NSFilePromiseProvider(fileType: fileType.identifier, delegate: self)
      provider.userInfo = [
        "dragId": dragId,
        "boxId": boxId,
        "itemId": itemId,
        "name": name,
        "isFolder": isFolder,
      ]

      let dragItem = NSDraggingItem(pasteboardWriter: provider)
      let frameOffset = CGFloat(min(index, 3)) * 5.0
      let itemFrame = NSRect(
        x: flippedPoint.x - 48 + frameOffset,
        y: flippedPoint.y - 48 - frameOffset,
        width: previewImage.size.width,
        height: previewImage.size.height
      )
      dragItem.setDraggingFrame(itemFrame, contents: previewImage)
      draggingItems.append(dragItem)
    }

    guard !draggingItems.isEmpty else {
      activeDragId = nil
      result(false)
      return
    }

    pendingPromiseCountsByDragId[dragId] = draggingItems.count
    let session = hostView.beginDraggingSession(with: draggingItems, event: event, source: self)
    session.animatesToStartingPositionsOnCancelOrFail = true
    result(true)
  }

  // MARK: - NSDraggingSource

  func draggingSession(
    _ session: NSDraggingSession,
    sourceOperationMaskFor context: NSDraggingContext
  ) -> NSDragOperation {
    context == .withinApplication ? [.move, .copy] : .copy
  }

  func draggingSession(
    _ session: NSDraggingSession,
    endedAt screenPoint: NSPoint,
    operation: NSDragOperation
  ) {
    guard let dragId = activeDragId else { return }
    activeDragId = nil
    if operation.isEmpty {
      pendingPromiseCountsByDragId.removeValue(forKey: dragId)
      dropChannel?.invokeMethod("cancelExternalDragSession", arguments: ["dragId": dragId])
      return
    }
    // Keep the session alive while NSFilePromiseProvider writes asynchronously,
    // with a 90s fallback in case the destination never requests the promise.
    DispatchQueue.main.asyncAfter(deadline: .now() + 90) { [weak self] in
      guard let self, self.pendingPromiseCountsByDragId.removeValue(forKey: dragId) != nil else {
        return
      }
      self.dropChannel?.invokeMethod("cancelExternalDragSession", arguments: ["dragId": dragId])
    }
  }

  private func completeFilePromise(dragId: String) {
    guard let remaining = pendingPromiseCountsByDragId[dragId] else { return }
    if remaining <= 1 {
      pendingPromiseCountsByDragId.removeValue(forKey: dragId)
      dropChannel?.invokeMethod("cancelExternalDragSession", arguments: ["dragId": dragId])
    } else {
      pendingPromiseCountsByDragId[dragId] = remaining - 1
    }
  }

  // MARK: - NSFilePromiseProviderDelegate (Zero Temp Files on macOS)

  func filePromiseProvider(
    _ filePromiseProvider: NSFilePromiseProvider,
    fileNameForType fileType: String
  ) -> String {
    let info = filePromiseProvider.userInfo as? [String: Any]
    let rawName = (info?["name"] as? String) ?? "item"
    let sanitized = rawName
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "\\", with: "_")
      .replacingOccurrences(of: "\0", with: "")
    return sanitized.isEmpty ? "item" : sanitized
  }

  func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue {
    filePromiseQueue
  }

  func filePromiseProvider(
    _ filePromiseProvider: NSFilePromiseProvider,
    writePromiseTo url: URL,
    completionHandler: @escaping (Error?) -> Void
  ) {
    guard let info = filePromiseProvider.userInfo as? [String: Any],
          let dragId = info["dragId"] as? String,
          let itemId = info["itemId"] as? String,
          let channel = self.dropChannel else {
      completionHandler(CocoaError(.fileWriteUnknown))
      return
    }

    DispatchQueue.main.async { [weak self] in
      channel.invokeMethod(
        "fulfillExternalDragItem",
        arguments: [
          "dragId": dragId,
          "itemId": itemId,
          "destinationPath": url.path,
        ]
      ) { [weak self] response in
        if let ok = response as? Bool, ok {
          completionHandler(nil)
        } else {
          completionHandler(CocoaError(.userCancelled))
        }
        self?.completeFilePromise(dragId: dragId)
      }
    }
  }

  // MARK: - Native Finder Drag & Drop (With Window Coordinates)

  private func flutterCoordinates(from sender: NSDraggingInfo) -> [String: Double] {
    guard let hostView = self.contentViewController?.view else { return [:] }
    let local = hostView.convert(sender.draggingLocation, from: nil)
    return [
      "x": Double(local.x),
      "y": Double(hostView.bounds.height - local.y),
    ]
  }

  func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard hasFileUrls(sender) else { return [] }
    dropChannel?.invokeMethod("dragEntered", arguments: flutterCoordinates(from: sender))
    return .copy
  }

  func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard hasFileUrls(sender) else { return [] }
    dropChannel?.invokeMethod("dragUpdated", arguments: flutterCoordinates(from: sender))
    return .copy
  }

  func draggingExited(_ sender: NSDraggingInfo?) {
    dropChannel?.invokeMethod("dragExited", arguments: nil)
  }

  func draggingEnded(_ sender: NSDraggingInfo) {
    dropChannel?.invokeMethod("dragExited", arguments: nil)
  }

  func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
    hasFileUrls(sender)
  }

  func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let coords = flutterCoordinates(from: sender)
    dropChannel?.invokeMethod("dragExited", arguments: nil)
    let urls = extractFileUrls(sender)
    guard !urls.isEmpty else { return false }

    let channel = self.dropChannel
    DispatchQueue.global(qos: .userInitiated).async {
      let staged = ApplePlatformBridgeMac.stageUrlsForImport(urls)
      var payload: [String: Any] = ["files": staged]
      if let x = coords["x"], let y = coords["y"] {
        payload["x"] = x
        payload["y"] = y
      }
      DispatchQueue.main.async {
        channel?.invokeMethod("filesDropped", arguments: payload)
      }
    }
    return true
  }

  private func hasFileUrls(_ info: NSDraggingInfo) -> Bool {
    info.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [
      .urlReadingFileURLsOnly: true,
    ])
  }

  private func extractFileUrls(_ info: NSDraggingInfo) -> [URL] {
    guard let objects = info.draggingPasteboard.readObjects(
      forClasses: [NSURL.self],
      options: [.urlReadingFileURLsOnly: true]
    ) as? [URL] else {
      return []
    }
    return objects
  }
}
