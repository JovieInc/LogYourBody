//
// DeleteAccountView.swift
// LogYourBody
//
import SwiftUI
import UIKit

enum AccountDeletionConfirmationPolicy {
    static let confirmationPhrase = "DELETE"

    /// The delete action is armed only by an exact, case-sensitive match of the phrase.
    static func isValidConfirmation(_ text: String) -> Bool {
        text == confirmationPhrase
    }

    /// What to change once something other than the phrase is typed. A word on
    /// its way there says nothing.
    static func validationMessage(for text: String) -> String? {
        guard !confirmationPhrase.hasPrefix(text), !text.isEmpty else { return nil }
        return confirmationPhrase.hasPrefix(text.uppercased())
            ? "Use capitals: \(confirmationPhrase)"
            : "Type \(confirmationPhrase) to go on"
    }
}

enum DeleteAccountCopy {
    static let title = "Delete account"
    static let detail = "It can’t be undone. Apple Health keeps its own copy. "
        + "Your plan keeps renewing until you cancel it in the App Store."
    static let detailWithoutPlan = "It can’t be undone. Apple Health keeps its own copy."
    static let field = "Type DELETE"
    static let delete = "Delete"
    static let exportFirst = "Export first"
    static let lastTitle = "Delete your account now?"
    static let renews = "Your plan keeps renewing until you cancel it in the App Store."
    static let deleteNow = "Delete my account"
    static let deleting = "Deleting your account"
    static let failedTitle = "Your account is still here"
    static let failedDetail = "Nothing was deleted. Check your connection, then try again."

    static func headline(_ counts: LoggedCounts?) -> String {
        "This deletes \(counts?.text ?? "your account")"
    }

    static func lastDetail(_ counts: LoggedCounts?, hasPlan: Bool) -> String {
        let loss = "\(counts?.text ?? "Your account") \(counts?.text == nil ? "goes" : "go") for good."
        return hasPlan ? "\(loss) \(renews)" : loss
    }
}

/// What goes, the word that arms it, and one last check.
struct DeleteAccountView: View {
    enum Step: Equatable {
        case asking
        case lastCheck
        case deleting
        case failed
    }

    @EnvironmentObject var authManager: AuthManager
    @State private var step: Step
    @State private var counts: LoggedCounts?
    @State private var typed: String
    @State private var showsExport = false
    @FocusState private var isTyping: Bool

    init(step: Step = .asking, counts: LoggedCounts? = nil, typed: String = "") {
        _step = State(initialValue: step)
        _counts = State(initialValue: counts)
        _typed = State(initialValue: typed)
    }

    private var isArmed: Bool { AccountDeletionConfirmationPolicy.isValidConfirmation(typed) }
    private var hasPlan: Bool { SubscriptionManager.shared.isSubscribed }

    var body: some View {
        Group {
            if step == .deleting {
                deleting
            } else {
                asking
            }
        }
        .worldClassScreen(.deleteAccount)
        .navigationDestination(isPresented: $showsExport) {
            ExportDataView()
                .environmentObject(authManager)
        }
        .sheet(isPresented: Binding(
            get: { step == .lastCheck || step == .failed },
            set: { isShown in if !isShown, step != .deleting { step = .asking } }
        )) { drawer }
        .task {
            guard counts == nil, let userId = authManager.currentUser?.id else { return }
            counts = await LoggedCounts.load(userId: userId)
        }
    }

    private var asking: some View {
        HomeV2YouPage(title: DeleteAccountCopy.title) {
            HomeV2YouHeadline(
                title: DeleteAccountCopy.headline(counts),
                detail: hasPlan ? DeleteAccountCopy.detail : DeleteAccountCopy.detailWithoutPlan
            )
            VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight) {
                SetupTextField(
                    placeholder: DeleteAccountCopy.field, text: $typed, identifier: "delete_account_confirmation_field"
                )
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($isTyping)
                .submitLabel(.done)
                .onSubmit { isTyping = false }
                if let message = AccountDeletionConfirmationPolicy.validationMessage(for: typed) {
                    Text(message)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                        .foregroundStyle(HomeV2Tokens.Colors.secondary)
                        .accessibilityIdentifier("delete_account_confirmation_error")
                }
            }
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .padding(.top, HomeV2Tokens.Space.margin)
        } footer: {
            HomeV2YouFooter(
                second: SetupAction(title: DeleteAccountCopy.exportFirst, identifier: "delete_account_export") {
                    isTyping = false
                    showsExport = true
                },
                main: SetupAction(
                    title: DeleteAccountCopy.delete, isEnabled: isArmed, identifier: "delete_account_confirm_button"
                ) {
                    isTyping = false
                    step = .lastCheck
                }
            )
        }
    }

    private var drawer: some View {
        let didFail = step == .failed
        return SetupDrawer(
            title: didFail ? DeleteAccountCopy.failedTitle : DeleteAccountCopy.lastTitle,
            detail: didFail ? DeleteAccountCopy.failedDetail : DeleteAccountCopy.lastDetail(counts, hasPlan: hasPlan),
            main: SetupAction(
                title: didFail ? HomeV2YouPageCopy.tryAgain : DeleteAccountCopy.deleteNow,
                identifier: "delete_account_final_delete", action: performDeletion
            ),
            quiet: SetupAction(title: HomeV2YouPageCopy.keepIt, identifier: "delete_account_final_cancel") { step = .asking }
        )
    }

    /// No way back while it works: leaving wouldn't stop it.
    private var deleting: some View {
        VStack(spacing: HomeV2Tokens.Space.margin) {
            ProgressView().controlSize(.large)
            SetupQuestion(title: DeleteAccountCopy.deleting, top: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { HomeV2WeaveBackdrop() }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("delete_account_deleting")
    }

    private func performDeletion() {
        guard isArmed, step != .deleting else { return }
        step = .deleting
        Task { @MainActor in
            do {
                try await AccountDeletionCleanupService.live(
                    authManager: authManager,
                    deleteProductAccount: authManager.deleteCurrentAccount
                ).performDeletion()
            } catch {
                // Signed out means the account went and only a local file stayed.
                guard authManager.currentUser != nil else { return }
                step = .failed
            }
        }
    }
}

struct AccountDeletionCleanupService {
    struct Dependencies {
        var logoutSubscriptionProvider: () async -> Void
        var resetHealthKitAnchors: () async -> Void
        var deleteProductAccount: () async throws -> Void
        var deleteCoreData: () async throws -> Void
        var clearKeychain: () -> Void
        var deleteSpotlightMetrics: () -> Void
        var clearUserDefaults: () -> [String]
        var logoutAuthSession: () async -> Void
        var deleteTrainingDrafts: () async throws -> Void = {}
        var deleteVisualizationAssets: () async throws -> Void = {}
        var deletePersonalBodyEstimates: () async -> Void = {}
    }

    static let accountUserDefaultsKeys: [String] = [
        Constants.hasCompletedOnboardingKey,
        Constants.onboardingCompletedVersionKey,
        Constants.onboardingCompletedUserIdKey,
        "pendingNameUpdate",
        Constants.preferredWeightUnitKey,
        Constants.preferredMeasurementSystemKey,
        Constants.goalWeightKey,
        Constants.goalWeightKilogramsKey,
        Constants.goalBodyFatPercentageKey,
        Constants.goalFFMIKey,
        Constants.timelineModeKey,
        Constants.defaultHomeModeKey,
        Constants.deletePhotosAfterImportKey,
        Constants.hasPromptedDeletePhotosKey,
        "stepGoal",
        "metricsOrder",
        "dashboard_selected_time_range",
        "dashboard_weight_uses_trend",
        "biometricLockEnabled",
        Constants.revenueCatIsSubscribedKey,
        RevenueCatManager.DefaultsKey.subscriptionOwner,
        "revenuecat_lastFetchTimestamp",
        Constants.healthKitSyncEnabledKey,
        HealthKitAccountSyncPolicy.accountIdKey,
        HealthKitDefaultsKey.authorizationConfirmed.rawValue,
        HealthKitDefaultsKey.lastObserverSyncDate.rawValue,
        HealthKitDefaultsKey.fullSyncCompleted.rawValue,
        "HasSyncedHistoricalSteps",
        "lastHealthKitWeightSyncDate",
        "appleSignInName",
        "lastSyncDate"
    ]

    private let dependencies: Dependencies

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    @MainActor
    static func live(
        authManager: AuthManager,
        deleteProductAccount: @escaping () async throws -> Void
    ) -> AccountDeletionCleanupService {
        let ownership = authManager.captureAccountSession()
        return AccountDeletionCleanupService(
            dependencies: Dependencies(
                logoutSubscriptionProvider: {
                    // Dissociates subscription state from the deleted account; subscriptions expire normally.
                    await logoutSubscriptionIfOwned(
                        authManager: authManager,
                        ownership: ownership,
                        subscriptionManager: .shared
                    )
                },
                resetHealthKitAnchors: {
                    await HealthSyncCoordinator.shared.resetForCurrentUser()
                },
                deleteProductAccount: {
                    guard let ownership, await authManager.ownsAccountSession(ownership) else {
                        throw AuthError.invalidToken
                    }
                    try await deleteProductAccount()
                },
                deleteCoreData: {
                    try await CoreDataManager.shared.deleteAllDataAndWait()
                },
                clearKeychain: {
                    try? KeychainManager.shared.clearAll()
                },
                deleteSpotlightMetrics: {
                    BodyMetricSpotlightIndexer.deleteAllIndexedMetrics()
                },
                clearUserDefaults: {
                    clearAccountUserDefaults(in: .standard)
                },
                logoutAuthSession: {
                    await authManager.logout()
                },
                deleteTrainingDrafts: {
                    guard let ownership else { throw AuthError.invalidToken }
                    try await MainActor.run {
                        UserDefaultsCanvasStore.clear(subject: ownership.subject)
                        try TrainingDraftStore.shared.purge(ownerId: ownership.subject)
                    }
                },
                deleteVisualizationAssets: {
                    guard let ownership else { throw AuthError.invalidToken }
                    try await BodyVisualizationLedger.shared.purge(accountId: ownership.subject)
                },
                deletePersonalBodyEstimates: {
                    guard let subject = ownership?.subject else { return }
                    await PersonalBodyEstimateStore.shared.forgetAccount(subject)
                    await PhotographicAppearanceStore.shared.forgetAccount(subject)
                }
            )
        )
    }

    @MainActor
    static func logoutSubscriptionIfOwned(
        authManager: AuthManager,
        ownership: AuthManager.ProfileSessionOwnership?,
        subscriptionManager: RevenueCatManager
    ) async {
        guard let ownership, authManager.ownsAccountSession(ownership) else { return }
        // Ownership admission and local billing invalidation are one synchronous actor step.
        let request = subscriptionManager.requestBillingIdentity(subject: nil)
        await subscriptionManager.waitForBillingIdentity(request)
    }

    func performDeletion() async throws {
        await dependencies.logoutSubscriptionProvider()
        await dependencies.resetHealthKitAnchors()
        try await dependencies.deleteProductAccount()

        var localCleanupError: Error?
        do {
            try await dependencies.deleteTrainingDrafts()
        } catch {
            localCleanupError = error
        }
        await dependencies.deletePersonalBodyEstimates()
        do {
            try await dependencies.deleteVisualizationAssets()
        } catch {
            localCleanupError = localCleanupError ?? error
        }
        do {
            try await dependencies.deleteCoreData()
        } catch {
            localCleanupError = localCleanupError ?? error
        }

        dependencies.clearKeychain()
        _ = dependencies.clearUserDefaults()
        dependencies.deleteSpotlightMetrics()
        await dependencies.logoutAuthSession()

        if let localCleanupError {
            throw localCleanupError
        }
    }

    @discardableResult
    static func clearAccountUserDefaults(in defaults: UserDefaults) -> [String] {
        var removedKeys = AuthManager.migrateLegacyAuthStorage(in: defaults)

        for key in accountUserDefaultsKeys where defaults.object(forKey: key) != nil {
            defaults.removeObject(forKey: key)
            removedKeys.append(key)
        }

        return removedKeys
    }
}

#Preview {
    NavigationStack {
        DeleteAccountView()
            .environmentObject(AuthManager())
    }
}
