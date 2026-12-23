import SwiftUI

/// Optical design tokens for Tamalock's native SwiftUI extensions (`iOS 17+` &
/// `macOS 14+`), matching `packages/adaptive_fold_kit` Light & Dark Liquid Glass
/// specifications (`docs/DESIGN_SYSTEM.md`).
public enum GlassDesignTokens {
    public static let sheetCornerRadius: CGFloat = 38
    public static let inputCornerRadius: CGFloat = 24
    public static let ctaCornerRadius: CGFloat = 26
    public static let rowCornerRadius: CGFloat = 22
    public static let inputHeight: CGFloat = 52
    public static let ctaHeight: CGFloat = 50
    public static let wideMaxWidth: CGFloat = 400

    public static let accentSapphire = Color(red: 0.039, green: 0.518, blue: 1.0) // #0A84FF
    public static let accentLink = Color(red: 0.251, green: 0.612, blue: 1.0) // #409CFF
    public static let selectedAccentIcon = Color(red: 0.369, green: 0.690, blue: 1.0) // #5EB0FF
    public static let destructive = Color(red: 1.0, green: 0.271, blue: 0.227) // #FF453A

    public static func sheetTint(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.043, green: 0.051, blue: 0.078).opacity(0.46)
            : Color.white.opacity(0.66)
    }

    public static func specularRimTop(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.24) : Color.white.opacity(0.85)
    }

    public static func specularRimBottom(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.08)
    }

    public static func recessedInputFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.031, green: 0.039, blue: 0.063).opacity(0.54)
            : Color.black.opacity(0.07)
    }

    public static func recessedInputBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10)
    }

    public static func nestedTrackFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06)
    }

    public static func nestedSelectedFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.17) : Color.black.opacity(0.11)
    }

    public static func selectedAccentFill(_ scheme: ColorScheme) -> Color {
        accentSapphire.opacity(scheme == .dark ? 0.24 : 0.16)
    }

    public static func selectedAccentBorder(_ scheme: ColorScheme) -> Color {
        accentLink.opacity(scheme == .dark ? 0.42 : 0.38)
    }

    public static func primaryLabel(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.961, green: 0.961, blue: 0.969)
            : Color(red: 0.07, green: 0.07, blue: 0.09)
    }

    public static func secondaryLabel(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.557, green: 0.557, blue: 0.576)
            : Color(red: 0.38, green: 0.38, blue: 0.42)
    }

    public static func tertiaryLabel(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.388, green: 0.388, blue: 0.400)
            : Color(red: 0.55, green: 0.55, blue: 0.58)
    }

    public static func barrierScrim(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.black.opacity(0.50) : Color.black.opacity(0.24)
    }
}
