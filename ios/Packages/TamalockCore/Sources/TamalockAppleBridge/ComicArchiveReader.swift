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

public struct ComicChapterDescriptor: Codable, Equatable, Sendable {
    public let title: String
    public let startPageIndex: Int

    public init(title: String, startPageIndex: Int) {
        self.title = title
        self.startPageIndex = startPageIndex
    }
}

public struct ComicSessionManifest: Codable, Equatable, Sendable {
    public let sessionId: String
    public let title: String
    public let format: String
    public let pageCount: Int
    public let pages: [ComicPageDescriptor]
    public let chapters: [ComicChapterDescriptor]

    public init(
        sessionId: String,
        title: String,
        format: String,
        pageCount: Int,
        pages: [ComicPageDescriptor],
        chapters: [ComicChapterDescriptor] = []
    ) {
        self.sessionId = sessionId
        self.title = title
        self.format = format
        self.pageCount = pageCount
        self.pages = pages
        self.chapters = chapters
    }
}

/// Decodes encrypted CBR/RAR and CB7/7z comic archives on demand in the main
/// Apple Runner process (keeps `SWCompression` and `UnrarKit` out of app extensions).
/// 7z stays 100% in memory; RAR uses an ephemeral temp file purged on close.
public final class ComicArchiveSession: @unchecked Sendable {
    private enum Backing {
        case memoryImages(entries: [(name: String, data: Data)])
        case rar(archive: URKArchive, filenames: [String], tempFileURL: URL)
    }

    public let sessionId: String
    public let boxId: String
    public let itemId: String
    public let title: String
    public let format: String
    public let pages: [ComicPageDescriptor]

    private var backing: Backing
    private let lock = NSLock()
    private var closed = false

    private static let maxPageBytes = 32 * 1024 * 1024 // 32 MiB per page
    private static let maxSessionArchiveBytes = 256 * 1024 * 1024 // 256 MiB total
    private static let maxPageCount = 10_000

    public static func open(
        vault: VaultManager,
        boxId: String,
        itemId: String,
        fileName: String
    ) throws -> ComicArchiveSession {
        let url = URL(fileURLWithPath: fileName)
        let ext = url.pathExtension.lowercased()
        let stem = url.deletingPathExtension().lastPathComponent
        let title = stem.isEmpty ? fileName : stem
        let sessionId = UUID().uuidString.lowercased()

        switch ext {
        case "cb7", "7z":
            let header = try vault.readItemHeader(boxId: boxId, itemId: itemId)
            guard header.plaintextSize <= UInt64(maxSessionArchiveBytes) else {
                throw TamalockError.corruptedContainer("Comic archive exceeds maximum safe size.")
            }
            let data = try vault.readItemData(boxId: boxId, itemId: itemId)
            let entries = try extractSevenZipImages(from: data)
            let pages = buildDescriptors(from: entries)
            return ComicArchiveSession(
                sessionId: sessionId,
                boxId: boxId,
                itemId: itemId,
                title: title,
                format: ext.uppercased(),
                pages: pages,
                backing: .memoryImages(entries: entries)
            )

        case "cbr", "rar":
            let header = try vault.readItemHeader(boxId: boxId, itemId: itemId)
            guard header.plaintextSize <= UInt64(maxSessionArchiveBytes) else {
                throw TamalockError.corruptedContainer("RAR/CBR archive exceeds maximum safe size.")
            }
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("tamalock_comic_\(sessionId)", isDirectory: true)
            // Use an opaque temp filename so plaintext item names never touch disk.
            let tempFile = try vault.exportItemToOpaqueTempFile(
                boxId: boxId,
                itemId: itemId,
                in: tempDir,
                fileExtension: ext
            )
            do {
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
                    boxId: boxId,
                    itemId: itemId,
                    title: title,
                    format: ext.uppercased(),
                    pages: pages,
                    backing: .rar(archive: archive, filenames: cappedNames, tempFileURL: tempDir)
                )
            } catch {
                try? FileManager.default.removeItem(at: tempDir)
                throw TamalockError.corruptedContainer("Failed to read RAR/CBR archive: \(error.localizedDescription)")
            }

        default:
            throw TamalockError.invalidArgument("Unsupported comic format: .\(ext)")
        }
    }

    private init(
        sessionId: String,
        boxId: String,
        itemId: String,
        title: String,
        format: String,
        pages: [ComicPageDescriptor],
        backing: Backing
    ) {
        self.sessionId = sessionId
        self.boxId = boxId
        self.itemId = itemId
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
            pages: pages,
            chapters: []
        )
    }

    public func pageData(at index: Int) throws -> Data {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else {
            throw TamalockError.boxLocked(boxId)
        }
        guard index >= 0 && index < pages.count else {
            throw TamalockError.invalidArgument("Page index \(index) out of range.")
        }

        switch backing {
        case .memoryImages(let entries):
            return entries[index].data

        case .rar(let archive, let filenames, _):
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
        } else if case .rar(_, _, let tempDir) = previousBacking {
            previousBacking = nil
            try? FileManager.default.removeItem(at: tempDir)
        }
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

/// Thread-safe registry of open comic reading sessions, auto-closing sessions when a box locks.
public final class ComicSessionRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var sessions: [String: ComicArchiveSession] = [:]
    private var boxLockEpochs: [String: UInt64] = [:]
    private var globalLockEpoch: UInt64 = 0

    public init() {}

    public func openSession(
        vault: VaultManager,
        boxId: String,
        itemId: String
    ) throws -> ComicSessionManifest {
        let canonicalBoxId = boxId.lowercased()
        lock.lock()
        let startBoxEpoch = boxLockEpochs[canonicalBoxId] ?? 0
        let startGlobalEpoch = globalLockEpoch
        lock.unlock()

        let item = try vault.getItem(boxId: canonicalBoxId, itemId: itemId)
        let session = try ComicArchiveSession.open(
            vault: vault,
            boxId: canonicalBoxId,
            itemId: itemId,
            fileName: item.name
        )
        lock.lock()
        let lockedDuringOpen =
            (boxLockEpochs[canonicalBoxId] ?? 0) != startBoxEpoch
            || globalLockEpoch != startGlobalEpoch
            || !vault.isBoxUnlocked(boxId: canonicalBoxId)
        if lockedDuringOpen {
            lock.unlock()
            session.close()
            throw TamalockError.boxLocked(canonicalBoxId)
        }
        sessions[session.sessionId] = session
        lock.unlock()
        return session.manifest
    }

    public func boxId(forSessionId sessionId: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return sessions[sessionId]?.boxId
    }

    public func activeBoxIds() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return Set(sessions.values.map { $0.boxId.lowercased() })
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

    public func closeSessions(forBoxId boxId: String) {
        let canonical = boxId.lowercased()
        lock.lock()
        boxLockEpochs[canonical, default: 0] &+= 1
        let matching = sessions.values.filter { $0.boxId.lowercased() == canonical }
        for s in matching {
            sessions.removeValue(forKey: s.sessionId)
        }
        lock.unlock()
        for s in matching { s.close() }
    }

    public func closeAll() {
        lock.lock()
        globalLockEpoch &+= 1
        let all = Array(sessions.values)
        sessions.removeAll()
        lock.unlock()
        for s in all { s.close() }
    }
}
