import FileProvider
import Foundation
import TamalockCore

final class FileProviderEnumerator: NSObject, NSFileProviderEnumerator {
    private let boxId: String
    private let containerItemIdentifier: NSFileProviderItemIdentifier
    private let vault: VaultManager
    private let sessionStore: SharedSessionKeyStore

    init(
        boxId: String,
        containerItemIdentifier: NSFileProviderItemIdentifier,
        vault: VaultManager,
        sessionStore: SharedSessionKeyStore
    ) {
        self.boxId = boxId
        self.containerItemIdentifier = containerItemIdentifier
        self.vault = vault
        self.sessionStore = sessionStore
        super.init()
    }

    func invalidate() {}

    func enumerateItems(for observer: NSFileProviderEnumerationObserver, startingAt page: NSFileProviderPage) {
        guard ensureUnlockedSession() else {
            observer.finishEnumeratingWithError(
                NSError(
                    domain: NSFileProviderErrorDomain,
                    code: NSFileProviderError.notAuthenticated.rawValue,
                    userInfo: [NSLocalizedDescriptionKey: "Unlock this box to view its files."]
                )
            )
            return
        }

        do {
            let items: [VaultItem]
            if containerItemIdentifier == .workingSet {
                items = try vault.listAllItems(boxId: boxId).filter { $0.attachedToItemId == nil }
            } else if containerItemIdentifier == .rootContainer {
                items = try vault.listItems(boxId: boxId, parentFolderId: nil)
            } else {
                items = try vault.listItems(boxId: boxId, parentFolderId: containerItemIdentifier.rawValue)
            }

            let fpItems = items.map { FileProviderItem(vaultItem: $0) }
            observer.didEnumerate(fpItems)
            observer.finishEnumerating(upTo: nil)
        } catch {
            observer.finishEnumeratingWithError(error)
        }
    }

    func enumerateChanges(for observer: NSFileProviderChangeObserver, from anchor: NSFileProviderSyncAnchor) {
        guard ensureUnlockedSession() else {
            observer.finishEnumeratingWithError(
                NSError(
                    domain: NSFileProviderErrorDomain,
                    code: NSFileProviderError.notAuthenticated.rawValue,
                    userInfo: nil
                )
            )
            return
        }

        // Signal syncAnchorExpired so fileproviderd performs a full authoritative
        // re-enumeration and purges any deleted files instead of retaining stale entries.
        observer.finishEnumeratingWithError(
            NSError(
                domain: NSFileProviderErrorDomain,
                code: NSFileProviderError.syncAnchorExpired.rawValue,
                userInfo: nil
            )
        )
    }

    func currentSyncAnchor(completionHandler: @escaping (NSFileProviderSyncAnchor?) -> Void) {
        let anchor = NSFileProviderSyncAnchor(Data("\(Date().timeIntervalSince1970)".utf8))
        completionHandler(anchor)
    }

    private func ensureUnlockedSession() -> Bool {
        guard let masterKey = sessionStore.loadMasterKey(forBoxId: boxId) else {
            vault.lockBox(boxId: boxId)
            return false
        }
        do {
            try vault.restoreUnlockedSession(boxId: boxId, masterKey: masterKey)
            return true
        } catch {
            return false
        }
    }
}
