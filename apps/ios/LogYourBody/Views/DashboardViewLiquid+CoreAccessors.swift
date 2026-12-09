import SwiftUI

extension DashboardViewLiquid {
    func handleDashboardBodyMetricsChange(_ metrics: [BodyMetrics]) {
        if layoutMode == .photoTimelineHUD, HomeV2Policy.isEnabled(), HealthSyncPresentationPolicy.isEnabled() {
            healthSyncPresentation.observe(metrics, owner: authManager.captureAccountSession())
        }
        scheduleDatedTimelineRefresh(metrics: metrics)
        refreshHeroInterpolation(with: metrics)
        reconcileHomeV2Timeline(with: metrics)
        scheduleDashboardDerivedStateRefresh()
        scheduleMetricCacheRefresh()
    }

    enum LayoutMode {
        case legacyTabbed
        case photoTimelineHUD
    }

    // MARK: - Goal Helpers

    /// Returns the user-selected FFMI goal. Population references never become
    /// personal targets without explicit user input.
    var ffmiGoal: Double? {
        AestheticGoalPolicy.resolvedGoal(explicitGoal: customFFMIGoal)
    }

    /// Returns the user-selected body-fat goal.
    var bodyFatGoal: Double? {
        AestheticGoalPolicy.resolvedGoal(explicitGoal: customBodyFatGoal)
    }

    /// Returns the weight goal (optional, nil if not set)
    var weightGoal: Double? {
        WeightGoal(kilograms: customWeightGoalKilograms ?? -1)?.kilograms
    }

    var currentMeasurementSystem: MeasurementSystem {
        MeasurementSystem.fromStored(rawValue: measurementSystem)
    }

    var weightUnit: String {
        currentMeasurementSystem.weightUnit
    }

    var bodyMetrics: [BodyMetrics] {
        viewModel.bodyMetrics
    }

    var sortedBodyMetricsAscending: [BodyMetrics] {
        viewModel.sortedBodyMetricsAscending
    }

    var recentDailyMetrics: [DailyMetrics] {
        viewModel.recentDailyMetrics
    }

    var dailyMetrics: DailyMetrics? {
        viewModel.dailyMetrics
    }

    /// Calculate age from date of birth
    func calculateAge(from dateOfBirth: Date?) -> Int? {
        guard let dob = dateOfBirth else { return nil }
        return ProfileBirthDatePolicy.age(from: dob)
    }

    var currentMetric: BodyMetrics? {
        if layoutMode == .photoTimelineHUD, HomeV2Policy.isEnabled() {
            if isHomeV2CheckIn { return homeV2DisplayedTodayMetric() }
            guard let selection = homeV2TimelineSelection,
                  selection.id.owner == authManager.currentUser?.id else { return nil }
            return homeV2Timeline.metric(for: selection.id)
        }
        let metrics = viewModel.bodyMetrics
        guard !metrics.isEmpty, selectedIndex >= 0, selectedIndex < metrics.count else { return nil }
        return metrics[selectedIndex].isExcluded ? metrics.first { !$0.isExcluded } : metrics[selectedIndex]
    }

    var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 0..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        default: return "Good evening"
        }
    }
}
