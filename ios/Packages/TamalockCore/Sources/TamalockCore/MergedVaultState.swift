import Foundation

/// Generic Last-Write-Wins CRDT table guaranteeing deterministic HLC ordering
/// with tombstone support.
struct LwwTable<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    private struct Slot: Sendable {
        let ts: HlcTimestamp
        let value: Value?
        let deleted: Bool
    }

    private var entries: [Key: Slot] = [:]

    mutating func putIfNewer(_ key: Key, ts: HlcTimestamp, value: Value) {
        if let prev = entries[key], prev.ts >= ts { return }
        entries[key] = Slot(ts: ts, value: value, deleted: false)
    }

    mutating func deleteIfNewer(_ key: Key, ts: HlcTimestamp) {
        if let prev = entries[key], prev.ts >= ts { return }
        entries[key] = Slot(ts: ts, value: nil, deleted: true)
    }

    func value(for key: Key) -> Value? {
        guard let slot = entries[key], !slot.deleted else { return nil }
        return slot.value
    }

    var activeValues: [Value] {
        entries.values.compactMap { $0.deleted ? nil : $0.value }
    }

    var activePairs: [(Key, Value)] {
        entries.compactMap { key, slot in
            guard !slot.deleted, let val = slot.value else { return nil }
            return (key, val)
        }
    }
}

/// Deterministic incremental CRDT/LWW materialized view for Swift extensions
/// (strictly RAM-only, discarded on lock).
public struct MergedVaultState: Sendable {
    private var folders = LwwTable<String, VaultItem>()
    private var files = LwwTable<String, VaultItem>()
    private var progress = LwwTable<String, ComicReadingProgress>()
    private var clips = LwwTable<String, String>()

    public init() {}

    public var items: [VaultItem] {
        var result = folders.activeValues
        for var file in files.activeValues {
            if let prog = progress.value(for: file.id) {
                file.comicProgress = prog
            }
            result.append(file)
        }
        return result
    }

    public var clipLabels: [String: String] {
        Dictionary(uniqueKeysWithValues: clips.activePairs)
    }

    public func item(byId id: String) -> VaultItem? {
        if let folder = folders.value(for: id) { return folder }
        guard var file = files.value(for: id) else { return nil }
        if let prog = progress.value(for: id) {
            file.comicProgress = prog
        }
        return file
    }

    /// Finds a deterministic active non-sidecar item whose encrypted
    /// `contentSha256` matches `sha256` (case-insensitive lowercase hex).
    /// Picks oldest `createdAt`, then lexicographical `id`.
    public func activeItem(matchingContentSha256 sha256: String) -> VaultItem? {
        let normalized = sha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return nil }
        var best: VaultItem?
        for item in files.activeValues where item.attachedToItemId == nil {
            guard item.contentSha256?.lowercased() == normalized else { continue }
            if let currentBest = best {
                if item.createdAt < currentBest.createdAt
                    || (item.createdAt == currentBest.createdAt && item.id < currentBest.id)
                {
                    best = item
                }
            } else {
                best = item
            }
        }
        if var found = best, let prog = progress.value(for: found.id) {
            found.comicProgress = prog
            return found
        }
        return best
    }

    /// Returns active non-sidecar legacy items missing `contentSha256` that match
    /// `sizeBytes`, sorted deterministically by `createdAt` then `id`.
    public func activeLegacyItems(matchingSizeBytes sizeBytes: Int64) -> [VaultItem] {
        files.activeValues
            .filter {
                $0.attachedToItemId == nil
                    && $0.contentSha256 == nil
                    && $0.sizeBytes == sizeBytes
            }
            .sorted { a, b in
                if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
                return a.id < b.id
            }
    }

    /// Incrementally applies a single strongly-typed CRDT operation in RAM.
    public mutating func apply(_ op: VaultMetaOp) {
        switch op.body {
        case .upsertFolder(let p):
            let createdMs = p.createdAtMs ?? op.ts.wallMs
            folders.putIfNewer(
                op.targetId,
                ts: op.ts,
                value: VaultItem(
                    id: op.targetId,
                    parentFolderId: p.parentFolderId,
                    kind: .folder,
                    name: p.name,
                    mimeType: "public.folder",
                    sizeBytes: 0,
                    createdAt: Date(timeIntervalSince1970: Double(createdMs) / 1000.0)
                )
            )
        case .deleteFolder:
            folders.deleteIfNewer(op.targetId, ts: op.ts)
        case .upsertItem(let p):
            let createdMs = p.createdAtMs ?? op.ts.wallMs
            files.putIfNewer(
                op.targetId,
                ts: op.ts,
                value: VaultItem(
                    id: op.targetId,
                    parentFolderId: p.parentFolderId,
                    kind: VaultItemKind(rawValue: p.kind) ?? .file,
                    name: p.name,
                    mimeType: p.mimeType,
                    sizeBytes: p.sizeBytes,
                    createdAt: Date(timeIntervalSince1970: Double(createdMs) / 1000.0),
                    width: p.width,
                    height: p.height,
                    durationSeconds: p.durationSeconds,
                    hasThumbnail: p.hasThumbnail ?? false,
                    hasTrickplay: p.hasTrickplay ?? false,
                    attachedToItemId: p.attachedToItemId,
                    contentSha256: p.contentSha256?.lowercased(),
                    exif: p.exif
                )
            )
        case .deleteItem:
            files.deleteIfNewer(op.targetId, ts: op.ts)
        case .upsertReadingProgress(let p):
            progress.putIfNewer(
                op.targetId,
                ts: op.ts,
                value: ComicReadingProgress(
                    pageIndex: p.pageIndex,
                    totalPages: p.totalPages,
                    readingDirection: p.readingDirection ?? "rtl",
                    layoutMode: p.layoutMode ?? "auto",
                    offsetFirstPage: p.offsetFirstPage ?? true,
                    updatedAt: Date(timeIntervalSince1970: Double(op.ts.wallMs) / 1000.0)
                )
            )
        case .upsertClipBookmark(let p):
            if p.deleted == true {
                clips.deleteIfNewer(op.targetId, ts: op.ts)
            } else {
                clips.putIfNewer(op.targetId, ts: op.ts, value: p.label)
            }
        case .upsertCollection, .deleteCollection, .setItemCollections,
             .upsertPageBookmark, .setWideSpreadOverride, .attachSubtitleTrack,
             .setManualOrder, .upsertMediaProgress, .unknown:
            break
        }
    }

    public static func merge(logs: [EncryptedMetadataLog]) -> MergedVaultState {
        var state = MergedVaultState()
        for op in logs.flatMap(\.ops).sorted(by: { $0.ts < $1.ts }) {
            state.apply(op)
        }
        return state
    }
}
