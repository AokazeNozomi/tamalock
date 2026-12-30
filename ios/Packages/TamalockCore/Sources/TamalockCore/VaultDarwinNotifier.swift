import Foundation
import notify

/// Cross-process Darwin notification broadcaster (`com.aokazenozomi.tamalock.vaultStateChanged`)
/// linking the main Tamalock app, Share Extensions, and FileProvider Extensions so:
/// - Locking a box in the main app immediately revokes extension handles & evicts FileProvider items
/// - Importing or unlocking in an extension immediately refreshes the main app's RAM index
public final class VaultDarwinNotifier: @unchecked Sendable {
    public static let vaultStateChangedName = "com.aokazenozomi.tamalock.vaultStateChanged"

    private let notificationName: String
    private let queue = DispatchQueue(label: "com.aokazenozomi.tamalock.darwinNotifier")
    private var notifyToken: Int32 = NOTIFY_TOKEN_INVALID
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
        _ = name.withCString { notify_post($0) }
    }

    public func startObserving(_ handler: @escaping () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        stopObservingLocked()
        callback = handler

        var token: Int32 = NOTIFY_TOKEN_INVALID
        let status = notificationName.withCString { cName in
            notify_register_dispatch(cName, &token, queue) { [weak self] _ in
                self?.invokeCallback()
            }
        }
        if status == NOTIFY_STATUS_OK {
            notifyToken = token
        } else {
            notifyToken = NOTIFY_TOKEN_INVALID
            callback = nil
        }
    }

    public func stopObserving() {
        lock.lock()
        defer { lock.unlock() }
        stopObservingLocked()
    }

    private func stopObservingLocked() {
        if notifyToken != NOTIFY_TOKEN_INVALID {
            _ = notify_cancel(notifyToken)
            notifyToken = NOTIFY_TOKEN_INVALID
        }
        callback = nil
    }

    private func invokeCallback() {
        lock.lock()
        let fn = callback
        lock.unlock()
        fn?()
    }
}
