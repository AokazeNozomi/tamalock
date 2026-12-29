import CryptoKit
import Foundation

public enum VaultMetaOpKind: String, Codable, Sendable {
    case upsertFolder = "upsert_folder"
    case deleteFolder = "delete_folder"
    case upsertItem = "upsert_item"
    case deleteItem = "delete_item"
    case upsertCollection = "upsert_collection"
    case deleteCollection = "delete_collection"
    case setItemCollections = "set_item_collections"
    case upsertReadingProgress = "upsert_reading_progress"
    case upsertPageBookmark = "upsert_page_bookmark"
    case setWideSpreadOverride = "set_wide_spread_override"
    case upsertClipBookmark = "upsert_clip_bookmark"
    case attachSubtitleTrack = "attach_subtitle_track"
    case setManualOrder = "set_manual_order"
    case upsertMediaProgress = "upsert_media_progress"
}

/// Lossless JSON value wrapper allowing unknown future CRDT operation payloads
/// to round-trip cleanly through decoding and log compaction.
public enum MetadataJsonValue: Codable, Equatable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: MetadataJsonValue])
    case array([MetadataJsonValue])
    case nullValue

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .nullValue
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([String: MetadataJsonValue].self) {
            self = .object(value)
        } else if let value = try? container.decode([MetadataJsonValue].self) {
            self = .array(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported JSON value in metadata payload."
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .nullValue: try container.encodeNil()
        }
    }
}

// MARK: - Strongly-Typed CRDT Operation Payloads

public struct UpsertFolderPayload: Codable, Equatable, Sendable {
    public let name: String
    public let parentFolderId: String?
    public let createdAtMs: Int64?

    public init(name: String, parentFolderId: String? = nil, createdAtMs: Int64? = nil) {
        self.name = name
        self.parentFolderId = parentFolderId
        self.createdAtMs = createdAtMs
    }
}

public struct UpsertItemPayload: Codable, Equatable, Sendable {
    public let kind: String
    public let name: String
    public let mimeType: String
    public let sizeBytes: Int64
    public let createdAtMs: Int64?
    public let parentFolderId: String?
    public let width: Int?
    public let height: Int?
    public let durationSeconds: Double?
    public let hasThumbnail: Bool?
    public let hasTrickplay: Bool?
    public let attachedToItemId: String?
    public let contentSha256: String?
    public let exif: [String: MetadataJsonValue]?

    public init(
        kind: String,
        name: String,
        mimeType: String,
        sizeBytes: Int64,
        createdAtMs: Int64? = nil,
        parentFolderId: String? = nil,
        width: Int? = nil,
        height: Int? = nil,
        durationSeconds: Double? = nil,
        hasThumbnail: Bool? = nil,
        hasTrickplay: Bool? = nil,
        attachedToItemId: String? = nil,
        contentSha256: String? = nil,
        exif: [String: MetadataJsonValue]? = nil
    ) {
        self.kind = kind
        self.name = name
        self.mimeType = mimeType
        self.sizeBytes = sizeBytes
        self.createdAtMs = createdAtMs
        self.parentFolderId = parentFolderId
        self.width = width
        self.height = height
        self.durationSeconds = durationSeconds
        self.hasThumbnail = hasThumbnail
        self.hasTrickplay = hasTrickplay
        self.attachedToItemId = attachedToItemId
        self.contentSha256 = contentSha256
        self.exif = exif
    }
}

public struct UpsertCollectionPayload: Codable, Equatable, Sendable {
    public let name: String
}

public struct SetItemCollectionsPayload: Codable, Equatable, Sendable {
    public let collectionIds: [String]
}

public struct ReadingProgressPayload: Codable, Equatable, Sendable {
    public let pageIndex: Int
    public let totalPages: Int
    public let readingDirection: String?
    public let layoutMode: String?
    public let offsetFirstPage: Bool?

    public init(
        pageIndex: Int,
        totalPages: Int,
        readingDirection: String = "rtl",
        layoutMode: String = "auto",
        offsetFirstPage: Bool = true
    ) {
        self.pageIndex = pageIndex
        self.totalPages = totalPages
        self.readingDirection = readingDirection
        self.layoutMode = layoutMode
        self.offsetFirstPage = offsetFirstPage
    }
}

public struct PageBookmarkPayload: Codable, Equatable, Sendable {
    public let itemId: String
    public let pageIndex: Int
    public let chapterLabel: String?
    public let note: String?
    public let deleted: Bool?
}

public struct WideSpreadOverridePayload: Codable, Equatable, Sendable {
    public let pageIndex: Int
    public let isWideSpread: Bool
}

public struct ClipBookmarkPayload: Codable, Equatable, Sendable {
    public let itemId: String
    public let startMs: Int64
    public let endMs: Int64?
    public let label: String
    public let isLooping: Bool?
    public let deleted: Bool?
}

public struct SubtitleTrackPayload: Codable, Equatable, Sendable {
    public let itemId: String
    public let label: String
    public let languageCode: String
    public let format: String
    public let source: String?
    public let deleted: Bool?
}

public struct SetManualOrderPayload: Codable, Equatable, Sendable {
    public let orderedIds: [String]

    public init(orderedIds: [String]) {
        self.orderedIds = orderedIds
    }
}

public struct MediaProgressPayload: Codable, Equatable, Sendable {
    public let positionMilliseconds: Int64
    public let durationMilliseconds: Int64
    public let playbackRate: Double?
    public let audioTrackId: String?
    public let primarySubtitleId: String?
    public let secondarySubtitleId: String?
    public let lastOpenedAtMilliseconds: Int64?

    public init(
        positionMilliseconds: Int64,
        durationMilliseconds: Int64,
        playbackRate: Double = 1.0,
        audioTrackId: String? = nil,
        primarySubtitleId: String? = nil,
        secondarySubtitleId: String? = nil,
        lastOpenedAtMilliseconds: Int64? = nil
    ) {
        self.positionMilliseconds = positionMilliseconds
        self.durationMilliseconds = durationMilliseconds
        self.playbackRate = playbackRate
        self.audioTrackId = audioTrackId
        self.primarySubtitleId = primarySubtitleId
        self.secondarySubtitleId = secondarySubtitleId
        self.lastOpenedAtMilliseconds = lastOpenedAtMilliseconds
    }
}

public enum VaultMetaOpPayload: Equatable, Sendable {
    case upsertFolder(UpsertFolderPayload)
    case deleteFolder
    case upsertItem(UpsertItemPayload)
    case deleteItem
    case upsertCollection(UpsertCollectionPayload)
    case deleteCollection
    case setItemCollections(SetItemCollectionsPayload)
    case upsertReadingProgress(ReadingProgressPayload)
    case upsertPageBookmark(PageBookmarkPayload)
    case setWideSpreadOverride(WideSpreadOverridePayload)
    case upsertClipBookmark(ClipBookmarkPayload)
    case attachSubtitleTrack(SubtitleTrackPayload)
    case setManualOrder(SetManualOrderPayload)
    case upsertMediaProgress(MediaProgressPayload)
    case unknown(kind: String, rawPayload: MetadataJsonValue)

    public var kind: VaultMetaOpKind? {
        switch self {
        case .upsertFolder: return .upsertFolder
        case .deleteFolder: return .deleteFolder
        case .upsertItem: return .upsertItem
        case .deleteItem: return .deleteItem
        case .upsertCollection: return .upsertCollection
        case .deleteCollection: return .deleteCollection
        case .setItemCollections: return .setItemCollections
        case .upsertReadingProgress: return .upsertReadingProgress
        case .upsertPageBookmark: return .upsertPageBookmark
        case .setWideSpreadOverride: return .setWideSpreadOverride
        case .upsertClipBookmark: return .upsertClipBookmark
        case .attachSubtitleTrack: return .attachSubtitleTrack
        case .setManualOrder: return .setManualOrder
        case .upsertMediaProgress: return .upsertMediaProgress
        case .unknown: return nil
        }
    }

    public var wireKind: String {
        switch self {
        case .unknown(let rawKind, _): return rawKind
        default: return kind!.rawValue
        }
    }
}

private struct EmptyPayload: Codable {}

/// Strongly-typed HLC-timestamped metadata operation serialized to the exact
/// canonical wire JSON `{ opId, ts, kind, targetId, payload }`.
public struct VaultMetaOp: Codable, Equatable, Sendable {
    public let opId: String
    public let ts: HlcTimestamp
    public let targetId: String
    public let body: VaultMetaOpPayload

    public var kind: VaultMetaOpKind? { body.kind }
    public var wireKind: String { body.wireKind }

    public init(
        opId: String = UUID().uuidString.lowercased(),
        ts: HlcTimestamp,
        targetId: String,
        body: VaultMetaOpPayload
    ) {
        self.opId = opId
        self.ts = ts
        self.targetId = targetId
        self.body = body
    }

    public var compactionKey: String {
        switch body {
        case .upsertFolder, .deleteFolder: return "folder:\(targetId)"
        case .upsertItem, .deleteItem: return "item:\(targetId)"
        case .upsertCollection, .deleteCollection: return "collection:\(targetId)"
        case .setItemCollections: return "item_cols:\(targetId)"
        case .upsertReadingProgress: return "progress:\(targetId)"
        case .upsertPageBookmark: return "page_bm:\(targetId)"
        case .setWideSpreadOverride(let p): return "wide_spread:\(targetId):\(p.pageIndex)"
        case .upsertClipBookmark: return "clip_bm:\(targetId)"
        case .attachSubtitleTrack: return "sub:\(targetId)"
        case .setManualOrder: return "manual_order:\(targetId)"
        case .upsertMediaProgress: return "media_progress:\(targetId)"
        case .unknown(let rawKind, _): return "unknown:\(rawKind):\(targetId):\(opId)"
        }
    }

    private enum CodingKeys: String, CodingKey {
        case opId, ts, kind, targetId, payload
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.opId = try c.decode(String.self, forKey: .opId)
        self.ts = try c.decode(HlcTimestamp.self, forKey: .ts)
        self.targetId = try c.decode(String.self, forKey: .targetId)
        let rawKind = try c.decode(String.self, forKey: .kind)
        guard let kind = VaultMetaOpKind(rawValue: rawKind) else {
            let rawPayload = (try? c.decode(MetadataJsonValue.self, forKey: .payload)) ?? .object([:])
            self.body = .unknown(kind: rawKind, rawPayload: rawPayload)
            return
        }

        switch kind {
        case .upsertFolder:
            self.body = .upsertFolder(try c.decode(UpsertFolderPayload.self, forKey: .payload))
        case .deleteFolder:
            self.body = .deleteFolder
        case .upsertItem:
            self.body = .upsertItem(try c.decode(UpsertItemPayload.self, forKey: .payload))
        case .deleteItem:
            self.body = .deleteItem
        case .upsertCollection:
            self.body = .upsertCollection(try c.decode(UpsertCollectionPayload.self, forKey: .payload))
        case .deleteCollection:
            self.body = .deleteCollection
        case .setItemCollections:
            self.body = .setItemCollections(try c.decode(SetItemCollectionsPayload.self, forKey: .payload))
        case .upsertReadingProgress:
            self.body = .upsertReadingProgress(try c.decode(ReadingProgressPayload.self, forKey: .payload))
        case .upsertPageBookmark:
            self.body = .upsertPageBookmark(try c.decode(PageBookmarkPayload.self, forKey: .payload))
        case .setWideSpreadOverride:
            self.body = .setWideSpreadOverride(try c.decode(WideSpreadOverridePayload.self, forKey: .payload))
        case .upsertClipBookmark:
            self.body = .upsertClipBookmark(try c.decode(ClipBookmarkPayload.self, forKey: .payload))
        case .attachSubtitleTrack:
            self.body = .attachSubtitleTrack(try c.decode(SubtitleTrackPayload.self, forKey: .payload))
        case .setManualOrder:
            self.body = .setManualOrder(try c.decode(SetManualOrderPayload.self, forKey: .payload))
        case .upsertMediaProgress:
            self.body = .upsertMediaProgress(try c.decode(MediaProgressPayload.self, forKey: .payload))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(opId, forKey: .opId)
        try c.encode(ts, forKey: .ts)
        try c.encode(body.wireKind, forKey: .kind)
        try c.encode(targetId, forKey: .targetId)
        switch body {
        case .upsertFolder(let p): try c.encode(p, forKey: .payload)
        case .deleteFolder: try c.encode(EmptyPayload(), forKey: .payload)
        case .upsertItem(let p): try c.encode(p, forKey: .payload)
        case .deleteItem: try c.encode(EmptyPayload(), forKey: .payload)
        case .upsertCollection(let p): try c.encode(p, forKey: .payload)
        case .deleteCollection: try c.encode(EmptyPayload(), forKey: .payload)
        case .setItemCollections(let p): try c.encode(p, forKey: .payload)
        case .upsertReadingProgress(let p): try c.encode(p, forKey: .payload)
        case .upsertPageBookmark(let p): try c.encode(p, forKey: .payload)
        case .setWideSpreadOverride(let p): try c.encode(p, forKey: .payload)
        case .upsertClipBookmark(let p): try c.encode(p, forKey: .payload)
        case .attachSubtitleTrack(let p): try c.encode(p, forKey: .payload)
        case .setManualOrder(let p): try c.encode(p, forKey: .payload)
        case .upsertMediaProgress(let p): try c.encode(p, forKey: .payload)
        case .unknown(_, let rawPayload): try c.encode(rawPayload, forKey: .payload)
        }
    }
}

/// Append-friendly encrypted per-device metadata log (`meta/<device>.tmm`).
public struct EncryptedMetadataLog: Codable, Equatable, Sendable {
    public static let currentVersion: Int = 2
    public static let compactionThreshold: Int = 1000

    public let version: Int
    public let deviceId: String
    public var ops: [VaultMetaOp]

    public init(deviceId: String, ops: [VaultMetaOp], version: Int = currentVersion) {
        self.version = version
        self.deviceId = deviceId.lowercased()
        self.ops = ops
    }

    public static func metaAad(boxId: String, deviceId: String) -> Data {
        Data("tamalock.v2.meta:\(boxId.lowercased()):\(deviceId.lowercased())".utf8)
    }

    public func compacted() -> EncryptedMetadataLog {
        guard ops.count > 1 else { return self }
        var latest: [String: VaultMetaOp] = [:]
        for op in ops {
            let key = op.compactionKey
            if let existing = latest[key], existing.ts >= op.ts { continue }
            latest[key] = op
        }
        return EncryptedMetadataLog(
            deviceId: deviceId,
            ops: latest.values.sorted { $0.ts < $1.ts },
            version: version
        )
    }

    public func seal(masterKey: SymmetricKey, boxId: String) throws -> Data {
        let key = CryptoPrimitives.deriveMetaKey(masterKey: masterKey, deviceUuid: deviceId)
        var plain = try JSONEncoder().encode(self)
        defer { CryptoPrimitives.secureZero(&plain) }
        return try CryptoPrimitives.sealBlob(
            plaintext: plain,
            key: key,
            aad: Self.metaAad(boxId: boxId, deviceId: deviceId)
        )
    }

    public static func open(
        sealedBytes: Data,
        masterKey: SymmetricKey,
        boxId: String,
        deviceId: String
    ) throws -> EncryptedMetadataLog {
        let canonicalDev = deviceId.lowercased()
        let key = CryptoPrimitives.deriveMetaKey(masterKey: masterKey, deviceUuid: canonicalDev)
        var plain = try CryptoPrimitives.openBlob(
            sealedBlob: sealedBytes,
            key: key,
            aad: metaAad(boxId: boxId, deviceId: canonicalDev)
        )
        defer { CryptoPrimitives.secureZero(&plain) }
        let log = try JSONDecoder().decode(EncryptedMetadataLog.self, from: plain)
        guard log.version == currentVersion else {
            throw TamalockError.corruptedContainer("Unsupported metadata log version \(log.version).")
        }
        return log
    }
}
