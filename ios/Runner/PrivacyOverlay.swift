import TamalockCore
import UIKit

/// Covers the application window with a **100% opaque**, theme-matched studio
/// backdrop + crystal padlock whenever the app moves to the background / App
/// Switcher so unlocked media or covers can NEVER bleed through system snapshots.
final class PrivacyOverlay {
    static let shared = PrivacyOverlay()

    private static let appGroupId = VaultManager.appGroupIdentifier
    private static let themePrefKey = "pref.themeMode"

    private var overlayViews: [ObjectIdentifier: OpaquePrivacyCoverView] = [:]
    private var isInstalled = false

    private init() {}

    func install() {
        guard !isInstalled else { return }
        isInstalled = true

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(showOverlay),
            name: UIApplication.willResignActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(hideOverlay),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(hideOverlay),
            name: UIScene.didActivateNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenCaptureChanged),
            name: UIScreen.capturedDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleProtectedDataUnavailable),
            name: UIApplication.protectedDataWillBecomeUnavailableNotification,
            object: nil
        )
        if Self.isAnyScreenCaptured() {
            showOverlaySync()
        }
    }

    @objc private func handleProtectedDataUnavailable() {
        showOverlay()
        FileProviderDomainSync.shared.lockAndRedactAllRegisteredDomains()
        ApplePlatformBridge.notifyOsSessionLocked()
    }

    @objc private func handleScreenCaptureChanged() {
        if Self.isAnyScreenCaptured() {
            showOverlaySync()
        } else if UIApplication.shared.applicationState == .active {
            hideOverlaySync()
        }
    }

    private static func isAnyScreenCaptured() -> Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .contains { $0.screen.isCaptured }
    }

    @objc private func showOverlay() {
        if Thread.isMainThread {
            showOverlaySync()
        } else {
            DispatchQueue.main.sync { self.showOverlaySync() }
        }
    }

    private func showOverlaySync() {
        let windows = Self.allSceneWindows()
        for window in windows {
            let key = ObjectIdentifier(window)
            if let existing = overlayViews[key] {
                existing.alpha = 1.0
                existing.frame = window.bounds
                window.bringSubviewToFront(existing)
                continue
            }
            let isDark = Self.resolveIsDark(for: window)
            let view = OpaquePrivacyCoverView(frame: window.bounds, isDark: isDark)
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            window.addSubview(view)
            view.layoutIfNeeded()
            overlayViews[key] = view
        }
    }

    @objc private func hideOverlay() {
        if Self.isAnyScreenCaptured() {
            showOverlay()
            return
        }
        if Thread.isMainThread {
            hideOverlaySync()
        } else {
            DispatchQueue.main.async { self.hideOverlaySync() }
        }
    }

    private func hideOverlaySync() {
        if Self.isAnyScreenCaptured() {
            showOverlaySync()
            return
        }
        let views = Array(overlayViews.values)
        overlayViews.removeAll()
        for view in views {
            UIView.animate(withDuration: 0.16, animations: {
                view.alpha = 0
            }, completion: { _ in
                view.removeFromSuperview()
            })
        }
    }

    private static func resolveIsDark(for window: UIWindow) -> Bool {
        let defaults = UserDefaults(suiteName: appGroupId) ?? .standard
        switch defaults.string(forKey: themePrefKey) {
        case "light":
            return false
        case "system":
            return window.traitCollection.userInterfaceStyle != .light
        default:
            return true
        }
    }

    static func allSceneWindows() -> [UIWindow] {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
    }

    static func activeKeyWindow() -> UIWindow? {
        allSceneWindows().first(where: \.isKeyWindow)
    }
}

/// 100% opaque theme-matched privacy cover (obsidian in Dark Mode, alabaster
/// in Light Mode) matching `StudioGraphiteBackdrop` with zero transparency.
private final class OpaquePrivacyCoverView: UIView {
    private let gradientLayer = CAGradientLayer()

    init(frame: CGRect, isDark: Bool) {
        super.init(frame: frame)
        isOpaque = true
        backgroundColor = isDark
            ? UIColor(red: 0.012, green: 0.012, blue: 0.020, alpha: 1.0)
            : UIColor(red: 0.949, green: 0.957, blue: 0.973, alpha: 1.0)

        gradientLayer.colors = isDark
            ? [
                UIColor(red: 0.055, green: 0.063, blue: 0.082, alpha: 1.0).cgColor,
                UIColor(red: 0.027, green: 0.031, blue: 0.043, alpha: 1.0).cgColor,
                UIColor(red: 0.012, green: 0.012, blue: 0.020, alpha: 1.0).cgColor
            ]
            : [
                UIColor(red: 0.965, green: 0.969, blue: 0.980, alpha: 1.0).cgColor,
                UIColor(red: 0.933, green: 0.941, blue: 0.961, alpha: 1.0).cgColor,
                UIColor(red: 0.898, green: 0.910, blue: 0.937, alpha: 1.0).cgColor
            ]
        gradientLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        gradientLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        layer.insertSublayer(gradientLayer, at: 0)

        let emblem = UIView()
        emblem.translatesAutoresizingMaskIntoConstraints = false
        emblem.backgroundColor = isDark
            ? UIColor(white: 1.0, alpha: 0.08)
            : UIColor(white: 0.0, alpha: 0.05)
        emblem.layer.cornerRadius = 42
        emblem.layer.borderWidth = 0.75
        emblem.layer.borderColor = isDark
            ? UIColor(white: 1.0, alpha: 0.16).cgColor
            : UIColor(white: 0.0, alpha: 0.10).cgColor

        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 32, weight: .medium)
        let icon = UIImageView(image: UIImage(systemName: "lock.fill", withConfiguration: symbolConfig))
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.tintColor = isDark
            ? UIColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1.0)
            : UIColor(red: 0.11, green: 0.12, blue: 0.15, alpha: 1.0)
        emblem.addSubview(icon)

        let title = UILabel()
        title.text = "Tamalock"
        title.font = .systemFont(ofSize: 22, weight: .semibold)
        title.textColor = isDark
            ? UIColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1.0)
            : UIColor(red: 0.11, green: 0.12, blue: 0.15, alpha: 1.0)

        let stack = UIStackView(arrangedSubviews: [emblem, title])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            emblem.widthAnchor.constraint(equalToConstant: 84),
            emblem.heightAnchor.constraint(equalToConstant: 84),
            icon.centerXAnchor.constraint(equalTo: emblem.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: emblem.centerYAnchor),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradientLayer.frame = bounds
    }
}
