import FileProvider
import Foundation
import TamalockCore
import UniformTypeIdentifiers

final class FileProviderItem: NSObject, NSFileProviderItem {
    private let identifierValue: NSFileProviderItemIdentifier
    private let parentIdentifierValue: NSFileProviderItemIdentifier
    private let filenameValue: String
    private let contentTypeValue: UTType
    private let sizeValue: NSNumber?
    private let creationDateValue: Date
    private let modificationDateValue: Date
    private let versionData: Data
    private let isFolder: Bool

    init(rootForBoxName name: String, updatedAt: Date) {
        self.identifierValue = .rootContainer
        self.parentIdentifierValue = .rootContainer
        self.filenameValue = name
        self.contentTypeValue = .folder
        self.sizeValue = nil
        self.creationDateValue = updatedAt
        self.modificationDateValue = updatedAt
        self.versionData = Data("\(Int(updatedAt.timeIntervalSince1970))".utf8)
        self.isFolder = true
    }

    init(vaultItem: VaultItem) {
        self.identifierValue = NSFileProviderItemIdentifier(vaultItem.id)
        if let parentId = vaultItem.parentFolderId {
            self.parentIdentifierValue = NSFileProviderItemIdentifier(parentId)
        } else {
            self.parentIdentifierValue = .rootContainer
        }
        self.filenameValue = vaultItem.name
        self.isFolder = vaultItem.kind == .folder

        if vaultItem.kind == .folder {
            self.contentTypeValue = .folder
            self.sizeValue = nil
        } else {
            let ext = URL(fileURLWithPath: vaultItem.name).pathExtension
            if let byMime = UTType(mimeType: vaultItem.mimeType) {
                self.contentTypeValue = byMime
            } else if !ext.isEmpty, let byExt = UTType(filenameExtension: ext) {
                self.contentTypeValue = byExt
            } else {
                self.contentTypeValue = .data
            }
            self.sizeValue = NSNumber(value: vaultItem.sizeBytes)
        }

        self.creationDateValue = vaultItem.createdAt
        self.modificationDateValue = vaultItem.createdAt
        self.versionData = Data("\(vaultItem.id)-\(vaultItem.sizeBytes)-\(vaultItem.name)".utf8)
    }

    var itemIdentifier: NSFileProviderItemIdentifier { identifierValue }
    var parentItemIdentifier: NSFileProviderItemIdentifier { parentIdentifierValue }
    var filename: String { filenameValue }
    var contentType: UTType { contentTypeValue }
    var documentSize: NSNumber? { sizeValue }
    var creationDate: Date? { creationDateValue }
    var contentModificationDate: Date? { modificationDateValue }

    var capabilities: NSFileProviderItemCapabilities {
        if isFolder {
            return [.allowsReading, .allowsAddingSubItems, .allowsContentEnumerating, .allowsRenaming, .allowsDeleting, .allowsEvicting]
        }
        // Omit `.allowsWriting` until in-place re-encryption is implemented so
        // third-party editors cannot silently drop edits. Include `.allowsEvicting`
        // so `fileproviderd` can evict materialized plaintext files on lock.
        return [.allowsReading, .allowsRenaming, .allowsDeleting, .allowsEvicting]
    }

    var itemVersion: NSFileProviderItemVersion {
        NSFileProviderItemVersion(contentVersion: versionData, metadataVersion: versionData)
    }
}
