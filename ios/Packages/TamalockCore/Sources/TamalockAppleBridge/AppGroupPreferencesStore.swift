import Foundation

/// Single source of truth for App Group `UserDefaults` preferences shared
/// between the iOS and macOS Runner bridges.
public final class AppGroupPreferencesStore: @unchecked Sendable {
    public static let allowedPrefKeys: [String] = [
        "pref.themeMode",
        "pref.glassOpticalProfile",
        "pref.autoLockOnBackground",
        "pref.lockOnFold",
        "pref.deleteOriginalsByDefault",
        "pref.mangaPagesGridColumns",
        "pref.showMediaInfoOnLockScreen",
        "pref.readerDefaultsJson",
    ]

    public static let allowedPrefKeySet: Set<String> = Set(allowedPrefKeys)

    private let defaults: UserDefaults

    public init(suiteName: String) {
        self.defaults = UserDefaults(suiteName: suiteName) ?? .standard
    }

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public func readAll() -> [String: Any] {
        var out: [String: Any] = [:]
        for key in Self.allowedPrefKeys {
            if let value = defaults.object(forKey: key) {
                out[key] = value
            }
        }
        return out
    }

    @discardableResult
    public func write(key: String, value: Any?) -> Bool {
        guard Self.allowedPrefKeySet.contains(key) else {
            return false
        }
        if let value {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
        return true
    }
}
