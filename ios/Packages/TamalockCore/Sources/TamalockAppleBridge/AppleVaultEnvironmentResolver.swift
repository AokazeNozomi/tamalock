import Foundation
import TamalockCore

/// Resolves local App Group / Application Support vault roots, optional iCloud
/// container root, and persistent `deviceId` for the Apple Runner bridges.
public enum AppleVaultEnvironmentResolver {
    public static let defaultDeviceIdKey = "com.aokazenozomi.tamalock.deviceId.v2"

    public static func resolveLocalRoot(
        appGroupId: String = VaultManager.appGroupIdentifier,
        fileManager: FileManager = .default,
        allowTempFallback: Bool = false
    ) throws -> URL {
        let localRoot: URL
        if let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupId) {
            localRoot = groupURL.appendingPathComponent("TamalockVault/Boxes", isDirectory: true)
        } else if allowTempFallback {
            let appSupport =
                fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            localRoot = appSupport.appendingPathComponent("TamalockVault/Boxes", isDirectory: true)
        } else {
            let appSupport = try fileManager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            localRoot = appSupport.appendingPathComponent("TamalockVault/Boxes", isDirectory: true)
        }

        if allowTempFallback {
            try? fileManager.createDirectory(
                at: localRoot,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } else {
            try fileManager.createDirectory(
                at: localRoot,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        var mutableLocal = localRoot
        var localRv = URLResourceValues()
        localRv.isExcludedFromBackup = true
        try? mutableLocal.setResourceValues(localRv)
        return localRoot
    }

    public static func resolveICloudRoot(fileManager: FileManager = .default) -> URL? {
        guard let icloudRoot = fileManager
            .url(forUbiquityContainerIdentifier: nil)?
            .appendingPathComponent("Documents/TamalockVault/Boxes", isDirectory: true) else {
            return nil
        }
        try? fileManager.createDirectory(at: icloudRoot, withIntermediateDirectories: true)
        return icloudRoot
    }

    public static func resolveDeviceId(
        defaults: UserDefaults,
        key: String = defaultDeviceIdKey
    ) -> String {
        if let existing = defaults.string(forKey: key), !existing.isEmpty {
            return existing
        }
        let created = UUID().uuidString.lowercased()
        defaults.set(created, forKey: key)
        return created
    }

    public static func resolveEnvironment(
        biometricStore: BiometricKeyStoring,
        appGroupId: String = VaultManager.appGroupIdentifier,
        defaults: UserDefaults? = nil,
        supportsCamera: Bool? = nil,
        allowTempFallback: Bool = false
    ) throws -> [String: Any] {
        let localRoot = try resolveLocalRoot(
            appGroupId: appGroupId,
            allowTempFallback: allowTempFallback
        )
        let icloudRoot = resolveICloudRoot()
        let resolvedDefaults = defaults ?? UserDefaults(suiteName: appGroupId) ?? .standard
        let deviceId = resolveDeviceId(defaults: resolvedDefaults)

        var env: [String: Any] = [
            "biometryKind": biometricStore.availableBiometry().rawValue,
            "isICloudAvailable": icloudRoot != nil,
            "localBoxesPath": localRoot.path,
            "deviceId": deviceId,
        ]
        if let supportsCamera {
            env["supportsCamera"] = supportsCamera
        }
        if let icloudRoot {
            env["icloudBoxesPath"] = icloudRoot.path
        }
        return env
    }
}
