//
// HomeV2TrendLineTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

final class HomeV2TrendLineTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private let now = Date(timeIntervalSince1970: 1_798_070_400)
    private let locale = Locale(identifier: "en_US")

    private func reading(daysAgo: Int, _ value: Double) -> HomeV2TrendReading {
        HomeV2TrendReading(date: calendar.date(byAdding: .day, value: -daysAgo, to: now)!, value: value)
    }

    private func prepare(_ readings: [HomeV2TrendReading], goal: HomeV2TrendReading? = nil) -> HomeV2TrendLineModel {
        HomeV2TrendLineModel.prepare(readings: readings, goal: goal, now: now, calendar: calendar, locale: locale)
    }

    func testNoReadingsDrawNothing() {
        XCTAssertTrue(prepare([]).isEmpty)
        XCTAssertTrue(prepare([HomeV2TrendReading(date: now, value: .nan)]).isEmpty)
    }

    func testOneReadingIsADotWithoutALine() {
        let model = prepare([reading(daysAgo: 0, 181)])
        XCTAssertFalse(model.isEmpty)
        XCTAssertTrue(model.segments.isEmpty)
        XCTAssertEqual(model.end, model.start)
    }

    func testReadingsAreSortedAndSpanTheWholeWidth() {
        let model = prepare([reading(daysAgo: 0, 180), reading(daysAgo: 29, 184), reading(daysAgo: 10, 182)])
        XCTAssertEqual(model.start?.x, 0)
        XCTAssertEqual(model.end?.x, 1)
        XCTAssertEqual(model.segments.count, 2)
        XCTAssertGreaterThan(model.start?.y ?? 0, model.end?.y ?? 1, "the oldest, highest reading starts higher")
    }

    func testTheLineKeepsClearOfTheTopAndBottom() {
        let model = prepare([reading(daysAgo: 2, 10), reading(daysAgo: 1, 20), reading(daysAgo: 0, 15)])
        let ys = [model.start!.y] + model.segments.map(\.end.y)
        XCTAssertEqual(ys.min()!, HomeV2TrendLineModel.verticalPadding, accuracy: 0.0001)
        XCTAssertEqual(ys.max()!, 1 - HomeV2TrendLineModel.verticalPadding, accuracy: 0.0001)
    }

    func testFlatHistorySitsInTheMiddle() {
        let model = prepare([reading(daysAgo: 1, 181), reading(daysAgo: 0, 181)])
        XCTAssertEqual(model.start?.y, 0.5)
        XCTAssertEqual(model.end?.y, 0.5)
    }

    /// Smoothing must never draw a value the person didn't have: each curve
    /// stays between the two readings it joins.
    func testSmoothingNeverOvershootsTheReadings() {
        let values: [Double] = [17.0, 17.1, 16.9, 16.95, 16.4, 16.42, 16.0, 16.3, 15.8, 15.85]
        let readings = values.enumerated().map { reading(daysAgo: (values.count - 1 - $0.offset) * 3, $0.element) }
        let model = prepare(readings)
        var start = model.start!
        for segment in model.segments {
            let low = min(start.y, segment.end.y) - 0.0001
            let high = max(start.y, segment.end.y) + 0.0001
            for step in 0...20 {
                let t = CGFloat(step) / 20
                let y = cubic(start.y, segment.control1.y, segment.control2.y, segment.end.y, t)
                XCTAssertGreaterThanOrEqual(y, low)
                XCTAssertLessThanOrEqual(y, high)
            }
            start = segment.end
        }
    }

    func testAPeakIsFlatAtTheReading() {
        let segments = HomeV2TrendLineModel.monotoneSegments([
            CGPoint(x: 0, y: 0), CGPoint(x: 0.5, y: 1), CGPoint(x: 1, y: 0)
        ])
        XCTAssertEqual(segments[0].control2.y, 1, accuracy: 0.0001)
        XCTAssertEqual(segments[1].control1.y, 1, accuracy: 0.0001)
    }

    func testAGoalExtendsTheAxisAndAddsAProjection() {
        let goalDate = calendar.date(byAdding: .day, value: 68, to: now)!
        let model = prepare(
            [reading(daysAgo: 29, 187), reading(daysAgo: 0, 181)],
            goal: HomeV2TrendReading(date: goalDate, value: 175)
        )
        let projection = try? XCTUnwrap(model.projection)
        XCTAssertEqual(projection?.x, 1)
        XCTAssertLessThan(model.end!.x, 1)
        XCTAssertEqual(projection?.y ?? 0, HomeV2TrendLineModel.verticalPadding, accuracy: 0.0001)
    }

    func testAxisLabelsEndOnTodayAndStartOnTheFirstReading() {
        let model = prepare([reading(daysAgo: 30, 17), reading(daysAgo: 0, 15.8)])
        XCTAssertEqual(model.axisLabels.map(\.text), ["Nov 24", "Dec 4", "Dec 14", "Today"])
        XCTAssertEqual(model.axisLabels.first?.position, 0)
        XCTAssertEqual(model.axisLabels.last?.position, 1)
    }

    func testReadingPointsAreKeptForSmallCharts() {
        let model = prepare([reading(daysAgo: 20, 17), reading(daysAgo: 10, 16), reading(daysAgo: 0, 15.8)])
        XCTAssertEqual(model.readingPoints.count, 3)
        XCTAssertEqual(model.readingPoints.first, model.start)
        XCTAssertEqual(model.readingPoints.last, model.end)
    }

    func testGapsLongerThanSevenDaysAreFaint() {
        let model = prepare([reading(daysAgo: 20, 17), reading(daysAgo: 15, 16.5), reading(daysAgo: 0, 15.8)])
        XCTAssertEqual(model.segments.map(\.isFaint), [false, true])
    }

    func testAxisLabelsArePlacedInTheLinesCoordinates() {
        let width: CGFloat = 300
        XCTAssertEqual(HomeV2TrendAxisLayout.offset(position: 0, index: 0, count: 4, plotWidth: width), 0)
        XCTAssertEqual(HomeV2TrendAxisLayout.offset(position: 1, index: 3, count: 4, plotWidth: width), 0)
        XCTAssertEqual(
            HomeV2TrendAxisLayout.offset(position: 1.0 / 3.0, index: 1, count: 4, plotWidth: width),
            (1.0 / 3.0 - 0.5) * width,
            accuracy: 0.001
        )
        XCTAssertEqual(
            HomeV2TrendAxisLayout.offset(position: 2.0 / 3.0, index: 2, count: 4, plotWidth: width),
            (2.0 / 3.0 - 0.5) * width,
            accuracy: 0.001
        )
    }

    func testDateTileShowsDayOverShortMonthAndSpeaksTheDate() {
        let parts = HomeV2DateTileText.parts(for: now, calendar: calendar, locale: locale)
        XCTAssertEqual(parts.day, "24")
        XCTAssertEqual(parts.month, "Dec")
        XCTAssertEqual(parts.spoken, "December 24")
    }

    private func cubic(_ p0: CGFloat, _ p1: CGFloat, _ p2: CGFloat, _ p3: CGFloat, _ t: CGFloat) -> CGFloat {
        let u = 1 - t
        return u * u * u * p0 + 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t * p3
    }
}
