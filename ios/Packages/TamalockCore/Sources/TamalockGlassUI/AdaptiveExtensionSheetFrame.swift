import SwiftUI

/// Adaptive floating container for native iOS/iPadOS & macOS extensions:
/// - Compact (`< 600pt`): Bottom-docked `38pt` smoked-crystal sheet with drag handle
/// - Wide (`>= 600pt`, iPad & macOS): Centered `38pt` floating sheet (`maxWidth: 400`)
/// - Scrim tap or downward drag dismisses cleanly (zero `✕` button).
public struct AdaptiveExtensionSheetFrame<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var dragOffset: CGFloat = 0

    private let onDismiss: () -> Void
    private let content: Content

    public init(
        onDismiss: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.onDismiss = onDismiss
        self.content = content()
    }

    public var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width >= 600

            ZStack(alignment: isWide ? .center : .bottom) {
                GlassDesignTokens.barrierScrim(colorScheme)
                    .ignoresSafeArea()
                    .onTapGesture(perform: onDismiss)

                SmokedCrystalSheetContainer(showGrabber: !isWide) {
                    content
                }
                .frame(maxWidth: isWide ? GlassDesignTokens.wideMaxWidth : .infinity)
                .padding(.horizontal, isWide ? 24 : 10)
                .padding(.bottom, isWide ? 24 : 10)
                .offset(y: max(0, dragOffset))
                .gesture(
                    DragGesture(minimumDistance: 12)
                        .onChanged { value in
                            if value.translation.height > 0 {
                                dragOffset = min(value.translation.height, 220)
                            }
                        }
                        .onEnded { value in
                            if value.translation.height > 72 || value.predictedEndTranslation.height > 180 {
                                onDismiss()
                            } else {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                    dragOffset = 0
                                }
                            }
                        }
                )
            }
        }
    }
}
