import CoreFoundation
import Foundation

/// Cross-process Darwin notification broadcaster (`com.aokazenozomi.tamalock.vaultStateChanged`)
/// linking the main Tamalock app, Share Extensions, and FileProvider Extensions so:
/// - Locking a box in the main app immediately revokes extension handles & evicts FileProvider items
/// - Importing or unlocking in an extension immediately refreshes the main app's RAM index
public final class VaultDarwinNotifier: @unchecked Sendable {
    public static let vaultStateChangedName = "com.aokazenozomi.tamalock.vaultStateChanged"

    private final class WeakBox {
        weak var target: VaultDarwinNotifier?
        init(_ target: VaultDarwinNotifier) { self.target = target }
    }

    private let notificationName: String
    private var observerToken: UnsafeMutableRawPointer?
    private var callback: (() -> Void)?
    private let lock = NSLock()

    public init(notificationName: String = VaultDarwinNotifier.vaultStateChangedName) {
        self.notificationName = notificationName
    }

    deinit {
        stopObserving()
    }

    public static func postVaultStateChanged(
        name: String = VaultDarwinNotifier.vaultStateChangedName
    ) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(
            center,
            CFNotificationName(name as CFString),
            nil,
            nil,
            true
        )
    }

    public func startObserving(_ handler: @escaping () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        stopObservingLocked()
        callback = handler

        let retained = Unmanaged.passRetained(WeakBox(self)).toOpaque()
        observerToken = retained

        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(
            center,
            retained,
            { _, observer, _, _, _ in
                guard let observer else { return }
                let box = Unmanaged<WeakBox>.fromOpaque(observer).takeUnretainedValue()
                box.target?.invokeCallback()
            },
            notificationName as CFString,
            nil,
            .deliverImmediately
        )
    }

    public func stopObserving() {
        lock.lock()
        defer { lock.unlock() }
        stopObservingLocked()
    }

    private func stopObservingLocked() {
        guard let token = observerToken else { return }
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterRemoveObserver(
            center,
            token,
            CFNotificationName(notificationName as CFString),
            nil
        )
        Unmanaged<WeakBox>.fromOpaque(token).release()
        observerToken = nil
        callback = nil
    }

    private func invokeCallback() {
        lock.lock()
        let fn = callback
        lock.unlock()
        fn?()
    }
}
