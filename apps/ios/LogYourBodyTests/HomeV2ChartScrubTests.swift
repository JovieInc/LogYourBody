//
// HomeV2ChartScrubTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

final class HomeV2ChartScrubTests: XCTestCase {
    /// A year of daily readings puts them about a point apart, far closer than a finger can tell.
    private let year = (0..<365).map { CGFloat($0) * 0.95 }

    func testCrowdedReadingsShareStopsAFingerCanTellApart() {
        let stops = HomeV2ChartStops.stops(year, keep: [200, 364])
        XCTAssertTrue(stops.contains(200), "The low is always within reach")
        XCTAssertEqual(stops.last, 364, "So is the newest reading")
        XCTAssertEqual(stops.first, 0)
        for (left, right) in zip(stops, stops.dropFirst()) {
            XCTAssertGreaterThanOrEqual(year[right] - year[left], HomeV2ChartStops.spacing)
        }
        XCTAssertGreaterThan(stops.count, 40, "Snapping still leaves a year plenty to read")
    }

    func testReadingsWithRoomAllKeepTheirOwnStop() {
        XCTAssertEqual(HomeV2ChartStops.stops([0, 40, 80, 200], keep: [3, 1]), [0, 1, 2, 3])
        XCTAssertEqual(HomeV2ChartStops.stops([], keep: [0]), [])
        XCTAssertEqual(HomeV2ChartStops.stops([5], keep: [0, 9]), [0])
    }

    func testAFingerRestingBetweenTwoReadingsNeverFlickers() {
        let positions: [CGFloat] = [0, 10, 20]
        func land(_ x: CGFloat, on current: Int?) -> Int? {
            HomeV2ChartStops.nearest(to: x, positions: positions, stops: [0, 1, 2], current: current)
        }
        XCTAssertEqual(land(5.5, on: nil), 1)
        XCTAssertEqual(land(5.5, on: 0), 0, "A tremble across the middle stays put")
        XCTAssertEqual(land(4.5, on: 1), 1)
        XCTAssertEqual(land(6.5, on: 0), 1, "A real move carries on")
        XCTAssertEqual(land(500, on: 1), 2, "Past the end holds the last reading")
        XCTAssertEqual(land(-40, on: 1), 0)
        XCTAssertNil(HomeV2ChartStops.nearest(to: 5, positions: [], stops: [], current: nil))
    }

    func testASlowDragMovesOneWayThroughTheReadings() {
        let stops = HomeV2ChartStops.stops(year, keep: [200, 364])
        var current: Int?
        var changes = 0
        for step in 0...690 {
            let tremble: CGFloat = step.isMultiple(of: 2) ? 0.6 : -0.6
            let next = HomeV2ChartStops.nearest(
                to: CGFloat(step) / 2 + tremble, positions: year, stops: stops, current: current
            )
            if let next, let held = current { XCTAssertGreaterThanOrEqual(next, held, "The number never steps back") }
            if next != current { changes += 1 }
            current = next
        }
        XCTAssertEqual(changes, stops.count, "One change for each stop, however unsteady the finger")
    }

    func testTheDayUnderTheFingerCoversOnlyTheDatesItTouches() {
        XCTAssertTrue(HomeV2TrendAxisLayout.isCovered(0, by: 20, plotWidth: 370))
        XCTAssertFalse(HomeV2TrendAxisLayout.isCovered(0, by: 185, plotWidth: 370))
        XCTAssertFalse(HomeV2TrendAxisLayout.isCovered(0, by: nil, plotWidth: 370))
        XCTAssertEqual(HomeV2TrendAxisLayout.pickedCenter(0, plotWidth: 370), HomeV2TrendAxisLayout.pickedWidth / 4)
    }

    /// Single weigh-ins scatter by pounds. Following them is what threw the number about.
    func testAMovingFingerFollowsTheAverageAndNotTheScatter() throws {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let points = (0..<60).map { day in
            ProgressPoint(date: now.addingTimeInterval(Double(day - 59) * 86_400),
                          value: 190 - Double(day) * 0.1 + (day.isMultiple(of: 2) ? 1.5 : -1.5), presence: .present)
        }
        let summary = MetricObservationSummary(points: points, range: .month3, now: now)
        let plot = ProgressPlot(summary: summary, metric: .weight)
        XCTAssertEqual(plot.averages.count, plot.points.count)
        XCTAssertEqual(plot.averagePositions.map(\.x), plot.positions.map(\.x), "The guide keeps its day")
        let settled = plot.averages.dropFirst(7)
        for (left, right) in zip(settled, settled.dropFirst()) {
            XCTAssertLessThan(abs(right.value - left.value), 0.6, "No three-pound hops between days")
        }
        let reading = try XCTUnwrap(plot.points.last)
        XCTAssertEqual(plot.average(on: reading)?.date, reading.date)
        for metric in [HomeV2ProgressMetric.bodyFat, .ffmi, .steps] {
            let other = ProgressPlot(summary: summary, metric: metric)
            XCTAssertTrue(other.averages.isEmpty, "These lines already go through their readings")
        }
    }
}
