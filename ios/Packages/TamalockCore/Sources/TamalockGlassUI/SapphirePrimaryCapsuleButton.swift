import SwiftUI

/// Translucent sapphire primary CTA capsule (`50pt` height, zero neon glow)
/// supporting an inline determinate progress fill (`Encrypting 2 of 3…`).
public struct SapphirePrimaryCapsuleButton: View {
    @Environment(\.colorScheme) private var colorScheme

    private let title: String
    private let isLoading: Bool
    private let isDisabled: Bool
    private let progress: Double?
    private let action: () -> Void

    public init(
        title: String,
        isLoading: Bool = false,
        isDisabled: Bool = false,
        progress: Double? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.isLoading = isLoading
        self.isDisabled = isDisabled
        self.progress = progress
        self.action = action
    }

    public var body: some View {
        let enabled = !isDisabled && !isLoading
        let fillAlpha: Double = colorScheme == .dark
            ? (enabled ? 0.52 : 0.24)
            : (enabled ? 0.88 : 0.40)

        Button(action: action) {
            ZStack {
                if let progress, progress > 0 {
                    GeometryReader { geo in
                        Capsule()
                            .fill(GlassDesignTokens.accentSapphire.opacity(0.55))
                            .frame(width: geo.size.width * min(max(progress, 0.05), 1.0))
                            .animation(.easeOut(duration: 0.2), value: progress)
                    }
                    .clipShape(Capsule())
                }

                HStack(spacing: 8) {
                    if isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    }
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(Color.white.opacity(enabled || isLoading ? 1.0 : 0.6))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: GlassDesignTokens.ctaHeight)
            .background(Capsule().fill(GlassDesignTokens.accentSapphire.opacity(fillAlpha)))
            .overlay(
                Capsule().strokeBorder(
                    GlassDesignTokens.accentLink.opacity(enabled || isLoading ? 0.56 : 0.22),
                    lineWidth: 0.75
                )
            )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
