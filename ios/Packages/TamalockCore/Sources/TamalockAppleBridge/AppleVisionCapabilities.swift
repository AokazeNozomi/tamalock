import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
#if canImport(Vision)
import Vision
#endif
#if canImport(VisionKit)
import VisionKit
#endif

public struct AppleVisionCapabilityResult: Equatable, Sendable {
    public let hasSubject: Bool
    public let hasText: Bool

    public init(hasSubject: Bool, hasText: Bool) {
        self.hasSubject = hasSubject
        self.hasText = hasText
    }
}

/// Unified Subject Lift / Live Text capability probe shared between iOS and macOS.
public enum AppleVisionCapabilities {
    public static var isSupported: Bool {
        #if canImport(VisionKit)
        return ImageAnalyzer.isSupported
        #else
        return false
        #endif
    }

    @MainActor
    public static func detect(imageData: Data) async -> AppleVisionCapabilityResult {
        #if canImport(VisionKit)
        guard ImageAnalyzer.isSupported else {
            return AppleVisionCapabilityResult(hasSubject: false, hasText: false)
        }

        #if canImport(UIKit)
        guard let image = UIImage(data: imageData) else {
            return AppleVisionCapabilityResult(hasSubject: false, hasText: false)
        }
        async let textCheck: Bool = {
            let analyzer = ImageAnalyzer()
            let config = ImageAnalyzer.Configuration([.text])
            guard let analysis = try? await analyzer.analyze(image, configuration: config) else {
                return false
            }
            return analysis.hasResults(for: .text)
        }()
        #elseif canImport(AppKit)
        guard let nsImage = NSImage(data: imageData) else {
            return AppleVisionCapabilityResult(hasSubject: false, hasText: false)
        }
        async let textCheck: Bool = {
            let analyzer = ImageAnalyzer()
            let config = ImageAnalyzer.Configuration([.text])
            guard let analysis = try? await analyzer.analyze(nsImage, orientation: .up, configuration: config) else {
                return false
            }
            return analysis.hasResults(for: .text)
        }()
        #else
        async let textCheck: Bool = false
        #endif

        async let subjectCheck: Bool = Task.detached(priority: .userInitiated) {
            #if canImport(Vision)
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(data: imageData, options: [:])
            do {
                try handler.perform([request])
                if let observation = request.results?.first {
                    return !observation.allInstances.isEmpty
                }
            } catch {
                return false
            }
            #endif
            return false
        }.value

        return await AppleVisionCapabilityResult(hasSubject: subjectCheck, hasText: textCheck)
        #else
        return AppleVisionCapabilityResult(hasSubject: false, hasText: false)
        #endif
    }
}
