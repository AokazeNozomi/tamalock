import Foundation
import TamalockCore

public struct AppleVaultEnvironment: Equatable, Sendable {
    public let biometryKind: String
    public let isICloudAvailable: Bool
    public let localBoxesPath: String
    public let icloudBoxesPath: String?
    public let deviceId: String
    public let cloudSyncKind: String
    public let supportsSyncedFolderConfig: Bool
    public let supportsPhotoLibrary: Bool
    public let supportsCamera: Bool
    public let supportsDeletePhotoOriginals: Bool
    public let supportsFoldPostures: Bool
    public let supportsScreenCaptureBlock: Bool
    public let supportsVisionOverlay: Bool
    public let supportsNativePageLift: Bool

    public init(
        biometryKind: String,
        isICloudAvailable: Bool,
        localBoxesPath: String,
        icloudBoxesPath: String?,
        deviceId: String,
        cloudSyncKind: String = "none",
        supportsSyncedFolderConfig: Bool = false,
        supportsPhotoLibrary: Bool = true,
        supportsCamera: Bool = false,
        supportsDeletePhotoOriginals: Bool = false,
        supportsFoldPostures: Bool = false,
        supportsScreenCaptureBlock: Bool = false,
        supportsVisionOverlay: Bool = false,
        supportsNativePageLift: Bool = false
    ) {
        self.biometryKind = biometryKind
        self.isICloudAvailable = isICloudAvailable
        self.localBoxesPath = localBoxesPath
        self.icloudBoxesPath = icloudBoxesPath
        self.deviceId = deviceId
        self.cloudSyncKind = cloudSyncKind
        self.supportsSyncedFolderConfig = supportsSyncedFolderConfig
        self.supportsPhotoLibrary = supportsPhotoLibrary
        self.supportsCamera = supportsCamera
        self.supportsDeletePhotoOriginals = supportsDeletePhotoOriginals
        self.supportsFoldPostures = supportsFoldPostures
        self.supportsScreenCaptureBlock = supportsScreenCaptureBlock
        self.supportsVisionOverlay = supportsVisionOverlay
        self.supportsNativePageLift = supportsNativePageLift
    }
}

/// Resolves local App Group / Application Support vault roots, optional iCloud
/// container root, capability flags, and persistent `deviceId` for the Apple Runner bridges.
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

        try fileManager.createDirectory(
            at: localRoot,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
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
        supportsCamera: Bool = false,
        supportsDeletePhotoOriginals: Bool = false,
        supportsScreenCaptureBlock: Bool = false,
        supportsVisionOverlay: Bool = AppleVisionCapabilities.isSupported,
        supportsNativePageLift: Bool = false,
        allowTempFallback: Bool = false
    ) throws -> AppleVaultEnvironment {
        let localRoot = try resolveLocalRoot(
            appGroupId: appGroupId,
            allowTempFallback: allowTempFallback
        )
        let icloudRoot = resolveICloudRoot()
        let resolvedDefaults = defaults ?? UserDefaults(suiteName: appGroupId) ?? .standard
        let deviceId = resolveDeviceId(defaults: resolvedDefaults)

        return AppleVaultEnvironment(
            biometryKind: biometricStore.availableBiometry().rawValue,
            isICloudAvailable: icloudRoot != nil,
            localBoxesPath: localRoot.path,
            icloudBoxesPath: icloudRoot?.path,
            deviceId: deviceId,
            cloudSyncKind: icloudRoot != nil ? "icloud" : "none",
            supportsSyncedFolderConfig: false,
            supportsPhotoLibrary: true,
            supportsCamera: supportsCamera,
            supportsDeletePhotoOriginals: supportsDeletePhotoOriginals,
            supportsFoldPostures: false,
            supportsScreenCaptureBlock: supportsScreenCaptureBlock,
            supportsVisionOverlay: supportsVisionOverlay,
            supportsNativePageLift: supportsNativePageLift
        )
    }
}
