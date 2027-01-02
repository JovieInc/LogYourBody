//
// HomeV2ActionButtonPage.swift
// LogYourBody
//
import SwiftUI
import UIKit

enum HomeV2ActionButtonCopy {
    static let title = "Hold it to log"
    /// Bold words are the ones to look for on the screen.
    static let steps = [
        "Tap back to the main **Settings** list, then tap **Action Button**",
        "Swipe to **Shortcut** and tap **Choose a Shortcut**",
        "Pick **LogYourBody**, then **Log Weight**"
    ]
    static let openSettings = "Open Settings"
    static let replaces = "This replaces what the button does now."
    static let tryTitle = "Now hold the button"
    static let tryDetail = "Your iPhone asks for your weight, and LogYourBody saves it."
    static let done = "Done"
    static let stepsAgain = "See the steps again"
    static let back = "Back"
}

/// How to set the Action button to log a weight. The app can't set it or see
/// whether it is set, so coming back from Settings says what to try.
struct HomeV2ActionButtonPage: View {
    @State private var hasOpenedSettings = false
    @State private var isBack = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            HomeV2ScreenHeader {
                HomeV2HeaderIconButton(
                    systemImage: "arrow.left", label: HomeV2ActionButtonCopy.back,
                    identifier: "action_button_back"
                ) { dismiss() }
            } trailing: {
                EmptyView()
            }
            ScrollView {
                VStack(spacing: HomeV2Tokens.Space.compact) {
                    HomeV2ActionButtonArt()
                    if isBack { tryIt } else { steps }
                }
                .padding(.bottom, HomeV2Tokens.Space.margin)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .readerWidth(.form)
        .background(HomeV2Tokens.Colors.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, hasOpenedSettings { isBack = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("action_button_page")
        #if DEBUG
        .onAppear { isBack = ProcessInfo.processInfo.arguments.contains("-lybUITestActionButtonBack") }
        #endif
    }

    private var steps: some View {
        VStack(spacing: HomeV2Tokens.Space.margin) {
            SetupQuestion(title: HomeV2ActionButtonCopy.title, top: 0)
            HomeV2NumberedSteps(steps: HomeV2ActionButtonCopy.steps)
            VStack(spacing: HomeV2Tokens.Space.row) {
                HomeV2SmallButton(title: HomeV2ActionButtonCopy.openSettings, identifier: "action_button_settings") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    hasOpenedSettings = true
                    openURL(url)
                }
                Text(HomeV2ActionButtonCopy.replaces)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, HomeV2Tokens.Space.inset)
        }
    }

    private var tryIt: some View {
        VStack(spacing: HomeV2Tokens.Space.margin) {
            SetupQuestion(title: HomeV2ActionButtonCopy.tryTitle, detail: HomeV2ActionButtonCopy.tryDetail, top: 0)
                .frame(maxWidth: HomeV2StepsLayout.width)
            VStack(spacing: 0) {
                HomeV2SmallButton(title: HomeV2ActionButtonCopy.done, identifier: "action_button_done") { dismiss() }
                SetupQuietButton(action: SetupAction(
                    title: HomeV2ActionButtonCopy.stepsAgain, identifier: "action_button_steps_again"
                ) { isBack = false })
            }
        }
    }
}

enum HomeV2StepsLayout {
    static let width: CGFloat = 300
    static let numberWidth: CGFloat = 24
}

/// Steps to follow in another app, with the words to tap in white.
struct HomeV2NumberedSteps: View {
    let steps: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.row) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text("\(index + 1)")
                        .monospacedDigit()
                        .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                        .frame(minWidth: HomeV2StepsLayout.numberWidth, alignment: .leading)
                    Text(Self.highlighted(step))
                        .foregroundStyle(HomeV2Tokens.Colors.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: HomeV2StepsLayout.width, alignment: .leading)
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .accessibilityIdentifier("numbered_steps")
    }

    static func highlighted(_ step: String) -> AttributedString {
        guard var text = try? AttributedString(markdown: step) else { return AttributedString(step) }
        for run in text.runs where run.inlinePresentationIntent == .stronglyEmphasized {
            text[run.range].inlinePresentationIntent = nil
            text[run.range].foregroundColor = HomeV2Tokens.Colors.ink
        }
        return text
    }
}

/// The phone's left edge with the Action button lit. Decoration only.
struct HomeV2ActionButtonArt: View {
    private enum Size {
        static let height: CGFloat = 300
        static let edge: CGFloat = 5
        static let corner: CGFloat = 76
        static let phone = CGSize(width: 420, height: 560)
        /// Where the phone's left edge sits across the page.
        static let share: CGFloat = 0.39
        static let button = CGSize(width: 8, height: 36)
        static let volume = CGSize(width: 5, height: 54)
        static let buttonTop: CGFloat = 96
        static let volumeTops: [CGFloat] = [170, 238]
        static let glow: CGFloat = 130
    }

    var body: some View {
        GeometryReader { proxy in
            let left = proxy.size.width * Size.share
            ZStack(alignment: .topLeading) {
                RadialGradient(
                    colors: [HomeV2Tokens.Colors.ink.opacity(0.42), HomeV2Tokens.Metric.steps.opacity(0.14), .clear],
                    center: .center, startRadius: 0, endRadius: Size.glow
                )
                .frame(width: Size.glow * 2, height: Size.glow * 2)
                .offset(x: left - Size.glow, y: Size.buttonTop + Size.button.height / 2 - Size.glow)
                RoundedRectangle(cornerRadius: Size.corner, style: .continuous)
                    .fill(HomeV2Tokens.Colors.elevated.opacity(0.5))
                    .strokeBorder(HomeV2Tokens.Colors.tertiary, lineWidth: Size.edge)
                    .frame(width: Size.phone.width, height: Size.phone.height)
                    .offset(x: left)
                ForEach(Size.volumeTops, id: \.self) { top in
                    Capsule()
                        .fill(HomeV2Tokens.Colors.floating)
                        .frame(width: Size.volume.width, height: Size.volume.height)
                        .offset(x: left - Size.volume.width, y: top)
                }
                Capsule()
                    .fill(HomeV2Tokens.Colors.ink)
                    .frame(width: Size.button.width, height: Size.button.height)
                    .offset(x: left - Size.button.width, y: Size.buttonTop)
            }
            .frame(width: proxy.size.width, height: Size.height, alignment: .topLeading)
        }
        .frame(height: Size.height)
        .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
        .accessibilityHidden(true)
    }
}
