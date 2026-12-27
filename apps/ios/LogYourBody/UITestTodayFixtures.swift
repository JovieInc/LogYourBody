//
// UITestTodayFixtures.swift
// LogYourBody
//
import Foundation

#if DEBUG
extension UITestFixtureIsolation {
    static let clashFixtureArgument = "-lybUITestHomeV2ClashFixture"
    static let noTodayFixtureArgument = "-lybUITestHomeV2NoTodayFixture"
    static let todayStepsOnlyFixtureArgument = "-lybUITestHomeV2TodayStepsOnlyFixture"
    static let clashFixtureMetricID = "ui_test_full_dashboard_metric_clash"

    /// Today states for the approved Today screen (LYB-433): a second weight in
    /// the same minute (a clash), a history with nothing today, and steps alone today.
    static func adjustTodayFixture(
        ids: [String], userId: String, now: Date, arguments: [String] = ProcessInfo.processInfo.arguments
    ) async throws -> [String] {
        try await removeBodyMetrics(ids: [clashFixtureMetricID])
        var result = ids
        let stepsOnly = arguments.contains(todayStepsOnlyFixtureArgument)
        if stepsOnly || arguments.contains(noTodayFixtureArgument),
           let todayID = ids.first(where: { $0.hasSuffix("_0") }) {
            try await removeBodyMetrics(ids: [todayID])
            result.removeAll { $0 == todayID }
            if stepsOnly { try await seedTodaySteps(userId: userId, now: now) }
        } else if arguments.contains(clashFixtureArgument) {
            let clash = clashMetric(userId: userId, now: now)
            try await CoreDataManager.shared.saveBodyMetricsAndWait(clash, userId: userId, markAsSynced: true)
            result.append(clashFixtureMetricID)
        }
        return result
    }

    private static func clashMetric(userId: String, now: Date) -> BodyMetrics {
        BodyMetrics(
            id: clashFixtureMetricID,
            userId: userId,
            date: now,
            weight: 83.28,
            weightUnit: "kg",
            bodyFatPercentage: nil,
            bodyFatMethod: nil,
            muscleMass: nil,
            boneMass: nil,
            waistCm: nil,
            hipCm: nil,
            waistUnit: nil,
            notes: "Same-minute scale reading",
            photoUrl: nil,
            dataSource: BodyMetricSource.healthKit.rawValue,
            createdAt: now,
            updatedAt: now
        )
    }

    private static func seedTodaySteps(userId: String, now: Date) async throws {
        let daily = DailyMetrics(
            id: "\(userId)_daily_steps_today_only",
            userId: userId,
            date: now,
            steps: 812,
            notes: "Steps-only Today UI fixture",
            createdAt: now,
            updatedAt: now
        )
        try await CoreDataManager.shared.saveDailyMetricsAndWait(daily, userId: userId)
    }
}
#endif
