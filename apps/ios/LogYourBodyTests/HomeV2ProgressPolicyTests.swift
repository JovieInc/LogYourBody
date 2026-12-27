//
// HomeV2ProgressPolicyTests.swift
// LogYourBodyTests
//
import SwiftUI
import XCTest
@testable import LogYourBody

final class HomeV2ProgressPolicyTests: XCTestCase {
    private func point(daysAgo: Int, value: Double) -> MetricChartDataPoint {
        let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        return MetricChartDataPoint(date: date, value: value, presence: .present)
    }

    func testDeltaSentencesReadAsSentences() {
        XCTAssertEqual(HomeV2ProgressCopy.deltaSentence(delta: -4.1, unit: "lb", range: .month3), "Down 4.1 lb in 3 months")
        XCTAssertEqual(
            HomeV2ProgressCopy.deltaSentence(delta: 0.9, unit: "points", range: .month1),
            "Up 0.9 points in 30 days"
        )
        XCTAssertEqual(HomeV2ProgressCopy.deltaSentence(delta: -0.3, unit: "", range: .year1), "Down 0.3 in a year")
        XCTAssertEqual(HomeV2ProgressCopy.deltaSentence(delta: 0.01, unit: "lb", range: .all), "No change overall")
        XCTAssertEqual(
            HomeV2ProgressCopy.deltaSentence(delta: nil, unit: "lb", range: .month6),
            "Your trend appears after 7 days"
        )
        XCTAssertEqual(HomeV2ProgressCopy.estimatedBy("Withings"), "Estimated by your Withings")
        XCTAssertEqual(HomeV2ProgressCopy.estimatedBy("Typed"), "Estimated, typed by you")
        XCTAssertEqual(
            HomeV2ProgressCopy.stepsComparison(latest: nil, average: 8_412, range: .month3),
            HomeV2ProgressCopy.noTrendYet
        )
    }

    func testStepFormatterPreservesOrdinaryRoundingAndLocale() {
        let formatter = FormatterCache.stepsFormatter
        let originalLocale = formatter.locale
        defer { formatter.locale = originalLocale }
        formatter.locale = Locale(identifier: "en_US")
        XCTAssertEqual(FormatterCache.formattedSteps(0), "0")
        XCTAssertEqual(FormatterCache.formattedSteps(8_421.49), "8,421")
        XCTAssertEqual(FormatterCache.formattedSteps(8_421.5), "8,422")
        XCTAssertEqual(FormatterCache.formattedSteps(-8_421.5), "-8,422")
        XCTAssertEqual(FormatterCache.formattedSteps(Double(Int32.max)), "2,147,483,647")
        formatter.locale = Locale(identifier: "de_DE")
        XCTAssertEqual(FormatterCache.formattedSteps(8_421.5), "8.422")
        formatter.locale = Locale(identifier: "hi_IN")
        XCTAssertEqual(FormatterCache.formattedSteps(123_456), "1,23,456")
    }

    func testStepFormatterHandlesFiniteValuesBeyondIntegerRange() {
        let formatter = FormatterCache.stepsFormatter
        let originalLocale = formatter.locale
        defer { formatter.locale = originalLocale }
        formatter.locale = Locale(identifier: "en_US")
        XCTAssertEqual(FormatterCache.formattedSteps(1e20), "100,000,000,000,000,000,000")
        for value in [Double(Int.max), Double(Int.min), Double.greatestFiniteMagnitude] {
            XCTAssertFalse(FormatterCache.formattedSteps(value)?.isEmpty ?? true)
        }
    }

    func testStepFormatterTreatsNonfiniteValuesAsMissing() {
        for value in [Double.nan, Double.infinity, -Double.infinity] {
            XCTAssertNil(FormatterCache.formattedSteps(value))
        }
    }

    func testStepComparisonFormatsLatestAgainstTheRangeAverage() {
        let formatter = FormatterCache.stepsFormatter
        let originalLocale = formatter.locale
        defer { formatter.locale = originalLocale }
        formatter.locale = Locale(identifier: "en_US")
        XCTAssertEqual(
            HomeV2ProgressCopy.stepsComparison(latest: 9_000, average: 6_210, range: .month1),
            "2,790 above the 6,210 daily average in 30 days"
        )
        XCTAssertEqual(
            HomeV2ProgressCopy.stepsComparison(latest: 5_000, average: 6_210, range: .month1),
            "1,210 below the 6,210 daily average in 30 days"
        )
        XCTAssertEqual(
            HomeV2ProgressCopy.stepsComparison(latest: 6_210, average: 6_210, range: .month1),
            "At the 6,210 daily average in 30 days"
        )
        XCTAssertEqual(
            HomeV2ProgressCopy.stepsComparison(latest: 8_421.5, average: 8_421.5, range: .month3),
            "At the 8,422 daily average in 3 months"
        )
        XCTAssertEqual(
            HomeV2ProgressCopy.stepsComparison(latest: 1e20, average: 1e20, range: .all),
            "At the 100,000,000,000,000,000,000 daily average overall"
        )
        XCTAssertEqual(
            HomeV2ProgressCopy.stepsComparison(latest: 0, average: 0, range: .week1),
            "At the 0 daily average in 7 days"
        )
    }

    func testStepComparisonTreatsMissingAndNonfiniteValuesAsNoTrend() {
        for value: Double? in [nil, .nan, .infinity, -.infinity] {
            XCTAssertEqual(
                HomeV2ProgressCopy.stepsComparison(latest: value, average: 6_210, range: .month1),
                HomeV2ProgressCopy.noTrendYet
            )
            XCTAssertEqual(
                HomeV2ProgressCopy.stepsComparison(latest: 6_210, average: value, range: .month1),
                HomeV2ProgressCopy.noTrendYet
            )
        }
    }

    func testStatsTakeStartLowAndChangeFromTheVisiblePoints() {
        let points = [point(daysAgo: 0, value: 173.4), point(daysAgo: 10, value: 172.9), point(daysAgo: 40, value: 186.2)]
        let stats = HomeV2ProgressPolicy.stats(points: points, prefersHigh: false)
        XCTAssertEqual(stats.latest ?? 0, 173.4, accuracy: 0.001)
        XCTAssertEqual(stats.start ?? 0, 186.2, accuracy: 0.001)
        XCTAssertEqual(stats.startDate, points[2].date)
        XCTAssertEqual(stats.extremeDate, points[1].date)
        XCTAssertEqual(stats.extreme ?? 0, 172.9, accuracy: 0.001)
        XCTAssertEqual(stats.delta ?? 0, -12.8, accuracy: 0.001)
        XCTAssertEqual(stats.distinctDays, 3)

        let steps = HomeV2ProgressPolicy.stats(
            points: [point(daysAgo: 0, value: 9_842), point(daysAgo: 1, value: 4_000)],
            prefersHigh: true
        )
        XCTAssertEqual(steps.extreme ?? 0, 9_842, accuracy: 0.001)
        XCTAssertEqual(steps.average ?? 0, 6_921, accuracy: 0.001)

        let empty = HomeV2ProgressPolicy.stats(points: [], prefersHigh: false)
        XCTAssertNil(empty.latest)
        XCTAssertNil(empty.delta)
        XCTAssertEqual(empty.distinctDays, 0)
    }

    func testEveryMetricHasAnAccentAndATitle() {
        XCTAssertEqual(HomeV2ProgressMetric.allCases, [.bodyFat, .ffmi, .weight, .steps])
        for metric in HomeV2ProgressMetric.allCases {
            XCTAssertFalse(metric.title.isEmpty)
            XCTAssertFalse(metric.identifier.isEmpty)
        }
        XCTAssertTrue(HomeV2ProgressMetric.steps.prefersHigh)
        XCTAssertFalse(HomeV2ProgressMetric.weight.prefersHigh)
        XCTAssertTrue(HomeV2ProgressMetric.steps.anchorsChartToZero)
        XCTAssertFalse(HomeV2ProgressMetric.weight.anchorsChartToZero)
        XCTAssertFalse(HomeV2ProgressMetric.bodyFat.anchorsChartToZero)
        XCTAssertFalse(HomeV2ProgressMetric.ffmi.anchorsChartToZero)
    }

    func testSparseClassificationUsesDistinctDaysInTheSelectedRange() {
        for days in 0...7 {
            let visible = (0..<days).flatMap { offset in
                [point(daysAgo: offset, value: 180), point(daysAgo: offset, value: 181)]
            }
            let all = visible + [point(daysAgo: 60, value: 190)]
            let selected = HomeV2TrendPolicy.points(all, in: .month1)
            let stats = HomeV2ProgressPolicy.stats(points: selected, prefersHigh: false)
            XCTAssertEqual(stats.distinctDays, days, "Multiple entries on one day do not advance the trend threshold")
            XCTAssertEqual(HomeV2TrendPolicy.hasEnoughData(selected), days >= HomeV2TrendPolicy.minimumDistinctDays)
        }
    }

    func testWeightProgressOmitsFlaggedValuesWithoutMutatingThem() {
        let flagged = point(daysAgo: 1, value: 18)
        let supported = point(daysAgo: 0, value: 80)

        XCTAssertEqual(
            HomeV2ProgressPolicy.supportedWeightPoints([flagged, supported], system: .metric).map(\.value),
            [supported.value]
        )
        XCTAssertEqual(flagged.value, 18)
    }

    @MainActor
    func testRawProgressChartsIdentifyTheirMetricWithoutClaimingAnAverage() {
        let points = (0..<7).map { point(daysAgo: $0, value: 20) }
        for metric in HomeV2ProgressMetric.allCases {
            let chart = HomeV2TrendChart(
                daily: points,
                trend: points,
                accent: metric.accent,
                range: .constant(.all),
                axis: .months,
                metricTitle: metric.title,
                usesSevenDayAverage: false
            )
            XCTAssertEqual(chart.accessibilitySummary, "\(metric.title) history")
        }
    }

    @MainActor
    func testAveragedWeightChartDescribesItsActualSeries() {
        let points = (0..<7).map { point(daysAgo: $0, value: 170) }
        let chart = HomeV2TrendChart(
            daily: points,
            trend: points,
            accent: HomeV2ProgressMetric.weight.accent,
            range: .constant(.all)
        )
        XCTAssertEqual(chart.accessibilitySummary, "Weight trend, 7-day average")
    }

    @MainActor
    func testSparseProgressChartKeepsMetricIdentityInItsAccessibilitySummary() {
        let chart = HomeV2TrendChart(
            daily: [point(daysAgo: 0, value: 8_000)],
            trend: [],
            accent: HomeV2ProgressMetric.steps.accent,
            range: .constant(.month1),
            axis: .months,
            metricTitle: HomeV2ProgressMetric.steps.title,
            usesSevenDayAverage: false
        )
        XCTAssertEqual(chart.accessibilitySummary, "Steps history. Your trend appears after 7 days")
    }
}

extension HomeV2ProgressPolicyTests {
    private func reading(_ offset: Int, _ value: Double) -> MetricChartDataPoint {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 800_000_000))
        return MetricChartDataPoint(date: calendar.date(byAdding: .day, value: offset, to: day) ?? day, value: value)
    }

    func testProgressDatesStayAtElapsedTimeThroughToday() {
        for days in [3, 30, 90, 180, 365, 900] {
            let ticks = ProgressPlot.ticks(from: reading(-days, 0).date, to: reading(0, 0).date)
            XCTAssertEqual(ticks.first?.x, 0)
            XCTAssertEqual(ticks.last?.text, "Today")
            XCTAssertEqual(ticks.last?.x, 369)
            for (index, tick) in ticks.enumerated() {
                XCTAssertFalse(tick.text.isEmpty)
                XCTAssertEqual(tick.x, 369 * CGFloat(index) / CGFloat(ticks.count - 1), accuracy: 0.001)
            }
        }
    }

    func testProgressJoinsFourteenCalendarDaysButNeverSelectsTheLongerGap() throws {
        let data = [-34, -33, -32, -18, -3, -2, -1, 0].map { reading($0, Double(50 + $0)) }
        let plot = ProgressPlot(summary: MetricObservationSummary(points: data, range: .all, now: reading(0, 0).date),
                                metric: .bodyFat)
        XCTAssertEqual(plot.runs.count, 2)
        XCTAssertEqual(plot.gaps.count, 1)
        let gap = try XCTUnwrap(plot.gaps.first)
        XCTAssertEqual(gap.lowerBound, plot.positions[3].x)
        XCTAssertEqual(gap.upperBound, plot.positions[4].x)
        XCTAssertNil(plot.selection(at: (gap.lowerBound + gap.upperBound) / 2))
        XCTAssertEqual(plot.selection(at: gap.upperBound), 4)
        XCTAssertTrue(plot.gapSpeech.contains("No readings from"))
    }

    func testProgressPlotContainsCurveFillAndBarsEvenAtExtremes() {
        let data = (-30...0).map { reading($0, $0.isMultiple(of: 2) ? 0 : 9_999) }
        let summary = MetricObservationSummary(points: data, range: .month1, now: reading(0, 0).date)
        let bounds = CGRect(x: 0, y: 0, width: 369, height: 206)
        for metric in HomeV2ProgressMetric.allCases {
            let plot = ProgressPlot(summary: summary, metric: metric)
            XCTAssertEqual(plot.positions.count, data.count)
            for point in plot.positions {
                XCTAssertTrue((0...369).contains(point.x))
                XCTAssertTrue((0...206).contains(point.y))
            }
            if metric == .steps {
                XCTAssertTrue(bounds.contains(plot.bars.boundingRect))
                XCTAssertTrue(bounds.contains(plot.lastBar.boundingRect))
            } else {
                XCTAssertFalse(plot.runs.isEmpty)
                for run in plot.runs {
                    XCTAssertTrue(bounds.contains(run.line.boundingRect))
                    XCTAssertTrue(bounds.contains(run.fill.boundingRect))
                }
            }
        }
    }

    func testProgressCompositionAddsToDisplayedDeltaInTenths() throws {
        let weights = [reading(-40, 168.73), reading(0, 175.09)]
        let fat = [reading(-26, 18.4), reading(-14, 17.2)]
        let result = try XCTUnwrap(ProgressComposition.make(weights: weights, fat: fat))
        XCTAssertEqual(result.lean, 73)
        XCTAssertEqual(result.lean + result.fat, 64)
    }

    func testProgressNeverGuessesMissingCompositionAtEitherEnd() {
        let weights = [reading(-40, 167), reading(0, 175)]
        for dates in [[], [-40], [0], [-25, 0], [-40, -15]] {
            XCTAssertNil(ProgressComposition.make(weights: weights, fat: dates.map { reading($0, 20) }))
        }
    }

    func testProgressMuscleChangeMatchesTheTwoNumbersOnScreen() throws {
        // 21.94 reads 21.9 and 22.06 reads 22.1. The change between them is 0.2, not the rounded 0.12.
        let data = (0..<8).map { reading($0 - 7, $0 == 7 ? 22.06 : 21.94) }
        let summary = MetricObservationSummary(points: data, range: .month1, now: reading(0, 0).date)
        let period = ProgressPeriod(metric: .ffmi, summary: summary, sources: [:], weightUnit: "lb", truth: false)
        XCTAssertEqual(period.value(try XCTUnwrap(period.points.first)), "21.9")
        XCTAssertEqual(period.value(try XCTUnwrap(period.current)), "22.1")
        XCTAssertEqual(period.comparison(nil), "Up 0.2 in 30 days")
    }

    func testProgressDrawsAnUnchangedMuscleNumberAsNearlyFlat() throws {
        let data = (0..<8).map { reading($0 - 7, $0.isMultiple(of: 2) ? 21.96 : 22.04) }
        let summary = MetricObservationSummary(points: data, range: .month1, now: reading(0, 0).date)
        let heights = ProgressPlot(summary: summary, metric: .ffmi).positions.map(\.y)
        let highest = try XCTUnwrap(heights.min())
        let lowest = try XCTUnwrap(heights.max())
        XCTAssertLessThan(lowest - highest, 14)
        XCTAssertEqual((lowest + highest) / 2, 83.5, accuracy: 0.01)
    }

    func testProgressCompositionUsesARealMinusSign() throws {
        let weights = [reading(-10, 180), reading(0, 178)]
        let result = try XCTUnwrap(ProgressComposition.make(weights: weights, fat: [reading(-10, 20), reading(0, 20)]))
        XCTAssertEqual(result.signed(-7), "−0.7")
        XCTAssertEqual(result.signed(73), "+7.3")
        XCTAssertEqual(result.signed(0), "+0.0")
    }
}
