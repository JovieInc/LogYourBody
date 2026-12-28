//
// HomeV2ProgressStatesTests.swift
// LogYourBodyTests
//
import SwiftUI
import XCTest
@testable import LogYourBody

@MainActor
final class HomeV2ProgressStatesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_000_000)

    private func reading(_ days: Int, _ value: Double) -> ProgressPoint {
        ProgressPoint(date: now.addingTimeInterval(Double(days) * 86_400), value: value)
    }

    private func period(_ metric: HomeV2ProgressMetric, _ points: [ProgressPoint], range: TimeRange = .month1) -> ProgressPeriod {
        ProgressPeriod(
            metric: metric, summary: MetricObservationSummary(points: points, range: range, now: now),
            sources: [:], weightUnit: "lb", truth: true
        )
    }

    func testAnEmptyRangePointsAtTheNearestOneWithReadings() {
        let old = [reading(-70, 16.4), reading(-75, 16.5), reading(-200, 17)]
        XCTAssertEqual(ProgressPeriod.wider(than: .month1, points: old, now: now), ProgressWider(range: .month3, count: 2))
        XCTAssertEqual(ProgressPeriod.wider(than: .month6, points: old, now: now), ProgressWider(range: .year1, count: 3))
        XCTAssertNil(ProgressPeriod.wider(than: .month1, points: [], now: now))
        XCTAssertNil(ProgressPeriod.wider(than: .all, points: old, now: now))
        XCTAssertTrue(period(.bodyFat, old).points.isEmpty)
        XCTAssertEqual(period(.bodyFat, old).summary.point?.value, 16.4, "The last reading stays up")
    }

    func testWordsForAnEmptyRange() {
        XCTAssertEqual(HomeV2ProgressCopy.wider(.init(range: .month3, count: 11)), "3M has 11 of them")
        XCTAssertEqual(HomeV2ProgressCopy.wider(.init(range: .month3, count: 1)), "3M has one")
        XCTAssertEqual(HomeV2ProgressCopy.wider(.init(range: .all, count: 4)), "You have 4 older")
        XCTAssertEqual(HomeV2ProgressCopy.nothing(in: .month1), "No readings this month")
        XCTAssertEqual(HomeV2ProgressCopy.nothing(in: .month6), "No readings in 6 months")
    }

    func testTheSourceDrawerNamesTheNumberAndWhatItIsMadeOf() throws {
        var muscle = period(.ffmi, [reading(0, 21.94)])
        muscle.sourceRows = [ProgressSourceRow(title: "Height", value: "5′ 10″")]
        let detail = try XCTUnwrap(muscle.provenance(reading(0, 21.94)))
        XCTAssertEqual(detail.title, "Where 21.9 comes from")
        XCTAssertEqual(detail.rows.map(\.title), ["Height"])

        let fat = try XCTUnwrap(period(.bodyFat, [reading(0, 15.8)]).provenance(reading(0, 15.8)))
        XCTAssertEqual(fat.title, "Where 15.8% comes from")
        XCTAssertEqual(fat.rows.map(\.value), ["15.8"])
        XCTAssertNil(period(.weight, [reading(0, 181)]).provenance(reading(0, 181)))
    }

    func testEveryStateRendersAtNormalAndLargestText() throws {
        let rows = [
            ProgressSourceRow(title: "Weight", note: "Smart scale", value: "181.0", unit: "lb", date: now),
            ProgressSourceRow(title: "Height", value: "5′ 10″")
        ]
        let states: [(String, AnyView)] = [
            ("loading", AnyView(ProgressLoading())),
            ("not-loaded", AnyView(ProgressNotLoaded(onRetry: {}))),
            ("quiet", AnyView(ProgressQuietPeriod(
                range: .constant(.month1), start: now, wider: ProgressWider(range: .month3, count: 11)
            ))),
            ("source-rows", AnyView(ProgressSourceRows(rows: rows)))
        ]
        for (name, view) in states {
            for dynamicType in [DynamicTypeSize.large, .accessibility5] {
                let renderer = ImageRenderer(content: view
                    .frame(width: 393)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(HomeV2Tokens.Colors.canvas)
                    .environment(\.dynamicTypeSize, dynamicType)
                    .environment(\.colorScheme, .dark))
                renderer.scale = 1
                let image = try XCTUnwrap(renderer.uiImage)
                XCTAssertEqual(image.size.width, 393, accuracy: 1, name)
                let attachment = XCTAttachment(image: image)
                attachment.name = "progress-\(name)-\(dynamicType)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }
}
