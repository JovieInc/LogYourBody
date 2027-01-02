//
// SetupScreen.swift
// LogYourBody
//
import SwiftUI

/// Measures from the approved setup drawings that Today and Check-in don't share.
enum SetupLayout {
    static let questionTop: CGFloat = 40
    static let questionSize: CGFloat = 28
    static let headlineSize: CGFloat = 46
    static let startHeadlineSize: CGFloat = 38
    static let numberTop: CGFloat = 48
    static let stepHeight: CGFloat = 2
    static let stepGap: CGFloat = 4
    /// Headlines over a picture stay inside the curve of the screen's corners.
    static let headlineInset: CGFloat = 56
    static let headlineBottom: CGFloat = 28
    static let progressWidth: CGFloat = 200
    static let progressHeight: CGFloat = 4
    static let unitWidth: CGFloat = 136
    static let unitHeight: CGFloat = 28
    static let noteWidth: CGFloat = 270
    static let detailWidth: CGFloat = 304
    static let noteInk: Double = 0.86
    static let fieldTop: CGFloat = 32
    static let fieldRadius: CGFloat = 14
    static let photoHeight: CGFloat = 440
    static let photoRadius: CGFloat = 22
    /// The most of the screen a photo may take, so its words stay in view.
    static let photoShare: CGFloat = 0.74
}

/// One setup screen: back and the step bars on top, the content, and the main
/// button bottom right above an optional keypad.
struct SetupScreen<Backdrop: View, Content: View, Footer: View>: View {
    var progress: OnboardingFlowViewModel.ProgressContext?
    var onBack: (() -> Void)?
    /// Nil on screens the launch inventory keeps off its list.
    var screen: WorldClassScreen?
    var contentAlignment: Alignment = .top
    @ViewBuilder let backdrop: () -> Backdrop
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer
    @State private var viewportHeight: CGFloat = 0

    @ViewBuilder var body: some View {
        if let screen {
            layout.worldClassScreen(screen)
        } else {
            layout
        }
    }

    private var layout: some View {
        VStack(spacing: 0) {
            if progress != nil || onBack != nil {
                SetupTopBar(progress: progress, onBack: onBack)
            }
            ScrollView {
                content()
                    .frame(maxWidth: .infinity, minHeight: viewportHeight, alignment: contentAlignment)
                    .readerWidth(.onboarding)
            }
            .scrollIndicators(.hidden)
            // Always gives a little, so a swipe that starts on a row moves the page and never presses the row.
            .scrollBounceBehavior(.always, axes: .vertical)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                viewportHeight = height
            }
            .accessibilityIdentifier("onboarding_scaffold_scroll")
            footer()
                .readerWidth(.onboarding)
        }
        .background {
            ZStack {
                HomeV2Tokens.Colors.canvas
                backdrop()
                    .accessibilityHidden(true)
            }
            .ignoresSafeArea()
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
    }
}

/// A full-bleed picture behind a setup screen. The pictures already sink to
/// the page black where the words and the button sit.
struct SetupBackdrop: View {
    enum Picture: String {
        case bench = "SetupBench"
        case formLow = "SetupFormLow"
        case formTall = "SetupFormTall"
        case formSide = "SetupFormSide"
    }

    let picture: Picture
    var isMirrored = false
    /// The shape sinks into the dark before the words at the bottom start.
    var fadesUnderWords = false

    var body: some View {
        Color.clear
            .overlay(alignment: .bottom) {
                Image(picture.rawValue)
                    .resizable()
                    .scaledToFill()
            }
            .clipped()
            .scaleEffect(x: isMirrored ? -1 : 1)
            .overlay {
                if fadesUnderWords {
                    LinearGradient(
                        stops: [
                            .init(color: HomeV2Tokens.Colors.canvas.opacity(0), location: 0.5),
                            .init(color: HomeV2Tokens.Colors.canvas, location: 0.76)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                }
            }
    }
}

/// Back, then one thin bar per step. No percentage and no label.
struct SetupTopBar: View {
    let progress: OnboardingFlowViewModel.ProgressContext?
    let onBack: (() -> Void)?

    var body: some View {
        HStack(spacing: HomeV2Tokens.Space.tight) {
            if let onBack {
                HomeV2HeaderIconButton(
                    systemImage: "arrow.left", label: SetupCopy.back, identifier: "setup_back_button", action: onBack
                )
            } else {
                balance
            }
            if let progress {
                steps(progress)
            } else {
                Spacer(minLength: 0)
            }
            balance
        }
        .padding(.horizontal, HomeV2Tokens.Space.tight)
        .readerWidth(.onboarding)
    }

    private var balance: some View {
        Color.clear
            .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
            .accessibilityHidden(true)
    }

    private func steps(_ progress: OnboardingFlowViewModel.ProgressContext) -> some View {
        HStack(spacing: SetupLayout.stepGap) {
            ForEach(0..<progress.totalCount, id: \.self) { index in
                Capsule()
                    .fill(index < progress.currentIndex ? HomeV2Tokens.Colors.ink : HomeV2Tokens.Colors.floating)
                    .frame(height: SetupLayout.stepHeight)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(progress.label)
        .accessibilityValue(SetupCopy.step(progress.currentIndex, of: progress.totalCount))
        .accessibilityIdentifier("setup_steps")
    }
}

struct SetupAction {
    let title: String
    var systemImage: String?
    var isEnabled = true
    let identifier: String
    let action: () -> Void
}

/// The main button bottom right and a quiet choice in words bottom left.
struct SetupActionBar: View {
    var quiet: SetupAction?
    var main: SetupAction?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: HomeV2Tokens.Space.tight) {
                quietButton
                Spacer(minLength: HomeV2Tokens.Space.tight)
                mainButton
            }
            VStack(alignment: .trailing, spacing: 0) {
                quietButton
                mainButton
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, HomeV2Tokens.MainAction.trailing)
        .padding(.top, HomeV2Tokens.Space.tight)
        .padding(.bottom, CheckInLayout.actionBottom)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    @ViewBuilder private var quietButton: some View {
        if let quiet {
            SetupQuietButton(action: quiet)
        }
    }

    @ViewBuilder private var mainButton: some View {
        if let main {
            HomeV2SmallButton(
                title: main.title,
                systemImage: main.systemImage,
                isEnabled: main.isEnabled,
                identifier: main.identifier,
                action: main.action
            )
            .keyboardShortcut(.defaultAction)
        }
    }
}

struct SetupQuietButton: View {
    let action: SetupAction
    @Environment(\.hitTarget) private var hitTarget

    var body: some View {
        Button(action: action.action) {
            Text(action.title)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, weight: .medium, relativeTo: .subheadline)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: hitTarget, minHeight: hitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!action.isEnabled)
        .accessibilityIdentifier(action.identifier)
    }
}

/// A picture, a large headline and a thin bar while something is being read.
struct SetupReading: View {
    let title: String
    let picture: SetupBackdrop.Picture
    var progress: OnboardingFlowViewModel.ProgressContext?
    var onBack: (() -> Void)?
    let screen: WorldClassScreen

    var body: some View {
        SetupScreen(progress: progress, onBack: onBack, screen: screen, contentAlignment: .bottom) {
            SetupBackdrop(picture: picture)
        } content: {
            VStack(alignment: .leading, spacing: HomeV2Tokens.Space.margin) {
                SetupHeadline(title: title)
                SetupReadingBar()
            }
            .padding(.horizontal, SetupLayout.headlineInset)
            .padding(.bottom, HomeV2Tokens.MainAction.bottom)
            .accessibilityElement(children: .combine)
            .accessibilityValue(SetupCopy.pleaseWait)
        } footer: {
            EmptyView()
        }
    }
}

/// The large headline over a picture, with one line under it when it helps.
struct SetupHeadline: View {
    let title: String
    var detail: String?
    var size = SetupLayout.headlineSize

    var body: some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.row) {
            Text(title)
                .font(HomeV2Tokens.Editor.display(size: size, weight: .regular, relativeTo: .largeTitle))
                .kerning(-size * 0.03)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Fills slowly and stops short of the end, because nothing reports how far
/// along a read is. It stands still under Reduce Motion.
struct SetupReadingBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fraction: CGFloat = 0.12

    var body: some View {
        Capsule()
            .fill(HomeV2Tokens.Colors.floating)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(HomeV2Tokens.Colors.ink)
                    .frame(width: SetupLayout.progressWidth * fraction)
            }
            .frame(width: SetupLayout.progressWidth, height: SetupLayout.progressHeight)
            .accessibilityHidden(true)
            .onAppear {
                guard !reduceMotion else {
                    fraction = 0.6
                    return
                }
                withAnimation(.easeOut(duration: 8)) {
                    fraction = 0.92
                }
            }
    }
}
