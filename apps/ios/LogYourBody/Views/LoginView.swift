//
// LoginView.swift
// LogYourBody
//

import SwiftUI

struct AppleSignInActionButton<Label: View>: View {
    @EnvironmentObject private var authManager: AuthManager
    @Binding private var isLoading: Bool

    private let identifier: String
    private let isEnabled: Bool
    private let onAttempt: () -> Void
    private let onSignedIn: () -> Void
    private let onAlreadySignedIn: () -> Void
    private let onCancelled: () -> Void
    private let onFailure: (Error) -> Void
    private let label: (Bool) -> Label

    init(
        isLoading: Binding<Bool>,
        identifier: String,
        isEnabled: Bool = true,
        onAttempt: @escaping () -> Void = {},
        onSignedIn: @escaping () -> Void = {},
        onAlreadySignedIn: @escaping () -> Void = {},
        onCancelled: @escaping () -> Void = {},
        onFailure: @escaping (Error) -> Void,
        @ViewBuilder label: @escaping (Bool) -> Label
    ) {
        self._isLoading = isLoading
        self.identifier = identifier
        self.isEnabled = isEnabled
        self.onAttempt = onAttempt
        self.onSignedIn = onSignedIn
        self.onAlreadySignedIn = onAlreadySignedIn
        self.onCancelled = onCancelled
        self.onFailure = onFailure
        self.label = label
    }

    var body: some View {
        Button(action: authenticate) {
            label(isLoading)
        }
        .disabled(!isEnabled || isLoading || (!authManager.isAuthenticated && !authManager.isAuthProviderReady))
        .accessibilityIdentifier(identifier)
    }

    private func authenticate() {
        guard !isLoading else { return }
        isLoading = true
        onAttempt()

        Task { @MainActor in
            defer { isLoading = false }
            guard !authManager.isAuthenticated else {
                onAlreadySignedIn()
                return
            }

            do {
                try await authManager.signInWithApple()
                onSignedIn()
            } catch AuthError.cancelled {
                onCancelled()
            } catch {
                onFailure(error)
            }
        }
    }
}

/// Geometry of the 390 x 844 sign-in drawing. The mark in the photo names the app, so the drawer has no title.
enum SignInLayout {
    static let referenceHeight: CGFloat = 844
    /// Drawer top in the drawing with all three methods (Google, Apple, email).
    static let fullDrawerTop: CGFloat = 592
    static let fullRowCount = 3
    static let rowPitch: CGFloat = 44
    static let drawerRadius: CGFloat = 28
    /// Drawer edge to the visible top of the first button.
    static let formInset: CGFloat = 28
    static let statusGap: CGFloat = 12
    static let rowWidth: CGFloat = 300
    static let rowVisibleHeight: CGFloat = 32
    static let rowTarget: CGFloat = 44
    static let rowLabelSize: CGFloat = 15
    static let troubleGap: CGFloat = 8
    static let troubleInset: CGFloat = 16
    static let troubleSize: CGFloat = 12
    static let legalSize: CGFloat = 11
    static let problemTitleSize: CGFloat = 24
    static let problemDetailSize: CGFloat = 14
    static let photoHeightRatio: CGFloat = 1.13
    static let minimumPhotoPeek: CGFloat = 96

    static let drawerFill = HomeV2Palette.signInDrawer
    static let troubleInk = HomeV2Palette.signInTrouble
    static let legalInk = HomeV2Palette.signInLegal
    static let appleFill = Color.white
    static let appleInk = Color.black
    static let waitingFill = HomeV2Palette.floating
    static let waitingInk = HomeV2Palette.ink.opacity(0.86)

    /// Each missing method lowers the drawer by one row, so one row sits at 680 and three at 592.
    static func referenceDrawerTop(rowCount: Int) -> CGFloat {
        fullDrawerTop + rowPitch * CGFloat(max(0, fullRowCount - rowCount))
    }

    static func drawerTop(screenHeight: CGFloat, rowCount: Int) -> CGFloat {
        (screenHeight * referenceDrawerTop(rowCount: rowCount) / referenceHeight).rounded()
    }
}

enum SignInCopy {
    /// Read by VoiceOver as the screen heading; the drawer never shows it.
    static let title = "Log in to \(ProductRegistry.appName)"
    static let continueWithApple = "Continue with Apple"
    static let openingApple = "Opening Apple"
    static let trouble = "Trouble signing in?"
    static let retry = "Try again"
    static let legal = "By continuing you agree to the [Terms](lyb-legal://terms) and [Privacy Policy](lyb-legal://privacy)."
    static let supportURL = URL(string: "\(ProductRegistry.Hosts.marketing)/support")

    static var legalText: AttributedString {
        var text = (try? AttributedString(markdown: legal)) ?? AttributedString(legal)
        for run in text.runs where run.link != nil {
            text[run.range].underlineStyle = .single
        }
        return text
    }
}

/// Why there is no account yet, and what to do about it.
enum SignInProblem: Equatable {
    case notFinished
    case locked
    /// Our side isn't set up to sign anyone in, so Apple isn't offered.
    case notReady

    var title: String { self == .notReady ? "Sign-in isn’t ready" : "Sign-in didn’t finish" }

    var detail: String {
        switch self {
        case .notFinished: "Check your connection, then try Apple again."
        case .locked: "Unlock your iPhone, then try Apple again."
        case .notReady: "This one’s on us. Give it a minute, then try again."
        }
    }

    init(_ error: Error) {
        self = error is KeychainError ? .locked : .notFinished
    }
}

/// Sign-in methods this app offers, in order. Google and email join when Jovie identity accepts them here.
enum SignInMethod: CaseIterable {
    case apple

    static let available: [SignInMethod] = [.apple]
}

/// The one sign-in screen: photo on top, the form in a drawer.
struct LoginView: View {
    @EnvironmentObject private var authManager: AuthManager
    @Environment(\.openURL) private var openURL
    @State private var isLoading = false
    @State private var failure: SignInProblem?
    @State private var isRetrying = false
    @State private var legalDocument: LegalDocumentView.LegalDocumentType?

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let screenHeight = proxy.size.height + insets.top + insets.bottom
            let drawerTop = SignInLayout.drawerTop(screenHeight: screenHeight, rowCount: SignInMethod.available.count)
            let drawerHeight = max(0, screenHeight - drawerTop - insets.bottom)

            ZStack(alignment: .bottom) {
                photo(drawerTop: drawerTop)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    Spacer(minLength: SignInLayout.minimumPhotoPeek)
                        .frame(maxWidth: .infinity)
                        .overlay {
                            // The spacer ends at the actual drawer, including at accessibility sizes.
                            GeometryReader { space in
                                let center = SplashBGeometry.centerY(screenHeight: screenHeight) - insets.top
                                if SplashBGeometry.fits(centerY: center, availableHeight: space.size.height) {
                                    LaunchMark()
                                        .position(x: space.size.width / 2, y: center)
                                }
                            }
                        }
                    ViewThatFits(in: .vertical) {
                        drawer(minHeight: drawerHeight)
                        ScrollView {
                            drawer(minHeight: drawerHeight)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .background(SignInLayout.drawerFill.ignoresSafeArea(edges: .bottom))
                    }
                }
            }
        }
        .background(SignInLayout.drawerFill.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .sheet(item: $legalDocument) { document in
            NavigationStack { LegalDocumentView(documentType: document) }
        }
        .onAppear {
            AppServicePorts.analyticsTracker.track(event: "login_view")
            if CaptureState.name == "sign-in-opening" { isLoading = true }
            if CaptureState.name == "sign-in-failed" { failure = .notFinished }
            if CaptureState.name == "sign-in-not-ready" { authManager.authProviderInitError = "Made-up outage" }
        }
        .worldClassScreen(.signIn)
    }

    private func photo(drawerTop: CGFloat) -> some View {
        Color.black
            .frame(maxWidth: .infinity)
            .frame(height: drawerTop + SignInLayout.drawerRadius)
            .overlay(alignment: .top) {
                Image("SignInPhoto")
                    .resizable()
                    .scaledToFill()
                    .frame(height: drawerTop * SignInLayout.photoHeightRatio, alignment: .top)
            }
            .clipped()
            .accessibilityHidden(true)
    }

    private func drawer(minHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            spokenHeading

            if let problem {
                words(for: problem)
            }

            if problem == .notReady {
                retryRow
            } else {
                appleRow
            }

            troubleRow
                .padding(.top, -(SignInLayout.rowTarget - SignInLayout.rowVisibleHeight) / 2)

            legalLine
        }
        .padding(.horizontal, JovieTokens.screenInset)
        .padding(.bottom, JovieTokens.compactInset)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .top)
        .background(alignment: .top) {
            UnevenRoundedRectangle(
                topLeadingRadius: SignInLayout.drawerRadius,
                topTrailingRadius: SignInLayout.drawerRadius,
                style: .continuous
            )
            .fill(SignInLayout.drawerFill)
            .ignoresSafeArea(edges: .bottom)
        }
    }

    /// Inset above the form that carries the screen heading for VoiceOver.
    private var spokenHeading: some View {
        Color.clear
            .frame(height: SignInLayout.formInset - (SignInLayout.rowTarget - SignInLayout.rowVisibleHeight) / 2)
            .accessibilityRepresentation {
                Text(SignInCopy.title)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("sign_in_title")
            }
    }

    private var problem: SignInProblem? {
        isRetrying || authManager.authProviderInitError != nil ? .notReady : failure
    }

    /// Takes no space until there is something to say, then the drawer grows.
    private func words(for problem: SignInProblem) -> some View {
        VStack(spacing: HomeV2Tokens.Space.tight / 2) {
            Text(problem.title)
                .font(HomeV2Tokens.Editor.display(size: SignInLayout.problemTitleSize, weight: .medium, relativeTo: .title2))
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .accessibilityAddTraits(.isHeader)
            Text(problem.detail)
                .scaledSystemFont(size: SignInLayout.problemDetailSize, relativeTo: .subheadline)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: SignInLayout.rowWidth)
        .padding(.bottom, SignInLayout.statusGap)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sign_in_error")
    }

    private var retryRow: some View {
        Button {
            isRetrying = true
            Task {
                await authManager.retryAuthProviderInitialization()
                isRetrying = false
            }
        } label: {
            SignInRowLabel(title: SignInCopy.retry, isWaiting: isRetrying)
        }
        .buttonStyle(.plain)
        .disabled(isRetrying)
        .accessibilityIdentifier("sign_in_retry")
    }

    private var appleRow: some View {
        AppleSignInActionButton(
            isLoading: $isLoading,
            identifier: "continueWithAppleButton",
            onAttempt: {
                failure = nil
                AppServicePorts.analyticsTracker.track(
                    event: "login_attempt",
                    properties: ["method": "apple"]
                )
            },
            onFailure: { error in
                failure = SignInProblem(error)
                AppServicePorts.analyticsTracker.track(
                    event: "login_failed",
                    properties: ["method": "apple"]
                )
            },
            label: { isLoading in
                SignInRowLabel(
                    systemImage: "apple.logo",
                    title: isLoading ? SignInCopy.openingApple : SignInCopy.continueWithApple,
                    isWaiting: isLoading
                )
            }
        )
        .buttonStyle(.plain)
        .accessibilityLabel(isLoading ? SignInCopy.openingApple : SignInCopy.continueWithApple)
        .accessibilityHint("Starts Sign in with Apple through Jovie.")
    }

    private var troubleRow: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            Button {
                guard let url = SignInCopy.supportURL else { return }
                openURL(url)
            } label: {
                Text(SignInCopy.trouble)
                    .scaledSystemFont(size: SignInLayout.troubleSize, relativeTo: .caption)
                    .foregroundStyle(SignInLayout.troubleInk)
                    .padding(.top, SignInLayout.troubleGap)
                    .frame(minHeight: SignInLayout.rowTarget, alignment: .top)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("sign_in_trouble")
        }
        .padding(.trailing, SignInLayout.troubleInset)
        .frame(maxWidth: SignInLayout.rowWidth)
    }

    private var legalLine: some View {
        Text(SignInCopy.legalText)
            .scaledSystemFont(size: SignInLayout.legalSize, relativeTo: .caption2)
            .foregroundStyle(SignInLayout.legalInk)
            .tint(SignInLayout.legalInk)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: SignInLayout.rowWidth)
            .environment(\.openURL, OpenURLAction { url in
                switch url.host {
                case "terms": legalDocument = .terms
                case "privacy": legalDocument = .privacy
                default: return .systemAction
                }
                return .handled
            })
            .accessibilityIdentifier("sign_in_legal")
    }
}

/// One sign-in row: 32pt visible, inside a 44pt tap target.
private struct SignInRowLabel: View {
    var systemImage: String?
    let title: String
    var isWaiting = false
    @ScaledMetric(relativeTo: .body) private var visibleHeight = SignInLayout.rowVisibleHeight

    var body: some View {
        HStack(spacing: JovieTokens.tightGap) {
            if isWaiting {
                ProgressView()
                    .controlSize(.mini)
                    .tint(SignInLayout.waitingInk)
            } else if let systemImage {
                Image(systemName: systemImage)
                    .scaledSystemFont(size: SignInLayout.rowLabelSize, weight: .semibold, relativeTo: .body)
            }
            Text(title)
                .scaledSystemFont(size: SignInLayout.rowLabelSize, weight: .medium, relativeTo: .body)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(isWaiting ? SignInLayout.waitingInk : SignInLayout.appleInk)
        .padding(.horizontal, JovieTokens.compactInset)
        .frame(maxWidth: SignInLayout.rowWidth, minHeight: visibleHeight)
        .background(
            isWaiting ? SignInLayout.waitingFill : SignInLayout.appleFill, in: Capsule(style: .continuous)
        )
        .frame(minHeight: SignInLayout.rowTarget)
        .contentShape(Rectangle())
    }
}

#Preview {
    NavigationStack { LoginView().environmentObject(AuthManager.shared) }
}
