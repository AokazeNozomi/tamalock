import CryptoKit
import FileProvider
import Foundation

/// Synchronizes Tamalock vaults with Apple File Provider (one `NSFileProviderDomain`
/// per box) and bridges active unlock sessions across the main iOS/macOS app and
/// App Extensions.
public final class FileProviderDomainSync: @unchecked Sendable {
    public static let shared = FileProviderDomainSync()

    private let sessionStore = SharedSessionKeyStore()
    private let domainQueue = DispatchQueue(label: "com.aokazenozomi.tamalock.fp.domains")

    private init() {}

    public func syncDomains(boxes: [BoxSummary]) {
        syncDomainDescriptors(boxes.map { ($0.id, $0.isUnlocked ? $0.name : "Locked Box") })
    }

    public func syncDomainDescriptors(_ descriptors: [(id: String, name: String)]) {
        domainQueue.async {
            let sem = DispatchSemaphore(value: 0)
            NSFileProviderManager.getDomainsWithCompletionHandler { existing, error in
                guard error == nil else {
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
                        NSFileProviderManager.add(domain) { _ in group.leave() }
                    }
                }

                for (existingId, domain) in existingById where desiredById[existingId] == nil {
                    self.sessionStore.removeMasterKey(forBoxId: existingId)
                    group.enter()
                    #if os(macOS)
                    NSFileProviderManager.remove(domain, mode: .removeAll) { _, _ in group.leave() }
                    #else
                    NSFileProviderManager.remove(domain) { _ in group.leave() }
                    #endif
                }

                group.notify(queue: DispatchQueue.global(qos: .utility)) {
                    sem.signal()
                }
            }
            _ = sem.wait(timeout: .now() + 10)
        }
    }

    public func notifyBoxUnlocked(box: BoxSummary, vault: VaultManager) {
        guard let masterKey = vault.activeMasterKey(boxId: box.id) else {
            return
        }
        do {
            try sessionStore.storeMasterKey(masterKey, forBoxId: box.id)
        } catch {
            // Never broadcast a Darwin state-change notification if session
            // persistence failed, or listeners will immediately revoke the box.
            return
        }
        registerAndSignalDomain(boxId: box.id, boxName: box.name)
        VaultDarwinNotifier.postVaultStateChanged()
    }

    public func notifyBoxUnlocked(boxId: String, boxName: String, masterKeyData: Data) {
        let key = SymmetricKey(data: masterKeyData)
        do {
            try sessionStore.storeMasterKey(key, forBoxId: boxId)
        } catch {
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
            NSFileProviderManager.add(domain) { _ in
                NSFileProviderManager(for: domain)?.signalEnumerator(for: .workingSet) { _ in }
                NSFileProviderManager(for: domain)?.signalEnumerator(for: .rootContainer) { _ in }
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 5)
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
            let sem = DispatchSemaphore(value: 0)
            let domain = NSFileProviderDomain(
                identifier: NSFileProviderDomainIdentifier(boxId),
                displayName: "Locked Box"
            )
            // Never block inside the XPC reply queue; signal `sem` directly on
            // early return or once the chained `add` completion finishes.
            let afterRemove: () -> Void = {
                guard reAddLocked,
                      self.sessionStore.loadMasterKey(forBoxId: boxId) == nil,
                      self.bundleExistsOnDisk(boxId: boxId) else {
                    sem.signal()
                    return
                }
                NSFileProviderManager.add(domain) { _ in
                    NSFileProviderManager(for: domain)?.signalEnumerator(for: .workingSet) { _ in }
                    sem.signal()
                }
            }
            #if os(macOS)
            NSFileProviderManager.remove(domain, mode: .removeAll) { _, _ in
                afterRemove()
            }
            #else
            NSFileProviderManager.remove(domain) { _ in
                afterRemove()
            }
            #endif
            _ = sem.wait(timeout: .now() + 10)
            completion?()
        }
    }

    private func bundleExistsOnDisk(boxId: String) -> Bool {
        guard let vault = try? VaultManager() else { return true }
        return (try? vault.boxHeader(boxId: boxId)) != nil
    }

    /// Wipes all shared session keys, redacts every registered File Provider
    /// domain back to `"Locked Box"`, evicts all materialized files, and
    /// broadcasts `VaultDarwinNotifier.postVaultStateChanged()`.
    public func lockAndRedactAllRegisteredDomains() {
        sessionStore.removeAllMasterKeys()
        NSFileProviderManager.getDomainsWithCompletionHandler { existing, error in
            guard error == nil else { return }
            for domain in existing {
                self.redactAndEvictDomain(boxId: domain.identifier.rawValue)
            }
        }
        VaultDarwinNotifier.postVaultStateChanged()
    }

    public func notifyAllBoxesLocked(boxes: [BoxSummary]) {
        notifyAllBoxesLocked(descriptors: boxes.map { ($0.id, $0.name) })
    }

    public func notifyAllBoxesLocked(descriptors: [(id: String, name: String)]) {
        sessionStore.removeAllMasterKeys()
        for (boxId, _) in descriptors {
            redactAndEvictDomain(boxId: boxId)
        }
        NSFileProviderManager.getDomainsWithCompletionHandler { existing, error in
            guard error == nil else { return }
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
        NSFileProviderManager(for: domain)?.signalEnumerator(for: .workingSet) { _ in }
        NSFileProviderManager(for: domain)?.signalEnumerator(for: .rootContainer) { _ in }
    }
}
