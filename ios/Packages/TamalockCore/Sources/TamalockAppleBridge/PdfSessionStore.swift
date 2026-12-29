import CoreGraphics
import Foundation
import PDFKit
import TamalockCore

public struct PdfPageDescriptor: Equatable, Sendable {
    public let index: Int
    public let name: String
    public let width: Double
    public let height: Double

    public init(index: Int, name: String, width: Double, height: Double) {
        self.index = index
        self.name = name
        self.width = width
        self.height = height
    }
}

public struct PdfDocumentDescriptor: Equatable, Sendable {
    public let sessionId: String
    public let pageCount: Int
    public let pages: [PdfPageDescriptor]

    public init(sessionId: String, pageCount: Int, pages: [PdfPageDescriptor]) {
        self.sessionId = sessionId
        self.pageCount = pageCount
        self.pages = pages
    }
}

/// In-memory PDFKit session store and bounded `CGContext` page renderer shared
/// by the iOS and macOS Runner bridges. Automatically invalidates in-flight
/// opens when `clearAll()` bumps the lock epoch.
public final class PdfSessionStore: @unchecked Sendable {
    public static let maxSessions = 4
    public static let maxPageCount = 10_000
    public static let maxRenderPixels: CGFloat = 16_000_000

    private let lock = NSLock()
    private var sessions: [String: PDFDocument] = [:]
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

    public func open(data: Data, expectedEpoch: UInt64? = nil) throws -> PdfDocumentDescriptor {
        let startEpoch: UInt64
        if let expectedEpoch {
            startEpoch = expectedEpoch
        } else {
            lock.lock()
            startEpoch = lockEpoch
            lock.unlock()
        }

        guard let doc = PDFDocument(data: data), doc.pageCount > 0 else {
            throw TamalockError.corruptedContainer("Failed to parse PDF document.")
        }

        let cappedCount = min(doc.pageCount, Self.maxPageCount)
        let sessionId = "pdf-\(UUID().uuidString.lowercased())"
        var pages: [PdfPageDescriptor] = []
        pages.reserveCapacity(cappedCount)
        for i in 0..<cappedCount {
            let bounds = doc.page(at: i)?.bounds(for: .mediaBox)
                ?? CGRect(x: 0, y: 0, width: 612, height: 792)
            let w = bounds.width.isFinite && bounds.width > 0 ? Double(bounds.width) : 612.0
            let h = bounds.height.isFinite && bounds.height > 0 ? Double(bounds.height) : 792.0
            pages.append(
                PdfPageDescriptor(index: i, name: "Page \(i + 1)", width: w, height: h)
            )
        }

        lock.lock()
        guard lockEpoch == startEpoch else {
            lock.unlock()
            throw TamalockError.boxLocked("pdf")
        }
        if sessions.count >= Self.maxSessions, let oldest = sessions.keys.first {
            sessions.removeValue(forKey: oldest)
        }
        sessions[sessionId] = doc
        lock.unlock()

        return PdfDocumentDescriptor(
            sessionId: sessionId,
            pageCount: cappedCount,
            pages: pages
        )
    }

    public func renderPage(
        sessionId: String,
        pageIndex: Int,
        maxDim: Int,
        quality: CGFloat = 0.9
    ) throws -> Data {
        lock.lock()
        let doc = sessions[sessionId]
        lock.unlock()

        guard let page = doc?.page(at: pageIndex) else {
            throw TamalockError.itemNotFound("PDF page \(pageIndex)")
        }

        let clampedMaxDim = min(max(maxDim, 64), 4096)
        let mediaRect = page.bounds(for: .mediaBox)
        guard mediaRect.width.isFinite, mediaRect.height.isFinite,
              mediaRect.origin.x.isFinite, mediaRect.origin.y.isFinite,
              mediaRect.width > 0, mediaRect.height > 0 else {
            throw TamalockError.corruptedContainer("Invalid PDF mediaBox dimensions.")
        }

        var scale = min(2.5, CGFloat(clampedMaxDim) / max(1, max(mediaRect.width, mediaRect.height)))
        let area = mediaRect.width * mediaRect.height
        if !area.isFinite || area * scale * scale > Self.maxRenderPixels {
            scale = sqrt(Self.maxRenderPixels / max(1, area))
        }
        guard scale.isFinite && scale > 0 else {
            throw TamalockError.corruptedContainer("Invalid PDF render scale.")
        }

        let width = max(1, min(4096, Int((mediaRect.width * scale).rounded())))
        let height = max(1, min(4096, Int((mediaRect.height * scale).rounded())))
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw TamalockError.storageError("Failed to allocate PDF render context.")
        }

        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -mediaRect.minX, y: -mediaRect.minY)
        page.draw(with: .mediaBox, to: ctx)

        guard let cgImage = ctx.makeImage(),
              let jpeg = MediaMetadataExtractor.encodeJpeg(cgImage, quality: quality) else {
            throw TamalockError.storageError("Failed to encode rendered PDF page.")
        }
        return jpeg
    }

    public func close(sessionId: String) {
        lock.lock()
        sessions.removeValue(forKey: sessionId)
        lock.unlock()
    }

    public func clearAll() {
        lock.lock()
        lockEpoch &+= 1
        sessions.removeAll()
        lock.unlock()
    }
}
