import FileProvider
import Foundation
import TamalockCore
import UniformTypeIdentifiers

/// Replicated File Provider Extension (`iOS 17.0+`) exposing each Tamalock as its own
/// `NSFileProviderDomain`. When a box is locked, throws `NSFileProviderError.notAuthenticated`,
/// causing iOS Files & any third-party Document Picker to launch `TamalockFileProviderUI` inline.
final class FileProviderExtension: NSObject,
    NSFileProviderReplicatedExtension,
    NSFileProviderThumbnailing,
    NSFileProviderCustomAction
{
    private let domain: NSFileProviderDomain
    private let boxId: String
    private let vault: VaultManager?
    private let sessionStore = SharedSessionKeyStore()
    private let darwinNotifier = VaultDarwinNotifier()
    private let workQueue = DispatchQueue(label: "com.aokazenozomi.tamalock.fp", qos: .userInitiated)

    required init(domain: NSFileProviderDomain) {
        self.domain = domain
        self.boxId = domain.identifier.rawValue
        self.vault = try? VaultManager()
        super.init()
        purgeAllFetchTempDirs()
        darwinNotifier.startObserving { [weak self] in
            guard let self else { return }
            self.workQueue.async {
                if self.sessionStore.loadMasterKey(forBoxId: self.boxId) == nil {
                    self.vault?.lockBox(boxId: self.boxId)
                    self.purgeAllFetchTempDirs()
                }
            }
        }
    }

    func invalidate() {
        darwinNotifier.stopObserving()
        vault?.lockBox(boxId: boxId)
        purgeAllFetchTempDirs()
    }

    // MARK: - Session Helper

    private func requireUnlocked() throws -> VaultManager {
        guard let vault else {
            throw NSError(
                domain: NSFileProviderErrorDomain,
                code: NSFileProviderError.serverUnreachable.rawValue,
                userInfo: [NSLocalizedDescriptionKey: "Vault storage is unavailable."]
            )
        }
        guard let key = sessionStore.loadMasterKey(forBoxId: boxId) else {
            vault.lockBox(boxId: boxId)
            purgeAllFetchTempDirs()
            throw NSError(
                domain: NSFileProviderErrorDomain,
                code: NSFileProviderError.notAuthenticated.rawValue,
                userInfo: [NSLocalizedDescriptionKey: "Unlock this box to access files."]
            )
        }
        try vault.ensureUnlockedSession(boxId: boxId, masterKey: key)
        return vault
    }

    // MARK: - NSFileProviderReplicatedExtension

    func item(
        for identifier: NSFileProviderItemIdentifier,
        request: NSFileProviderRequest,
        completionHandler: @escaping (NSFileProviderItem?, Error?) -> Void
    ) -> Progress {
        let progress = Progress(totalUnitCount: 1)
        workQueue.async {
            do {
                let vault = try self.requireUnlocked()
                if identifier == .rootContainer {
                    let header = try vault.boxHeader(boxId: self.boxId)
                    progress.completedUnitCount = 1
                    completionHandler(FileProviderItem(rootForBoxName: header.name, updatedAt: header.updatedAt), nil)
                    return
                }
                let item = try vault.getItem(boxId: self.boxId, itemId: identifier.rawValue)
                progress.completedUnitCount = 1
                completionHandler(FileProviderItem(vaultItem: item), nil)
            } catch {
                completionHandler(nil, error)
            }
        }
        return progress
    }

    func fetchContents(
        for itemIdentifier: NSFileProviderItemIdentifier,
        version requestedVersion: NSFileProviderItemVersion?,
        request: NSFileProviderRequest,
        completionHandler: @escaping (URL?, NSFileProviderItem?, Error?) -> Void
    ) -> Progress {
        let progress = Progress(totalUnitCount: 1)
        workQueue.async {
            var tempDir: URL?
            do {
                let vault = try self.requireUnlocked()
                self.cleanupStaleFetchTempDirs()
                let item = try vault.getItem(boxId: self.boxId, itemId: itemIdentifier.rawValue)
                let baseTemp = (try? NSFileProviderManager(for: self.domain)?.temporaryDirectoryURL())
                    ?? FileManager.default.temporaryDirectory
                let dir = baseTemp
                    .appendingPathComponent("fp_fetch_\(UUID().uuidString)", isDirectory: true)
                tempDir = dir
                let ext = URL(fileURLWithPath: item.name).pathExtension.lowercased()
                let fileURL = try vault.exportItemToOpaqueTempFile(
                    boxId: self.boxId,
                    itemId: item.id,
                    in: dir,
                    fileExtension: ext.isEmpty ? "bin" : ext
                )
                guard self.sessionStore.loadMasterKey(forBoxId: self.boxId) != nil else {
                    try? FileManager.default.removeItem(at: dir)
                    vault.lockBox(boxId: self.boxId)
                    self.purgeAllFetchTempDirs()
                    throw NSError(
                        domain: NSFileProviderErrorDomain,
                        code: NSFileProviderError.notAuthenticated.rawValue,
                        userInfo: [NSLocalizedDescriptionKey: "Unlock this box to access files."]
                    )
                }
                progress.completedUnitCount = 1
                completionHandler(fileURL, FileProviderItem(vaultItem: item), nil)
            } catch {
                if let dir = tempDir {
                    try? FileManager.default.removeItem(at: dir)
                }
                completionHandler(nil, nil, error)
            }
        }
        return progress
    }

    private func cleanupStaleFetchTempDirs() {
        purgeFetchTempDirs(olderThan: Date().addingTimeInterval(-300))
    }

    private func purgeAllFetchTempDirs() {
        purgeFetchTempDirs(olderThan: nil)
    }

    private func purgeFetchTempDirs(olderThan cutoff: Date?) {
        let fm = FileManager.default
        var roots = [fm.temporaryDirectory]
        if let fpTemp = try? NSFileProviderManager(for: domain)?.temporaryDirectoryURL() {
            roots.append(fpTemp)
        }
        for root in roots {
            guard let items = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.creationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for url in items where url.lastPathComponent.hasPrefix("fp_fetch_") {
                if let cutoff {
                    let created = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                    guard created < cutoff else { continue }
                }
                try? fm.removeItem(at: url)
            }
        }
    }

    func createItem(
        basedOn itemTemplate: NSFileProviderItem,
        fields: NSFileProviderItemFields,
        contents url: URL?,
        options: NSFileProviderCreateItemOptions = [],
        request: NSFileProviderRequest,
        completionHandler: @escaping (NSFileProviderItem?, NSFileProviderItemFields, Bool, Error?) -> Void
    ) -> Progress {
        let progress = Progress(totalUnitCount: 1)
        workQueue.async {
            do {
                let vault = try self.requireUnlocked()
                let parentId = itemTemplate.parentItemIdentifier == .rootContainer
                    ? nil
                    : itemTemplate.parentItemIdentifier.rawValue

                if itemTemplate.contentType == .folder {
                    let folder = try vault.createFolder(
                        boxId: self.boxId,
                        name: itemTemplate.filename,
                        parentFolderId: parentId
                    )
                    progress.completedUnitCount = 1
                    completionHandler(FileProviderItem(vaultItem: folder), [], false, nil)
                    return
                }

                guard let url else {
                    throw NSError(domain: NSFileProviderErrorDomain, code: NSFileProviderError.noSuchItem.rawValue)
                }
                let vals = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
                guard vals?.isSymbolicLink != true, vals?.isRegularFile == true else {
                    throw NSError(
                        domain: NSFileProviderErrorDomain,
                        code: NSFileProviderError.cannotSynchronize.rawValue,
                        userInfo: [NSLocalizedDescriptionKey: "Only regular files can be imported into Tamalock."]
                    )
                }

                let ext = URL(fileURLWithPath: itemTemplate.filename).pathExtension.lowercased()
                let kind = Self.classifyKind(ext: ext)
                let mime = itemTemplate.contentType?.preferredMIMEType ?? "application/octet-stream"
                let thumb = kind == .comic ? ComicArchiveSession.extractCoverThumbnail(from: url, maxPixelSize: 540) : nil

                let imported = try vault.importFile(
                    into: self.boxId,
                    sourceURL: url,
                    originalName: itemTemplate.filename,
                    kind: kind,
                    mimeType: mime,
                    parentFolderId: parentId,
                    thumbnailData: thumb
                )
                progress.completedUnitCount = 1
                completionHandler(FileProviderItem(vaultItem: imported), [], false, nil)
            } catch {
                completionHandler(nil, [], false, error)
            }
        }
        return progress
    }

    func modifyItem(
        _ item: NSFileProviderItem,
        baseVersion version: NSFileProviderItemVersion,
        changedFields: NSFileProviderItemFields,
        contents newContents: URL?,
        options: NSFileProviderModifyItemOptions = [],
        request: NSFileProviderRequest,
        completionHandler: @escaping (NSFileProviderItem?, NSFileProviderItemFields, Bool, Error?) -> Void
    ) -> Progress {
        let progress = Progress(totalUnitCount: 1)
        workQueue.async {
            do {
                let vault = try self.requireUnlocked()
                if changedFields.contains(.contents) || changedFields.contains(.parentItemIdentifier) {
                    throw NSError(
                        domain: NSFileProviderErrorDomain,
                        code: NSFileProviderError.cannotSynchronize.rawValue,
                        userInfo: [NSLocalizedDescriptionKey: "In-place content modification is not supported."]
                    )
                }
                let updated: VaultItem
                if changedFields.contains(.filename) {
                    updated = try vault.renameItem(
                        boxId: self.boxId,
                        itemId: item.itemIdentifier.rawValue,
                        newName: item.filename
                    )
                } else {
                    updated = try vault.getItem(boxId: self.boxId, itemId: item.itemIdentifier.rawValue)
                }
                progress.completedUnitCount = 1
                completionHandler(FileProviderItem(vaultItem: updated), [], false, nil)
            } catch {
                completionHandler(nil, [], false, error)
            }
        }
        return progress
    }

    func deleteItem(
        identifier: NSFileProviderItemIdentifier,
        baseVersion version: NSFileProviderItemVersion,
        options: NSFileProviderDeleteItemOptions = [],
        request: NSFileProviderRequest,
        completionHandler: @escaping (Error?) -> Void
    ) -> Progress {
        let progress = Progress(totalUnitCount: 1)
        workQueue.async {
            do {
                let vault = try self.requireUnlocked()
                try vault.deleteItem(boxId: self.boxId, itemId: identifier.rawValue)
                progress.completedUnitCount = 1
                completionHandler(nil)
            } catch {
                completionHandler(error)
            }
        }
        return progress
    }

    func enumerator(
        for containerItemIdentifier: NSFileProviderItemIdentifier,
        request: NSFileProviderRequest
    ) throws -> NSFileProviderEnumerator {
        let vault = try workQueue.sync { try requireUnlocked() }
        return FileProviderEnumerator(
            boxId: boxId,
            containerItemIdentifier: containerItemIdentifier,
            vault: vault,
            sessionStore: sessionStore
        )
    }

    // MARK: - NSFileProviderThumbnailing

    func fetchThumbnails(
        for itemIdentifiers: [NSFileProviderItemIdentifier],
        requestedSize size: CGSize,
        perThumbnailCompletionHandler: @escaping (NSFileProviderItemIdentifier, Data?, Error?) -> Void,
        completionHandler: @escaping (Error?) -> Void
    ) -> Progress {
        let progress = Progress(totalUnitCount: Int64(itemIdentifiers.count))
        workQueue.async {
            do {
                let vault = try self.requireUnlocked()
                for id in itemIdentifiers {
                    guard self.sessionStore.loadMasterKey(forBoxId: self.boxId) != nil else {
                        vault.lockBox(boxId: self.boxId)
                        self.purgeAllFetchTempDirs()
                        throw NSError(
                            domain: NSFileProviderErrorDomain,
                            code: NSFileProviderError.notAuthenticated.rawValue,
                            userInfo: [NSLocalizedDescriptionKey: "Unlock this box to access files."]
                        )
                    }
                    let data = try? vault.readThumbnailData(boxId: self.boxId, itemId: id.rawValue)
                    guard self.sessionStore.loadMasterKey(forBoxId: self.boxId) != nil else {
                        vault.lockBox(boxId: self.boxId)
                        self.purgeAllFetchTempDirs()
                        throw NSError(
                            domain: NSFileProviderErrorDomain,
                            code: NSFileProviderError.notAuthenticated.rawValue,
                            userInfo: [NSLocalizedDescriptionKey: "Unlock this box to access files."]
                        )
                    }
                    perThumbnailCompletionHandler(id, data, nil)
                    progress.completedUnitCount += 1
                }
                completionHandler(nil)
            } catch {
                completionHandler(error)
            }
        }
        return progress
    }

    // MARK: - NSFileProviderCustomAction (Tamalock from Files app)

    func performAction(
        identifier actionIdentifier: NSFileProviderExtensionActionIdentifier,
        onItemsWithIdentifiers itemIdentifiers: [NSFileProviderItemIdentifier],
        completionHandler: @escaping (Error?) -> Void
    ) -> Progress {
        let progress = Progress(totalUnitCount: 1)
        if actionIdentifier.rawValue == "com.aokazenozomi.tamalock.lockBox" {
            // Revoke shared Keychain session FIRST so no concurrent workQueue
            // operation can re-unlock before RAM wipe & temp purge complete.
            sessionStore.removeMasterKey(forBoxId: boxId)
            workQueue.async {
                self.vault?.lockBox(boxId: self.boxId)
                self.purgeAllFetchTempDirs()
                FileProviderDomainSync.shared.notifyBoxLocked(boxId: self.boxId) {
                    progress.completedUnitCount = 1
                    completionHandler(nil)
                }
            }
            return progress
        }
        progress.completedUnitCount = 1
        completionHandler(nil)
        return progress
    }

    private static func classifyKind(ext: String) -> VaultItemKind {
        MediaMetadataExtractor.classifyKind(fileExtension: ext)
    }
}
