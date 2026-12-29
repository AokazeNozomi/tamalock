import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Memory-capped (`<25 MB` RAM) streaming attachment importer for iOS & macOS
/// Share Extensions:
/// - Streams files directly through `VaultManager.importFile` (`ChunkedCipherV2` 64 KiB chunks)
/// - Downsamples thumbnails via `ImageIO` (`CGImageSourceCreateThumbnailAtIndex`) inside
///   an `autoreleasepool` without ever decoding full-resolution images into RAM
/// - Cleans up ephemeral staging files immediately after encryption completes
public enum StreamingShareImporter {
    public struct ImportProgress: Sendable {
        public let completed: Int
        public let total: Int
        public let currentName: String
    }

    public struct PreparedSource: Sendable {
        public let url: URL
        public let filename: String
        public let mimeType: String
        public let kind: VaultItemKind
        public let shouldDeleteSource: Bool
    }

    /// Purges any orphaned plaintext staging files left behind by a prior
    /// Share Extension run (e.g., if terminated by the 25 MB memory limit).
    public static func purgeStagingDirectory() {
        let stageDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tamalock_share_stage", isDirectory: true)
        try? FileManager.default.removeItem(at: stageDir)
    }

    /// Encrypts an array of `NSItemProvider` attachments sequentially into `boxId`
    /// while keeping peak memory safely below extension limits (`<25 MB`).
    public static func importProviders(
        _ providers: [NSItemProvider],
        into boxId: String,
        parentFolderId: String?,
        vault: VaultManager,
        isAuthorized: (@Sendable () -> Bool)? = nil,
        onProgress: @escaping @Sendable (ImportProgress) -> Void
    ) async throws -> Int {
        purgeStagingDirectory()
        defer { purgeStagingDirectory() }
        var imported = 0
        let total = providers.count

        for (index, provider) in providers.enumerated() {
            if let isAuthorized, !isAuthorized() {
                vault.lockBox(boxId: boxId)
                throw TamalockError.boxLocked(boxId)
            }

            let fallbackName = provider.suggestedName ?? "Item_\(index + 1)"
            onProgress(ImportProgress(completed: index, total: total, currentName: fallbackName))

            guard let source = try await loadFileRepresentation(from: provider, fallbackName: fallbackName) else {
                continue
            }

            defer {
                if source.shouldDeleteSource {
                    try? FileManager.default.removeItem(at: source.url)
                }
            }

            if let isAuthorized, !isAuthorized() {
                vault.lockBox(boxId: boxId)
                throw TamalockError.boxLocked(boxId)
            }

            try autoreleasepool {
                let meta = extractBoundedMetadata(for: source.url, kind: source.kind)
                if let isAuthorized, !isAuthorized() {
                    vault.lockBox(boxId: boxId)
                    throw TamalockError.boxLocked(boxId)
                }
                _ = try vault.importFile(
                    into: boxId,
                    sourceURL: source.url,
                    originalName: source.filename,
                    kind: source.kind,
                    mimeType: source.mimeType,
                    parentFolderId: parentFolderId,
                    thumbnailData: meta.thumbnailData,
                    width: meta.width,
                    height: meta.height,
                    durationSeconds: meta.durationSeconds
                )
            }

            imported += 1
            onProgress(ImportProgress(completed: imported, total: total, currentName: source.filename))
        }

        return imported
    }

    /// Extracts downsampled JPEG thumbnail + dimensions/duration using the single
    /// shared `MediaMetadataExtractor` without decoding full bitmaps into RAM.
    public static func extractBoundedMetadata(
        for url: URL,
        kind: VaultItemKind,
        maxThumbnailDimension: Int = 420
    ) -> (thumbnailData: Data?, width: Int?, height: Int?, durationSeconds: Double?) {
        let meta = MediaMetadataExtractor.extract(
            url: url,
            kind: kind,
            maxThumbnailPixelSize: maxThumbnailDimension
        )
        return (meta.thumbnail, meta.width, meta.height, meta.duration)
    }

    public static func inferKindAndMime(for url: URL, typeIdentifier: String?) -> (VaultItemKind, String) {
        MediaMetadataExtractor.inferKindAndMime(for: url, typeIdentifier: typeIdentifier)
    }

    /// Sanitizes an untrusted attachment file extension strictly to ASCII
    /// alphanumeric characters (`[A-Za-z0-9]`), lowercased, with fallback.
    public static func sanitizeExtension(_ raw: String, fallback: String = "bin") -> String {
        BundlePaths.sanitizeFileExtension(raw, fallback: fallback)
    }

    private static func loadFileRepresentation(
        from provider: NSItemProvider,
        fallbackName: String
    ) async throws -> PreparedSource? {
        let preferredTypes: [UTType] = [.movie, .image, .audio, .pdf, .item, .data]
        let chosenType = preferredTypes.first { provider.hasItemConformingToTypeIdentifier($0.identifier) }
            ?? provider.registeredTypeIdentifiers.first.flatMap { UTType($0) }
            ?? .data

        return try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: chosenType.identifier) { tempURL, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let tempURL else {
                    continuation.resume(returning: nil)
                    return
                }

                // Verify the shared source is a regular non-symlink file before staging.
                let vals = try? tempURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard vals?.isSymbolicLink != true, vals?.isRegularFile == true else {
                    continuation.resume(returning: nil)
                    return
                }

                // `loadFileRepresentation` deletes `tempURL` when this closure returns,
                // so copy into our own protected staging directory before resuming.
                let stageDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("tamalock_share_stage", isDirectory: true)
                try? FileManager.default.createDirectory(
                    at: stageDir,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
                var mutableStage = stageDir
                var rv = URLResourceValues()
                rv.isExcludedFromBackup = true
                try? mutableStage.setResourceValues(rv)

                let rawName = tempURL.lastPathComponent.isEmpty ? fallbackName : tempURL.lastPathComponent
                let ext = sanitizeExtension(
                    tempURL.pathExtension.isEmpty
                        ? (chosenType.preferredFilenameExtension ?? "bin")
                        : tempURL.pathExtension,
                    fallback: "bin"
                )
                let finalName = rawName.contains(".") ? rawName : "\(rawName).\(ext)"
                let stagedURL = stageDir.appendingPathComponent("\(UUID().uuidString).\(ext)")

                do {
                    try FileManager.default.copyItem(at: tempURL, to: stagedURL)
                    BundlePaths.applyFileProtection(to: stagedURL)
                    let (kind, mime) = inferKindAndMime(for: stagedURL, typeIdentifier: chosenType.identifier)
                    continuation.resume(returning: PreparedSource(
                        url: stagedURL,
                        filename: finalName,
                        mimeType: mime,
                        kind: kind,
                        shouldDeleteSource: true
                    ))
                } catch {
                    try? FileManager.default.removeItem(at: stagedURL)
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
