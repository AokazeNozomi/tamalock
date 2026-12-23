import SwiftUI

/// Unified `38pt` continuous-superellipse smoked-crystal Liquid Glass sheet
/// container shared across iOS & macOS extensions (zero `✕` button, swipe or
/// scrim tap to dismiss, Light + Dark parity).
///
/// Uses native `.glassEffect` on iOS 26 / macOS 26+ and falls back cleanly to
/// `.ultraThinMaterial` + smoked tint + `0.75pt` directional Fresnel rim on
/// iOS 17–25 and macOS 14–15.
public struct SmokedCrystalSheetContainer<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    private let showGrabber: Bool
    private let content: Content

    public init(
        showGrabber: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.showGrabber = showGrabber
        self.content = content()
    }

    public var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: GlassDesignTokens.sheetCornerRadius,
            style: .continuous
        )
        let inner = VStack(spacing: 0) {
            if showGrabber {
                Capsule()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.30) : Color.black.opacity(0.20))
                    .frame(width: 36, height: 4.5)
                    .padding(.top, 10)
                    .padding(.bottom, 12)
            }
            content
        }
        .padding(.horizontal, 16)
        .padding(.top, showGrabber ? 0 : 20)
        .padding(.bottom, 18)

        sheetChrome(inner: inner, shape: shape)
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.55 : 0.16),
                radius: 32,
                x: 0,
                y: 14
            )
    }

    @ViewBuilder
    private func sheetChrome<Inner: View>(
        inner: Inner,
        shape: RoundedRectangle
    ) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, macOS 26.0, *) {
            inner
                .glassEffect(
                    .regular.tint(GlassDesignTokens.sheetTint(colorScheme)),
                    in: shape
                )
        } else {
            legacySmokedCrystal(inner: inner, shape: shape)
        }
        #else
        legacySmokedCrystal(inner: inner, shape: shape)
        #endif
    }

    private func legacySmokedCrystal<Inner: View>(
        inner: Inner,
        shape: RoundedRectangle
    ) -> some View {
        inner
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(GlassDesignTokens.sheetTint(colorScheme))
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            GlassDesignTokens.specularRimTop(colorScheme),
                            GlassDesignTokens.specularRimBottom(colorScheme)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
            }
            .clipShape(shape)
    }
}
