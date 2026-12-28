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
        if arguments.contains("-lybCaptureReadings") {
            let readings = captureReadings(userId: userId, now: now)
            try await removeBodyMetrics(ids: readings.map(\.id))
            for reading in readings {
                try await CoreDataManager.shared.saveBodyMetricsAndWait(reading, userId: userId, markAsSynced: true)
                result.append(reading.id)
            }
        }
        return result
    }

    /// Made-up daily readings for a recording: a slow fall with ordinary day to day noise.
    private static func captureReadings(userId: String, now: Date) -> [BodyMetrics] {
        (1...120).filter { ![7, 14, 21, 35].contains($0) }.compactMap { day in
            guard let date = Calendar.current.date(byAdding: .day, value: -day, to: now) else { return nil }
            let noise = sin(Double(day) * 2.4) * 0.45 + sin(Double(day) * 0.9) * 0.35
            return BodyMetrics(
                id: "ui_test_capture_reading_\(day)", userId: userId, date: date,
                weight: 82.1 + Double(day) * 0.035 + noise, weightUnit: "kg",
                bodyFatPercentage: 15.8 + Double(day) * 0.022 + noise * 0.4,
                bodyFatMethod: "scale", muscleMass: nil, boneMass: nil, waistCm: nil, hipCm: nil, waistUnit: nil,
                notes: nil, photoUrl: nil, dataSource: BodyMetricSource.healthKit.rawValue, createdAt: date, updatedAt: date
            )
        }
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
