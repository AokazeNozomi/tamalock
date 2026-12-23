import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Single source of truth for media classification, MIME inference, and bounded
/// RAM thumbnail/metadata extraction across iOS Runner, macOS Runner, Share
/// Extensions, and File Provider Extensions.
public enum MediaMetadataExtractor {
    public struct Metadata: Sendable {
        public let thumbnail: Data?
        public let width: Int?
        public let height: Int?
        public let duration: Double?

        public init(thumbnail: Data?, width: Int?, height: Int?, duration: Double?) {
            self.thumbnail = thumbnail
            self.width = width
            self.height = height
            self.duration = duration
        }
    }

    public static func extract(
        url: URL,
        kind: VaultItemKind,
        maxThumbnailPixelSize: Int = 480
    ) -> Metadata {
        switch kind {
        case .photo:
            return extractImage(url: url, maxPixelSize: maxThumbnailPixelSize)
        case .video:
            return extractVideo(url: url, maxPixelSize: maxThumbnailPixelSize)
        case .audio:
            return extractAudio(url: url)
        case .comic:
            let cover = ComicArchiveSession.extractCoverThumbnail(
                from: url,
                maxPixelSize: maxThumbnailPixelSize
            )
            var width: Int?
            var height: Int?
            if let cover,
               let src = CGImageSourceCreateWithData(cover as CFData, nil),
               let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
                width = props[kCGImagePropertyPixelWidth] as? Int
                height = props[kCGImagePropertyPixelHeight] as? Int
            }
            return Metadata(thumbnail: cover, width: width, height: height, duration: nil)
        case .file, .folder:
            return Metadata(thumbnail: nil, width: nil, height: nil, duration: nil)
        }
    }

    /// Convenience wrapper preserved for callers that know only `isVideo`.
    public static func extract(url: URL, isVideo: Bool) -> Metadata {
        extract(url: url, kind: isVideo ? .video : .photo)
    }

    public static func classifyKind(fileExtension ext: String, typeIdentifier: String? = nil) -> VaultItemKind {
        let lower = ext.lowercased()
        let utType = typeIdentifier.flatMap { UTType($0) } ?? UTType(filenameExtension: lower)

        if ["cbz", "cbr", "cb7", "pdf"].contains(lower) {
            return .comic
        }
        if utType?.conforms(to: .image) == true
            || ["jpg", "jpeg", "png", "heic", "heif", "webp", "gif", "bmp", "tiff", "avif"].contains(lower) {
            return .photo
        }
        if utType?.conforms(to: .movie) == true
            || utType?.conforms(to: .video) == true
            || ["mp4", "mov", "m4v", "mkv", "webm", "avi", "ts"].contains(lower) {
            return .video
        }
        if utType?.conforms(to: .audio) == true
            || ["mp3", "m4a", "flac", "wav", "ogg", "opus", "aac", "alac"].contains(lower) {
            return .audio
        }
        return .file
    }

    public static func inferKindAndMime(for url: URL, typeIdentifier: String? = nil) -> (VaultItemKind, String) {
        let ext = url.pathExtension.lowercased()
        let kind = classifyKind(fileExtension: ext, typeIdentifier: typeIdentifier)
        if kind == .comic {
            return (kind, fallbackMimeType(for: ext))
        }
        let utType = typeIdentifier.flatMap { UTType($0) } ?? UTType(filenameExtension: ext)
        let mime = utType?.preferredMIMEType ?? fallbackMimeType(for: ext)
        return (kind, mime)
    }

    public static func fallbackMimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "cbz": return "application/vnd.comicbook+zip"
        case "cbr": return "application/vnd.comicbook-rar"
        case "cb7": return "application/x-cb7"
        case "pdf": return "application/pdf"
        case "heic": return "image/heic"
        case "mkv": return "video/x-matroska"
        case "webm": return "video/webm"
        case "ass", "ssa": return "text/x-ssa"
        case "srt": return "application/x-subrip"
        case "vtt": return "text/vtt"
        case "lrc": return "text/plain"
        default: return "application/octet-stream"
        }
    }

    public static func encodeJpeg(_ cgImage: CGImage, quality: CGFloat = 0.78) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else { return nil }
        let opts: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(dest, cgImage, opts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    /// Forbids external QuickTime/MOV `dref` network or local-file references
    /// during offline metadata extraction.
    private static let restrictedAssetOptions: [String: Any] = [
        AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue
    ]

    private static func extractVideo(url: URL, maxPixelSize: Int) -> Metadata {
        let asset = AVURLAsset(url: url, options: restrictedAssetOptions)
        let duration = loadDurationSeconds(asset)
        var width: Int?
        var height: Int?
        if let track = asset.tracks(withMediaType: .video).first {
            let size = track.naturalSize.applying(track.preferredTransform)
            let w = Int(abs(size.width))
            let h = Int(abs(size.height))
            if w > 0 && h > 0 {
                width = w
                height = h
            }
        }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)
        let captureTime = CMTime(
            seconds: min(1.0, max(0, (duration ?? 0) * 0.1)),
            preferredTimescale: 600
        )
        var thumbData: Data?
        if let cgImage = try? generator.copyCGImage(at: captureTime, actualTime: nil) {
            thumbData = encodeJpeg(cgImage, quality: 0.78)
            width = width ?? cgImage.width
            height = height ?? cgImage.height
        }
        return Metadata(thumbnail: thumbData, width: width, height: height, duration: duration)
    }

    private static func extractAudio(url: URL) -> Metadata {
        let asset = AVURLAsset(url: url, options: restrictedAssetOptions)
        return Metadata(thumbnail: nil, width: nil, height: nil, duration: loadDurationSeconds(asset))
    }

    private static func extractImage(url: URL, maxPixelSize: Int) -> Metadata {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return Metadata(thumbnail: nil, width: nil, height: nil, duration: nil)
        }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        var width = props?[kCGImagePropertyPixelWidth] as? Int
        var height = props?[kCGImagePropertyPixelHeight] as? Int
        if let orientation = props?[kCGImagePropertyOrientation] as? Int,
           (5...8).contains(orientation),
           let w = width, let h = height {
            width = h
            height = w
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: false,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        var thumbData: Data?
        if let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            thumbData = encodeJpeg(cgThumb, quality: 0.78)
        }
        return Metadata(thumbnail: thumbData, width: width, height: height, duration: nil)
    }

    private static func loadDurationSeconds(_ asset: AVURLAsset) -> Double? {
        let secs = CMTimeGetSeconds(asset.duration)
        return secs.isFinite && secs > 0 ? secs : nil
    }
}
