import SwiftUI

/// The first screen asks where the person's numbers already live. A DEXA or
/// InBody report is the primary path for existing body-composition data;
/// Apple Health and typing the numbers are the alternatives.
struct BodyScoreHookView: View {
    @ObservedObject var viewModel: OnboardingFlowViewModel
    @EnvironmentObject private var authManager: AuthManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var scan = SetupScanReader()
    @State private var isSelectingScan = false
    @State private var picksAgain = false

    static let scanImportFixtureArgument = "-lybUITestOnboardingScanImportFixture"

    private var offersScanImport: Bool {
        viewModel.entryContext == .authenticated
    }

    var body: some View {
        Group {
            if scan.phase == .reading {
                SetupReading(
                    title: SetupCopy.readingScan,
                    picture: .formTall,
                    progress: viewModel.progress(for: .bodyScore),
                    onBack: { scan.reset() },
                    screen: .calculation
                )
            } else {
                start
            }
        }
        .fileImporter(
            isPresented: $isSelectingScan,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    scan.read(url, auth: authManager, onScans: viewModel.applyImportedScans)
                }
            case .failure:
                scan.fail(.unreadable)
            }
        }
        .sheet(item: scanFailure, onDismiss: pickAgainIfAsked, content: failureDrawer)
    }

    private var start: some View {
        SetupScreen(screen: .bodyScoreIntro) {
            EmptyView()
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                if viewModel.entryContext == .preAuth {
                    SetupQuietButton(action: SetupAction(
                        title: SetupCopy.haveAccount, identifier: "body_score_onboarding_have_account_button"
                    ) { dismiss() })
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, HomeV2Tokens.Space.inset)
                }
                if !dynamicTypeSize.isAccessibilitySize {
                    SetupSampleTrend()
                        .padding(.top, HomeV2Tokens.Space.margin)
                }
                Spacer(minLength: HomeV2Tokens.Space.margin)
                SetupHeadline(title: SetupCopy.startTitle, size: SetupLayout.startHeadlineSize)
                    .padding(.horizontal, HomeV2Tokens.Space.inset)
                    .padding(.bottom, HomeV2Tokens.Space.row)
                otherWays
            }
        } footer: {
            SetupActionBar(main: mainAction, isCovered: scan.failure != nil)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("body_score_onboarding_hook_footer")
        }
    }

    private var mainAction: SetupAction {
        guard offersScanImport else {
            return SetupAction(
                title: SetupCopy.useHealth, systemImage: "heart",
                identifier: "body_score_onboarding_use_health_button", action: viewModel.chooseHealthPath
            )
        }
        return SetupAction(
            title: SetupCopy.bringScan, systemImage: "doc.viewfinder",
            identifier: "body_score_onboarding_import_scan_button", action: startScanImport
        )
    }

    private var otherWays: some View {
        VStack(spacing: 0) {
            if offersScanImport {
                SetupChoiceRow(
                    title: SetupCopy.useHealth, systemImage: "heart",
                    identifier: "body_score_onboarding_use_health_button", action: viewModel.chooseHealthPath
                )
            }
            SetupChoiceRow(
                title: SetupCopy.typeNumbers, systemImage: "pencil",
                identifier: "body_score_onboarding_start_button", action: viewModel.chooseManualPath
            )
        }
    }

    // MARK: - Scan

    private var scanFailure: Binding<SetupScanFailure?> {
        Binding(
            get: { scan.failure },
            set: { if $0 == nil, scan.failure != nil { scan.reset() } }
        )
    }

    private func failureDrawer(_ failure: SetupScanFailure) -> some View {
        SetupDrawer(
            title: failure.title,
            detail: failure.detail,
            main: SetupAction(title: failure.mainTitle, identifier: "body_score_onboarding_scan_again_button") {
                if failure.retriesSameFile {
                    scan.retry(auth: authManager, onScans: viewModel.applyImportedScans)
                } else {
                    picksAgain = true
                    scan.reset()
                }
            },
            quiet: SetupAction(
                title: SetupCopy.typeNumbers, identifier: "body_score_onboarding_scan_type_button"
            ) {
                scan.reset()
                viewModel.chooseManualPath()
            }
        )
    }

    /// The Files picker can only open once the drawer has finished closing.
    private func pickAgainIfAsked() {
        guard picksAgain else { return }
        picksAgain = false
        isSelectingScan = true
    }

    private func startScanImport() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains(Self.scanImportFixtureArgument) {
            viewModel.applyImportedScans(Self.fixtureScans)
            return
        }
        #endif
        isSelectingScan = true
    }

    #if DEBUG
    /// Two BodySpec-style scans, so UI tests can cover the "what changed" reveal
    /// without the Files picker or the parser endpoint.
    static let fixtureScans: [DexaPDFScan] = [
        DexaPDFScan(
            date: "2026-06-02", weight: 186, weightUnit: "lbs", bodyFatPercentage: 22,
            muscleMass: nil, boneMass: nil, source: "BodySpec"
        ),
        DexaPDFScan(
            date: "2026-09-01", weight: 180, weightUnit: "lbs", bodyFatPercentage: 19,
            muscleMass: nil, boneMass: nil, source: "BodySpec"
        )
    ]
    #endif
}

/// A sample of the chart that fills in week by week. It is decoration, so
/// VoiceOver skips it.
private struct SetupSampleTrend: View {
    private static let values = [
        17.0, 17.05, 16.95, 16.7, 16.62, 16.66, 16.6, 16.35, 16.2, 16.18, 16.22, 16.05, 15.9, 15.86, 15.8
    ]
    private static let model = HomeV2TrendLineModel.prepare(
        readings: values.enumerated().map { index, value in
            HomeV2TrendReading(date: Date(timeIntervalSinceReferenceDate: Double(index) * 86_400), value: value)
        },
        axisLabelCount: 0
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(SetupCopy.bodyFat)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .padding(.horizontal, HomeV2Tokens.Space.inset)
            SetupBigNumber(model: SetupNumberModel(text: "15.8", unit: "%"))
                .padding(.horizontal, HomeV2Tokens.Space.inset)
            HomeV2TrendLine(
                model: Self.model, accent: HomeV2Tokens.Metric.bodyFat, showsAxis: false, accessibilityLabel: ""
            )
        }
        .accessibilityHidden(true)
    }
}

/// The gated first run collects the dated constraint before any measurement or
/// optional permission. A manual entry is enough to continue neutral tracking.
struct DatedOutcomeLaunchView: View {
    let auth: AuthManager
    let owner: AuthManager.ProfileSessionOwnership
    let store: DatedOutcomeStore
    var onCompleted: () -> Void
    @State private var showsEditor = false
    @State private var showsMeasurement = false
    @State private var showsSavedOutcome = false
    @State private var model: DatedOutcomeEditorModel
    @State private var baselineSnapshot: DatedTimelineProjector.Snapshot?
    private let projector = DatedTimelineProjector()

    init(
        auth: AuthManager, owner: AuthManager.ProfileSessionOwnership, store: DatedOutcomeStore,
        onCompleted: @escaping () -> Void
    ) {
        self.auth = auth
        self.owner = owner
        self.store = store
        self.onCompleted = onCompleted
        _model = State(initialValue: DatedOutcomeEditorModel(store: store) { auth.ownsAccountSession(owner) })
    }

    var body: some View {
        OnboardingPageTemplate(
            title: showsSavedOutcome ? "Your outcome and date" : LaunchPromiseCopy.datedOutcomePromise,
            subtitle: LaunchPromiseCopy.framing,
            showsBackButton: showsSavedOutcome,
            onBack: { showsSavedOutcome = false },
            screen: .bodyScoreIntro,
            content: {
                if showsSavedOutcome, let saved = model.snapshot {
                    Text(baselineSnapshot?.outcomeText ?? saved.value.outcomeDate)
                        .accessibilityIdentifier("dated_launch_saved_outcome")
                    if let decision = baselineSnapshot?.presentation { Text(decision.action.detail) }
                    if model.hasPending {
                        Text("Saved on this device. Waiting to sync.")
                            .accessibilityIdentifier("dated_outcome_pending")
                    }
                }
                if let error = model.errorText { Text(error) }
            }, footer: {
                VStack(spacing: 12) {
                    Button(nextActionTitle, action: performNextAction)
                        .buttonStyle(OnboardingPrimaryButtonStyle())
                        .accessibilityIdentifier("dated_launch_continue")
                    if showsSavedOutcome {
                        if baselineSnapshot?.destination == .editor {
                            OnboardingTextButton(title: "Enter one measurement") { showsMeasurement = true }
                        } else {
                            OnboardingTextButton(title: "Edit outcome and date") { showsEditor = true }
                        }
                        OnboardingTextButton(title: "Continue with tracking", action: complete)
                    }
                }
            }
        )
        .sheet(isPresented: $showsEditor) {
            DatedOutcomeEditorHost(store: store, auth: auth, owner: owner) {
                showsEditor = false
                Task { await refresh() }
            }
        }
        .sheet(isPresented: $showsMeasurement) {
            AddEntrySheet(
                isPresented: $showsMeasurement,
                initialTab: baselineSnapshot?.baselineTab ?? 0,
                onWeightSaved: { _ in complete() },
                onBodyFatSaved: { _ in complete() },
                presentationOwner: owner
            )
            .environmentObject(auth)
        }
        .task { await refresh() }
    }

    private func refresh() async {
        await model.load(refresh: true)
        guard auth.ownsAccountSession(owner) else { return }
        let metrics = await CoreDataManager.shared.fetchVisibleBodyMetrics(for: owner.subject)
        let snapshot = await projector.project(
            owner: owner.subject, metrics: metrics,
            input: .init(
                now: Date(), outcome: model.snapshot?.value, offline: !RealtimeSyncManager.shared.isOnline,
                enforcesDatedOutcomeDecision: true
            ), heightCm: auth.currentUser?.profile?.height
        )
        guard !Task.isCancelled, auth.ownsAccountSession(owner) else { return }
        baselineSnapshot = snapshot
        showsSavedOutcome = model.snapshot != nil
    }

    private func performNextAction() {
        guard auth.ownsAccountSession(owner) else { return }
        guard showsSavedOutcome else { showsEditor = true; return }
        if store.syncIssue == .conflict { showsEditor = true; return }
        if store.syncIssue == .retry {
            RealtimeSyncManager.shared.syncAll()
            Task { await refresh() }
            return
        }
        switch baselineSnapshot?.destination {
        case .editor: showsEditor = true
        case .retry:
            RealtimeSyncManager.shared.syncAll()
            Task { await refresh() }
        case .measurement, .profile, .timeline, .none: showsMeasurement = true
        }
    }

    private var nextActionTitle: String {
        guard showsSavedOutcome else { return "Choose an outcome and date" }
        if store.syncIssue == .conflict { return "Review account outcome" }
        if store.syncIssue == .retry { return "Retry outcome sync" }
        return baselineSnapshot?.presentation.action.title ?? "Enter one measurement"
    }

    private func complete() {
        guard auth.ownsAccountSession(owner) else { return }
        onCompleted()
    }
}

#Preview {
    BodyScoreHookView(viewModel: OnboardingFlowViewModel())
        .environmentObject(AuthManager.shared)
        .preferredColorScheme(.dark)
}
