import Compression
import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import SWCompression
import UniformTypeIdentifiers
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
    public let format: String
    public let pages: [ComicPageDescriptor]
}

/// Decodes encrypted CBZ/ZIP, CBR/RAR, CB7/7z, and PDF comic archives on demand.
/// ZIP, 7z, and PDF stay 100% in memory; RAR uses an ephemeral temp file purged on close.
public final class ComicArchiveSession: @unchecked Sendable {
    private enum Backing {
        case memoryImages(entries: [(name: String, data: Data)])
        case rar(archive: URKArchive, filenames: [String], tempFileURL: URL)
        case pdf(document: PDFDocument)
    }

    public let sessionId: String
    public let boxId: String
    public let itemId: String
    public let format: String
    public let pages: [ComicPageDescriptor]

    private let backing: Backing
    private let lock = NSLock()
    private var closed = false

    private static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "webp", "heic", "heif", "gif", "bmp", "tif", "tiff"
    ]
    private static let maxPageBytes = 32 * 1024 * 1024 // 32 MiB per page
    private static let maxSessionArchiveBytes = 256 * 1024 * 1024 // 256 MiB total
    private static let maxThumbnailDecompressedBytes = 24 * 1024 * 1024 // 24 MiB
    private static let maxThumbnailCompressedBytes = 16 * 1024 * 1024 // 16 MiB
    private static let maxPageCount = 10_000

    public static func open(
        vault: VaultManager,
        boxId: String,
        itemId: String,
        fileName: String
    ) throws -> ComicArchiveSession {
        let ext = URL(fileURLWithPath: fileName).pathExtension.lowercased()
        let sessionId = UUID().uuidString.lowercased()

        switch ext {
        case "cbz", "zip":
            let header = try vault.readItemHeader(boxId: boxId, itemId: itemId)
            guard header.plaintextSize <= UInt64(maxSessionArchiveBytes) else {
                throw TamalockError.corruptedContainer("Comic archive exceeds maximum safe size.")
            }
            let data = try vault.readItemData(boxId: boxId, itemId: itemId)
            let entries = try extractZipImages(from: data)
            let pages = buildDescriptors(from: entries)
            return ComicArchiveSession(
                sessionId: sessionId,
                boxId: boxId,
                itemId: itemId,
                format: ext.uppercased(),
                pages: pages,
                backing: .memoryImages(entries: entries)
            )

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
                        isSupportedImagePath(info.filename)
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
                    format: ext.uppercased(),
                    pages: pages,
                    backing: .rar(archive: archive, filenames: cappedNames, tempFileURL: tempDir)
                )
            } catch {
                try? FileManager.default.removeItem(at: tempDir)
                throw TamalockError.corruptedContainer("Failed to read RAR/CBR archive: \(error.localizedDescription)")
            }

        case "pdf":
            let header = try vault.readItemHeader(boxId: boxId, itemId: itemId)
            guard header.plaintextSize <= UInt64(maxSessionArchiveBytes) else {
                throw TamalockError.corruptedContainer("PDF document exceeds maximum safe size.")
            }
            let data = try vault.readItemData(boxId: boxId, itemId: itemId)
            guard let doc = PDFDocument(data: data) else {
                throw TamalockError.corruptedContainer("Failed to decode PDF document.")
            }
            let cappedPages = min(doc.pageCount, maxPageCount)
            var pages: [ComicPageDescriptor] = []
            pages.reserveCapacity(cappedPages)
            for idx in 0..<cappedPages {
                let bounds = doc.page(at: idx)?.bounds(for: .mediaBox) ?? CGRect(x: 0, y: 0, width: 1200, height: 1700)
                pages.append(
                    ComicPageDescriptor(
                        index: idx,
                        name: "Page \(idx + 1)",
                        width: Double(bounds.width),
                        height: Double(bounds.height)
                    )
                )
            }
            return ComicArchiveSession(
                sessionId: sessionId,
                boxId: boxId,
                itemId: itemId,
                format: "PDF",
                pages: pages,
                backing: .pdf(document: doc)
            )

        default:
            throw TamalockError.invalidArgument("Unsupported comic format: .\(ext)")
        }
    }

    private init(
        sessionId: String,
        boxId: String,
        itemId: String,
        format: String,
        pages: [ComicPageDescriptor],
        backing: Backing
    ) {
        self.sessionId = sessionId
        self.boxId = boxId
        self.itemId = itemId
        self.format = format
        self.pages = pages
        self.backing = backing
    }

    deinit {
        close()
    }

    public var manifest: ComicSessionManifest {
        ComicSessionManifest(sessionId: sessionId, format: format, pages: pages)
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

        case .pdf(let doc):
            guard let page = doc.page(at: index),
                  let rendered = Self.renderPDFPageToJPEG(page, maxPixelDimension: 2200) else {
                throw TamalockError.corruptedContainer("Failed to render PDF page \(index + 1).")
            }
            return rendered
        }
    }

    public func close() {
        lock.lock()
        defer { lock.unlock() }
        if closed { return }
        closed = true
        if case .rar(_, _, let tempDir) = backing {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    // MARK: - Cover Thumbnail Helper for Import

    /// Extracts a resized cover JPEG from page 0 of a local CBZ/ZIP, CBR/RAR, CB7/7z, or PDF file
    /// using bounded-RAM central-directory streaming for ZIP/CBZ so FileProvider extensions stay
    /// well under their 25 MB memory budget.
    public static func extractCoverThumbnail(from fileURL: URL, maxPixelSize: Int = 540) -> Data? {
        let ext = fileURL.pathExtension.lowercased()
        switch ext {
        case "cbz", "zip":
            if let page0 = extractFirstZipImageStreaming(from: fileURL) {
                return resizeImageToJPEG(page0, maxPixelSize: maxPixelSize)
            }
            return nil

        case "cb7", "7z":
            // Inspect 7z header info first to prevent LZMA2 decompression bombs
            // inside 25 MB extensions before decompressing any entry.
            let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size > 0, size <= 4 * 1024 * 1024,
                  let data = try? Data(contentsOf: fileURL),
                  let infos = try? SevenZipContainer.info(container: data) else { return nil }
            var totalDeclared: UInt64 = 0
            for info in infos {
                let rawSize = info.size ?? 0
                guard rawSize >= 0 else { return nil }
                let (next, overflow) = totalDeclared.addingReportingOverflow(UInt64(rawSize))
                if overflow || next > UInt64(maxThumbnailDecompressedBytes) { return nil }
                totalDeclared = next
            }
            guard totalDeclared > 0,
                  let entries = try? extractSevenZipImages(from: data, maxTotalBytes: maxThumbnailDecompressedBytes),
                  let first = entries.first else { return nil }
            return resizeImageToJPEG(first.data, maxPixelSize: maxPixelSize)

        case "cbr", "rar":
            guard let archive = try? URKArchive(url: fileURL),
                  let infos = try? archive.listFileInfo(),
                  infos.count <= maxPageCount else { return nil }
            var totalUncomp: UInt64 = 0
            for info in infos where !info.isDirectory {
                guard info.uncompressedSize >= 0 else { return nil }
                let (next, overflow) = totalUncomp.addingReportingOverflow(UInt64(info.uncompressedSize))
                if overflow || next > UInt64(maxThumbnailDecompressedBytes) { return nil }
                totalUncomp = next
            }
            let sorted = infos
                .filter { !$0.isDirectory && $0.uncompressedSize >= 0 && $0.uncompressedSize <= Int64(maxThumbnailDecompressedBytes) && isSupportedImagePath($0.filename) }
                .map(\.filename)
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            guard let firstName = sorted.first,
                  let data = try? extractRarEntryBounded(
                    archive: archive,
                    filename: firstName,
                    maxBytes: maxThumbnailDecompressedBytes
                  ) else { return nil }
            return resizeImageToJPEG(data, maxPixelSize: maxPixelSize)

        case "pdf":
            guard let doc = PDFDocument(url: fileURL),
                  let firstPage = doc.page(at: 0) else { return nil }
            return renderPDFPageToJPEG(firstPage, maxPixelDimension: CGFloat(maxPixelSize))

        default:
            return nil
        }
    }

    /// Reads only the ZIP End-of-Central-Directory, Central Directory, and the single
    /// sorted page-0 entry from `fileURL` without buffering the whole archive in RAM.
    private static func extractFirstZipImageStreaming(from fileURL: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
        defer { try? handle.close() }
        guard let fileSize = try? handle.seekToEnd(), fileSize >= 22 else { return nil }

        let tailSize = min(fileSize, 65_557)
        try? handle.seek(toOffset: fileSize - tailSize)
        guard let tail = try? handle.read(upToCount: Int(tailSize)), tail.count >= 22 else {
            return nil
        }

        func u16(_ d: Data, _ o: Int) -> UInt16 {
            UInt16(d[o]) | (UInt16(d[o + 1]) << 8)
        }
        func u32(_ d: Data, _ o: Int) -> UInt32 {
            UInt32(d[o])
                | (UInt32(d[o + 1]) << 8)
                | (UInt32(d[o + 2]) << 16)
                | (UInt32(d[o + 3]) << 24)
        }

        // Locate EOCD signature 0x06054b50 from end of tail, validating comment length.
        var eocdOffset = -1
        for i in stride(from: tail.count - 22, through: 0, by: -1) {
            if tail[i] == 0x50 && tail[i + 1] == 0x4b && tail[i + 2] == 0x05 && tail[i + 3] == 0x06 {
                let commentLen = Int(u16(tail, i + 20))
                if i + 22 + commentLen == tail.count {
                    eocdOffset = i
                    break
                }
            }
        }
        guard eocdOffset >= 0 else { return nil }

        let cdSize = UInt64(u32(tail, eocdOffset + 12))
        let cdOffset = UInt64(u32(tail, eocdOffset + 16))
        guard cdSize > 0, cdSize <= 8 * 1024 * 1024, cdOffset <= fileSize, cdSize <= fileSize - cdOffset else {
            return nil
        }

        try? handle.seek(toOffset: cdOffset)
        guard let cd = try? handle.read(upToCount: Int(cdSize)), cd.count == Int(cdSize) else {
            return nil
        }

        struct ZipEntryMeta {
            let name: String
            let method: UInt16
            let compressedSize: UInt64
            let uncompressedSize: UInt64
            let localHeaderOffset: UInt64
        }

        var best: ZipEntryMeta?
        var pos = 0
        while pos + 46 <= cd.count {
            guard u32(cd, pos) == 0x02014b50 else { break }
            let method = u16(cd, pos + 10)
            let compSize = UInt64(u32(cd, pos + 20))
            let uncompSize = UInt64(u32(cd, pos + 24))
            let nameLen = Int(u16(cd, pos + 28))
            let extraLen = Int(u16(cd, pos + 30))
            let commentLen = Int(u16(cd, pos + 32))
            let localOffset = UInt64(u32(cd, pos + 42))
            let nextPos = pos + 46 + nameLen + extraLen + commentLen
            guard nextPos <= cd.count else { break }

            if let name = String(data: cd.subdata(in: (pos + 46)..<(pos + 46 + nameLen)), encoding: .utf8),
               isSupportedImagePath(name),
               (method == 0 || method == 8),
               compSize <= UInt64(maxThumbnailCompressedBytes),
               uncompSize <= UInt64(maxThumbnailDecompressedBytes) {
                if let current = best {
                    if name.localizedStandardCompare(current.name) == .orderedAscending {
                        best = ZipEntryMeta(
                            name: name,
                            method: method,
                            compressedSize: compSize,
                            uncompressedSize: uncompSize,
                            localHeaderOffset: localOffset
                        )
                    }
                } else {
                    best = ZipEntryMeta(
                        name: name,
                        method: method,
                        compressedSize: compSize,
                        uncompressedSize: uncompSize,
                        localHeaderOffset: localOffset
                    )
                }
            }
            pos = nextPos
        }

        guard let entry = best,
              entry.compressedSize <= UInt64(maxThumbnailCompressedBytes),
              entry.localHeaderOffset <= fileSize - 30 else { return nil }
        try? handle.seek(toOffset: entry.localHeaderOffset)
        guard let lfh = try? handle.read(upToCount: 30),
              lfh.count == 30,
              u32(lfh, 0) == 0x04034b50 else { return nil }
        let nameLen = UInt64(u16(lfh, 26))
        let extraLen = UInt64(u16(lfh, 28))
        let headerSpan = 30 + nameLen + extraLen
        guard headerSpan <= fileSize - entry.localHeaderOffset else { return nil }
        let dataOffset = entry.localHeaderOffset + headerSpan
        guard entry.compressedSize <= fileSize - dataOffset else { return nil }

        try? handle.seek(toOffset: dataOffset)
        guard let payload = try? handle.read(upToCount: Int(entry.compressedSize)),
              payload.count == Int(entry.compressedSize) else { return nil }

        if entry.method == 0 {
            return payload
        }
        return inflateRawBounded(payload, maxBytes: maxThumbnailDecompressedBytes)
    }

    /// Streams raw DEFLATE inflation via Apple `Compression`, aborting immediately
    /// if decompressed bytes exceed `maxBytes` (prevents zip-bomb OOMs in 25 MB extensions).
    private static func inflateRawBounded(_ payload: Data, maxBytes: Int) -> Data? {
        var stream = compression_stream(
            dst_ptr: UnsafeMutablePointer<UInt8>(bitPattern: 1)!,
            dst_size: 0,
            src_ptr: UnsafePointer<UInt8>(bitPattern: 1)!,
            src_size: 0,
            state: nil
        )
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            return nil
        }
        defer { compression_stream_destroy(&stream) }

        let chunkSize = 64 * 1024
        var outBuf = [UInt8](repeating: 0, count: chunkSize)
        var result = Data()

        let ok: Bool = payload.withUnsafeBytes { rawSrc -> Bool in
            guard let base = rawSrc.bindMemory(to: UInt8.self).baseAddress else { return false }
            stream.src_ptr = base
            stream.src_size = rawSrc.count

            while true {
                let status: compression_status = outBuf.withUnsafeMutableBufferPointer { dst in
                    stream.dst_ptr = dst.baseAddress!
                    stream.dst_size = chunkSize
                    let flags = stream.src_size == 0 ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
                    return compression_stream_process(&stream, flags)
                }
                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    if result.count + produced > maxBytes {
                        return false
                    }
                    result.append(outBuf, count: produced)
                }
                if status == COMPRESSION_STATUS_END {
                    return true
                }
                if status != COMPRESSION_STATUS_OK {
                    return false
                }
                if produced == 0 && stream.src_size == 0 {
                    return false
                }
            }
        }
        return ok ? result : nil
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

    // MARK: - Internal Decoders & Image Utilities

    private static func isSupportedImagePath(_ path: String) -> Bool {
        let lower = path.lowercased()
        if lower.contains("__macosx/") { return false }
        let fileName = URL(fileURLWithPath: path).lastPathComponent
        if fileName.hasPrefix(".") { return false }
        let ext = URL(fileURLWithPath: fileName).pathExtension.lowercased()
        return imageExtensions.contains(ext)
    }

    /// Extracts ONLY supported image entries from a ZIP/CBZ archive using bounded
    /// Central-Directory parsing and streaming `inflateRawBounded`, completely
    /// bypassing `ZipContainer.open`'s unbounded full-archive decompression.
    private static func extractZipImages(
        from data: Data,
        maxTotalBytes: Int = maxSessionArchiveBytes
    ) throws -> [(name: String, data: Data)] {
        guard data.count >= 22 else {
            throw TamalockError.corruptedContainer("ZIP/CBZ archive truncated.")
        }
        func u16(_ d: Data, _ o: Int) -> UInt16 {
            UInt16(d[o]) | (UInt16(d[o + 1]) << 8)
        }
        func u32(_ d: Data, _ o: Int) -> UInt32 {
            UInt32(d[o])
                | (UInt32(d[o + 1]) << 8)
                | (UInt32(d[o + 2]) << 16)
                | (UInt32(d[o + 3]) << 24)
        }
        let searchFloor = max(0, data.count - 65_557)
        var eocdPos: Int?
        var idx = data.count - 22
        while idx >= searchFloor {
            if u32(data, idx) == 0x0605_4B50 {
                let commentLen = Int(u16(data, idx + 20))
                if idx + 22 + commentLen == data.count {
                    eocdPos = idx
                    break
                }
            }
            idx -= 1
        }
        guard let eocd = eocdPos else {
            throw TamalockError.corruptedContainer("Missing ZIP End of Central Directory.")
        }
        let cdSize = Int(u32(data, eocd + 12))
        let cdOffset = Int(u32(data, eocd + 16))
        guard cdSize > 0, cdSize <= 8 * 1024 * 1024,
              cdOffset >= 0, cdOffset + cdSize <= data.count else {
            throw TamalockError.corruptedContainer("ZIP Central Directory out of bounds.")
        }

        struct ZipImageEntry {
            let name: String
            let method: UInt16
            let compressedSize: Int
            let localOffset: Int
        }

        var entries: [ZipImageEntry] = []
        var cursor = cdOffset
        let cdEnd = cdOffset + cdSize
        var totalSeen = 0
        while cursor + 46 <= cdEnd {
            guard u32(data, cursor) == 0x0201_4B50 else { break }
            totalSeen += 1
            guard totalSeen <= maxPageCount else {
                throw TamalockError.corruptedContainer("ZIP/CBZ archive exceeds maximum entry count.")
            }
            let method = u16(data, cursor + 10)
            let compSize = Int(u32(data, cursor + 20))
            let uncompSize = Int(u32(data, cursor + 24))
            let nameLen = Int(u16(data, cursor + 28))
            let extraLen = Int(u16(data, cursor + 30))
            let commentLen = Int(u16(data, cursor + 32))
            let localOff = Int(u32(data, cursor + 42))
            let nameStart = cursor + 46
            let next = nameStart + nameLen + extraLen + commentLen
            guard next <= cdEnd else { break }
            if let name = String(data: data.subdata(in: nameStart..<(nameStart + nameLen)), encoding: .utf8),
               !name.hasSuffix("/"),
               isSupportedImagePath(name),
               (method == 0 || method == 8),
               compSize >= 0, compSize <= maxPageBytes,
               uncompSize >= 0, uncompSize <= maxPageBytes {
                entries.append(
                    ZipImageEntry(
                        name: name,
                        method: method,
                        compressedSize: compSize,
                        localOffset: localOff
                    )
                )
            }
            cursor = next
        }

        entries.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        var runningTotal = 0
        var out: [(String, Data)] = []
        out.reserveCapacity(entries.count)
        for entry in entries {
            guard entry.localOffset >= 0, entry.localOffset + 30 <= data.count,
                  u32(data, entry.localOffset) == 0x0403_4B50 else { continue }
            let lNameLen = Int(u16(data, entry.localOffset + 26))
            let lExtraLen = Int(u16(data, entry.localOffset + 28))
            let payloadStart = entry.localOffset + 30 + lNameLen + lExtraLen
            let payloadEnd = payloadStart + entry.compressedSize
            guard payloadStart >= entry.localOffset, payloadEnd <= data.count else { continue }
            let payload = data.subdata(in: payloadStart..<payloadEnd)
            let remainingBudget = min(maxPageBytes, maxTotalBytes - runningTotal)
            guard remainingBudget > 0 else {
                throw TamalockError.corruptedContainer("ZIP/CBZ archive exceeded safe memory budget.")
            }
            let imageBytes: Data
            if entry.method == 0 {
                guard payload.count <= remainingBudget else {
                    throw TamalockError.corruptedContainer("ZIP/CBZ page exceeds safe memory budget.")
                }
                imageBytes = payload
            } else {
                guard let inflated = inflateRawBounded(payload, maxBytes: remainingBudget) else {
                    throw TamalockError.corruptedContainer("ZIP/CBZ decompression exceeded safe memory budget.")
                }
                imageBytes = inflated
            }
            if !imageBytes.isEmpty {
                runningTotal += imageBytes.count
                out.append((entry.name, imageBytes))
            }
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
                  isSupportedImagePath(entry.info.name),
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
            let dims = imageDimensions(from: entry.data)
            return ComicPageDescriptor(
                index: idx,
                name: URL(fileURLWithPath: entry.name).lastPathComponent,
                width: dims?.width,
                height: dims?.height
            )
        }
    }

    public static func imageDimensions(from data: Data) -> (width: Double, height: Double)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? NSNumber,
              let h = props[kCGImagePropertyPixelHeight] as? NSNumber else {
            return nil
        }
        let orientation = (props[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        // EXIF orientations 5..8 swap width & height
        if orientation >= 5 && orientation <= 8 {
            return (h.doubleValue, w.doubleValue)
        }
        return (w.doubleValue, h.doubleValue)
    }

    private static func resizeImageToJPEG(_ data: Data, maxPixelSize: Int) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return encodeCGImageAsJPEG(cgImage, quality: 0.82)
    }

    private static func renderPDFPageToJPEG(_ page: PDFPage, maxPixelDimension: CGFloat) -> Data? {
        let box = page.bounds(for: .mediaBox)
        guard box.width.isFinite, box.height.isFinite,
              box.origin.x.isFinite, box.origin.y.isFinite,
              box.width > 0, box.height > 0 else { return nil }
        let maxSide = max(box.width, box.height)
        var scale = min(maxPixelDimension / maxSide, 3.0)
        let area = box.width * box.height
        let maxPixels: CGFloat = 16_000_000
        if !area.isFinite || area * scale * scale > maxPixels {
            scale = sqrt(maxPixels / max(1, area))
        }
        guard scale.isFinite && scale > 0 else { return nil }
        let pixelW = max(1, min(4096, Int((box.width * scale).rounded())))
        let pixelH = max(1, min(4096, Int((box.height * scale).rounded())))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pixelW,
            height: pixelH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return nil
        }

        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: pixelW, height: pixelH))
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -box.origin.x, y: -box.origin.y)
        page.draw(with: .mediaBox, to: ctx)

        guard let cgImage = ctx.makeImage() else { return nil }
        return encodeCGImageAsJPEG(cgImage, quality: 0.85)
    }

    private static func encodeCGImageAsJPEG(_ image: CGImage, quality: CGFloat) -> Data? {
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutableData as Data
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
