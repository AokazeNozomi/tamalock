import Foundation
import TamalockCore

/// Coordinates a lazily initialized `VaultManager` alongside active comic
/// reading sessions for the iOS and macOS Runner bridges.
public final class ComicSessionCoordinator: @unchecked Sendable {
    private let biometricStore: BiometricKeyStoring
    private let sessionStore: SharedSessionKeyStore
    private let comicSessions = ComicSessionRegistry()
    private let vaultLock = NSLock()
    private var _vault: VaultManager?

    public init(
        biometricStore: BiometricKeyStoring,
        sessionStore: SharedSessionKeyStore = SharedSessionKeyStore()
    ) {
        self.biometricStore = biometricStore
        self.sessionStore = sessionStore
    }

    private func vault(createIfNeeded: Bool) -> VaultManager? {
        vaultLock.lock()
        defer { vaultLock.unlock() }
        if _vault == nil, createIfNeeded {
            _vault = try? VaultManager(biometricStore: biometricStore)
        }
        return _vault
    }

    public func openSession(boxId: String, itemId: String) throws -> Any {
        guard let vault = vault(createIfNeeded: true) else {
            throw TamalockError.storageError("Failed to initialize vault manager.")
        }
        guard let key = sessionStore.loadMasterKey(forBoxId: boxId) else {
            throw TamalockError.boxLocked(boxId)
        }
        try vault.ensureUnlockedSession(boxId: boxId, masterKey: key)
        let manifest = try comicSessions.openSession(vault: vault, boxId: boxId, itemId: itemId)
        let data = try JSONEncoder().encode(manifest)
        return try JSONSerialization.jsonObject(with: data)
    }

    public func readPage(sessionId: String, pageIndex: Int) throws -> Data {
        if let sessionBoxId = comicSessions.boxId(forSessionId: sessionId),
           sessionStore.loadMasterKey(forBoxId: sessionBoxId) == nil {
            comicSessions.closeSessions(forBoxId: sessionBoxId)
            vault(createIfNeeded: false)?.lockBox(boxId: sessionBoxId)
            throw TamalockError.boxLocked(sessionBoxId)
        }
        return try comicSessions.pageData(sessionId: sessionId, pageIndex: pageIndex)
    }

    public func closeSession(_ sessionId: String) {
        comicSessions.closeSession(sessionId)
    }

    public func closeAndLock(boxId: String) {
        comicSessions.closeSessions(forBoxId: boxId)
        vault(createIfNeeded: false)?.lockBox(boxId: boxId)
    }

    public func closeAndLockAll() {
        comicSessions.closeAll()
        vault(createIfNeeded: false)?.lockAllBoxes()
    }

    public func reconcileRevoked(activeBoxIdsLowercased: Set<String>) {
        for boxId in comicSessions.activeBoxIds() where !activeBoxIdsLowercased.contains(boxId.lowercased()) {
            closeAndLock(boxId: boxId)
        }
    }
}
