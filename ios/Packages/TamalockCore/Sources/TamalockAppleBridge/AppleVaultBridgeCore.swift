import CryptoKit
import Foundation
import TamalockCore

public extension TamalockError {
    var bridgeErrorCode: String {
        switch self {
        case .invalidCredentials: return "invalid_credentials"
        case .biometricsUnavailable: return "biometrics_unavailable"
        case .biometricKeyMissing: return "biometric_key_missing"
        case .biometricAuthFailed: return "biometric_auth_failed"
        case .icloudUnavailable: return "icloud_unavailable"
        default: return "tamalock_error"
        }
    }
}

/// Shared non-Flutter core backing both the iOS and macOS Runner bridges.
/// Owns session/domain sync, box labels, preferences sync, Keychain PQ seeds,
/// comic/PDF session stores, Darwin notifications, and Now Playing controls.
public final class AppleVaultBridgeCore: @unchecked Sendable {
    public let appGroupId: String
    public let biometricStore: KeychainBiometricKeyStore
    public let sessionStore: SharedSessionKeyStore
    public let darwinNotifier: VaultDarwinNotifier
    public let comicCoordinator: ComicSessionCoordinator
    public let pdfStore: PdfSessionStore
    public let preferencesStore: AppGroupPreferencesStore
    public let nowPlaying: AppleNowPlayingController
    public let workQueue: DispatchQueue

    private let sessionStateLock = NSLock()
    private var lastKnownActiveBoxIds: Set<String> = []

    public init(
        appGroupId: String = VaultManager.appGroupIdentifier,
        queueLabel: String = "com.aokazenozomi.tamalock.platform",
        onRemoteCommand: ((String, Double?) -> Void)? = nil
    ) {
        self.appGroupId = appGroupId
        self.biometricStore = KeychainBiometricKeyStore()
        self.sessionStore = SharedSessionKeyStore()
        self.darwinNotifier = VaultDarwinNotifier()
        self.comicCoordinator = ComicSessionCoordinator(
            biometricStore: biometricStore,
            sessionStore: sessionStore
        )
        self.pdfStore = PdfSessionStore()
        self.preferencesStore = AppGroupPreferencesStore(suiteName: appGroupId)
        self.nowPlaying = AppleNowPlayingController(onCommand: onRemoteCommand)
        self.workQueue = DispatchQueue(label: queueLabel, qos: .userInitiated)
    }

    // MARK: - Async Helper

    public func run<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            workQueue.async {
                do {
                    continuation.resume(returning: try work())
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - Biometric PQ Seed CRUD

    public func createSeed96(account: String) throws -> Data {
        guard !account.isEmpty else {
            throw TamalockError.invalidArgument("Missing account.")
        }
        return try biometricStore.createSecret(account: account)
    }

    public func fetchSeed96(account: String, reason: String) throws -> Data {
        guard !account.isEmpty else {
            throw TamalockError.invalidArgument("Missing account.")
        }
        let prompt = reason.isEmpty ? "Unlock Tamalock" : reason
        return try biometricStore.fetchSecret(account: account, reason: prompt)
    }

    public func deleteSeed96(account: String) throws {
        guard !account.isEmpty else {
            throw TamalockError.invalidArgument("Missing account.")
        }
        biometricStore.deleteSecret(account: account)
    }

    // MARK: - Session & FileProvider Domain Sync

    public func syncDomains(_ descriptors: [(id: String, name: String)]) {
        FileProviderDomainSync.shared.syncDomainDescriptors(descriptors)
    }

    public func listUnlockedSessionBoxIds() -> [String] {
        Array(sessionStore.activeUnlockedBoxIds())
    }

    public func syncSessionUnlock(boxId: String, boxName: String, masterKeyData: Data) {
        var keyCopy = Data(masterKeyData)
        defer { CryptoPrimitives.secureZero(&keyCopy) }
        FileProviderDomainSync.shared.notifyBoxUnlocked(
            boxId: boxId,
            boxName: boxName,
            masterKeyData: keyCopy
        )
        sessionStateLock.lock()
        lastKnownActiveBoxIds.insert(boxId.lowercased())
        sessionStateLock.unlock()
    }

    @discardableResult
    public func syncSessionLock(boxId: String, boxName: String) -> Set<String> {
        let lowerBoxId = boxId.lowercased()
        sessionStateLock.lock()
        lastKnownActiveBoxIds.remove(lowerBoxId)
        sessionStateLock.unlock()
        // PdfSessionStore is not box-scoped (Pigeon pdfOpenFromBytes carries no boxId),
        // so clearAll() fails closed to avoid retaining a locked box's PDF in memory.
        pdfStore.clearAll()
        comicCoordinator.closeAndLock(boxId: boxId)
        FileProviderDomainSync.shared.notifyBoxLocked(boxId: boxId, boxName: boxName)
        var remaining = Set(sessionStore.activeUnlockedBoxIds().map { $0.lowercased() })
        remaining.remove(lowerBoxId)
        if remaining.isEmpty {
            AppleTempStagingGuard.purgeAllTempStaging()
            DispatchQueue.main.async { [nowPlaying] in
                nowPlaying.clear()
            }
        }
        return remaining
    }

    public func syncSessionLockAll(descriptors: [(id: String, name: String)]) {
        sessionStateLock.lock()
        lastKnownActiveBoxIds.removeAll()
        sessionStateLock.unlock()
        pdfStore.clearAll()
        comicCoordinator.closeAndLockAll()
        FileProviderDomainSync.shared.notifyAllBoxesLocked(descriptors: descriptors)
        AppleTempStagingGuard.purgeAllTempStaging()
        DispatchQueue.main.async { [nowPlaying] in
            nowPlaying.clear()
        }
    }

    public func reconcileRevokedNativeSessions() -> (revoked: Set<String>, active: Set<String>) {
        let active = sessionStore.activeUnlockedBoxIds()
        let activeLower = Set(active.map { $0.lowercased() })
        sessionStateLock.lock()
        let revoked = lastKnownActiveBoxIds.subtracting(activeLower)
        lastKnownActiveBoxIds = activeLower
        sessionStateLock.unlock()
        comicCoordinator.reconcileRevoked(activeBoxIdsLowercased: activeLower)
        if !revoked.isEmpty {
            pdfStore.clearAll()
        }
        if active.isEmpty {
            pdfStore.clearAll()
            comicCoordinator.closeAndLockAll()
            DispatchQueue.main.async { [nowPlaying] in
                nowPlaying.clear()
            }
            AppleTempStagingGuard.purgeAllTempStaging()
        }
        return (revoked: revoked, active: activeLower)
    }

    public func handleOsSessionLocked() {
        sessionStateLock.lock()
        lastKnownActiveBoxIds.removeAll()
        sessionStateLock.unlock()
        pdfStore.clearAll()
        comicCoordinator.closeAndLockAll()
        AppleTempStagingGuard.purgeAllTempStaging()
        DispatchQueue.main.async { [nowPlaying] in
            nowPlaying.clear()
        }
    }

    // MARK: - Box Labels

    public func getBoxLabels() -> [String: String] {
        sessionStore.loadAllBoxLabels()
    }

    public func setBoxLabel(boxId: String, name: String) throws {
        guard !boxId.isEmpty, !name.isEmpty else {
            throw TamalockError.invalidArgument("Missing box label args.")
        }
        sessionStore.storeBoxLabel(name, forBoxId: boxId)
    }

    public func deleteBoxLabel(boxId: String) throws {
        guard !boxId.isEmpty else {
            throw TamalockError.invalidArgument("Missing boxId.")
        }
        sessionStore.removeBoxLabel(forBoxId: boxId)
    }

    // MARK: - Host Preferences Sync

    public func syncHostPreferences(
        themeMode: String?,
        blockScreenCapture _: Bool?,
        syncedFolderPath _: String?
    ) {
        if let themeMode, !themeMode.isEmpty {
            preferencesStore.write(key: "pref.themeMode", value: themeMode)
        }
    }
}
