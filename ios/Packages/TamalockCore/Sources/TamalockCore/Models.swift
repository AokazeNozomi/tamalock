import Foundation

public enum UnlockPolicy: String, Codable, CaseIterable, Sendable {
    case passwordOnly = "password_only"
    case biometricOnly = "biometric_only"
    case biometricOrPassword = "biometric_or_password"
}

public enum StorageMode: String, Codable, CaseIterable, Sendable {
    case local = "local"
    case icloud = "icloud"
}

public struct BoxHeader: Codable, Equatable, Sendable {
    public let id: String
    public let version: Int
    public var name: String
    public let unlockPolicy: UnlockPolicy
    public var storageMode: StorageMode
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: String,
        version: Int = 2,
        name: String,
        unlockPolicy: UnlockPolicy,
        storageMode: StorageMode,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.version = version
        self.name = name
        self.unlockPolicy = unlockPolicy
        self.storageMode = storageMode
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public enum VaultItemKind: String, Codable, CaseIterable, Sendable {
    case photo = "photo"
    case video = "video"
    case audio = "audio"
    case comic = "comic"
    case file = "file"
    case folder = "folder"
}

public struct ComicReadingProgress: Codable, Equatable, Sendable {
    public var pageIndex: Int
    public var totalPages: Int
    public var readingDirection: String
    public var layoutMode: String
    public var offsetFirstPage: Bool
    public var updatedAt: Date

    public init(
        pageIndex: Int,
        totalPages: Int,
        readingDirection: String = "rtl",
        layoutMode: String = "auto",
        offsetFirstPage: Bool = true,
        updatedAt: Date = Date()
    ) {
        self.pageIndex = pageIndex
        self.totalPages = totalPages
        self.readingDirection = readingDirection
        self.layoutMode = layoutMode
        self.offsetFirstPage = offsetFirstPage
        self.updatedAt = updatedAt
    }
}

public struct VaultItem: Codable, Equatable, Sendable {
    public let id: String
    public var parentFolderId: String?
    public var kind: VaultItemKind
    public var name: String
    public var mimeType: String
    public var sizeBytes: Int64
    public let createdAt: Date
    public var width: Int?
    public var height: Int?
    public var durationSeconds: Double?
    public var hasThumbnail: Bool
    public var hasTrickplay: Bool
    public var comicProgress: ComicReadingProgress?
    /// Optional parent item ID when this encrypted file is an attached sidecar (e.g. imported subtitle).
    public var attachedToItemId: String?
    /// Optional lowercase 64-char hex SHA-256 of the plaintext bytes (encrypted inside `.tmm`).
    public var contentSha256: String?
    /// Optional encrypted EXIF metadata dictionary round-tripped losslessly through `.tmm`.
    public var exif: [String: MetadataJsonValue]?

    public init(
        id: String,
        parentFolderId: String? = nil,
        kind: VaultItemKind,
        name: String,
        mimeType: String,
        sizeBytes: Int64,
        createdAt: Date = Date(),
        width: Int? = nil,
        height: Int? = nil,
        durationSeconds: Double? = nil,
        hasThumbnail: Bool = false,
        hasTrickplay: Bool = false,
        comicProgress: ComicReadingProgress? = nil,
        attachedToItemId: String? = nil,
        contentSha256: String? = nil,
        exif: [String: MetadataJsonValue]? = nil
    ) {
        self.id = id
        self.parentFolderId = parentFolderId
        self.kind = kind
        self.name = name
        self.mimeType = mimeType
        self.sizeBytes = sizeBytes
        self.createdAt = createdAt
        self.width = width
        self.height = height
        self.durationSeconds = durationSeconds
        self.hasThumbnail = hasThumbnail
        self.hasTrickplay = hasTrickplay
        self.comicProgress = comicProgress
        self.attachedToItemId = attachedToItemId
        self.contentSha256 = contentSha256
        self.exif = exif
    }
}

public struct BoxSummary: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let unlockPolicy: UnlockPolicy
    public let storageMode: StorageMode
    public let isUnlocked: Bool
    public let itemCount: Int?
    public let createdAt: Date
    public let updatedAt: Date
}

public enum BiometryKind: String, Codable, Sendable {
    case faceID = "face_id"
    case touchID = "touch_id"
    case opticID = "optic_id"
    case none = "none"
}
