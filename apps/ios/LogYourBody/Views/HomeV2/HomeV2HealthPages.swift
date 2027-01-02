//
// HomeV2HealthPages.swift
// LogYourBody
//
import SwiftUI

enum HomeV2HealthCopy {
    static let title = "Apple Health"
    static let emptyTitle = "Nothing came in"
    static let emptyDetail = "Empty in Health too? Then you’re all set. If not, let LogYourBody read it."
    static let steps = [
        "Open **Health** and tap your picture",
        "Tap **Apps**, then **LogYourBody**",
        "Turn on **Weight**, **Body Fat** and **Steps**"
    ]
    static let openHealth = "Open Health"
    static let chooseTitle = "Choose what comes in"
    static let chooseDetail = "In Health, tap your picture, then Apps and LogYourBody."
    static let turnOff = "Turn it off here"
    static let didNotOpen = "Apple Health didn’t open. Try again."
    static let link = URL(string: "x-apple-health://")
}

/// Nothing arrived from Apple Health, which can be fine. Coming back from
/// Health looks once more, and closes when something came.
struct HomeV2HealthEmptyPage: View {
    let onAdded: (Int) -> Void
    var connection = HomeV2HealthConnection.live
    @State private var hasOpenedHealth = false
    @State private var isReading = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            HomeV2ScreenHeader(title: HomeV2HealthCopy.title) {
                HomeV2HeaderIconButton(
                    systemImage: "arrow.left", label: HomeV2ActionButtonCopy.back, identifier: "health_empty_back"
                ) { dismiss() }
            } trailing: {
                EmptyView()
            }
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: HomeV2Tokens.Space.margin) {
                        SetupQuestion(title: HomeV2HealthCopy.emptyTitle, detail: HomeV2HealthCopy.emptyDetail, top: 0)
                            .frame(maxWidth: HomeV2StepsLayout.width + HomeV2Tokens.Space.inset * 2)
                        HomeV2NumberedSteps(steps: HomeV2HealthCopy.steps)
                        HomeV2SmallButton(
                            title: HomeV2HealthCopy.openHealth, isBusy: isReading, isEnabled: !isReading,
                            identifier: "health_empty_open", action: openHealth
                        )
                    }
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .readerWidth(.form)
        .background { HomeV2WeaveBackdrop() }
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, hasOpenedHealth, !isReading else { return }
            isReading = true
            Task {
                if case .added(let count) = await connection.read() { onAdded(count) }
                isReading = false
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("health_empty_page")
    }

    private func openHealth() {
        guard let url = HomeV2HealthCopy.link else { return }
        hasOpenedHealth = true
        openURL(url)
    }
}

/// The quiet knit behind pages with nothing on them.
struct HomeV2WeaveBackdrop: View {
    var body: some View {
        HomeV2Tokens.Colors.canvas
            .overlay { Image("QuietWeave").resizable().scaledToFill().opacity(0.8) }
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

/// Your page's Apple Health row. Off, it connects; on, it says where to choose
/// what comes in, and can turn it off.
struct HomeV2YouHealthRow: View {
    let isAuthorized: Bool
    @AppStorage(Constants.healthKitSyncEnabledKey) private var syncEnabled = true
    @State private var isConnecting = false
    @State private var showsChoices = false
    @State private var showsEmpty = false
    @State private var note: HomeV2YouRowNote?
    @Environment(\.openURL) private var openURL

    private var isOn: Bool { isAuthorized && syncEnabled }

    var body: some View {
        let text = HomeV2YouPolicy.appleHealthText(isAuthorized: isAuthorized, syncEnabled: syncEnabled)
        HomeV2YouButtonRow(row: .appleHealth, spokenValue: text, note: note) {
            if isOn { showsChoices = true } else { connect() }
        } trailing: {
            if isConnecting {
                ProgressView()
            } else {
                HomeV2YouValue(text: text)
            }
        }
        .disabled(isConnecting)
        .sheet(isPresented: $showsChoices) { choices }
        .fullScreenCover(isPresented: $showsEmpty) {
            HomeV2HealthEmptyPage(onAdded: { _ in showsEmpty = false })
        }
    }

    private var choices: some View {
        SetupDrawer(
            title: HomeV2HealthCopy.chooseTitle,
            detail: HomeV2HealthCopy.chooseDetail,
            main: SetupAction(title: HomeV2HealthCopy.openHealth, identifier: "health_choices_open") {
                showsChoices = false
                if let url = HomeV2HealthCopy.link { openURL(url) }
            },
            quiet: SetupAction(title: HomeV2HealthCopy.turnOff, identifier: "health_choices_turn_off") {
                syncEnabled = false
                showsChoices = false
            }
        )
    }

    private func connect() {
        isConnecting = true
        note = nil
        Task {
            let result = await HomeV2HealthConnection.live.connect {}
            isConnecting = false
            switch result {
            case .added: break
            case .nothing: showsEmpty = true
            case .failed: note = .message(HomeV2HealthCopy.didNotOpen)
            }
        }
    }
}
