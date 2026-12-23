import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow, NSDraggingDestination {
  private var privacyOverlay: MacPrivacyOverlay?
  private var dropChannel: FlutterMethodChannel?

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
    self.registerForDraggedTypes([.fileURL])

    let overlay = MacPrivacyOverlay()
    overlay.attach(to: self)
    self.privacyOverlay = overlay

    super.awakeFromNib()
  }

  // MARK: - Native Finder Drag & Drop

  func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard hasFileUrls(sender) else { return [] }
    dropChannel?.invokeMethod("dragEntered", arguments: nil)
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
    dropChannel?.invokeMethod("dragExited", arguments: nil)
    let urls = extractFileUrls(sender)
    guard !urls.isEmpty else { return false }

    let channel = self.dropChannel
    DispatchQueue.global(qos: .userInitiated).async {
      let staged = ApplePlatformBridgeMac.stageUrlsForImport(urls)
      DispatchQueue.main.async {
        channel?.invokeMethod("filesDropped", arguments: ["files": staged])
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
