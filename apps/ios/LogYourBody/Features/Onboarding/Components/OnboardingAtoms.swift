import SwiftUI

// MARK: - Words

struct OnboardingTitleText: View {
    @Environment(\.theme)
    private var theme

    let text: String
    var alignment: TextAlignment = .center

    var body: some View {
        Text(text)
            .font(theme.typography.headlineMedium)
            .multilineTextAlignment(alignment)
            .foregroundStyle(theme.colors.text)
            .accessibilityAddTraits(.isHeader)
    }
}

struct OnboardingSubtitleText: View {
    @Environment(\.theme)
    private var theme

    let text: String
    var alignment: TextAlignment = .center

    var body: some View {
        Text(text)
            .font(theme.typography.bodyMedium)
            .foregroundStyle(theme.colors.textSecondary)
            .multilineTextAlignment(alignment)
    }
}

// MARK: - Buttons

struct OnboardingPrimaryButtonStyle: ButtonStyle {
    @Environment(\.theme)
    private var theme

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func makeBody(configuration: Self.Configuration) -> some View {
        configuration.label
            .font(theme.typography.labelLarge)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .frame(minHeight: JovieTokens.controlHeight)
            .foregroundStyle(isEnabled ? theme.colors.background : theme.colors.background.opacity(0.55))
            .background(
                RoundedRectangle(
                    cornerRadius: dynamicTypeSize.isAccessibilitySize ? theme.radius.card : JovieTokens.controlHeight,
                    style: .continuous
                )
                    .fill(theme.colors.text.opacity(buttonOpacity(isPressed: configuration.isPressed)))
            )
            .jovieTouchTarget()
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(reduceMotion ? nil : theme.animation.fast, value: configuration.isPressed)
    }

    private func buttonOpacity(isPressed: Bool) -> Double {
        guard isEnabled else { return 0.35 }
        return isPressed ? 0.92 : 1
    }
}

struct OnboardingSecondaryButtonStyle: ButtonStyle {
    @Environment(\.theme)
    private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func makeBody(configuration: Self.Configuration) -> some View {
        configuration.label
            .font(theme.typography.labelLarge)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .frame(minHeight: JovieTokens.compactControlHeight)
            .jovieTouchTarget()
            .foregroundStyle(theme.colors.text)
            .systemBGlassSurface(
                cornerRadius: dynamicTypeSize.isAccessibilitySize ? theme.radius.card : JovieTokens.controlHeight,
                tint: theme.colors.text,
                tintOpacity: configuration.isPressed ? 0.05 : 0.035,
                borderColor: theme.colors.border,
                borderOpacity: 0.65
            )
            .clipShape(RoundedRectangle(
                cornerRadius: dynamicTypeSize.isAccessibilitySize ? theme.radius.card : JovieTokens.controlHeight,
                style: .continuous
            ))
            .animation(reduceMotion ? nil : theme.animation.fast, value: configuration.isPressed)
    }
}

struct OnboardingTextButton: View {
    @Environment(\.theme)
    private var theme

    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(theme.typography.labelMedium)
                .foregroundStyle(theme.colors.primary)
                .padding(.vertical, 8)
                .jovieTouchTarget()
        }
    }
}
