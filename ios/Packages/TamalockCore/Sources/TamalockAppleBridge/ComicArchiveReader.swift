import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import SWCompression
import TamalockCore
import UnrarKit

public struct ComicPageDescriptor: Codable, Equatable, Sendable {
    public let index: Int
    public let name: String
    public let width: Double?
    public let height: Double?

    public init(index: Int, name: String, width: Double? = nil, height: Double? = nil) {
        self.index = index
        self.name = name
        self.width = width
        self.height = height
    }
}

public struct ComicSessionManifest: Codable, Equatable, Sendable {
    public let sessionId: String
    public let title: String
    public let format: String
    public let pageCount: Int
    public let pages: [ComicPageDescriptor]

    public init(
        sessionId: String,
        title: String,
        format: String,
        pageCount: Int,
        pages: [ComicPageDescriptor]
    ) {
        self.sessionId = sessionId
        self.title = title
        self.format = format
        self.pageCount = pageCount
        self.pages = pages
    }
}

/// Decodes encrypted CBR/RAR and CB7/7z comic archives on demand in the main
/// Apple Runner process (keeps `SWCompression` and `UnrarKit` out of app extensions).
/// 7z stays 100% in memory; RAR uses an opaque 0600 ephemeral temp file zeroized and purged on close/error/lock.
public final class ComicArchiveSession: @unchecked Sendable {
    private enum Backing {
        case memoryImages(entries: [(name: String, data: Data)])
        case rar(archive: URKArchive, filenames: [String], tempFileURL: URL, tempDirURL: URL)
    }

    public let sessionId: String
    public let title: String
    public let format: String
    public let pages: [ComicPageDescriptor]

    private var backing: Backing
    private let lock = NSLock()
    private var closed = false

    private static let maxPageBytes = 32 * 1024 * 1024 // 32 MiB per page
    private static let maxSessionArchiveBytes = 256 * 1024 * 1024 // 256 MiB total
    private static let maxPageCount = 10_000
    private static let zeroChunkSize = 1024 * 1024

    public static func open(
        bytes: Data,
        fileExtension: String,
        title: String
    ) throws -> ComicArchiveSession {
        let ext = AppleTempStagingGuard.sanitizeExtension(
            fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ".")),
            fallback: ""
        )
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = trimmedTitle.isEmpty ? "Comic" : trimmedTitle
        let sessionId = UUID().uuidString.lowercased()

        guard !bytes.isEmpty, bytes.count <= maxSessionArchiveBytes else {
            throw TamalockError.corruptedContainer("Comic archive exceeds maximum safe size.")
        }

        switch ext {
        case "cb7", "7z":
            let entries = try extractSevenZipImages(from: bytes)
            let pages = buildDescriptors(from: entries)
            return ComicArchiveSession(
                sessionId: sessionId,
                title: resolvedTitle,
                format: ext.uppercased(),
                pages: pages,
                backing: .memoryImages(entries: entries)
            )

        case "cbr", "rar":
            let fm = FileManager.default
            let tempDir = fm.temporaryDirectory
                .appendingPathComponent("tamalock_comic_\(sessionId)", isDirectory: true)
            let tempFile = tempDir.appendingPathComponent("archive.\(ext)")
            do {
                try fm.createDirectory(
                    at: tempDir,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
                var rv = URLResourceValues()
                rv.isExcludedFromBackup = true
                var mutableDir = tempDir
                try? mutableDir.setResourceValues(rv)

                var attrs: [FileAttributeKey: Any] = [.posixPermissions: 0o600]
                #if os(iOS)
                attrs[.protectionKey] = FileProtectionType.complete
                #endif
                guard fm.createFile(atPath: tempFile.path, contents: bytes, attributes: attrs) else {
                    throw TamalockError.storageError("Failed to stage comic archive.")
                }
                BundlePaths.applyFileProtection(to: tempFile)

                let archive = try URKArchive(url: tempFile)
                let infos = try archive.listFileInfo()
                guard infos.count <= maxPageCount else {
                    throw TamalockError.corruptedContainer("RAR/CBR archive exceeds maximum entry count.")
                }
                // Enforce cumulative uncompressed cap across ALL entries (defends
                // against solid RAR archives with multi-GB non-image filler).
                var cumulativeUncomp: UInt64 = 0
                for info in infos where !info.isDirectory {
                    guard info.uncompressedSize >= 0 else {
                        throw TamalockError.corruptedContainer("Invalid negative RAR entry size.")
                    }
                    let (next, overflow) = cumulativeUncomp.addingReportingOverflow(UInt64(info.uncompressedSize))
                    if overflow || next > UInt64(maxSessionArchiveBytes) {
                        throw TamalockError.corruptedContainer("RAR/CBR archive exceeds maximum decompressed size.")
                    }
                    cumulativeUncomp = next
                }
                let safeNames = infos
                    .filter { info in
                        !info.isDirectory &&
                        info.uncompressedSize >= 0 &&
                        info.uncompressedSize <= Int64(maxPageBytes) &&
                        ComicCoverExtractor.isSupportedImagePath(info.filename)
                    }
                    .map(\.filename)
                    .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                let cappedNames = Array(safeNames.prefix(maxPageCount))
                let pages = cappedNames.enumerated().map { idx, name in
                    ComicPageDescriptor(
                        index: idx,
                        name: URL(fileURLWithPath: name).lastPathComponent
                    )
                }
                return ComicArchiveSession(
                    sessionId: sessionId,
                    title: resolvedTitle,
                    format: ext.uppercased(),
                    pages: pages,
                    backing: .rar(archive: archive, filenames: cappedNames, tempFileURL: tempFile, tempDirURL: tempDir)
                )
            } catch {
                zeroizeAndRemove(fileURL: tempFile, dirURL: tempDir)
                throw TamalockError.corruptedContainer("Failed to read RAR/CBR archive: \(error.localizedDescription)")
            }

        default:
            throw TamalockError.invalidArgument("Unsupported comic format: .\(ext)")
        }
    }

    private init(
        sessionId: String,
        title: String,
        format: String,
        pages: [ComicPageDescriptor],
        backing: Backing
    ) {
        self.sessionId = sessionId
        self.title = title
        self.format = format
        self.pages = pages
        self.backing = backing
    }

    deinit {
        close()
    }

    public var manifest: ComicSessionManifest {
        ComicSessionManifest(
            sessionId: sessionId,
            title: title,
            format: format,
            pageCount: pages.count,
            pages: pages
        )
    }

    public func pageData(at index: Int) throws -> Data {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else {
            throw TamalockError.boxLocked("comic")
        }
        guard index >= 0 && index < pages.count else {
            throw TamalockError.invalidArgument("Page index \(index) out of range.")
        }

        switch backing {
        case .memoryImages(let entries):
            return entries[index].data

        case .rar(let archive, let filenames, _, _):
            return try Self.extractRarEntryBounded(
                archive: archive,
                filename: filenames[index],
                maxBytes: Self.maxPageBytes
            )
        }
    }

    public func close() {
        lock.lock()
        defer { lock.unlock() }
        if closed { return }
        closed = true
        var previousBacking: Backing? = backing
        backing = .memoryImages(entries: [])
        if case .memoryImages(var entries) = previousBacking {
            previousBacking = nil
            for i in entries.indices {
                CryptoPrimitives.secureZero(&entries[i].data)
            }
            entries.removeAll(keepingCapacity: false)
        } else if case .rar(_, _, let tempFile, let tempDir) = previousBacking {
            previousBacking = nil
            Self.zeroizeAndRemove(fileURL: tempFile, dirURL: tempDir)
        }
    }

    private static func zeroizeAndRemove(fileURL: URL, dirURL: URL) {
        let fm = FileManager.default
        if fm.fileExists(atPath: fileURL.path),
           let handle = try? FileHandle(forUpdating: fileURL) {
            let fileSize = (try? handle.seekToEnd()) ?? 0
            try? handle.seek(toOffset: 0)
            let zeros = Data(count: zeroChunkSize)
            var remaining = fileSize
            while remaining > 0 {
                let toWrite = Int(min(remaining, UInt64(zeroChunkSize)))
                do {
                    if toWrite == zeroChunkSize {
                        try handle.write(contentsOf: zeros)
                    } else {
                        try handle.write(contentsOf: zeros.prefix(toWrite))
                    }
                } catch {
                    break
                }
                remaining -= UInt64(toWrite)
            }
            try? handle.close()
        }
        try? fm.removeItem(at: dirURL)
    }

    // MARK: - Archive Cover Thumbnail Helper for Runner Staging

    /// Extracts a resized cover JPEG from page 0 of a local CB7/7z, CBR/RAR,
    /// CBZ/ZIP, or PDF archive. Extension targets call `ComicCoverExtractor` directly.
    public static func extractArchiveCoverThumbnail(from fileURL: URL, maxPixelSize: Int = 540) -> Data? {
        let ext = fileURL.pathExtension.lowercased()
        let maxDecompressed = ComicCoverExtractor.maxThumbnailDecompressedBytes
        switch ext {
        case "cbz", "zip", "pdf":
            return ComicCoverExtractor.extractCoverThumbnail(from: fileURL, maxPixelSize: maxPixelSize)

        case "cb7", "7z":
            let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size > 0, size <= 4 * 1024 * 1024,
                  let data = try? Data(contentsOf: fileURL),
                  let infos = try? SevenZipContainer.info(container: data) else { return nil }
            var totalDeclared: UInt64 = 0
            for info in infos {
                let rawSize = info.size ?? 0
                guard rawSize >= 0 else { return nil }
                let (next, overflow) = totalDeclared.addingReportingOverflow(UInt64(rawSize))
                if overflow || next > UInt64(maxDecompressed) { return nil }
                totalDeclared = next
            }
            guard totalDeclared > 0,
                  let entries = try? extractSevenZipImages(from: data, maxTotalBytes: maxDecompressed),
                  let first = entries.first else { return nil }
            return ComicCoverExtractor.resizeImageToJPEG(first.data, maxPixelSize: maxPixelSize)

        case "cbr", "rar":
            guard let archive = try? URKArchive(url: fileURL),
                  let infos = try? archive.listFileInfo(),
                  infos.count <= maxPageCount else { return nil }
            var totalUncomp: UInt64 = 0
            for info in infos where !info.isDirectory {
                guard info.uncompressedSize >= 0 else { return nil }
                let (next, overflow) = totalUncomp.addingReportingOverflow(UInt64(info.uncompressedSize))
                if overflow || next > UInt64(maxDecompressed) { return nil }
                totalUncomp = next
            }
            let sorted = infos
                .filter {
                    !$0.isDirectory
                        && $0.uncompressedSize >= 0
                        && $0.uncompressedSize <= Int64(maxDecompressed)
                        && ComicCoverExtractor.isSupportedImagePath($0.filename)
                }
                .map(\.filename)
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            guard let firstName = sorted.first,
                  let data = try? extractRarEntryBounded(
                    archive: archive,
                    filename: firstName,
                    maxBytes: maxDecompressed
                  ) else { return nil }
            return ComicCoverExtractor.resizeImageToJPEG(data, maxPixelSize: maxPixelSize)

        default:
            return nil
        }
    }

    private static func extractRarEntryBounded(
        archive: URKArchive,
        filename: String,
        maxBytes: Int
    ) throws -> Data {
        var out = Data()
        var exceeded = false
        let progress = Progress(totalUnitCount: Int64(maxBytes))
        let prevProgress = archive.progress
        archive.progress = progress
        defer { archive.progress = prevProgress }

        do {
            try archive.extractBufferedData(fromFile: filename) { chunk, _ in
                if exceeded { return }
                if out.count + chunk.count > maxBytes {
                    exceeded = true
                    progress.cancel()
                    return
                }
                out.append(chunk)
            }
        } catch {
            if exceeded {
                throw TamalockError.corruptedContainer("RAR entry exceeds maximum safe size.")
            }
            throw error
        }
        if exceeded {
            throw TamalockError.corruptedContainer("RAR entry exceeds maximum safe size.")
        }
        return out
    }

    private static func extractSevenZipImages(
        from data: Data,
        maxTotalBytes: Int = maxSessionArchiveBytes
    ) throws -> [(name: String, data: Data)] {
        let infos: [SevenZipEntryInfo]
        do {
            infos = try SevenZipContainer.info(container: data)
        } catch {
            throw TamalockError.corruptedContainer("Invalid 7z/CB7 archive: \(error.localizedDescription)")
        }
        guard infos.count <= maxPageCount else {
            throw TamalockError.corruptedContainer("7z/CB7 archive exceeds maximum entry count.")
        }
        var declaredTotal: UInt64 = 0
        for info in infos where info.type == .regular {
            let rawSz = info.size ?? 0
            guard rawSz >= 0 else {
                throw TamalockError.corruptedContainer("7z/CB7 entry has invalid negative size.")
            }
            let sz = UInt64(rawSz)
            guard sz <= UInt64(maxPageBytes) else {
                throw TamalockError.corruptedContainer("7z/CB7 entry exceeds maximum safe size.")
            }
            let (next, overflow) = declaredTotal.addingReportingOverflow(sz)
            if overflow || next > UInt64(maxTotalBytes) {
                throw TamalockError.corruptedContainer("7z/CB7 archive exceeds maximum decompressed size.")
            }
            declaredTotal = next
        }

        let container: [SevenZipEntry]
        do {
            container = try SevenZipContainer.open(container: data)
        } catch {
            throw TamalockError.corruptedContainer("Invalid 7z/CB7 archive: \(error.localizedDescription)")
        }
        var runningTotal = 0
        var out: [(String, Data)] = []
        for entry in container {
            guard entry.info.type == .regular,
                  ComicCoverExtractor.isSupportedImagePath(entry.info.name),
                  let bytes = entry.data, !bytes.isEmpty else { continue }
            guard bytes.count <= maxPageBytes, runningTotal + bytes.count <= maxTotalBytes else {
                throw TamalockError.corruptedContainer("7z/CB7 archive exceeded safe memory budget.")
            }
            runningTotal += bytes.count
            out.append((entry.info.name, bytes))
        }
        return out.sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }

    private static func buildDescriptors(from entries: [(name: String, data: Data)]) -> [ComicPageDescriptor] {
        entries.enumerated().map { idx, entry in
            let dims = ComicCoverExtractor.imageDimensions(from: entry.data)
            return ComicPageDescriptor(
                index: idx,
                name: URL(fileURLWithPath: entry.name).lastPathComponent,
                width: dims?.width,
                height: dims?.height
            )
        }
    }
}

/// Thread-safe registry of open comic reading sessions with lock-epoch
/// invalidation (mirrors `PdfSessionStore`: fail-closed on any box/global lock).
public final class ComicSessionRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var sessions: [String: ComicArchiveSession] = [:]
    private var lockEpoch: UInt64 = 0

    public init() {}

    public var currentLockEpoch: UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return lockEpoch
    }

    public var activeSessionCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return sessions.count
    }

    public func openSession(
        bytes: Data,
        fileExtension: String,
        title: String,
        expectedEpoch: UInt64? = nil
    ) throws -> ComicSessionManifest {
        lock.lock()
        let startEpoch = expectedEpoch ?? lockEpoch
        if lockEpoch != startEpoch {
            lock.unlock()
            throw TamalockError.boxLocked("comic")
        }
        lock.unlock()

        let session = try ComicArchiveSession.open(
            bytes: bytes,
            fileExtension: fileExtension,
            title: title
        )
        lock.lock()
        guard lockEpoch == startEpoch else {
            lock.unlock()
            session.close()
            throw TamalockError.boxLocked("comic")
        }
        sessions[session.sessionId] = session
        lock.unlock()
        return session.manifest
    }

    public func pageData(sessionId: String, pageIndex: Int) throws -> Data {
        lock.lock()
        let session = sessions[sessionId]
        lock.unlock()
        guard let session else {
            throw TamalockError.itemNotFound("Comic session \(sessionId)")
        }
        return try session.pageData(at: pageIndex)
    }

    public func closeSession(_ sessionId: String) {
        lock.lock()
        let session = sessions.removeValue(forKey: sessionId)
        lock.unlock()
        session?.close()
    }

    public func closeAll() {
        lock.lock()
        lockEpoch &+= 1
        let all = Array(sessions.values)
        sessions.removeAll()
        lock.unlock()
        for s in all { s.close() }
    }
}
