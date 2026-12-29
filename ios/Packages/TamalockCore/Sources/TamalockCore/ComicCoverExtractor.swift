import Compression
import CoreGraphics
import Foundation
import ImageIO
import PDFKit

/// Extension-safe cover thumbnail extraction and image helpers using only Apple
/// system frameworks (zero 3rd-party archive dependencies).
public enum ComicCoverExtractor {
    public static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "webp", "heic", "heif", "gif", "bmp", "tif", "tiff", "avif"
    ]
    public static let maxThumbnailDecompressedBytes = 24 * 1024 * 1024 // 24 MiB
    public static let maxThumbnailCompressedBytes = 16 * 1024 * 1024 // 16 MiB

    /// Extracts a resized cover JPEG from page 0 of a local CBZ/ZIP or PDF file
    /// using bounded-RAM central-directory streaming for ZIP/CBZ so FileProvider
    /// extensions stay well under their 25 MB memory budget.
    public static func extractCoverThumbnail(from fileURL: URL, maxPixelSize: Int = 540) -> Data? {
        let ext = fileURL.pathExtension.lowercased()
        switch ext {
        case "cbz", "zip":
            if let page0 = extractFirstZipImageStreaming(from: fileURL) {
                return resizeImageToJPEG(page0, maxPixelSize: maxPixelSize)
            }
            return nil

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
    public static func extractFirstZipImageStreaming(from fileURL: URL) -> Data? {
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
    public static func inflateRawBounded(_ payload: Data, maxBytes: Int) -> Data? {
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

    public static func isSupportedImagePath(_ path: String) -> Bool {
        let lower = path.lowercased()
        if lower.contains("__macosx/") { return false }
        let fileName = URL(fileURLWithPath: path).lastPathComponent
        if fileName.hasPrefix(".") { return false }
        let ext = URL(fileURLWithPath: fileName).pathExtension.lowercased()
        return imageExtensions.contains(ext)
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

    public static func resizeImageToJPEG(_ data: Data, maxPixelSize: Int) -> Data? {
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
        return MediaMetadataExtractor.encodeJpeg(cgImage, quality: 0.82)
    }

    public static func renderPDFPageToJPEG(_ page: PDFPage, maxPixelDimension: CGFloat) -> Data? {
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
        return MediaMetadataExtractor.encodeJpeg(cgImage, quality: 0.85)
    }
}
