//
// Constants.swift
// LogYourBody
//
import SwiftUI

extension Notification.Name {
    static let profileUpdated = Notification.Name("profileUpdated")
    static let bodyScoreUpdated = Notification.Name("bodyScoreUpdated")
    static let featureGatesDidChange = Notification.Name("featureGatesDidChange")
}

struct Constants {
    // MARK: - App Info
    static let appName = ProductRegistry.appName
    static let appVersion = "1.0.0"
    static let buildNumber = "1"

    // MARK: - Product Capabilities
    static let isBodySpecEnabled = true

    // MARK: - API Configuration (from Config.xcconfig via Info.plist)
    static var baseURL: String {
        Configuration.apiBaseURL
    }

    #if DEBUG
    static let useMockAuth = false  // Set to true only for local mock testing in debug builds
    #else
    static let useMockAuth = false  // Always disabled in non-debug builds
    #endif

    static var isAuthConfigured: Bool {
        Configuration.isAuthConfigured
    }

    // MARK: - RevenueCat Configuration (from Config.xcconfig via Info.plist)
    static var revenueCatAPIKey: String {
        Configuration.revenueCatAPIKey
    }

    // RevenueCat Entitlement ID (must match RevenueCat dashboard)
    static let proEntitlementID = ProductRegistry.Paywall.entitlementID

    // MARK: - UserDefaults Keys
    static let authTokenKey = "authToken"
    static let currentUserKey = "currentUser"
    static let preferredWeightUnitKey = "preferredWeightUnit"
    static let preferredMeasurementSystemKey = "preferredMeasurementSystem"
    static let defaultHomeModeKey = "defaultHomeMode"
    static let hasCompletedOnboardingKey = "hasCompletedOnboarding"
    static let onboardingCompletedVersionKey = "onboardingCompletedVersion"
    static let onboardingCompletedUserIdKey = "onboardingCompletedUserId"
    static let dailyWeighInReminderEnabledKey = "dailyWeighInReminderEnabled"
    static let dailyWeighInReminderHourKey = "dailyWeighInReminderHour"
    static let dailyWeighInReminderMinuteKey = "dailyWeighInReminderMinute"
    static let dailyWeighInReminderPromptCompletedKey = "dailyWeighInReminderPromptCompleted"
    static let hasLoggedFirstWeighInKey = "hasLoggedFirstWeighIn"
    static let latestWeighInDayKey = "latestWeighInDay"

    // Goal Keys
    static let goalBodyFatPercentageKey = "goalBodyFatPercentage"
    static let goalFFMIKey = "goalFFMI"
    static let goalWeightKey = "goalWeight"
    /// Canonical storage for the user's weight target. The legacy `goalWeight`
    /// value was a display-unit value and could be converted twice.
    static let goalWeightKilogramsKey = "goalWeightKilograms"

    // Timeline Keys
    static let timelineModeKey = "timelineMode"

    // Photo Management Keys
    static let deletePhotosAfterImportKey = "deletePhotosAfterImportKey"
    static let hasPromptedDeletePhotosKey = "hasPromptedDeletePhotosKey"

    // HealthKit Sync Keys
    static let healthKitSyncEnabledKey = "healthKitSyncEnabled"
    static let pendingSyncOperationsKey = "pendingSyncOperations"

    // Navigation Keys
    static let pendingEntryTabKey = "pendingEntryTab"

    // Subscription Keys
    static let revenueCatIsSubscribedKey = "revenuecat_isSubscribed"

    // Changelog Keys
    static let lastViewedChangelogVersionKey = "lastViewedChangelogVersion"

    // MARK: - Units
    static let weightUnits = ["kg", "lbs"]
    static let heightUnits = ["cm", "ft"]

    // MARK: - Layout
    static let cornerRadius: CGFloat = 8  // More modern, Linear-inspired
    static let cornerRadiusLarge: CGFloat = 12
    static let cornerRadiusSmall: CGFloat = 6
    static let padding: CGFloat = 20
    static let paddingSmall: CGFloat = 12
    static let paddingLarge: CGFloat = 24
    static let spacing: CGFloat = 12
    static let spacingSmall: CGFloat = 8
    static let spacingLarge: CGFloat = 16

    // MARK: - Animation
    static let animationDuration: Double = 0.3
    static let springAnimation = SwiftUI.Animation.spring(response: 0.4, dampingFraction: 0.8)
    static let smoothAnimation = SwiftUI.Animation.easeInOut(duration: 0.3)

    // MARK: - Body Composition Reference Ranges
    struct BodyComposition {
        // Body Fat Percentage
        struct BodyFat {
            static let maleReferenceRange: ClosedRange<Double> = 8...12
            static let maleReferenceMidpoint: Double = 10
            static let femaleReferenceRange: ClosedRange<Double> = 16...20
            static let femaleReferenceMidpoint: Double = 18
        }

        // Fat-Free Mass Index (FFMI)
        struct FFMI {
            static let maleReferenceRange: ClosedRange<Double> = 20...23
            static let maleReferenceMidpoint: Double = 22
            static let femaleReferenceRange: ClosedRange<Double> = 14...17
            static let femaleReferenceMidpoint: Double = 15
        }
    }
}

enum AestheticGoalPolicy {
    /// A population reference is not a personal target. Only a goal the user
    /// explicitly selected may drive goal UI or dashboard progress.
    static func resolvedGoal(explicitGoal: Double?) -> Double? {
        explicitGoal
    }
}

struct AuthSurfacePolicy {
    static let primarySignInMethod = "apple"
}

enum PhotoTimelineHUDPolicy {
    static let defaultShowsPhotoTimelineHUD = true

    static func shouldShowPhotoTimelineHUD() -> Bool {
        true
    }

    static let noRecentTrendCaption = "No 30d trend"

    // Metric captions show the 30-day trend; never fall back to a bare unit that repeats the value's own unit.
    static func metricCaption(trend: String?) -> String {
        trend ?? noRecentTrendCaption
    }

    static func stateText(
        presence: MetricPresence,
        confidence: GlobalTimelineMetricConfidence? = nil
    ) -> String {
        switch presence {
        case .present:
            return "Measured"
        case .estimated:
            return "Estimated"
        case .interpolated:
            if let confidence {
                return "Interpolated - \(confidence.rawValue) confidence"
            }
            return "Interpolated"
        case .lastKnown:
            return "Last known"
        case .missing:
            return "Missing"
        }
    }

    static func hasUsablePhoto(_ metric: BodyMetrics?) -> Bool {
        guard let photoUrl = metric?.photoUrl?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }
        return !photoUrl.isEmpty
    }
}

/// Founder-locked Timeline photo-scrub contract v1.1.1 (2026-08-04).
/// Body Score stays off this surface. ScoreCalibrationContract is design-spec only.
enum TimelinePhotoScrubLock {
    static let version = "1.1.1"
    static let visibleMetricTitles = ["FFMI", "Weight", "Body Fat"]
    static let showsBodyScoreOnTimeline = false
    static let showsIdleThumbnails = false
    static let shareActionTitle = "Share"
    static let visibleControlPointSize: CGFloat = 32
}

enum BulkProgressPhotoImportPolicy {
    static let defaultShowsBulkImport = false
    static let activationProgressPhotoCount = 2

    static func shouldShowBulkImport(existingProgressPhotoCount: Int) -> Bool {
        existingProgressPhotoCount >= activationProgressPhotoCount
    }

    static func footerText(
        isEnabled: Bool,
        existingProgressPhotoCount: Int
    ) -> String {
        if isEnabled {
            return "Import progress photos from your photo library."
        }

        if existingProgressPhotoCount == 1 {
            return "Bulk import unlocks after one more added progress photo or migration access."
        }

        return "Bulk import unlocks after you have added progress photos or request migration access."
    }
}

/// The one gate for "Bring in old photos": Integrations and the You page both use it.
extension BulkProgressPhotoImportPolicy {
    static let enabledFixtureArgument = "-lybUITestBulkPhotoImportEnabledFixture"
    static let activationFixtureArgument = "-lybUITestBulkPhotoImportActivationFixture"

    static func isUnlocked(progressPhotoCount: Int, arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        #if DEBUG
        if arguments.contains(enabledFixtureArgument) { return true }
        #endif
        return shouldShowBulkImport(existingProgressPhotoCount: progressPhotoCount)
    }

    @MainActor
    static func progressPhotoCount(userId: String?, arguments: [String] = ProcessInfo.processInfo.arguments) async -> Int {
        #if DEBUG
        if arguments.contains(activationFixtureArgument) { return activationProgressPhotoCount }
        #endif
        guard let userId else { return 0 }
        let metrics = await CoreDataManager.shared.fetchVisibleBodyMetrics(for: userId)
        return metrics.filter { PhotoTimelineHUDPolicy.hasUsablePhoto($0) }.count
    }
}
