import Foundation
import TamalockCore

/// Shared temporary-staging hygiene, share/export path validation, bundle source
/// authorization, and unique filename deduplication helpers for Apple Runners.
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
