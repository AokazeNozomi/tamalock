import CryptoKit
import FileProvider
import Foundation
import OSLog

/// Synchronizes Tamalock vaults with Apple File Provider (one `NSFileProviderDomain`
/// per box) and bridges active unlock sessions across the main iOS/macOS app and
/// App Extensions.
public final class FileProviderDomainSync: @unchecked Sendable {
    public static let shared = FileProviderDomainSync()
    private static let logger = Logger(
        subsystem: "com.aokazenozomi.tamalock",
        category: "FileProviderDomainSync"
    )

    private let sessionStore = SharedSessionKeyStore()
    private let domainQueue = DispatchQueue(label: "com.aokazenozomi.tamalock.fp.domains")

    private init() {}

    internal static func shouldEvictAndReAddDomain(
        boxId: String,
        displayName: String,
        previouslyUnlockedBoxIds: Set<String>,
        dirtyDomainBoxIds: Set<String> = [],
        bundleExists: Bool
    ) -> Bool {
        let lowerId = boxId.lowercased()
        let wasUnlocked = previouslyUnlockedBoxIds.contains(lowerId)
            || previouslyUnlockedBoxIds.contains { $0.lowercased() == lowerId }
        let isDirty = dirtyDomainBoxIds.contains(lowerId)
            || dirtyDomainBoxIds.contains { $0.lowercased() == lowerId }
        return wasUnlocked || isDirty || displayName != "Locked Box" || !bundleExists
    }

    public func syncDomainDescriptors(_ descriptors: [(id: String, name: String)]) {
        domainQueue.async {
            let sem = DispatchSemaphore(value: 0)
            NSFileProviderManager.getDomainsWithCompletionHandler { existing, error in
                if let error {
                    Self.logger.error("getDomains failed during syncDomainDescriptors: \(error.localizedDescription, privacy: .public)")
                    sem.signal()
                    return
                }

                // Read active unlock state right inside the callback so a lock
                // that raced with getDomains never gets overwritten with a
                // plaintext box name.
                let unlockedIds = self.sessionStore.activeUnlockedBoxIds()
                let desiredById = Dictionary(
                    uniqueKeysWithValues: descriptors.map {
                        ($0.id, unlockedIds.contains($0.id.lowercased()) ? $0.name : "Locked Box")
                    }
                )
                let existingById = Dictionary(uniqueKeysWithValues: existing.map { ($0.identifier.rawValue, $0) })

                let group = DispatchGroup()
                for (boxId, boxName) in desiredById {
                    let current = existingById[boxId]
                    if current == nil || current?.displayName != boxName {
                        let domain = NSFileProviderDomain(
                            identifier: NSFileProviderDomainIdentifier(boxId),
                            displayName: boxName
                        )
                        group.enter()
                        NSFileProviderManager.add(domain) { addError in
                            if let addError {
                                Self.logger.error("add domain failed for \(boxId, privacy: .public): \(addError.localizedDescription, privacy: .public)")
                            }
                            group.leave()
                        }
                    }
                }

                for (existingId, domain) in existingById where desiredById[existingId] == nil {
                    self.sessionStore.removeMasterKey(forBoxId: existingId)
                    group.enter()
                    #if os(macOS)
                    NSFileProviderManager.remove(domain, mode: .removeAll) { _, removeError in
                        if let removeError {
                            Self.logger.error("remove domain failed for \(existingId, privacy: .public): \(removeError.localizedDescription, privacy: .public)")
                        } else if self.sessionStore.loadMasterKey(forBoxId: existingId) == nil {
                            self.sessionStore.clearDomainDirty(boxId: existingId)
                        }
                        group.leave()
                    }
                    #else
                    NSFileProviderManager.remove(domain) { removeError in
                        if let removeError {
                            Self.logger.error("remove domain failed for \(existingId, privacy: .public): \(removeError.localizedDescription, privacy: .public)")
                        } else if self.sessionStore.loadMasterKey(forBoxId: existingId) == nil {
                            self.sessionStore.clearDomainDirty(boxId: existingId)
                        }
                        group.leave()
                    }
                    #endif
                }

                group.notify(queue: DispatchQueue.global(qos: .utility)) {
                    sem.signal()
                }
            }
            if sem.wait(timeout: .now() + 10) == .timedOut {
                Self.logger.error("Timed out waiting for syncDomainDescriptors.")
            }
        }
    }

    public func notifyBoxUnlocked(boxId: String, boxName: String, masterKeyData: Data) {
        let key = SymmetricKey(data: masterKeyData)
        do {
            try sessionStore.storeMasterKey(key, forBoxId: boxId)
        } catch {
            Self.logger.error("storeMasterKey failed for \(boxId, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return
        }
        registerAndSignalDomain(boxId: boxId, boxName: boxName)
        VaultDarwinNotifier.postVaultStateChanged()
    }

    private func registerAndSignalDomain(boxId: String, boxName: String) {
        domainQueue.async {
            // Re-verify the session is still unlocked on domainQueue so a
            // concurrent lock never gets overwritten with a plaintext box name.
            guard self.sessionStore.loadMasterKey(forBoxId: boxId) != nil else {
                return
            }
            let sem = DispatchSemaphore(value: 0)
            let domain = NSFileProviderDomain(
                identifier: NSFileProviderDomainIdentifier(boxId),
                displayName: boxName
            )
            NSFileProviderManager.add(domain) { error in
                if let error {
                    Self.logger.error("registerAndSignalDomain add failed for \(boxId, privacy: .public): \(error.localizedDescription, privacy: .public)")
                } else {
                    self.signalEnumerators(for: domain, context: "registerAndSignalDomain")
                }
                sem.signal()
            }
            if sem.wait(timeout: .now() + 5) == .timedOut {
                Self.logger.error("Timed out waiting for registerAndSignalDomain on \(boxId, privacy: .public).")
            }
        }
    }

    public func notifyBoxLocked(
        boxId: String,
        boxName: String = "Locked Box",
        completion: (@Sendable () -> Void)? = nil
    ) {
        sessionStore.removeMasterKey(forBoxId: boxId)
        redactAndEvictDomain(boxId: boxId, completion: completion)
        VaultDarwinNotifier.postVaultStateChanged()
    }

    /// Tears down the File Provider domain's local replica completely (purging
    /// materialized decrypted files, thumbnails, and cached plaintext filenames
    /// in `fileproviderd`) and re-registers a clean empty `"Locked Box"` domain
    /// ONLY if the box still exists on disk and has not been re-unlocked.
    public func redactAndEvictDomain(
        boxId: String,
        reAddLocked: Bool = true,
        completion: (@Sendable () -> Void)? = nil
    ) {
        domainQueue.async {
            self.redactAndEvictDomainOnQueue(boxId: boxId, reAddLocked: reAddLocked)
            completion?()
        }
    }

    private func redactAndEvictDomainOnQueue(boxId: String, reAddLocked: Bool, vault: VaultManager? = nil) {
        let sem = DispatchSemaphore(value: 0)
        startRedactAndEvictDomain(boxId: boxId, reAddLocked: reAddLocked, vault: vault) {
            sem.signal()
        }
        if sem.wait(timeout: .now() + 10) == .timedOut {
            Self.logger.error("Timed out waiting for redactAndEvictDomain on \(boxId, privacy: .public).")
        }
    }

    private func startRedactAndEvictDomain(
        boxId: String,
        reAddLocked: Bool,
        vault: VaultManager?,
        completion: @escaping @Sendable () -> Void
    ) {
        let domain = NSFileProviderDomain(
            identifier: NSFileProviderDomainIdentifier(boxId),
            displayName: "Locked Box"
        )
        let bundleExists = self.bundleExistsOnDisk(boxId: boxId, vault: vault)
        // Never block inside the XPC reply queue; invoke `completion` directly
        // on early return or once the chained `add` completion finishes.
        let afterRemove: () -> Void = {
            guard reAddLocked,
                  self.sessionStore.loadMasterKey(forBoxId: boxId) == nil,
                  bundleExists else {
                completion()
                return
            }
            NSFileProviderManager.add(domain) { addError in
                if let addError {
                    Self.logger.error("re-add locked domain failed for \(boxId, privacy: .public): \(addError.localizedDescription, privacy: .public)")
                } else {
                    NSFileProviderManager(for: domain)?.signalEnumerator(for: .workingSet) { signalError in
                        if let signalError {
                            Self.logger.error("signalEnumerator(.workingSet) failed after lock for \(boxId, privacy: .public): \(signalError.localizedDescription, privacy: .public)")
                        }
                    }
                }
                completion()
            }
        }
        #if os(macOS)
        NSFileProviderManager.remove(domain, mode: .removeAll) { _, removeError in
            if let removeError {
                Self.logger.error("redactAndEvictDomain remove failed for \(boxId, privacy: .public): \(removeError.localizedDescription, privacy: .public)")
            } else if self.sessionStore.loadMasterKey(forBoxId: boxId) == nil {
                self.sessionStore.clearDomainDirty(boxId: boxId)
            }
            afterRemove()
        }
        #else
        NSFileProviderManager.remove(domain) { removeError in
            if let removeError {
                Self.logger.error("redactAndEvictDomain remove failed for \(boxId, privacy: .public): \(removeError.localizedDescription, privacy: .public)")
            } else if self.sessionStore.loadMasterKey(forBoxId: boxId) == nil {
                self.sessionStore.clearDomainDirty(boxId: boxId)
            }
            afterRemove()
        }
        #endif
    }

    private func bundleExistsOnDisk(boxId: String, vault: VaultManager? = nil) -> Bool {
        guard let resolved = vault ?? (try? VaultManager()) else { return true }
        return (try? resolved.boxHeader(boxId: boxId)) != nil
    }

    /// Wipes all shared session keys, redacts any unlocked, dirty, non-redacted,
    /// or deleted File Provider domains back to `"Locked Box"` on `domainQueue`,
    /// evicts materialized files, and broadcasts `VaultDarwinNotifier.postVaultStateChanged()`.
    ///
    /// Pass `waitForCompletion: true` on app termination so active domains finish
    /// their remove + re-add cycle instead of being left removed when the process exits.
    public func lockAndRedactAllRegisteredDomains(waitForCompletion: Bool = false) {
        let previouslyUnlocked = sessionStore.activeUnlockedBoxIds()
        let dirtyDomains = sessionStore.dirtyDomainBoxIds()
        sessionStore.removeAllMasterKeys()
        VaultDarwinNotifier.postVaultStateChanged()

        let doneSem = waitForCompletion ? DispatchSemaphore(value: 0) : nil
        domainQueue.async {
            defer { doneSem?.signal() }
            let fetchSem = DispatchSemaphore(value: 0)
            var fetchedDomains: [NSFileProviderDomain]?
            NSFileProviderManager.getDomainsWithCompletionHandler { existing, error in
                if let error {
                    Self.logger.error("getDomains failed during lockAndRedactAllRegisteredDomains: \(error.localizedDescription, privacy: .public)")
                } else {
                    fetchedDomains = existing
                }
                fetchSem.signal()
            }
            if fetchSem.wait(timeout: .now() + 5) == .timedOut {
                Self.logger.error("Timed out fetching domains during lockAndRedactAllRegisteredDomains.")
                return
            }
            guard let existing = fetchedDomains else { return }

            let vault = try? VaultManager()
            let existingIds = Set(existing.map { $0.identifier.rawValue.lowercased() })
            for staleDirtyId in dirtyDomains
            where !existingIds.contains(staleDirtyId) && self.sessionStore.loadMasterKey(forBoxId: staleDirtyId) == nil {
                self.sessionStore.clearDomainDirty(boxId: staleDirtyId)
            }

            let group = DispatchGroup()
            var launchedCount = 0
            for domain in existing {
                let id = domain.identifier.rawValue
                let exists = self.bundleExistsOnDisk(boxId: id, vault: vault)
                guard Self.shouldEvictAndReAddDomain(
                    boxId: id,
                    displayName: domain.displayName,
                    previouslyUnlockedBoxIds: previouslyUnlocked,
                    dirtyDomainBoxIds: dirtyDomains,
                    bundleExists: exists
                ) else {
                    continue
                }
                launchedCount += 1
                group.enter()
                self.startRedactAndEvictDomain(boxId: id, reAddLocked: true, vault: vault) {
                    group.leave()
                }
            }
            if launchedCount > 0 && group.wait(timeout: .now() + 10) == .timedOut {
                Self.logger.error("Timed out waiting for concurrent domain redaction.")
            }
        }

        if let doneSem, doneSem.wait(timeout: .now() + 2.5) == .timedOut {
            Self.logger.error("Timed out waiting for lockAndRedactAllRegisteredDomains completion.")
        }
    }

    public func notifyAllBoxesLocked(descriptors: [(id: String, name: String)]) {
        sessionStore.removeAllMasterKeys()
        for (boxId, _) in descriptors {
            redactAndEvictDomain(boxId: boxId)
        }
        NSFileProviderManager.getDomainsWithCompletionHandler { existing, error in
            if let error {
                Self.logger.error("getDomains failed during notifyAllBoxesLocked: \(error.localizedDescription, privacy: .public)")
                return
            }
            let known = Set(descriptors.map { $0.id })
            for domain in existing where !known.contains(domain.identifier.rawValue) {
                self.redactAndEvictDomain(boxId: domain.identifier.rawValue)
            }
        }
        VaultDarwinNotifier.postVaultStateChanged()
    }

    public func signalBoxChanged(boxId: String, boxName: String = "Box") {
        let domain = NSFileProviderDomain(
            identifier: NSFileProviderDomainIdentifier(boxId),
            displayName: boxName
        )
        signalEnumerators(for: domain, context: "signalBoxChanged")
    }

    private func signalEnumerators(for domain: NSFileProviderDomain, context: String) {
        guard let manager = NSFileProviderManager(for: domain) else {
            Self.logger.error("NSFileProviderManager(for:) returned nil during \(context, privacy: .public) for \(domain.identifier.rawValue, privacy: .public)")
            return
        }
        manager.signalEnumerator(for: .workingSet) { error in
            if let error {
                Self.logger.error("signalEnumerator(.workingSet) failed during \(context, privacy: .public) for \(domain.identifier.rawValue, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        manager.signalEnumerator(for: .rootContainer) { error in
            if let error {
                Self.logger.error("signalEnumerator(.rootContainer) failed during \(context, privacy: .public) for \(domain.identifier.rawValue, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
