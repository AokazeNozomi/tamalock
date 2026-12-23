import SwiftUI

/// High-legibility `52pt` recessed translucent password capsule (`r = 24`)
/// with an optional integrated `36pt` Option D Face ID / Touch ID circle button.
public struct RecessedPasswordCapsule: View {
    @Environment(\.colorScheme) private var colorScheme

    @Binding private var password: String
    private let placeholder: String
    private let hasError: Bool
    private let isDisabled: Bool
    private let biometricSymbol: String?
    private let biometricSelected: Bool
    private let onBiometricTap: (() -> Void)?
    private let onSubmit: () -> Void

    public init(
        password: Binding<String>,
        placeholder: String = "Password",
        hasError: Bool = false,
        isDisabled: Bool = false,
        biometricSymbol: String? = nil,
        biometricSelected: Bool = false,
        onBiometricTap: (() -> Void)? = nil,
        onSubmit: @escaping () -> Void = {}
    ) {
        self._password = password
        self.placeholder = placeholder
        self.hasError = hasError
        self.isDisabled = isDisabled
        self.biometricSymbol = biometricSymbol
        self.biometricSelected = biometricSelected
        self.onBiometricTap = onBiometricTap
        self.onSubmit = onSubmit
    }

    public var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: GlassDesignTokens.inputCornerRadius,
            style: .continuous
        )
        HStack(spacing: 8) {
            SecureField(placeholder, text: $password)
                .textFieldStyle(.plain)
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(GlassDesignTokens.primaryLabel(colorScheme))
                .disabled(isDisabled)
                .submitLabel(.done)
                .onSubmit(onSubmit)

            if let biometricSymbol, let onBiometricTap {
                Button(action: onBiometricTap) {
                    Image(systemName: biometricSymbol)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(
                            biometricSelected
                                ? GlassDesignTokens.selectedAccentIcon
                                : GlassDesignTokens.secondaryLabel(colorScheme)
                        )
                        .frame(width: 36, height: 36)
                        .background(
                            Circle().fill(
                                biometricSelected
                                    ? GlassDesignTokens.selectedAccentFill(colorScheme)
                                    : GlassDesignTokens.nestedTrackFill(colorScheme)
                            )
                        )
                        .overlay(
                            Circle().strokeBorder(
                                biometricSelected
                                    ? GlassDesignTokens.selectedAccentBorder(colorScheme)
                                    : GlassDesignTokens.recessedInputBorder(colorScheme),
                                lineWidth: 0.75
                            )
                        )
                }
                .buttonStyle(.plain)
                .disabled(isDisabled)
                .accessibilityLabel("Unlock with Biometrics")
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, biometricSymbol != nil ? 7 : 16)
        .frame(height: GlassDesignTokens.inputHeight)
        .background(shape.fill(GlassDesignTokens.recessedInputFill(colorScheme)))
        .overlay(
            shape.strokeBorder(
                hasError
                    ? GlassDesignTokens.destructive.opacity(0.75)
                    : GlassDesignTokens.recessedInputBorder(colorScheme),
                lineWidth: hasError ? 1.0 : 0.75
            )
        )
    }
}
