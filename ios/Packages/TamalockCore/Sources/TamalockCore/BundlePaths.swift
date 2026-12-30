import Darwin
import Foundation

/// Path-traversal-safe `.tamalock` v2 directory layout resolver and atomic file
/// writer using Apple `FileManager.replaceItemAt`.
public struct BundlePaths: @unchecked Sendable {
    let localBoxesRoot: URL
    let icloudBoxesRootProvider: () -> URL?
    private let fileManager = FileManager.default

    /// Validates an identifier for single-segment filename interpolation
    /// (`^[a-z0-9][a-z0-9\-_]{0,63}$`), rejecting `/`, `\`, `..`, and control chars.
    static func requireSafeId(_ raw: String, fieldName: String = "id") throws -> String {
        let canonical = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !canonical.isEmpty, canonical.count <= 64 else {
            throw TamalockError.invalidArgument("Invalid \(fieldName): \(raw)")
        }
        let bytes = Array(canonical.utf8)
        guard isAlphaNum(bytes[0]) else {
            throw TamalockError.invalidArgument("Invalid \(fieldName): \(raw)")
        }
        for b in bytes {
            guard isAlphaNum(b) || b == 0x2D || b == 0x5F else { // '-' or '_'
                throw TamalockError.invalidArgument("Unsafe \(fieldName): \(raw)")
            }
        }
        return canonical
    }

    private static func isAlphaNum(_ b: UInt8) -> Bool {
        (b >= 0x30 && b <= 0x39) || (b >= 0x61 && b <= 0x7A)
    }

    /// Sanitizes an untrusted vault filename for single-segment temp/export writes,
    /// blocking `/`, `\`, NUL/control characters, `.` / `..`, and empty names.
    public static func sanitizeExportFilename(_ raw: String, fallback: String = "item") -> String {
        let stripped = raw
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "\0", with: "")
            .unicodeScalars
            .filter { $0.value >= 0x20 && $0.value != 0x7F }
        var name = String(String.UnicodeScalarView(stripped))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix(".") {
            name.removeFirst()
        }
        if name.isEmpty || name == "." || name == ".." {
            name = fallback
        }
        if name.count > 200 {
            name = String(name.prefix(200))
        }
        return name
    }

    /// Sanitizes an untrusted file extension strictly to ASCII alphanumeric
    /// characters (`[A-Za-z0-9]`), lowercased, returning `fallback` when empty.
    public static func sanitizeFileExtension(_ raw: String, fallback: String = "bin") -> String {
        let cleanedBytes: [UInt8] = raw.utf8.compactMap { b in
            if b >= 0x41 && b <= 0x5A { return b + 0x20 } // A-Z -> a-z
            if (b >= 0x30 && b <= 0x39) || (b >= 0x61 && b <= 0x7A) { return b } // 0-9, a-z
            return nil
        }
        guard !cleanedBytes.isEmpty else { return fallback }
        return String(decoding: cleanedBytes, as: UTF8.self)
    }

    /// Resolves a sanitized filename inside `directory` and verifies strict containment.
    public static func safeChildURL(
        in directory: URL,
        filename: String,
        fallback: String = "item"
    ) throws -> URL {
        let safe = sanitizeExportFilename(filename, fallback: fallback)
        let dirStd = directory.standardizedFileURL.resolvingSymlinksInPath()
        let dest = dirStd.appendingPathComponent(safe, isDirectory: false).standardizedFileURL
        guard dest.deletingLastPathComponent().path == dirStd.path else {
            throw TamalockError.invalidArgument("Unsafe export destination path.")
        }
        return dest
    }

    /// Checks whether `url` is a symbolic link without following it.
    public static func isSymbolicLink(_ url: URL) -> Bool {
        let vals = try? url.resourceValues(forKeys: [.isSymbolicLinkKey])
        return vals?.isSymbolicLink == true
    }

    /// Reads a regular, non-symlink file strictly bounded to `maxBytes` using
    /// `open(O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)` + `fstat` (`S_IFREG`)
    /// + a bounded `read` loop up to `maxBytes + 1` bytes so oversized files,
    /// symlinks, FIFOs, and concurrent growth can never cause unbounded allocation.
    public static func readBoundedRegularFile(at url: URL, maxBytes: Int) throws -> Data {
        guard maxBytes >= 0 else {
            throw TamalockError.invalidArgument("maxBytes must be non-negative.")
        }
        let fd: Int32 = url.withUnsafeFileSystemRepresentation { cPath in
            guard let cPath else { return -1 }
            return Darwin.open(cPath, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        }
        if fd < 0 {
            let err = errno
            if err == ELOOP {
                throw TamalockError.corruptedContainer("Refusing to read symbolic link \(url.lastPathComponent).")
            }
            throw TamalockError.storageError("Failed to open \(url.lastPathComponent) (errno \(err)).")
        }
        defer { _ = Darwin.close(fd) }

        var st = stat()
        guard Darwin.fstat(fd, &st) == 0 else {
            throw TamalockError.storageError("Failed to stat \(url.lastPathComponent) (errno \(errno)).")
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            throw TamalockError.corruptedContainer("Expected regular file at \(url.lastPathComponent).")
        }
        guard st.st_size >= 0, st.st_size <= off_t(maxBytes) else {
            throw TamalockError.corruptedContainer(
                "File \(url.lastPathComponent) exceeds maximum allowed size (\(maxBytes) bytes)."
            )
        }

        var data = Data()
        data.reserveCapacity(min(Int(st.st_size), maxBytes))
        let chunkSize = 64 * 1024
        var buffer = [UInt8](repeating: 0, count: chunkSize)
        let limit = maxBytes + 1

        while data.count < limit {
            let toRead = min(chunkSize, limit - data.count)
            let bytesRead = buffer.withUnsafeMutableBytes { rawBuf -> ssize_t in
                guard let base = rawBuf.baseAddress else { return -1 }
                while true {
                    let r = Darwin.read(fd, base, toRead)
                    if r < 0 && errno == EINTR { continue }
                    return r
                }
            }
            if bytesRead < 0 {
                throw TamalockError.storageError("Failed reading \(url.lastPathComponent) (errno \(errno)).")
            }
            if bytesRead == 0 {
                break
            }
            data.append(buffer, count: bytesRead)
            if data.count > maxBytes {
                throw TamalockError.corruptedContainer(
                    "File \(url.lastPathComponent) exceeds maximum allowed size (\(maxBytes) bytes)."
                )
            }
        }
        return data
    }

    /// Copies an untrusted `.tamalock` bundle directory while rejecting all symlinks
    /// and permitting only the canonical `.tamalock` v2 layout (`manifest.tml` +
    /// `items/`, `thumbs/`, `subs/`, `meta/`).
    public static func copyBundleWithoutSymlinks(
        from sourceDir: URL,
        to destDir: URL,
        excludeFromBackup: Bool
    ) throws {
        let fm = FileManager.default
        guard !isSymbolicLink(sourceDir) else {
            throw TamalockError.corruptedContainer("Refusing to import symlinked bundle.")
        }
        let allowedDirs: Set<String> = ["items", "thumbs", "subs", "meta"]
        let stagingDir = destDir.deletingLastPathComponent()
            .appendingPathComponent(".import_\(UUID().uuidString).tmp", isDirectory: true)
        var succeeded = false
        defer {
            if !succeeded { try? fm.removeItem(at: stagingDir) }
        }

        try fm.createDirectory(
            at: stagingDir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let srcManifest = sourceDir.appendingPathComponent("manifest.tml")
        guard !isSymbolicLink(srcManifest), fm.fileExists(atPath: srcManifest.path) else {
            throw TamalockError.corruptedContainer("Missing or invalid manifest.tml.")
        }
        let dstManifest = stagingDir.appendingPathComponent("manifest.tml")
        let manifestData = try readBoundedRegularFile(
            at: srcManifest,
            maxBytes: VaultManifestV2.maxManifestBytes
        )
        try writeProtected(manifestData, to: dstManifest)

        for sub in allowedDirs {
            let srcSub = sourceDir.appendingPathComponent(sub, isDirectory: true)
            guard fm.fileExists(atPath: srcSub.path) else { continue }
            guard !isSymbolicLink(srcSub) else {
                throw TamalockError.corruptedContainer("Refusing to import symlinked subdirectory \(sub).")
            }
            let dstSub = stagingDir.appendingPathComponent(sub, isDirectory: true)
            try fm.createDirectory(
                at: dstSub,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let children = try fm.contentsOfDirectory(
                at: srcSub,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            )
            for child in children {
                let vals = try child.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                if vals.isSymbolicLink == true {
                    throw TamalockError.corruptedContainer("Refusing to import symlink inside bundle.")
                }
                guard vals.isRegularFile == true else { continue }
                let safeChild = try safeChildURL(in: dstSub, filename: child.lastPathComponent)
                try fm.copyItem(at: child, to: safeChild)
                applyFileProtection(to: safeChild)
            }
        }

        var mutable = stagingDir
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = excludeFromBackup
        try? mutable.setResourceValues(rv)
        try fm.moveItem(at: stagingDir, to: destDir)
        succeeded = true
    }

    public static func applyFileProtection(to url: URL) {
        var attrs: [FileAttributeKey: Any] = [.posixPermissions: 0o600]
        #if os(iOS)
        attrs[.protectionKey] = FileProtectionType.complete
        #endif
        try? FileManager.default.setAttributes(attrs, ofItemAtPath: url.path)
    }

    static func writeProtected(_ data: Data, to url: URL) throws {
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: [.atomic])
        #endif
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    func allSearchRoots() -> [URL] {
        var roots = [localBoxesRoot]
        if let icloud = icloudBoxesRootProvider() {
            roots.append(icloud)
        }
        return roots
    }

    func bundleDirectory(boxId: String, storageMode: StorageMode) throws -> URL {
        let safeBox = try Self.requireSafeId(boxId, fieldName: "boxId")
        let root: URL
        switch storageMode {
        case .local:
            root = localBoxesRoot
        case .icloud:
            guard let icloud = icloudBoxesRootProvider() else {
                throw TamalockError.icloudUnavailable
            }
            root = icloud
        }
        return root.appendingPathComponent("\(safeBox).tamalock", isDirectory: true)
    }

    func locateBundle(boxId: String) throws -> (URL, VaultManifestV2) {
        let safeBox = try Self.requireSafeId(boxId, fieldName: "boxId")
        for root in allSearchRoots() {
            let dir = root.appendingPathComponent("\(safeBox).tamalock", isDirectory: true)
            guard !Self.isSymbolicLink(dir) else { continue }
            let mf = manifestURL(boxDir: dir)
            if !Self.isSymbolicLink(mf), fileManager.fileExists(atPath: mf.path) {
                let manifestData = try Self.readBoundedRegularFile(
                    at: mf,
                    maxBytes: VaultManifestV2.maxManifestBytes
                )
                let manifest = try VaultManifestV2.decode(manifestData)
                guard manifest.boxId.lowercased() == safeBox else {
                    throw TamalockError.corruptedContainer("Manifest boxId does not match bundle directory.")
                }
                return (dir, manifest)
            }
        }
        throw TamalockError.boxNotFound(safeBox)
    }

    func manifestURL(boxDir: URL) -> URL {
        boxDir.appendingPathComponent("manifest.tml")
    }

    func itemBlobURL(boxDir: URL, itemId: String) throws -> URL {
        let safe = try Self.requireSafeId(itemId, fieldName: "itemId")
        return boxDir.appendingPathComponent("items/\(safe).tmi")
    }

    func thumbURL(boxDir: URL, itemId: String) throws -> URL {
        let safe = try Self.requireSafeId(itemId, fieldName: "itemId")
        return boxDir.appendingPathComponent("thumbs/\(safe).tmt")
    }

    func trickplayURL(boxDir: URL, itemId: String) throws -> URL {
        let safe = try Self.requireSafeId(itemId, fieldName: "itemId")
        return boxDir.appendingPathComponent("thumbs/\(safe).tpt")
    }

    func metaLogURL(boxDir: URL, deviceId: String) throws -> URL {
        let safe = try Self.requireSafeId(deviceId, fieldName: "deviceId")
        return boxDir.appendingPathComponent("meta/\(safe).tmm")
    }

    func ensureBundleSubdirectories(boxDir: URL, excludeFromBackup: Bool) throws {
        try ensureDirectoryExists(boxDir, excludeFromBackup: excludeFromBackup)
        for sub in ["items", "thumbs", "subs", "meta"] {
            try ensureDirectoryExists(
                boxDir.appendingPathComponent(sub, isDirectory: true),
                excludeFromBackup: excludeFromBackup
            )
        }
    }

    func ensureDirectoryExists(_ url: URL, excludeFromBackup: Bool) throws {
        if !fileManager.fileExists(atPath: url.path) {
            try fileManager.createDirectory(
                at: url,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        if excludeFromBackup {
            var mutableURL = url
            var resourceValues = URLResourceValues()
            resourceValues.isExcludedFromBackup = true
            try? mutableURL.setResourceValues(resourceValues)
        }
    }

    /// Atomically replaces `targetURL` without deleting the previous version
    /// first (`FileManager.replaceItemAt`), preventing manifest/log loss on crash.
    func writeAtomically(_ data: Data, to targetURL: URL) throws {
        try ensureDirectoryExists(targetURL.deletingLastPathComponent(), excludeFromBackup: false)
        let tmp = targetURL.appendingPathExtension("tmp.\(UUID().uuidString)")
        try Self.writeProtected(data, to: tmp)
        do {
            if fileManager.fileExists(atPath: targetURL.path) {
                _ = try fileManager.replaceItemAt(targetURL, withItemAt: tmp)
            } else {
                try fileManager.moveItem(at: tmp, to: targetURL)
            }
            Self.applyFileProtection(to: targetURL)
        } catch {
            try? fileManager.removeItem(at: tmp)
            throw error
        }
    }
}
