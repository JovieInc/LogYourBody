//
// LogYourBodyApp.swift
// LogYourBody
//
import SwiftUI
import AppIntents
import CoreData
import UIKit

enum LogYourBodyDeepLink {
    enum Destination: Equatable {
        case entry(tab: Int)
    }

    private static let universalLinkHosts: Set<String> = [
        "logyourbody.com",
        "www.logyourbody.com"
    ]

    static func destination(for url: URL) -> Destination? {
        if isCustomScheme(url) {
            guard url.host?.lowercased() == "log" else { return nil }
            return entryDestination(from: Array(url.pathComponents.dropFirst()))
        }

        if isUniversalLink(url) {
            let pathComponents = Array(url.pathComponents.dropFirst())
            guard pathComponents.first?.lowercased() == "log" else { return nil }
            return entryDestination(from: Array(pathComponents.dropFirst()))
        }

        return nil
    }

    static func isOAuthCallback(_ url: URL) -> Bool {
        guard isCustomScheme(url) else { return false }
        let host = url.host?.lowercased()
        return host == "oauth" || host == "oauth-callback"
    }

    private static func isCustomScheme(_ url: URL) -> Bool {
        url.scheme == "logyourbody"
    }

    private static func isUniversalLink(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased() else {
            return false
        }
        return universalLinkHosts.contains(host)
    }

    private static func entryDestination(from pathComponents: [String]) -> Destination {
        switch pathComponents.first?.lowercased() {
        case "bodyfat":
            return .entry(tab: 1)
        case "photo":
            return .entry(tab: 2)
        default:
            return .entry(tab: 0)
        }
    }
}

enum EntryDeepLinkRoutingPolicy {
    struct PendingDestination: Equatable {
        let destination: LogYourBodyDeepLink.Destination
        let userId: String?
        let receivedAt: Date
    }

    enum Action: Equatable {
        case open(LogYourBodyDeepLink.Destination)
        case store(LogYourBodyDeepLink.Destination)
        case keepPending
        case ignore
    }

    static let pendingLinkTTL: TimeInterval = 120

    static func canStoreForLater(isAuthProviderLoaded: Bool, isAuthenticated: Bool) -> Bool {
        !isAuthProviderLoaded || isAuthenticated
    }

    static func action(
        for destination: LogYourBodyDeepLink.Destination?,
        canOpenNow: Bool,
        canStoreForLater: Bool
    ) -> Action {
        guard let destination else { return .ignore }

        if canOpenNow {
            return .open(destination)
        }

        return canStoreForLater ? .store(destination) : .ignore
    }

    static func actionForStoredDestination(
        _ pendingDestination: PendingDestination?,
        currentUserId: String?,
        canOpenNow: Bool,
        canStoreForLater: Bool,
        now: Date,
        ttl: TimeInterval = pendingLinkTTL
    ) -> Action {
        guard let pendingDestination else { return .ignore }

        if now.timeIntervalSince(pendingDestination.receivedAt) > ttl {
            return .ignore
        }

        if let pendingUserId = pendingDestination.userId,
           let currentUserId,
           pendingUserId != currentUserId {
            return .ignore
        }

        if canOpenNow {
            return .open(pendingDestination.destination)
        }

        return canStoreForLater ? .keepPending : .ignore
    }
}

/// Looks like the launch screen, so opening the app is one picture.
private struct PersistentStoreLoadingView: View {
    var body: some View {
        LoadingScreen(progress: .constant(0.46), loadingStatus: .constant(""), onComplete: {})
            .accessibilityIdentifier("persistent_store_loading_view")
    }
}

private struct PersistentStoreRecoveryView: View {
    let retry: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: HomeV2Tokens.Space.margin) {
                    LaunchMark().opacity(0.35).padding(.top, max(proxy.size.height * 0.24 - SplashBGeometry.markSize / 2, 0))
                    Text("Your data didn’t open")
                        .font(HomeV2Tokens.Editor.display(size: 24, weight: .medium, relativeTo: .title2))
                        .foregroundStyle(HomeV2Tokens.Colors.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Nothing was changed. Try again, and if it still won’t open, restart your iPhone.")
                        .scaledSystemFont(size: 14, relativeTo: .subheadline)
                        .foregroundStyle(HomeV2Tokens.Colors.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, HomeV2Tokens.Space.margin)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SetupActionBar(
                quiet: SetupAction(title: PaywallCopy.getHelp, identifier: "persistent_store_help_button") {
                    if let url = SignInCopy.supportURL { openURL(url) }
                },
                main: SetupAction(title: SetupCopy.tryAgain, identifier: "persistent_store_retry_button", action: retry)
            )
        }
        .background(Color("LaunchScreenBackground").ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("persistent_store_recovery_view")
    }
}

#if DEBUG
/// Test-only viewport constraint used to exercise layouts narrower than the
/// iOS 26 simulator device catalog exposes. It is activated only by a UI-test
/// launch argument and never changes a production build or user layout.
private struct UITestViewportModifier: ViewModifier {
    private var requestedWidth: CGFloat? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-lybUITestViewportWidth"),
              arguments.indices.contains(index + 1),
              let value = Double(arguments[index + 1]),
              value > 0 else {
            return nil
        }

        return CGFloat(value)
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if let requestedWidth {
            content
                .frame(width: requestedWidth)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("lyb_ui_test_viewport")
                .frame(maxWidth: .infinity)
        } else {
            content
        }
    }
}
#endif

@main
struct LogYourBodyApp: App {
    @StateObject private var authManager = AuthManager.shared
    @StateObject private var subscriptionManager = SubscriptionManager.shared
    @StateObject private var healthKitManager = HealthKitManager.shared
    @StateObject private var realtimeSyncManager = RealtimeSyncManager.shared
    @StateObject private var bugReportManager = BugReportManager.shared
    @State private var showAddEntrySheet = false
    @State private var selectedEntryTab = 0
    @State private var pendingEntryDeepLinkDestination: EntryDeepLinkRoutingPolicy.PendingDestination?

    @StateObject private var persistenceController = CoreDataManager.shared

    private static var isRunningUnitTests: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        let isUITestFixture = arguments.contains { $0.hasPrefix("-lybUITest") }
        return !isUITestFixture &&
            ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    #if DEBUG
    static func usesDeterministicUITestAnimations(arguments: [String]) -> Bool {
        arguments.contains("-lybUITestChatReplayFixture") ||
            arguments.contains("-lybUITestBodyScoreOnboardingFixture")
    }
    #endif

    init() {
        LaunchMetrics.begin()
        LogYourBodyAppShortcuts.updateAppShortcutParameters()
        #if DEBUG
        // State fixtures verify terminal states and identity, independently of
        // animation timing. iOS 26 can leave XCTest waiting 60s per transition.
        if Self.usesDeterministicUITestAnimations(arguments: ProcessInfo.processInfo.arguments) {
            UIView.setAnimationsEnabled(false)
        }
        FrameHitchMonitor.shared.start()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            switch CaptureState.store ?? persistenceController.persistentStoreLoadState {
            case .ready:
                appContent
#if DEBUG
                .modifier(UITestViewportModifier())
                .transaction { transaction in
                    if Self.usesDeterministicUITestAnimations(arguments: ProcessInfo.processInfo.arguments) {
                        transaction.animation = nil
                        transaction.disablesAnimations = true
                    }
                }
#endif
                .environment(\.managedObjectContext, persistenceController.viewContext)
                .environmentObject(authManager)
                .environmentObject(realtimeSyncManager)
                .environmentObject(subscriptionManager)
                .environmentObject(bugReportManager)
                .sheet(isPresented: $bugReportManager.isPromptPresented) {
                    BugReportPromptSheet()
                        .environmentObject(bugReportManager)
                }
                .fullScreenCover(isPresented: $bugReportManager.isFormPresented) {
                    BugReportFormView()
                        .environmentObject(bugReportManager)
                }
                .sheet(isPresented: $showAddEntrySheet) {
                    AddEntrySheet(isPresented: $showAddEntrySheet, initialTab: selectedEntryTab)
                        .environmentObject(authManager)
                        .onAppear {
                            // Set the selected tab based on deep link
                            if let tab = UserDefaults.standard.object(forKey: Constants.pendingEntryTabKey) as? Int {
                                selectedEntryTab = tab
                                UserDefaults.standard.removeObject(forKey: Constants.pendingEntryTabKey)
                            }
                        }
                }
                .onOpenURL { url in
                    handleDeepLink(url)
                }
                .task {
                    // Hosted unit tests launch the app process to load the test
                    // bundle. Do not let real startup race test-owned Keychain
                    // fixtures or external-service stubs in that environment.
                    guard !Self.isRunningUnitTests else { return }
#if DEBUG
                    guard !ProcessInfo.processInfo.arguments.contains("-lybUITestTrainingFixture"),
                          !ProcessInfo.processInfo.arguments.contains("-lybUITestCanvasFixture"),
                          !ProcessInfo.processInfo.arguments.contains("-lybUITestMetricCardFixture") else { return }
#endif
                    await performStartupSequence()
                    resolvePendingEntryDeepLinkIfPossible()
                }
                .onChange(of: authManager.isAuthProviderLoaded) { _, _ in
                    resolvePendingEntryDeepLinkIfPossible()
                }
                .onChange(of: authManager.isAuthenticated) { _, _ in
                    resolvePendingEntryDeepLinkIfPossible()
                }
                .onChange(of: authManager.currentUser?.id) { _, _ in
                    resolvePendingEntryDeepLinkIfPossible()
                }
                .onChange(of: authManager.currentUser?.profile?.onboardingCompleted) { _, _ in
                    resolvePendingEntryDeepLinkIfPossible()
                }
                .onChange(of: subscriptionManager.isSubscribed) { _, _ in
                    resolvePendingEntryDeepLinkIfPossible()
                }
                .onReceive(NotificationCenter.default.publisher(for: OnboardingStateManager.onboardingStateDidChange)) { _ in
                    resolvePendingEntryDeepLinkIfPossible()
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                    // App entering background - ensure sync is complete
                    realtimeSyncManager.syncIfNeeded()
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                    // App entering foreground - refresh data
                    Task {
                        await bootstrapHealthKit()

                        if healthKitManager.isAuthorized {
                            try? await HealthSyncCoordinator.shared.syncStepsFromHealthKit()
                        }
                    }
                }
            case .loading:
                PersistentStoreLoadingView()
            case .failed:
                PersistentStoreRecoveryView(
                    retry: persistenceController.retryPersistentStoreLoad
                )
            }
        }
    }

    @ViewBuilder
    private var appContent: some View {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-lybUITestMetricCardFixture") {
            MetricCardFixtureView()
        } else if ProcessInfo.processInfo.arguments.contains("-lybUITestCanvasFixture") {
            MesocycleCanvasFixtureView()
        } else if ProcessInfo.processInfo.arguments.contains("-lybUITestTrainingFixture") {
            TrainingLiveSessionFixtureView()
        } else {
            ContentView()
        }
#else
        ContentView()
#endif
    }

    // MARK: - Startup Helpers

    @MainActor
    private func performStartupSequence() async {
        #if DEBUG
        if applySignedOutUITestFixtureIfNeeded() {
            return
        }

        if await applyPaidMVPUITestFixtureIfNeeded() {
            return
        }
        #endif

        scheduleDeferredMaintenance()

        AppServicePorts.errorTracker.start()
        ErrorTrackingService.shared.updateUserId(authManager.currentUser?.id)

        AppServicePorts.analyticsTracker.start()
        AppServicePorts.analyticsTracker.track(event: "app_open")

        let authInitializationTask = authManager.ensureAuthInitializationTask(priority: .userInitiated)

        Task { @MainActor in
            await configureSubscriptions(waitingFor: authInitializationTask)
        }

        Task { @MainActor in
            await authInitializationTask.value
            await bootstrapHealthKit()
        }

        await authInitializationTask.value
    }

    @MainActor
    private func configureSubscriptions(waitingFor authTask: Task<Void, Never>) async {
        let apiKey = Constants.revenueCatAPIKey
        guard !apiKey.isEmpty else { return }

        subscriptionManager.configure(apiKey: apiKey)

        await authTask.value

        // AuthManager's bound lifecycle owns every account transition, including cold restore.
        await subscriptionManager.waitForBillingReconciliation()
    }

    @MainActor
    private func bootstrapHealthKit() async {
        let syncEnabled = UserDefaults.standard.bool(forKey: Constants.healthKitSyncEnabledKey)
        HealthKitAccountSyncPolicy.bindIfUnbound(
            userId: authManager.currentUser?.id,
            syncEnabled: syncEnabled,
            defaults: .standard
        )
        HealthSyncCoordinator.shared.bootstrapIfNeeded(syncEnabled: syncEnabled)
    }

    @MainActor
    private func scheduleDeferredMaintenance() {
        let container = persistenceController.persistentContainer
        Task.detached(priority: .utility) {
            await BodyMetricLaunchRepair.runOnBackgroundContext(container: container)
        }

        Task.detached(priority: .utility) {
            AppVersionManager.shared.performStartupMaintenance()
        }

        MetricChartDataHelper.setupCacheInvalidation()
    }

    #if DEBUG
    @MainActor
    @discardableResult
    private func applySignedOutUITestFixtureIfNeeded() -> Bool {
        guard ProcessInfo.processInfo.arguments.contains("-lybUITestSignedOutFixture") else {
            return false
        }

        authManager.applySignedOutUITestFixture()
        subscriptionManager.isSubscribed = false
        subscriptionManager.customerInfo = nil
        subscriptionManager.currentOffering = nil
        subscriptionManager.errorMessage = nil
        subscriptionManager.isPurchasing = false

        return true
    }

    @MainActor
    @discardableResult
    private func applyPaidMVPUITestFixtureIfNeeded() async -> Bool {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-lybUITestResetWhatsNewReviewState") {
            ReleaseReviewStateStore().reset()
        }
        if arguments.contains("-lybUITestResetHomeV2TimelineCoach") {
            UserDefaults.standard.removeObject(forKey: HomeV2Copy.coachDismissedDefaultsKey)
        }
        let usesPaidFixture = arguments.contains("-lybUITestPaidMVPFixture")
        let usesPaywallFixture = arguments.contains("-lybUITestPaywallFixture")
        let usesPaywallPlansFixture = arguments.contains("-lybUITestPaywallPlansFixture")
        let usesPhotoTimelineHUDFixture = arguments.contains("-lybUITestPhotoTimelineHUDFixture")
        let usesBodyScoreOnboardingFixture = arguments.contains("-lybUITestBodyScoreOnboardingFixture") ||
            arguments.contains("-lybUITestBodyScoreFirstPhotoFixture")
        let usesDailyReminderPromptFixture = arguments.contains("-lybUITestDailyReminderPromptFixture")

        guard !RealtimeSyncManager.online(true, arguments) else { return false }

        let isSubscribed = usesPaidFixture ||
            usesPhotoTimelineHUDFixture ||
            usesBodyScoreOnboardingFixture ||
            usesDailyReminderPromptFixture
        let fixtureName: String
        let fixtureEmail: String
        let fixtureUsername: String
        if usesBodyScoreOnboardingFixture {
            fixtureName = "Onboarding UI"
            fixtureEmail = "onboarding-ui@example.com"
            fixtureUsername = "onboarding_ui"
        } else if usesPhotoTimelineHUDFixture {
            fixtureName = "Photo HUD UI"
            fixtureEmail = "photo-hud-ui@example.com"
            fixtureUsername = "photo_hud_ui"
        } else if isSubscribed {
            fixtureName = "Paid MVP UI"
            fixtureEmail = "paid-mvp-ui@example.com"
            fixtureUsername = "paid_mvp_ui"
        } else {
            fixtureName = "Paywall UI"
            fixtureEmail = "paywall-ui@example.com"
            fixtureUsername = "paywall_ui"
        }
        let fixtureSlug: String
        if usesBodyScoreOnboardingFixture {
            fixtureSlug = "onboarding"
        } else if usesPhotoTimelineHUDFixture {
            fixtureSlug = "photo_hud"
        } else {
            fixtureSlug = isSubscribed ? "paid_mvp" : "paywall"
        }
        let usesUndoPhotoFixture = arguments.contains("-lybUITestHomeV2UndoPhotoOnlyFixture")
        let undoFixtureAccount = ProcessInfo.processInfo.environment["LYB_UI_TEST_UNDO_ACCOUNT"]
            .flatMap(UUID.init(uuidString:))
        let fixtureAccount = usesUndoPhotoFixture ? undoFixtureAccount ?? UUID() : UUID()
        let userId = "ui_test_\(fixtureSlug)_user_\(fixtureAccount.uuidString)"
        let profile = UserProfile(
            id: userId,
            email: fixtureEmail,
            username: fixtureUsername,
            fullName: fixtureName,
            dateOfBirth: Calendar.current.date(from: DateComponents(year: 1_990, month: 1, day: 1)),
            height: 178,
            heightUnit: "cm",
            gender: "male",
            activityLevel: "active",
            goalWeight: nil,
            goalWeightUnit: "kg",
            onboardingCompleted: !usesBodyScoreOnboardingFixture
        )
        if usesDailyReminderPromptFixture {
            NotificationManager.shared.resetDailyWeighInPromptForUITests(
                afterFirstWeighIn: !arguments.contains("-lybUITestBeforeFirstWeighIn")
            )
        } else if isSubscribed {
            NotificationManager.shared.skipDailyWeighInPrompt()
        }

        UserDefaults.standard.set(
            MeasurementSystem.imperial.rawValue,
            forKey: Constants.preferredMeasurementSystemKey
        )
        // UI fixtures must not inherit a goal saved by a prior test process. The
        // weight-goal editor intentionally starts empty in this fixture so its
        // validation and disabled-save state remain reproducible.
        UserDefaults.standard.removeObject(forKey: Constants.goalWeightKilogramsKey)
        UserDefaults.standard.removeObject(forKey: Constants.goalWeightKey)
        OnboardingStateManager.shared.updateCompletionStatus(!usesBodyScoreOnboardingFixture)

        realtimeSyncManager.applyOfflineUITestFixture()

        // These data-only aliases exercise the ordinary Home policy without
        // the HomeV2 fixture arguments that force a particular rollout state.
        let usesEmptyHomeData = arguments.contains(HomeV2Policy.emptyFixtureArgument) ||
            arguments.contains("-lybUITestPhotoTimelineEmptyFixture")
        // The plans sit over the person's own Today.
        if usesPaywallPlansFixture {
            await seedFullDashboardUITestFixtureData(userId: userId, photoURL: nil)
        }
        if usesPhotoTimelineHUDFixture && !usesEmptyHomeData {
            let usesPhotoData = arguments.contains(HomeV2Policy.photoFixtureArgument) ||
                arguments.contains("-lybUITestPhotoTimelinePhotoFixture")
            let fixturePhotoURL = usesPhotoData ? writeHomeV2FixturePhoto() : nil
            if usesUndoPhotoFixture && arguments.contains("-lybUITestReuseUndoFixtureData") {
                let persisted = await CoreDataManager.shared.fetchBodyMetrics(for: userId)
                precondition(!persisted.isEmpty, "Undo relaunch must read persisted rows without reseeding")
            } else {
                await seedFullDashboardUITestFixtureData(userId: userId, photoURL: fixturePhotoURL)
            }
        }

        if arguments.contains("-lybUITestGlp1WeeklyCheckInFixture") &&
            !arguments.contains("-lybUITestGlp1EmptyMedicationFixture") {
            await seedGlp1WeeklyCheckInUITestFixtureData(userId: userId)
        }

        // Publish the authenticated fixture only after its data and service
        // state are ready. Otherwise the dashboard can load a partially seeded
        // history while the remaining Core Data saves are still suspended.
        authManager.currentUser = User(
            id: userId,
            email: fixtureEmail,
            name: fixtureName,
            profile: profile,
            onboardingCompleted: !usesBodyScoreOnboardingFixture
        )
        authManager.authSession = .localFixture(
            subject: userId,
            email: fixtureEmail,
            name: fixtureName
        )
        authManager.isAuthProviderLoaded = true

        // Auth publication synchronously invalidates the previous billing owner.
        // Install the synthetic UI-test state afterward, without yielding or
        // configuring the live purchasing SDK.
        subscriptionManager.isSubscribed = isSubscribed
        subscriptionManager.customerInfo = nil
        subscriptionManager.currentOffering = nil
        subscriptionManager.errorMessage = nil
        subscriptionManager.isPurchasing = false
        if usesPaywallFixture {
            subscriptionManager.applyCachedPaywallOfferingUITestFixture()
        } else if usesPaywallPlansFixture {
            subscriptionManager.applyPaywallPlansUITestFixture()
        }
        UserDefaults.standard.set(isSubscribed, forKey: Constants.revenueCatIsSubscribedKey)

        return true
    }

    /// A deterministic 4:5 "photo" so the photo-first Home is testable without a
    /// network: a soft gradient with a darker figure in the middle.
    private func writeHomeV2FixturePhoto(variant: Int? = nil) -> String? {
        let size = CGSize(width: 400, height: 500)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let palette: [Int: UIColor] = [0: .red, 7: .blue, 14: .green, 21: .purple, 35: .orange]
            let tint = variant.flatMap { palette[$0] }
            let colors = [(tint ?? .lightGray).cgColor, (tint ?? .darkGray).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                context.cgContext.drawLinearGradient(
                    gradient,
                    start: .zero,
                    end: CGPoint(x: 0, y: size.height),
                    options: []
                )
            }
            UIColor.black.withAlphaComponent(0.85).setFill()
            UIBezierPath(roundedRect: CGRect(x: 150, y: 90, width: 100, height: 360), cornerRadius: 48).fill()
        }
        guard let data = image.jpegData(compressionQuality: 0.9) else { return nil }
        let suffix = variant.map { "-\($0)" } ?? ""
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lyb-ui-test-home-v2-photo\(suffix).jpg")
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            return nil
        }
        return url.absoluteString
    }

    private func seedFullDashboardUITestFixtureData(userId: String, photoURL: String? = nil) async {
        let calendar = Calendar.current
        let now = Date()
        if ProcessInfo.processInfo.arguments.contains("-lybUITestHomeV2HistoricalOnlyFixture") {
            await seedHistoricalWeightUITestFixtureData(userId: userId, calendar: calendar, now: now)
            return
        }
        guard let expectedMetricIDs = try? await UITestFixtureIsolation.seedDashboardMetrics(
            userId: userId, photoURL: photoURL, now: Date(),
            timelinePhoto: { writeHomeV2FixturePhoto(variant: $0) }
        ) else {
            preconditionFailure("Dashboard UI fixture could not persist its measurements")
        }
        let savedMetrics = await CoreDataManager.shared.fetchBodyMetrics(for: userId)
        let savedIds = savedMetrics.compactMap { $0.toBodyMetrics()?.id }
        let expectedIds = Set(expectedMetricIDs)
        precondition(
            savedIds.count == expectedIds.count && Set(savedIds) == expectedIds,
            "Dashboard UI fixture expected \(expectedIds.count) saved measurements, found \(savedIds.count)"
        )
        if ProcessInfo.processInfo.arguments.contains("-lybUITestHomeV2StepsFixture") {
            await seedHomeV2StepsUITestFixtureData(userId: userId, metrics: savedMetrics.compactMap { $0.toBodyMetrics() })
        }
    }

    /// Opt-in real saved totals for the selected today and preceding timeline entry.
    private func seedHomeV2StepsUITestFixtureData(userId: String, metrics: [BodyMetrics]) async {
        var entries = [(daysAgo: 0, steps: 6_000), (daysAgo: 7, steps: 8_000)]
        if ProcessInfo.processInfo.arguments.contains("-lybCaptureYear") {
            entries = (0...29).map { (daysAgo: $0, steps: 8_400 + Int(1_900 * sin(Double($0) * 2.7)) - 40 * $0) }
        }
        for entry in entries {
            guard let metric = metrics.first(where: {
                $0.userId == userId && $0.id == "ui_test_full_dashboard_metric_\(entry.daysAgo)"
            }) else {
                preconditionFailure("Steps UI fixture requires the full dashboard's today and seven-days-ago entries")
            }
            let daily = DailyMetrics(
                id: "\(userId)_daily_steps_\(entry.daysAgo)",
                userId: userId,
                date: metric.date,
                steps: entry.steps,
                notes: "Selected-day steps UI fixture",
                createdAt: metric.createdAt,
                updatedAt: metric.updatedAt
            )
            do {
                try await CoreDataManager.shared.saveDailyMetricsAndWait(daily, userId: userId)
            } catch {
                preconditionFailure("Steps UI fixture could not save its daily row")
            }
            let saved = await CoreDataManager.shared.fetchDailyMetrics(for: userId, date: metric.date)
            precondition(
                saved?.id == daily.id && saved?.userId == userId && saved?.steps == Int32(entry.steps),
                "Steps UI fixture expected its saved owner/day total before authentication"
            )
        }
    }

    private func seedHistoricalWeightUITestFixtureData(
        userId: String,
        calendar: Calendar,
        now: Date
    ) async {
        UserDefaults.standard.set(
            MeasurementSystem.metric.rawValue,
            forKey: Constants.preferredMeasurementSystemKey
        )
        let day = calendar.date(from: DateComponents(year: 2_018, month: 11, day: 2)) ?? now
        let samples: [(id: String, hour: Int, minute: Int, weight: Double)] = [
            ("morning", 7, 2, 18),
            ("evening", 19, 4, 17.99)
        ]

        for sample in samples {
            let date = calendar.date(
                bySettingHour: sample.hour,
                minute: sample.minute,
                second: 0,
                of: day
            ) ?? day
            let metric = BodyMetrics(
                id: "\(userId)_historical_\(sample.id)",
                userId: userId,
                date: date,
                weight: sample.weight,
                weightUnit: "kg",
                bodyFatPercentage: nil,
                bodyFatMethod: nil,
                muscleMass: nil,
                boneMass: nil,
                notes: "Imported from Apple Health",
                photoUrl: nil,
                dataSource: BodyMetricSource.healthKit.rawValue,
                sourceMetadata: BodyMetricSourceMetadata(
                    vendor: "healthkit",
                    sourceName: "Withings",
                    sourceBundleId: "com.withings.wiScaleNG",
                    sampleId: "historical-\(sample.id)",
                    quantityType: "HKQuantityTypeIdentifierBodyMass"
                ),
                createdAt: now,
                updatedAt: now
            )
            try? await CoreDataManager.shared.saveBodyMetricsAndWait(
                metric,
                userId: userId,
                markAsSynced: true
            )
        }

        let savedMetrics = await CoreDataManager.shared.fetchBodyMetrics(for: userId)
        let savedIds = Set(savedMetrics.compactMap { $0.toBodyMetrics()?.id })
        let expectedIds = Set(samples.map { "\(userId)_historical_\($0.id)" })
        precondition(savedIds == expectedIds, "Historical UI fixture did not save both source samples")
    }

    private func seedGlp1WeeklyCheckInUITestFixtureData(userId: String) async {
        await CoreDataManager.shared.replaceUITestGlp1WeeklyCheckInFixture(userId: userId)
    }
    #endif

    // MARK: - Deep Link Handling

    @MainActor
    private func handleDeepLink(_ url: URL) {
        if LogYourBodyDeepLink.isOAuthCallback(url) {
            // ASWebAuthenticationSession owns the active OAuth callback.
            return
        }

        if url.isFileURL, url.pathExtension.lowercased() == "pdf" {
            NotificationCenter.default.post(name: .dexaPDFReceived, object: url)
            return
        }

        guard let destination = LogYourBodyDeepLink.destination(for: url) else {
            return
        }

        let action = EntryDeepLinkRoutingPolicy.action(
            for: destination,
            canOpenNow: canOpenEntrySheetFromDeepLink,
            canStoreForLater: canStoreEntryDeepLinkForLater
        )

        applyEntryDeepLinkAction(action)
    }

    @MainActor
    private func resolvePendingEntryDeepLinkIfPossible() {
        let action = EntryDeepLinkRoutingPolicy.actionForStoredDestination(
            pendingEntryDeepLinkDestination,
            currentUserId: authManager.currentUser?.id,
            canOpenNow: canOpenEntrySheetFromDeepLink,
            canStoreForLater: canStoreEntryDeepLinkForLater,
            now: Date()
        )

        applyEntryDeepLinkAction(action)
    }

    @MainActor
    private func applyEntryDeepLinkAction(_ action: EntryDeepLinkRoutingPolicy.Action) {
        switch action {
        case .open(let destination):
            pendingEntryDeepLinkDestination = nil
            openEntryDeepLink(destination)
        case .store(let destination):
            pendingEntryDeepLinkDestination = EntryDeepLinkRoutingPolicy.PendingDestination(
                destination: destination,
                userId: authManager.currentUser?.id,
                receivedAt: Date()
            )
        case .keepPending:
            break
        case .ignore:
            pendingEntryDeepLinkDestination = nil
        }
    }

    @MainActor
    private func openEntryDeepLink(_ destination: LogYourBodyDeepLink.Destination) {
        switch destination {
        case .entry(let tab):
            selectedEntryTab = tab
            UserDefaults.standard.set(tab, forKey: Constants.pendingEntryTabKey)
            showAddEntrySheet = true
        }
    }

    private var canStoreEntryDeepLinkForLater: Bool {
        EntryDeepLinkRoutingPolicy.canStoreForLater(
            isAuthProviderLoaded: authManager.isAuthProviderLoaded,
            isAuthenticated: authManager.isAuthenticated
        )
    }

    private var canOpenEntrySheetFromDeepLink: Bool {
        let user = authManager.currentUser

        return EntryDeepLinkPolicy.canOpenEntrySheet(
            isAuthenticated: authManager.isAuthenticated,
            user: user,
            hasCompletedOnboarding: OnboardingStateManager.shared.hasCompletedCurrentVersion(for: user?.id),
            isSubscribed: subscriptionManager.isSubscribed, datedOutcomeEnabled: DatedOutcomeEntry.isEnabled()
        )
    }
}


#if DEBUG
enum UITestFixtureIsolation {
    static let dashboardMetricIDs = [0, 7, 14, 21, 35].map { "ui_test_full_dashboard_metric_\($0)" }

    /// UI launches mint a new fixture user but reuse these ids. Production writes
    /// must still refuse a different account; remove only these DEBUG fixture ids.
    @discardableResult
    /// Capture branch only: a made-up year of readings with a gap, so a chart has something to draw.
    private static func captureYear(
        _ arguments: [String]
    ) -> [(daysAgo: Int, weight: Double, bodyFat: Double?, muscle: Double, notes: String, source: String)] {
        guard arguments.contains("-lybCaptureYear") else { return [] }
        var year: [(daysAgo: Int, weight: Double, bodyFat: Double?, muscle: Double, notes: String, source: String)] = []
        let recent = (1...34).filter { ![7, 14, 21].contains($0) }
        let older = stride(from: 38, through: 362, by: 3).filter { !(130...205).contains($0) && !(265...290).contains($0) }
        for daysAgo in recent + older {
            let age = Double(daysAgo)
            let noise = 0.45 * sin(age * 2.3) + 0.35 * sin(age * 5.1)
            let slope: Double = age < 35 ? 82.1 + age * 0.074 : 84.7 - (age - 35) * 0.012
            let fat: Double = age < 35 ? 15.8 + age * 0.045 : 17.4 + (age - 35) * 0.004
            let bodyFat: Double? = daysAgo.isMultiple(of: 2) ? fat + noise * 0.5 : nil
            year.append((daysAgo, slope + noise, bodyFat, 65.4 - age / 200, "Made-up reading", "healthkit"))
        }
        return year
    }

    static func seedDashboardMetrics(
        userId: String, photoURL: String?, now: Date,
        arguments: [String] = ProcessInfo.processInfo.arguments,
        timelinePhoto: ((Int) -> String?)? = nil
    ) async throws -> [String] {
        let calendar = Calendar.current
        let usesUndoPhotoFixture = arguments.contains("-lybUITestHomeV2UndoPhotoOnlyFixture")
        let metricIdPrefix = usesUndoPhotoFixture ? "\(userId)_metric" : "ui_test_full_dashboard_metric"
        let entries: [
            (daysAgo: Int, weight: Double, bodyFat: Double?, muscle: Double, notes: String, source: String)
        ] = [
            (0, 82.1, 15.8, 66.2, "Latest check-in", "manual"),
            (7, 82.8, 16.2, 66.0, "Weekly check-in", "healthkit"),
            (14, 83.4, nil, 65.9, "Weight-only import", "healthkit"),
            (21, 84.0, 16.9, 65.7, "DEXA baseline", "bodyspec_dexa"),
            (35, 84.7, 17.4, 65.4, "Manual baseline", "manual")
        ] + captureYear(arguments)

        try await removeBodyMetrics(ids: entries.map { "\(metricIdPrefix)_\($0.daysAgo)" })

        let editorialArguments = arguments
        let usesWeightOnlyHero = editorialArguments.contains("-lybUITestHomeV2WeightOnlyHeroFixture")
        let usesSingleWeightHero = editorialArguments.contains("-lybUITestHomeV2SingleWeightHeroFixture")
        let usesSingleReading = usesSingleWeightHero || editorialArguments.contains("-lybUITestHomeV2SingleReadingFixture")
        let usesVisualEstimateHero = editorialArguments.contains("-lybUITestHomeV2EstimateHeroFixture")
        for entry in entries {
            if usesSingleReading && entry.daysAgo != 0 { continue }
            guard let date = calendar.date(byAdding: .day, value: -entry.daysAgo, to: now) else {
                continue
            }

            let timelinePhotoURL = editorialArguments.contains("-lybUITestHomeV2TimelineFixture")
                ? timelinePhoto?(entry.daysAgo) : photoURL
            let isPhotoOnly = usesUndoPhotoFixture && entry.daysAgo == 0
            let fixturePhotoURL: String?
            if editorialArguments.contains("-lybUITestHomeV2SinglePhotoFixture"), entry.daysAgo != 0 {
                fixturePhotoURL = nil
            } else if editorialArguments.contains("-lybUITestHomeV2ShareMissingPhotoFixture"), entry.daysAgo != 0 {
                fixturePhotoURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("lyb-ui-test-missing-share-photo.jpg").absoluteString
            } else if editorialArguments.contains(HomeV2StageReservation.photoLoadFailedFixtureArgument), entry.daysAgo == 0 {
                fixturePhotoURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("lyb-ui-test-failed-today-photo.jpg").absoluteString
            } else {
                fixturePhotoURL = timelinePhotoURL
            }
            let fixtureSource = arguments.contains("-lybUITestHomeV2ImportedCorrectionFixture") && entry.daysAgo == 0
                ? BodyMetricSource.healthKit.rawValue : entry.source
            let metric = BodyMetrics(
                id: "\(metricIdPrefix)_\(entry.daysAgo)",
                userId: userId,
                date: date,
                weight: isPhotoOnly ? nil : entry.weight,
                weightUnit: "kg",
                bodyFatPercentage: usesWeightOnlyHero || usesSingleWeightHero || isPhotoOnly
                    ? nil : entry.bodyFat,
                bodyFatMethod: usesWeightOnlyHero || usesSingleWeightHero || isPhotoOnly || entry.bodyFat == nil
                    ? nil : (usesVisualEstimateHero ? "visual_estimate" : fixtureSource),
                muscleMass: isPhotoOnly ? nil : entry.muscle,
                boneMass: nil,
                waistCm: nil,
                hipCm: nil,
                waistUnit: nil,
                notes: entry.notes,
                photoUrl: fixturePhotoURL,
                dataSource: fixtureSource,
                createdAt: date,
                updatedAt: now
            )

            try await CoreDataManager.shared.saveBodyMetricsAndWait(
                metric,
                userId: userId,
                markAsSynced: entry.source != "manual"
            )
        }

        let seeded = entries.filter { !usesSingleReading || $0.daysAgo == 0 }.map { "\(metricIdPrefix)_\($0.daysAgo)" }
        return try await adjustTodayFixture(ids: seeded, userId: userId, now: now, arguments: arguments)
    }

    static func removeBodyMetrics(ids: [String]) async throws {
        guard !ids.isEmpty else { return }
        let context = CoreDataManager.shared.viewContext
        try await context.perform {
            let request: NSFetchRequest<CachedBodyMetrics> = CachedBodyMetrics.fetchRequest()
            request.predicate = NSPredicate(format: "id IN %@", ids as NSArray)
            let rows = try context.fetch(request)
            rows.forEach(context.delete)
            if context.hasChanges {
                try context.save()
            }
        }
    }
}
#endif
