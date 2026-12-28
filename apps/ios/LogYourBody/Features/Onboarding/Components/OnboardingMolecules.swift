import SwiftUI

// MARK: - Progress Indicator

struct OnboardingProgressIndicator: View {
    @Environment(\.theme)
    private var theme

    let context: OnboardingFlowViewModel.ProgressContext

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xs) {
            Text("\(context.label) · \(Int((context.fractionComplete * 100).rounded()))%")
                .font(theme.typography.labelSmall)
                .foregroundStyle(theme.colors.textSecondary)

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(theme.colors.surfaceTertiary.opacity(0.55))

                    Capsule()
                        .fill(theme.colors.primary)
                        .frame(
                            width: min(
                                max(geometry.size.width * context.fractionComplete, 12),
                                geometry.size.width
                            )
                        )
                }
            }
            .frame(height: 3)
        }
    }
}

// MARK: - Page Template

struct OnboardingScaffold<Content: View, CTA: View>: View {
    @Environment(\.theme)
    private var theme

    let showsCTA: Bool
    let content: Content
    let cta: CTA

    init(
        showsCTA: Bool = true,
        @ViewBuilder content: () -> Content,
        @ViewBuilder cta: () -> CTA
    ) {
        self.showsCTA = showsCTA
        self.content = content()
        self.cta = cta()
    }

    var body: some View {
        ZStack {
            theme.colors.background
                .ignoresSafeArea()

            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(.horizontal, JovieTokens.screenInset)
                    .padding(.top, theme.spacing.xs)
                    .padding(.bottom, showsCTA ? theme.spacing.lg : theme.spacing.xl)
                    .readerWidth(.onboarding)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .accessibilityIdentifier("onboarding_scaffold_scroll")
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if showsCTA {
                ctaContainer
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private var ctaContainer: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(theme.colors.border.opacity(JovieTokens.hairlineOpacity))
                .frame(height: 1)

            cta
                .padding(.horizontal, JovieTokens.screenInset)
                .padding(.vertical, theme.spacing.sm)
                .readerWidth(.onboarding)
        }
        .background(
            theme.colors.background
                .opacity(0.96)
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

struct OnboardingPageTemplate<Content: View, Footer: View>: View {
    @Environment(\.theme)
    private var theme

    let title: String
    let subtitle: String?
    var showsBackButton: Bool
    var onBack: (() -> Void)?
    var content: Content
    var footer: Footer
    var progress: OnboardingFlowViewModel.ProgressContext?
    var screen: WorldClassScreen?
    var hasFooter: Bool

    init(
        title: String,
        subtitle: String? = nil,
        showsBackButton: Bool = true,
        onBack: (() -> Void)? = nil,
        progress: OnboardingFlowViewModel.ProgressContext? = nil,
        screen: WorldClassScreen? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) {
        self.title = title
        self.subtitle = subtitle
        self.showsBackButton = showsBackButton
        self.onBack = onBack
        self.content = content()
        self.footer = footer()
        self.progress = progress
        self.screen = screen
        self.hasFooter = true
    }

    var body: some View {
        Group {
            if let screen {
                scaffold.worldClassScreen(screen)
            } else {
                scaffold
            }
        }
    }

    private var scaffold: some View {
        OnboardingScaffold(showsCTA: hasFooter) {
            contentStack
        } cta: {
            footer
        }
    }

    private var contentStack: some View {
        VStack(alignment: .leading, spacing: theme.spacing.lg) {
            header

            content
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: theme.spacing.md) {
            if showsBackButton {
                Button(action: {
                    onBack?()
                }, label: {
                    Image(systemName: "chevron.left")
                        .font(theme.typography.labelLarge)
                        .foregroundStyle(theme.colors.text)
                        .padding(theme.spacing.xs)
                        .systemBGlassSurface(
                            cornerRadius: JovieTokens.controlHeight,
                            tint: theme.colors.text,
                            tintOpacity: 0.05,
                            borderColor: theme.colors.border,
                            borderOpacity: 0.5
                        )
                        .clipShape(Circle())
                })
                .buttonStyle(.plain)
                .jovieTouchTarget()
                .accessibilityLabel("Back")
            }

            if let progress {
                OnboardingProgressIndicator(context: progress)
            }

            OnboardingTitleText(text: title, alignment: .leading)

            if let subtitle {
                OnboardingSubtitleText(text: subtitle, alignment: .leading)
            }
        }
    }
}

extension OnboardingPageTemplate where Footer == EmptyView {
    init(
        title: String,
        subtitle: String? = nil,
        showsBackButton: Bool = true,
        onBack: (() -> Void)? = nil,
        progress: OnboardingFlowViewModel.ProgressContext? = nil,
        screen: WorldClassScreen? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.showsBackButton = showsBackButton
        self.onBack = onBack
        self.content = content()
        self.footer = EmptyView()
        self.progress = progress
        self.screen = screen
        self.hasFooter = false
    }
}
