import Foundation
import TamalockCore

public struct AppleStagedImportDescriptor: Equatable, Sendable {
    public let path: String
    public let name: String
    public let kind: String
    public let mimeType: String
    public let assetId: String?
    public let width: Int?
    public let height: Int?
    public let durationSeconds: Double?
    public let thumbnailBytes: Data?
    public let deleteAfterImport: Bool

    public init(
        path: String,
        name: String,
        kind: String,
        mimeType: String,
        assetId: String? = nil,
        width: Int? = nil,
        height: Int? = nil,
        durationSeconds: Double? = nil,
        thumbnailBytes: Data? = nil,
        deleteAfterImport: Bool = true
    ) {
        self.path = path
        self.name = name
        self.kind = kind
        self.mimeType = mimeType
        self.assetId = assetId
        self.width = width
        self.height = height
        self.durationSeconds = durationSeconds
        self.thumbnailBytes = thumbnailBytes
        self.deleteAfterImport = deleteAfterImport
    }
}

/// Shared temporary-staging hygiene, share/export path validation, bundle source
/// authorization, import staging helpers, and unique filename deduplication for Apple Runners.
public enum AppleTempStagingGuard {
    public static let stagingPrefixes: [String] = [
        "tamalock_stage_",
        "tamalock_share_",
        "tamalock_export_",
        "tamalock_bundle_",
        "tamalock_comic_",
        "tamalock_share_stage",
        "tamalock_transfer_",
        "tamalock_drag_",
        "fp_fetch_",
    ]

    public static func purgeAllTempStaging(
        in tempDirectory: URL = FileManager.default.temporaryDirectory
    ) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: tempDirectory,
            includingPropertiesForKeys: nil
        ) else {
            return
        }
        for item in items where stagingPrefixes.contains(where: { item.lastPathComponent.hasPrefix($0) }) {
            try? fm.removeItem(at: item)
        }
    }

    public static func createProtectedStageDirectory(
        in tempDirectory: URL = FileManager.default.temporaryDirectory
    ) -> URL {
        let stageDir = tempDirectory
            .appendingPathComponent("tamalock_stage_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: stageDir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        var mutableDir = stageDir
        try? mutableDir.setResourceValues(rv)
        return stageDir
    }

    public static func makeImportTimestamp(date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        return formatter.string(from: date)
    }

    public static func sanitizeExtension(_ raw: String, fallback: String = "bin") -> String {
        let cleaned = raw.lowercased().filter { $0.isLetter || $0.isNumber }
        return cleaned.isEmpty ? fallback : cleaned
    }

    public static func makeSanitizedImportName(
        suggestedName: String?,
        sourceFileName: String?,
        ext: String,
        prefix: String,
        stamp: String
    ) -> String {
        let fallback = "\(prefix)_\(stamp).\(ext)"
        let cleanSuggested = suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate: String?
        if let cleanSuggested, !cleanSuggested.isEmpty {
            candidate = cleanSuggested
        } else if let sourceFileName, !sourceFileName.isEmpty {
            candidate = sourceFileName
        } else {
            candidate = nil
        }
        let sanitized = candidate.map { BundlePaths.sanitizeExportFilename($0, fallback: fallback) } ?? fallback
        if (sanitized as NSString).pathExtension.isEmpty {
            return "\(sanitized).\(ext)"
        }
        return sanitized
    }

    /// Validates that a bundle export destination is not a symlink and does not
    /// target the source bundle itself or a path inside it.
    public static func validateBundleExportDestination(
        sourceURL: URL,
        destURL: URL
    ) -> Bool {
        guard !BundlePaths.isSymbolicLink(destURL) else { return false }
        let srcStd = sourceURL.standardizedFileURL.resolvingSymlinksInPath().path
        let dstParentStd = destURL.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().path
        let dstEffective = (dstParentStd as NSString).appendingPathComponent(destURL.lastPathComponent)
        let dstStd = destURL.standardizedFileURL.resolvingSymlinksInPath().path
        return dstEffective != srcStd
            && !dstEffective.hasPrefix(srcStd + "/")
            && dstStd != srcStd
            && !dstStd.hasPrefix(srcStd + "/")
    }

    /// Extracts metadata and thumbnail for a staged local file, falling back to
    /// `ComicArchiveSession.extractArchiveCoverThumbnail` for `.cbr`/`.rar`/`.cb7`/`.7z`
    /// archives (whose third-party decoders live in `TamalockAppleBridge`, not `TamalockCore`).
    public static func extractStagedImport(
        url: URL,
        displayName: String,
        kind explicitKind: VaultItemKind? = nil,
        mimeType explicitMime: String? = nil,
        typeIdentifier: String? = nil,
        assetId: String? = nil,
        deleteAfterImport: Bool = true
    ) -> AppleStagedImportDescriptor {
        let inferred = MediaMetadataExtractor.inferKindAndMime(for: url, typeIdentifier: typeIdentifier)
        let kind = explicitKind ?? inferred.0
        let mime = explicitMime ?? inferred.1
        let maxThumb = kind == .comic ? 540 : 720
        let meta = MediaMetadataExtractor.extract(
            url: url,
            kind: kind,
            maxThumbnailPixelSize: maxThumb
        )

        var thumbnail = meta.thumbnail
        var width = meta.width
        var height = meta.height
        if kind == .comic, thumbnail == nil,
           let archiveCover = ComicArchiveSession.extractArchiveCoverThumbnail(
               from: url,
               maxPixelSize: maxThumb
           ) {
            thumbnail = archiveCover
            if width == nil || height == nil,
               let dims = ComicCoverExtractor.imageDimensions(from: archiveCover) {
                width = width ?? Int(dims.width)
                height = height ?? Int(dims.height)
            }
        }

        return AppleStagedImportDescriptor(
            path: url.path,
            name: displayName,
            kind: kind.rawValue,
            mimeType: mime,
            assetId: assetId,
            width: width,
            height: height,
            durationSeconds: meta.duration,
            thumbnailBytes: thumbnail,
            deleteAfterImport: deleteAfterImport
        )
    }

    public static func validatedShareCleanupURL(
        _ rawPath: String?,
        tempDirectory: URL = FileManager.default.temporaryDirectory
    ) -> URL? {
        guard let rawPath, !rawPath.isEmpty else { return nil }
        let candidate = URL(fileURLWithPath: rawPath).standardizedFileURL
        let vals = try? candidate.resourceValues(forKeys: [.isSymbolicLinkKey])
        guard vals?.isSymbolicLink != true else { return nil }
        let tmpStd = tempDirectory.standardizedFileURL.resolvingSymlinksInPath().path
        let parentStd = candidate.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().path
        guard parentStd == tmpStd, candidate.lastPathComponent.hasPrefix("tamalock_share_") else {
            return nil
        }
        return candidate
    }

    public static func validatedStagedShareURLs(
        paths: [String],
        cleanupURL: URL
    ) -> [URL] {
        let allowedParent = cleanupURL.standardizedFileURL.resolvingSymlinksInPath().path
        return paths.compactMap { raw -> URL? in
            let rawURL = URL(fileURLWithPath: raw).standardizedFileURL
            let vals = try? rawURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
            guard vals?.isSymbolicLink != true, vals?.isRegularFile == true else { return nil }
            let resolved = rawURL.resolvingSymlinksInPath()
            guard resolved.deletingLastPathComponent().path == allowedParent else { return nil }
            return resolved
        }
    }

    public static func isAuthorizedBundleSource(
        _ sourceURL: URL,
        appGroupId: String = VaultManager.appGroupIdentifier,
        allowedRoots: [URL]? = nil
    ) -> Bool {
        guard !BundlePaths.isSymbolicLink(sourceURL) else { return false }
        let std = sourceURL.standardizedFileURL.resolvingSymlinksInPath()
        guard std.pathExtension.lowercased() == "tamalock" else { return false }

        let roots: [URL]
        if let allowedRoots {
            roots = allowedRoots
        } else {
            let fm = FileManager.default
            var resolved: [URL] = []
            if let groupURL = fm.containerURL(forSecurityApplicationGroupIdentifier: appGroupId) {
                resolved.append(groupURL.appendingPathComponent("TamalockVault/Boxes", isDirectory: true))
            }
            if let appSupport = try? fm.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: false
            ) {
                resolved.append(appSupport.appendingPathComponent("TamalockVault/Boxes", isDirectory: true))
            }
            if let ubiq = fm.url(forUbiquityContainerIdentifier: nil) {
                resolved.append(ubiq.appendingPathComponent("Documents/TamalockVault/Boxes", isDirectory: true))
            }
            roots = resolved
        }

        return roots.contains { root in
            let r = root.standardizedFileURL.resolvingSymlinksInPath().path
            return std.path.hasPrefix(r + "/")
        }
    }

    public static func deduplicateFilename(
        _ rawName: String,
        fallback: String = "item",
        usedLowercased: inout Set<String>
    ) -> String {
        let base = BundlePaths.sanitizeExportFilename(rawName, fallback: fallback)
        var unique = base
        var suffix = 2
        while usedLowercased.contains(unique.lowercased()) {
            let ext = (base as NSString).pathExtension
            let stem = (base as NSString).deletingPathExtension
            unique = ext.isEmpty ? "\(stem) (\(suffix))" : "\(stem) (\(suffix)).\(ext)"
            suffix += 1
        }
        usedLowercased.insert(unique.lowercased())
        return unique
    }
}
