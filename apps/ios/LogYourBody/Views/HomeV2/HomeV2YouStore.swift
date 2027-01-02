//
// HomeV2YouStore.swift
// LogYourBody
//
import Combine
import Foundation
import Observation
import UserNotifications

/// What the You page shows from the shared managers, read once per change.
struct HomeV2YouSnapshot: Equatable {
    var userId: String?
    var name: String
    var email: String
    var avatarURL: URL?
    var dateOfBirth: Date?
    var heightCentimeters: Double?
    var healthyRange: HealthyRangeChoice?
    var isSubscribed: Bool
    var isTrial: Bool
    var willRenew: Bool
    var expiration: Date?
    var reminderEnabled: Bool
    var reminderTime: String
    var reminderDate: Date
    var notificationsDenied: Bool
    var healthAuthorized: Bool
    var bodySpecConnected: Bool
}

/// Bridges the app's older shared managers to the You page without adding
/// observation wrappers: each change re-reads one value snapshot.
@MainActor
@Observable
final class HomeV2YouStore {
    private(set) var snapshot: HomeV2YouSnapshot
    private(set) var scanCount: Int?
    private(set) var progressPhotoCount = 0
    private(set) var datedOutcome: DatedOutcome?
    @ObservationIgnored private var isFixed = false
    @ObservationIgnored private var subscriptions: Set<AnyCancellable> = []

    init() {
        snapshot = Self.read()
        Publishers.MergeMany(
            AuthManager.shared.objectWillChange.eraseToAnyPublisher(),
            NotificationManager.shared.objectWillChange.eraseToAnyPublisher(),
            SubscriptionManager.shared.objectWillChange.eraseToAnyPublisher(),
            HealthKitManager.shared.objectWillChange.eraseToAnyPublisher()
        )
        // objectWillChange fires before the value changes; read on the next turn.
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in self?.refresh() }
        .store(in: &subscriptions)
    }

    /// Holds one snapshot and follows nothing, for previews and pictures.
    init(fixed snapshot: HomeV2YouSnapshot) {
        self.snapshot = snapshot
        isFixed = true
    }

    func refresh() {
        guard !isFixed else { return }
        let next = Self.read()
        if next != snapshot { snapshot = next }
    }

    /// Counts and the dated outcome come from storage; load them off the render.
    func load() async {
        let userId = snapshot.userId
        progressPhotoCount = await BulkProgressPhotoImportPolicy.progressPhotoCount(userId: userId)
        if let userId {
            scanCount = await CoreDataManager.shared.fetchDexaResults(for: userId, limit: 100).count
        } else {
            scanCount = nil
        }
        await loadGoals()
    }

    func loadGoals() async {
        let auth = AuthManager.shared
        guard DatedOutcomeEntry.isEnabled(), let owner = auth.captureAccountSession() else {
            datedOutcome = nil
            return
        }
        let snapshot = try? await RealtimeSyncManager.shared.datedOutcomeStore.loadForPresentation {
            auth.ownsAccountSession(owner)
        }
        datedOutcome = snapshot?.value
    }

    private static func read() -> HomeV2YouSnapshot {
        let user = AuthManager.shared.currentUser
        let notifications = NotificationManager.shared
        let billing = SubscriptionManager.shared
        let entitlement = billing.currentEntitlementSnapshot
        return HomeV2YouSnapshot(
            userId: user?.id,
            name: HomeV2YouPolicy.displayName(fullName: user?.profile?.fullName, name: user?.name, email: user?.email),
            email: user?.email ?? "",
            avatarURL: user?.avatarUrl.flatMap { URL(string: $0) },
            dateOfBirth: user?.profile?.dateOfBirth,
            heightCentimeters: user?.profile?.height,
            healthyRange: HealthyRangeChoice(stored: user?.profile?.gender),
            isSubscribed: billing.isSubscribed,
            isTrial: billing.isInTrialPeriod,
            willRenew: entitlement?.willRenew ?? true,
            expiration: billing.subscriptionExpirationDate,
            reminderEnabled: notifications.isDailyWeighInReminderEnabled,
            reminderTime: notifications.dailyWeighInDisplayTime,
            reminderDate: notifications.dailyWeighInReminderDate,
            notificationsDenied: notifications.authorizationStatus == .denied,
            healthAuthorized: HealthKitManager.shared.isAuthorized,
            bodySpecConnected: Constants.isBodySpecEnabled && BodySpecAuthManager.shared.isConnected
        )
    }
}
