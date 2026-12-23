import AppKit
import TamalockCore
import QuartzCore

/// 100% opaque theme-matched privacy curtain for macOS that covers the window
/// synchronously whenever Tamalock resigns active, sleeps, or locks the screen
/// so zero vault contents leak in Mission Control or window snapshots.
@MainActor
final class MacPrivacyOverlay {
  private static let appGroupId = VaultManager.appGroupIdentifier
  private static let themeModeKey = "pref.themeMode"

  private weak var window: NSWindow?
  private var overlayView: NSView?
  private var gradientLayer: CAGradientLayer?
  private var observers: [NSObjectProtocol] = []
  private var workspaceObservers: [NSObjectProtocol] = []
  private var distributedObservers: [NSObjectProtocol] = []

  func attach(to window: NSWindow) {
    self.window = window
    let nc = NotificationCenter.default
    observers.append(
      nc.addObserver(
        forName: NSApplication.willResignActiveNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.showIfEnabled() }
      }
    )
    observers.append(
      nc.addObserver(
        forName: NSApplication.didBecomeActiveNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.hide() }
      }
    )

    let ws = NSWorkspace.shared.notificationCenter
    for name in [
      NSWorkspace.willSleepNotification,
      NSWorkspace.sessionDidResignActiveNotification,
    ] {
      workspaceObservers.append(
        ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated {
            self?.showIfEnabled()
            FileProviderDomainSync.shared.lockAndRedactAllRegisteredDomains()
            ApplePlatformBridgeMac.notifyOsSessionLocked()
          }
        }
      )
    }

    let dnc = DistributedNotificationCenter.default()
    distributedObservers.append(
      dnc.addObserver(
        forName: NSNotification.Name("com.apple.screenIsLocked"),
        object: nil,
        queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated {
          self?.showIfEnabled()
          FileProviderDomainSync.shared.lockAndRedactAllRegisteredDomains()
          ApplePlatformBridgeMac.notifyOsSessionLocked()
        }
      }
    )
  }

  deinit {
    let nc = NotificationCenter.default
    for token in observers { nc.removeObserver(token) }
    let ws = NSWorkspace.shared.notificationCenter
    for token in workspaceObservers { ws.removeObserver(token) }
    let dnc = DistributedNotificationCenter.default()
    for token in distributedObservers { dnc.removeObserver(token) }
  }

  private func defaults() -> UserDefaults {
    UserDefaults(suiteName: Self.appGroupId) ?? .standard
  }

  private func isLightMode() -> Bool {
    let mode = defaults().string(forKey: Self.themeModeKey) ?? "dark"
    switch mode {
    case "light":
      return true
    case "system":
      let best = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
      return best == .aqua
    default:
      return false
    }
  }

    private var overlayGeneration: UInt64 = 0

    private func showIfEnabled() {
    guard let contentView = window?.contentView else { return }
    overlayGeneration &+= 1

    let view: NSView
    let gradient: CAGradientLayer
    if let existing = overlayView, let existingGrad = gradientLayer {
      view = existing
      gradient = existingGrad
    } else {
      let created = NSView(frame: contentView.bounds)
      created.autoresizingMask = [.width, .height]
      created.wantsLayer = true
      let grad = CAGradientLayer()
      grad.startPoint = CGPoint(x: 0.5, y: 1.0)
      grad.endPoint = CGPoint(x: 0.5, y: 0.0)
      grad.frame = created.bounds
      grad.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
      created.layer?.addSublayer(grad)

      if let lockImg = NSImage(
        systemSymbolName: "lock.fill",
        accessibilityDescription: "Tamalock Protected"
      ) {
        let iconView = NSImageView(image: lockImg)
        iconView.symbolConfiguration = .init(pointSize: 36, weight: .semibold)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.identifier = NSUserInterfaceItemIdentifier("privacyLockIcon")
        created.addSubview(iconView)
        NSLayoutConstraint.activate([
          iconView.centerXAnchor.constraint(equalTo: created.centerXAnchor),
          iconView.centerYAnchor.constraint(equalTo: created.centerYAnchor),
        ])
      }

      view = created
      gradient = grad
      overlayView = created
      gradientLayer = grad
    }

    let light = isLightMode()
    if light {
      gradient.colors = [
        NSColor(srgbRed: 0.96, green: 0.965, blue: 0.978, alpha: 1.0).cgColor,
        NSColor(srgbRed: 0.935, green: 0.94, blue: 0.955, alpha: 1.0).cgColor,
        NSColor(srgbRed: 0.91, green: 0.918, blue: 0.935, alpha: 1.0).cgColor,
      ]
    } else {
      gradient.colors = [
        NSColor(srgbRed: 0.055, green: 0.063, blue: 0.082, alpha: 1.0).cgColor,
        NSColor(srgbRed: 0.027, green: 0.031, blue: 0.043, alpha: 1.0).cgColor,
        NSColor(srgbRed: 0.012, green: 0.012, blue: 0.020, alpha: 1.0).cgColor,
      ]
    }

    if let iconView = view.subviews.first(where: {
      $0.identifier?.rawValue == "privacyLockIcon"
    }) as? NSImageView {
      iconView.contentTintColor = light
        ? NSColor(srgbRed: 0.22, green: 0.23, blue: 0.27, alpha: 0.72)
        : NSColor(srgbRed: 0.96, green: 0.96, blue: 0.97, alpha: 0.72)
    }

    view.frame = contentView.bounds
    gradient.frame = view.bounds
    view.alphaValue = 1.0
    if view.superview != nil {
      view.removeFromSuperview()
    }
    contentView.addSubview(view, positioned: .above, relativeTo: nil)
  }

  private func hide() {
    guard let view = overlayView else { return }
    overlayGeneration &+= 1
    let gen = overlayGeneration
    NSAnimationContext.runAnimationGroup(
      { ctx in
        ctx.duration = 0.16
        view.animator().alphaValue = 0.0
      },
      completionHandler: { [weak self] in
        Task { @MainActor in
          guard let self, self.overlayGeneration == gen else { return }
          view.removeFromSuperview()
        }
      }
    )
  }
}
