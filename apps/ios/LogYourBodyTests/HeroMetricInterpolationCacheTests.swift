//
// HeroMetricInterpolationCacheTests.swift
// LogYourBodyTests
//
// Value-exactness guard for the scrub optimization: HeroMetricInterpolationCache
// must produce EXACTLY the same weight / body-fat / FFMI values as the previous
// per-call MetricsInterpolationService.estimate{Weight,BodyFat,FFMI} path it replaces.
// Also verifies the cache rebuilds when the underlying metrics change.
//
import XCTest
@testable import LogYourBody

final class HeroMetricInterpolationCacheTests: XCTestCase {
    private let service = MetricsInterpolationService.shared
    private let heightInches: Double = 70

    // MARK: - Reference (pre-optimization) computation

    private func referenceWeight(for metric: BodyMetrics, in metrics: [BodyMetrics]) -> Double? {
        if let weight = metric.weight { return weight }
        return service.estimateWeight(for: metric.date, metrics: metrics)?.value
    }

    private func referenceBodyFat(for metric: BodyMetrics, in metrics: [BodyMetrics]) -> Double? {
        if let bodyFat = metric.bodyFatPercentage { return bodyFat }
        return service.estimateBodyFat(for: metric.date, metrics: metrics)?.value
    }

    private func referenceFFMI(for metric: BodyMetrics, in metrics: [BodyMetrics], heightInches: Double?) -> Double? {
        service.estimateFFMI(for: metric.date, metrics: metrics, heightInches: heightInches)?.value
    }

    private func assertMatchesReference(
        _ metrics: [BodyMetrics],
        heightInches: Double?,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let snapshot = HeroMetricInterpolationCache.buildSnapshot(metrics: metrics, heightInches: heightInches)
        for (index, metric) in metrics.enumerated() {
            guard let values = snapshot[metric.id] else {
                XCTFail("Missing snapshot at index \(index)", file: file, line: line)
                continue
            }
            XCTAssertEqual(values.weight, referenceWeight(for: metric, in: metrics),
                           "weight mismatch at index \(index)", file: file, line: line)
            XCTAssertEqual(values.bodyFat, referenceBodyFat(for: metric, in: metrics),
                           "bodyFat mismatch at index \(index)", file: file, line: line)
            XCTAssertEqual(values.ffmi, referenceFFMI(for: metric, in: metrics, heightInches: heightInches),
                           "ffmi mismatch at index \(index)", file: file, line: line)
            XCTAssertEqual(values.trendWeight, service.estimateTrendWeight(for: metric.date, metrics: metrics)?.value,
                           "trend mismatch at index \(index)", file: file, line: line)
            XCTAssertEqual(values.headlineTrendWeight, HomeV2WeightQuality.trendWeight(for: metric, in: metrics),
                           "headline mismatch at index \(index)", file: file, line: line)
        }
    }

    // MARK: - Tests

    func testMatchesReferenceForMixedMetrics() {
        assertMatchesReference(Self.mixedMetrics(), heightInches: heightInches)
    }

    func testMatchesReferenceWithoutHeight_ffmiAlwaysNil() throws {
        let metrics = Self.mixedMetrics()
        let snapshot = HeroMetricInterpolationCache.buildSnapshot(metrics: metrics, heightInches: nil)
        for metric in metrics {
            let values = try XCTUnwrap(snapshot[metric.id])
            XCTAssertNil(values.ffmi)
            XCTAssertEqual(values.weight, referenceWeight(for: metric, in: metrics))
            XCTAssertEqual(values.bodyFat, referenceBodyFat(for: metric, in: metrics))
        }
    }

    func testMatchesReferenceForSingleMetric() {
        assertMatchesReference([Self.metric(daysAgo: 0, weight: 80, bodyFat: 18)], heightInches: heightInches)
    }

    func testMatchesReferenceWhenValuesSparse() {
        // Only the endpoints carry weight/bf; the middle entries must interpolate.
        let metrics = [
            Self.metric(daysAgo: 40, weight: 84, bodyFat: 22),
            Self.metric(daysAgo: 30, weight: nil, bodyFat: nil),
            Self.metric(daysAgo: 20, weight: nil, bodyFat: nil),
            Self.metric(daysAgo: 10, weight: nil, bodyFat: nil),
            Self.metric(daysAgo: 0, weight: 79, bodyFat: 17)
        ]
        assertMatchesReference(metrics, heightInches: heightInches)
    }

    @MainActor
    func testRepeatedCallsAreStable() async {
        let metrics = Self.mixedMetrics()
        let cache = HeroMetricInterpolationCache()
        await cache.refresh(metrics: metrics, heightInches: heightInches).value
        let first = metrics.map { cache.values(for: $0) }
        let second = metrics.reversed().map { cache.values(for: $0) }.reversed()
        XCTAssertEqual(first, Array(second))
    }

    @MainActor
    func testCacheInvalidatesWhenMetricsChange() async {
        let cache = HeroMetricInterpolationCache()

        let metricsA = Self.mixedMetrics()
        // Warm the cache on data set A.
        await cache.refresh(metrics: metricsA, heightInches: heightInches).value

        // Different data set (shifted values) — the cache must rebuild, not return A.
        let metricsB = [
            Self.metric(daysAgo: 30, weight: 90, bodyFat: 25),
            Self.metric(daysAgo: 20, weight: nil, bodyFat: nil),
            Self.metric(daysAgo: 10, weight: 88, bodyFat: 23),
            Self.metric(daysAgo: 0, weight: 86, bodyFat: 21)
        ]
        await cache.refresh(metrics: metricsB, heightInches: heightInches).value
        for metric in metricsB {
            let values = cache.values(for: metric)
            XCTAssertEqual(values.weight, referenceWeight(for: metric, in: metricsB))
            XCTAssertEqual(values.bodyFat, referenceBodyFat(for: metric, in: metricsB))
            XCTAssertEqual(values.ffmi, referenceFFMI(for: metric, in: metricsB, heightInches: heightInches))
        }
    }

    func testFirstTimestampedMeasurementSeedsTrendAndHeroFFMI() throws {
        let noon = try XCTUnwrap(Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Self.baseDate))
        let metric = Self.metric(daysAgo: 0, weight: 80, bodyFat: 18, dateOverride: noon)
        let context = try XCTUnwrap(service.makeWeightInterpolationContext(for: [metric]))
        let trend = try XCTUnwrap(context.trendWeight(for: noon))
        XCTAssertEqual(trend.value, 80)
        XCTAssertFalse(trend.isInterpolated)
        XCTAssertFalse(trend.isLastKnown)

        let expected = try XCTUnwrap(UnitConversion.calculateFFMI(
            weightKg: 80, bodyFatPercentage: 18, heightCm: heightInches * 2.54
        ))
        let snapshot = HeroMetricInterpolationCache.buildSnapshot(metrics: [metric], heightInches: heightInches)
        let values = try XCTUnwrap(snapshot[metric.id])
        XCTAssertEqual(try XCTUnwrap(values.ffmi), (expected * 10).rounded() / 10)
    }

    @MainActor
    func testLargeHistoryBuildsOffMainAndScrubOnlyReadsPreparedValues() async {
        let history = (0..<10_000).map { index in
            Self.metric(daysAgo: index, weight: 80, bodyFat: index.isMultiple(of: 10) ? 18 : nil)
        }
        let cache = HeroMetricInterpolationCache()
        await cache.refresh(metrics: history, heightInches: heightInches, build: { metrics, height in
            XCTAssertFalse(Thread.isMainThread)
            return HeroMetricInterpolationCache.buildSnapshot(metrics: metrics, heightInches: height)
        }).value

        let start = ProcessInfo.processInfo.systemUptime
        var resolved = 0
        for metric in history.reversed() where cache.values(for: metric).headlineTrendWeight == 80 {
            resolved += 1
        }
        XCTAssertEqual(resolved, history.count)
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 1)
    }

    @MainActor
    func testResetRejectsAnOutstandingRefresh() async {
        let metric = Self.metric(daysAgo: 0, weight: 80, bodyFat: 18)
        let cache = HeroMetricInterpolationCache()
        let obsolete = cache.refresh(metrics: [metric], heightInches: heightInches, didPublish: {
            XCTFail("An obsolete refresh published after reset")
        })
        cache.reset()
        await obsolete.value
        XCTAssertNil(cache.values(for: metric).ffmi)
    }

    func testFirstDayTrendRemainsAvailableAfterLaterReadWithoutBackdating() throws {
        let noon = try XCTUnwrap(Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Self.baseDate))
        let nextNoon = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: noon))
        let metrics = [
            Self.metric(daysAgo: 1, weight: 80, bodyFat: 18, dateOverride: noon),
            Self.metric(daysAgo: 0, weight: 84, bodyFat: 18, dateOverride: nextNoon)
        ]
        let context = try XCTUnwrap(service.makeWeightInterpolationContext(for: metrics))
        XCTAssertNotNil(context.trendWeight(for: nextNoon))
        XCTAssertEqual(try XCTUnwrap(context.trendWeight(for: noon)).value, 80)
        XCTAssertNil(context.trendWeight(for: noon.addingTimeInterval(-1)))
        XCTAssertNil(context.trendWeight(for: noon.addingTimeInterval(-86_400)))
    }

    func testHomeWeightTrendExcludesFlaggedSourcesBeforeSmoothing() throws {
        let firstDay = Calendar.current.startOfDay(for: Self.baseDate)
        let flaggedDay = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: firstDay))
        let lastDay = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 2, to: firstDay))
        let supported = Self.metric(daysAgo: 2, weight: 80, bodyFat: 18, dateOverride: firstDay)
        let flagged = Self.metric(daysAgo: 1, weight: 18, bodyFat: 18, dateOverride: flaggedDay)
        let latest = Self.metric(daysAgo: 0, weight: 80, bodyFat: 18, dateOverride: lastDay)
        let metrics = [supported, flagged, latest]

        let context = try XCTUnwrap(HomeV2WeightQuality.trendContext(for: metrics))
        XCTAssertEqual(try XCTUnwrap(context.trendWeight(for: flaggedDay)).value, 80)
        XCTAssertEqual(try XCTUnwrap(context.trendWeight(for: lastDay)).value, 80)
        XCTAssertEqual(HomeV2WeightQuality.trendWeight(for: latest, in: metrics), 80)
        XCTAssertNil(HomeV2WeightQuality.trendWeight(for: flagged, in: metrics))
        XCTAssertEqual(
            TimelineWeightHeadlinePolicy.kilograms(
                measuredWeight: flagged.weight,
                trendWeight: HomeV2WeightQuality.trendWeight(for: flagged, in: metrics),
                prefersTrend: true
            ),
            18,
            "A flagged source must remain visible instead of becoming an apparently valid trend"
        )
        XCTAssertEqual(metrics.map(\.weight), [80, 18, 80])
    }

    func testHomeWeightTrendUsesStoredKilogramsAndKeepsSupportedBounds() throws {
        for kilograms in [32.0, 80.0, 300.0] {
            let metric = Self.metric(daysAgo: 0, weight: kilograms, bodyFat: nil)
            let trend = try XCTUnwrap(HomeV2WeightQuality.trendWeight(for: metric, in: [metric]))
            XCTAssertEqual(trend, kilograms)
            XCTAssertEqual(trend.kgToLbs.lbsToKg, kilograms, accuracy: 0.000001)
            XCTAssertTrue(HomeV2WeightQuality.isWithinSupportedLoggingRange(trend.kgToLbs.lbsToKg))
        }
        let unsupported: [Double?] = [nil, 31.99, 300.01, .nan, .infinity, -.infinity]
        for kilograms in unsupported {
            let metric = Self.metric(daysAgo: 0, weight: kilograms, bodyFat: nil)
            XCTAssertNil(HomeV2WeightQuality.trendContext(for: [metric]))
            XCTAssertNil(HomeV2WeightQuality.trendWeight(for: metric, in: [metric]))
        }
        let supported = Self.metric(daysAgo: 1, weight: 80, bodyFat: 18)
        let photoOnly = Self.metric(daysAgo: 0, weight: nil, bodyFat: 18)
        XCTAssertEqual(HomeV2WeightQuality.trendWeight(for: photoOnly, in: [supported, photoOnly]), 80)
        XCTAssertNil(photoOnly.weight)
    }

    // MARK: - Service context memo (App Hanging fix)

    /// The memoized convenience APIs must equal a freshly built context for
    /// every query, in any order, and must rebuild when the data changes.
    func testMemoizedEstimatesMatchFreshContextsInAnyQueryOrder() throws {
        service.resetInterpolationMemo()
        let metrics = Self.mixedMetrics()
        // Query newest-first, then oldest-first, so reused EMA checkpoints are
        // exercised in both directions.
        let orders = [Array(metrics.reversed()), metrics]
        for order in orders {
            for metric in order {
                let freshWeight = service.makeWeightInterpolationContext(for: metrics)?.trendWeight(for: metric.date)
                XCTAssertEqual(service.estimateTrendWeight(for: metric.date, metrics: metrics)?.value, freshWeight?.value)
                let memoized = service.estimateTrendWeight(for: metric.date, metrics: metrics)
                XCTAssertEqual(memoized?.isInterpolated, freshWeight?.isInterpolated)
                let freshBodyFat = service.makeBodyFatInterpolationContext(for: metrics)?.estimate(for: metric.date)
                XCTAssertEqual(service.estimateBodyFat(for: metric.date, metrics: metrics)?.value, freshBodyFat?.value)
            }
        }
    }

    func testMemoRebuildsWhenAWeightChanges() throws {
        service.resetInterpolationMemo()
        let original = [
            Self.metric(daysAgo: 20, weight: 90, bodyFat: 25),
            Self.metric(daysAgo: 10, weight: 88, bodyFat: 23),
            Self.metric(daysAgo: 0, weight: 86, bodyFat: 21)
        ]
        let date = original[2].date
        let before = try XCTUnwrap(service.estimateTrendWeight(for: date, metrics: original)).value

        var edited = original
        edited[2] = Self.metric(daysAgo: 0, weight: 70, bodyFat: 21)
        let after = try XCTUnwrap(service.estimateTrendWeight(for: date, metrics: edited)).value
        let fresh = try XCTUnwrap(service.makeWeightInterpolationContext(for: edited)?.trendWeight(for: date)).value
        XCTAssertEqual(after, fresh)
        XCTAssertNotEqual(after, before)
        XCTAssertNotEqual(
            MetricsInterpolationService.interpolationFingerprint(for: original),
            MetricsInterpolationService.interpolationFingerprint(for: edited)
        )
    }

    /// Regression guard for the Sentry hang: a long history queried once per
    /// rendered card must stay well under a frame budget after the first call.
    func testRepeatedTrendQueriesOnLongHistoryReuseTheContext() throws {
        service.resetInterpolationMemo()
        let history = (0..<730).map { day in
            Self.metric(
                daysAgo: day * 2,
                weight: 80 + Double(day % 7) * 0.1,
                bodyFat: day.isMultiple(of: 30) ? 18 : nil
            )
        }
        _ = service.estimateFFMI(for: history[0].date, metrics: history, heightInches: heightInches)
        let start = Date()
        for metric in history.prefix(60) {
            _ = service.estimateFFMI(for: metric.date, metrics: history, heightInches: heightInches)
        }
        // 60 FFMI estimates used to rebuild and re-walk the EMA per call.
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.0)
    }

    // MARK: - Fixtures

    private static let baseDate = Date(timeIntervalSinceReferenceDate: 700_000_000)

    private static func metric(
        daysAgo: Int, weight: Double?, bodyFat: Double?, dateOverride: Date? = nil
    ) -> BodyMetrics {
        let date = dateOverride ?? baseDate.addingTimeInterval(TimeInterval(-daysAgo) * 86_400)
        return BodyMetrics(
            id: "metric-\(daysAgo)",
            userId: "user",
            date: date,
            weight: weight,
            weightUnit: "kg",
            bodyFatPercentage: bodyFat,
            bodyFatMethod: bodyFat == nil ? nil : "manual",
            muscleMass: nil,
            boneMass: nil,
            notes: nil,
            photoUrl: nil,
            dataSource: "manual",
            createdAt: date,
            updatedAt: date
        )
    }

    /// Oldest → newest, mixing recorded and missing weight/body-fat so weight, body
    /// fat and FFMI each exercise actual, interpolated and last-known paths.
    private static func mixedMetrics() -> [BodyMetrics] {
        [
            metric(daysAgo: 40, weight: 84, bodyFat: 22),
            metric(daysAgo: 30, weight: nil, bodyFat: 20),
            metric(daysAgo: 20, weight: 81, bodyFat: nil),
            metric(daysAgo: 10, weight: nil, bodyFat: nil),
            metric(daysAgo: 5, weight: 79, bodyFat: 18),
            metric(daysAgo: 0, weight: 78, bodyFat: nil)
        ]
    }
}
