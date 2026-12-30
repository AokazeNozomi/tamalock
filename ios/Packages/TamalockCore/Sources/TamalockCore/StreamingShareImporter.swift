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
    public static let maxInMemoryFallbackBytes = 16 * 1024 * 1024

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
        try? FileManager.default.removeItem(at: defaultStageDirectory())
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

            guard let source = try await prepareSource(from: provider, fallbackName: fallbackName) else {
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

    internal static func stagePlainText(
        _ text: String,
        suggestedName: String,
        in stageDir: URL
    ) throws -> PreparedSource {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw TamalockError.invalidArgument("Shared text is empty.")
        }
        let data = Data(text.utf8)
        guard data.count <= maxInMemoryFallbackBytes else {
            throw TamalockError.invalidArgument("Shared text exceeds maximum in-memory size.")
        }
        try ensureStageDirectory(stageDir)
        let baseName = BundlePaths.sanitizeExportFilename(suggestedName, fallback: "shared_note")
        let stem = baseName.lowercased().hasSuffix(".txt")
            ? String(baseName.dropLast(4))
            : baseName
        let finalStem = stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "shared_note"
            : stem
        let finalName = "\(finalStem).txt"
        let stagedURL = stageDir.appendingPathComponent("\(UUID().uuidString).txt")
        try BundlePaths.writeProtected(data, to: stagedURL)
        return PreparedSource(
            url: stagedURL,
            filename: finalName,
            mimeType: "text/plain",
            kind: .file,
            shouldDeleteSource: true
        )
    }

    private static func defaultStageDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("tamalock_share_stage", isDirectory: true)
    }

    private static func ensureStageDirectory(_ stageDir: URL) throws {
        try FileManager.default.createDirectory(
            at: stageDir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        var mutableStage = stageDir
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? mutableStage.setResourceValues(rv)
    }

    private static func prepareSource(
        from provider: NSItemProvider,
        fallbackName: String
    ) async throws -> PreparedSource? {
        let mediaOrFileTypes: [UTType] = [.movie, .image, .audio, .pdf, .zip, .archive]
        if let fileType = mediaOrFileTypes.first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) }) {
            return try await loadFileOrData(from: provider, type: fileType, fallbackName: fallbackName)
        }

        let registeredTypes = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        // Never pass UTType.fileURL to loadFileRepresentation: Apple writes the
        // literal "file:///..." URL string instead of the file's contents.
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            if let contentType = registeredTypes.first(where: { !$0.conforms(to: .url) }) {
                return try await loadFileOrData(from: provider, type: contentType, fallbackName: fallbackName)
            }
            return try await loadFileURLSource(from: provider, fallbackName: fallbackName)
        }

        if let concreteDataType = registeredTypes.first(where: {
            $0.conforms(to: .data) && !$0.conforms(to: .plainText) && !$0.conforms(to: .url)
        }) {
            return try await loadFileOrData(from: provider, type: concreteDataType, fallbackName: fallbackName)
        }

        let stageDir = defaultStageDirectory()
        // Never fetch web URLs over the network; persist non-file URL strings offline as notes.
        var handledTextOrUrl = false
        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            handledTextOrUrl = true
            if let urlString = try await loadUrlString(from: provider) {
                let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    if let parsed = URL(string: trimmed), parsed.isFileURL {
                        return nil
                    }
                    return try stagePlainText(trimmed, suggestedName: fallbackName, in: stageDir)
                }
            }
        }

        if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            handledTextOrUrl = true
            if let text = try await loadPlainTextString(from: provider),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return try stagePlainText(text, suggestedName: fallbackName, in: stageDir)
            }
        }

        if handledTextOrUrl {
            return nil
        }

        if let fallbackType = registeredTypes.first(where: {
            !$0.conforms(to: .url) && !$0.conforms(to: .plainText)
        }) {
            return try await loadFileOrData(from: provider, type: fallbackType, fallbackName: fallbackName)
        }
        return nil
    }

    private enum FileLoadOutcome {
        case loaded(PreparedSource)
        case unavailable
    }

    private static func loadFileOrData(
        from provider: NSItemProvider,
        type: UTType,
        fallbackName: String
    ) async throws -> PreparedSource? {
        switch try await loadFileRepresentation(
            from: provider,
            type: type,
            fallbackName: fallbackName
        ) {
        case .loaded(let streamed):
            return streamed
        case .unavailable:
            // Never fall back to loadDataRepresentation for UTType.fileURL:
            // it yields the UTF-8 "file:///..." path string instead of file bytes.
            guard type != .fileURL else { return nil }
            return try await loadDataRepresentationFallback(
                from: provider,
                type: type,
                fallbackName: fallbackName
            )
        }
    }

    private static func loadFileRepresentation(
        from provider: NSItemProvider,
        type chosenType: UTType,
        fallbackName: String
    ) async throws -> FileLoadOutcome {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: chosenType.identifier) { tempURL, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let tempURL else {
                    continuation.resume(returning: .unavailable)
                    return
                }

                // Verify the shared source is a regular non-symlink file before staging.
                let vals = try? tempURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard vals?.isSymbolicLink != true, vals?.isRegularFile == true else {
                    continuation.resume(
                        throwing: TamalockError.corruptedContainer(
                            "Refusing to import symlinked or non-regular attachment."
                        )
                    )
                    return
                }

                // `loadFileRepresentation` deletes `tempURL` when this closure returns,
                // so copy into our own protected staging directory before resuming.
                let stageDir = defaultStageDirectory()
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
                    try ensureStageDirectory(stageDir)
                    try FileManager.default.copyItem(at: tempURL, to: stagedURL)
                    BundlePaths.applyFileProtection(to: stagedURL)
                    let (kind, mime) = inferKindAndMime(for: stagedURL, typeIdentifier: chosenType.identifier)
                    continuation.resume(returning: .loaded(PreparedSource(
                        url: stagedURL,
                        filename: finalName,
                        mimeType: mime,
                        kind: kind,
                        shouldDeleteSource: true
                    )))
                } catch {
                    try? FileManager.default.removeItem(at: stagedURL)
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    internal static func loadDataRepresentationFallback(
        from provider: NSItemProvider,
        type chosenType: UTType,
        fallbackName: String
    ) async throws -> PreparedSource? {
        let data: Data? = try await withCheckedThrowingContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: chosenType.identifier) { data, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: data)
            }
        }
        guard let data, !data.isEmpty else { return nil }
        guard data.count <= maxInMemoryFallbackBytes else {
            throw TamalockError.invalidArgument("Shared attachment exceeds maximum in-memory size.")
        }

        let stageDir = defaultStageDirectory()
        try ensureStageDirectory(stageDir)
        let ext = sanitizeExtension(chosenType.preferredFilenameExtension ?? "bin", fallback: "bin")
        let baseName = BundlePaths.sanitizeExportFilename(fallbackName, fallback: "Item")
        let finalName = baseName.contains(".") ? baseName : "\(baseName).\(ext)"
        let stagedURL = stageDir.appendingPathComponent("\(UUID().uuidString).\(ext)")
        try BundlePaths.writeProtected(data, to: stagedURL)
        let (kind, mime) = inferKindAndMime(for: stagedURL, typeIdentifier: chosenType.identifier)
        return PreparedSource(
            url: stagedURL,
            filename: finalName,
            mimeType: mime,
            kind: kind,
            shouldDeleteSource: true
        )
    }

    private static func loadFileURLSource(
        from provider: NSItemProvider,
        fallbackName: String
    ) async throws -> PreparedSource? {
        let item: NSSecureCoding? = try await withCheckedThrowingContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: item)
            }
        }
        let resolvedURL: URL?
        if let url = item as? URL {
            resolvedURL = url
        } else if let data = item as? Data {
            guard data.count <= maxInMemoryFallbackBytes else {
                throw TamalockError.invalidArgument("Shared file URL exceeds maximum in-memory size.")
            }
            if let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !str.isEmpty {
                resolvedURL = URL(string: str)
            } else {
                resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
            }
        } else if let str = item as? String {
            resolvedURL = URL(string: str.trimmingCharacters(in: .whitespacesAndNewlines))
        } else {
            resolvedURL = nil
        }

        guard let url = resolvedURL, url.isFileURL else {
            return nil
        }
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }

        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        let vals = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard vals?.isSymbolicLink != true, vals?.isRegularFile == true else {
            throw TamalockError.corruptedContainer(
                "Refusing to import symlinked or non-regular attachment."
            )
        }

        let stageDir = defaultStageDirectory()
        try ensureStageDirectory(stageDir)
        let rawName = url.lastPathComponent.isEmpty ? fallbackName : url.lastPathComponent
        let ext = sanitizeExtension(url.pathExtension, fallback: "bin")
        let finalName = rawName.contains(".") ? rawName : "\(rawName).\(ext)"
        let stagedURL = stageDir.appendingPathComponent("\(UUID().uuidString).\(ext)")
        do {
            try FileManager.default.copyItem(at: url, to: stagedURL)
            BundlePaths.applyFileProtection(to: stagedURL)
            let (kind, mime) = inferKindAndMime(for: stagedURL, typeIdentifier: nil)
            return PreparedSource(
                url: stagedURL,
                filename: finalName,
                mimeType: mime,
                kind: kind,
                shouldDeleteSource: true
            )
        } catch {
            try? FileManager.default.removeItem(at: stagedURL)
            throw error
        }
    }

    private static func loadUrlString(from provider: NSItemProvider) async throws -> String? {
        let item: NSSecureCoding? = try await withCheckedThrowingContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: item)
            }
        }
        if let url = item as? URL {
            return url.absoluteString
        }
        if let data = item as? Data {
            guard data.count <= maxInMemoryFallbackBytes else {
                throw TamalockError.invalidArgument("Shared URL exceeds maximum in-memory size.")
            }
            if let decoded = String(data: data, encoding: .utf8) {
                let trimmed = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            }
            if let url = URL(dataRepresentation: data, relativeTo: nil) {
                let candidate = url.absoluteString
                let unescaped = candidate.removingPercentEncoding ?? candidate
                return unescaped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : candidate
            }
            return nil
        }
        if let string = item as? String {
            return string
        }
        return nil
    }

    private static func loadPlainTextString(from provider: NSItemProvider) async throws -> String? {
        if let data = try? await loadPlainTextData(from: provider) {
            guard data.count <= maxInMemoryFallbackBytes else {
                throw TamalockError.invalidArgument("Shared text exceeds maximum in-memory size.")
            }
            if let decoded = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) {
                return decoded
            }
        }
        let item: NSSecureCoding? = try await withCheckedThrowingContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: item)
            }
        }
        if let string = item as? String {
            return string
        }
        if let data = item as? Data {
            guard data.count <= maxInMemoryFallbackBytes else {
                throw TamalockError.invalidArgument("Shared text exceeds maximum in-memory size.")
            }
            return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16)
        }
        return nil
    }

    private static func loadPlainTextData(from provider: NSItemProvider) async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: UTType.plainText.identifier) { data, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: data)
            }
        }
    }
}
