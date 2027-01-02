//
// HomeV2TodayBuilderTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

/// Today's content is built from stored readings only, off the main actor.
final class HomeV2TodayBuilderTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_070_400)

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func day(_ offset: Int, minute: Int = 0) -> Date {
        calendar.date(byAdding: .minute, value: minute, to: calendar.date(byAdding: .day, value: offset, to: now)!)!
    }

    private func sample(
        _ id: String, day offset: Int, minute: Int = 0, kilograms: Double? = nil, bodyFat: Double? = nil,
        source: String = "Smart scale", isManual: Bool = false, photo: String? = nil
    ) -> HomeV2TodaySample {
        HomeV2TodaySample(
            id: id, date: day(offset, minute: minute), kilograms: kilograms, bodyFat: bodyFat,
            bodyFatCaption: bodyFat == nil ? nil : "Entered by you", ffmi: bodyFat == nil ? nil : 21.9,
            source: source, isManual: isManual, photoURL: photo
        )
    }

    private func build(
        _ samples: [HomeV2TodaySample], stepsToday: Int? = nil, goal: Double? = nil, steps: [HomeV2TrendReading] = []
    ) -> HomeV2TodayContent {
        HomeV2TodayBuilder.build(HomeV2TodayInput(
            samples: samples, stepPoints: steps, stepsToday: stepsToday, system: .imperial,
            weightGoalKilograms: goal, now: now, calendar: calendar
        ))
    }

    private var history: [HomeV2TodaySample] {
        [
            sample("a", day: -21, kilograms: 84.0, bodyFat: 16.9),
            sample("b", day: -7, kilograms: 82.8, bodyFat: 16.2),
            sample("c", day: 0, kilograms: 82.1, bodyFat: 15.8)
        ]
    }

    func testBodyFatLeadsWithItsTrendAndRows() throws {
        let steps = [HomeV2TrendReading(date: day(-1), value: 7_000), HomeV2TrendReading(date: day(0), value: 8_412)]
        let content = build(history, stepsToday: 8_412, steps: steps)
        let headline = try XCTUnwrap(content.headline)
        XCTAssertEqual(headline.lead, .bodyFat)
        XCTAssertEqual(headline.caption, "Body fat")
        XCTAssertEqual(headline.value, "15.8")
        XCTAssertEqual(headline.unit, "%")
        XCTAssertEqual(headline.sentence, "Down 1.1 points in 30 days")
        XCTAssertTrue(headline.spoken.contains("15.8 percent"))
        XCTAssertTrue(headline.spoken.contains("Entered by you"))
        XCTAssertEqual(content.chartReadings.map(\.value), [16.9, 16.2, 15.8])
        XCTAssertFalse(content.chart.isEmpty)
        XCTAssertEqual(content.rows.map(\.kind), [.weight, .ffmi, .steps])
        XCTAssertEqual(content.rows.first?.value, "181.0")
        XCTAssertEqual(content.rows.last?.value, "8,412")
        XCTAssertEqual(content.rows.last?.identifier, "home_v2_steps_summary")
        XCTAssertFalse(content.asksForCheckIn)
        XCTAssertNil(content.clash)
        XCTAssertFalse(content.isBrandNew)
    }

    func testAsksWhenNothingHasArrivedTodayAndNamesYesterday() throws {
        let content = build(Array(history.dropLast()) + [sample("y", day: -1, kilograms: 82.1, bodyFat: 15.8)])
        XCTAssertTrue(content.asksForCheckIn)
        XCTAssertEqual(content.headline?.caption, "Body fat, yesterday")
        XCTAssertFalse(content.rows.contains { $0.kind == .steps })
    }

    func testNoAskOnceStepsHaveSynced() {
        let content = build(Array(history.dropLast()), stepsToday: 812)
        XCTAssertFalse(content.asksForCheckIn)
        XCTAssertEqual(content.rows.last?.kind, .steps)
    }

    func testAnOlderReadingNamesItsDate() {
        let content = build([sample("old", day: -4, kilograms: 82.1, bodyFat: 15.8)])
        let date = HomeV2TodayBuilder.shortDate(day(-4), calendar: calendar)
        XCTAssertEqual(content.headline?.caption, "Body fat, \(date)")
        XCTAssertEqual(content.headline?.sentence, "No 30-day trend yet")
    }

    func testWeightLeadsWithoutBodyFatAndOffersToAddIt() throws {
        let content = build([sample("w1", day: -20, kilograms: 84.0), sample("w2", day: 0, kilograms: 82.1)])
        let headline = try XCTUnwrap(content.headline)
        XCTAssertEqual(headline.lead, .weight)
        XCTAssertEqual(headline.value, "181.0")
        XCTAssertEqual(headline.unit, "lb")
        XCTAssertEqual(headline.sentence, "Down 4.2 lb in 30 days")
        XCTAssertEqual(content.rows.first?.kind, .bodyFat)
        XCTAssertNil(content.rows.first?.value, "A missing body fat offers Add, never a made-up value")
    }

    func testAWeightGoalLeadsWithWeightAndAProjectedDate() throws {
        let readings = [
            sample("g1", day: -28, kilograms: 84.5, bodyFat: 17.0),
            sample("g2", day: -14, kilograms: 83.3, bodyFat: 16.4),
            sample("g3", day: 0, kilograms: 82.1, bodyFat: 15.8)
        ]
        let content = build(readings, goal: 175 / HomeV2TodayPolicy.poundsPerKilogram)
        let headline = try XCTUnwrap(content.headline)
        XCTAssertEqual(headline.lead, .weight)
        XCTAssertEqual(headline.sentence, "6 lb to go")
        let goal = try XCTUnwrap(content.rows.first)
        XCTAssertEqual(goal.kind, .goal)
        XCTAssertEqual(goal.value, "175")
        let date = try XCTUnwrap(goal.date)
        XCTAssertGreaterThan(date, now)
        XCTAssertNotNil(content.chart.projection)
        XCTAssertEqual(content.rows.map(\.kind), [.goal, .bodyFat])
    }

    func testAGoalMovingTheOtherWayDrawsNoProjection() {
        let readings = [sample("u1", day: -20, kilograms: 80.0), sample("u2", day: 0, kilograms: 82.1)]
        let content = build(readings, goal: 175 / HomeV2TodayPolicy.poundsPerKilogram)
        XCTAssertNil(content.chart.projection)
        XCTAssertNil(content.rows.first?.date)
    }

    func testThisWeeksPhotoOnlyComesFromTheLastSevenDays() {
        let recent = build(history + [sample("p", day: -3, photo: "file:///photo.jpg")])
        XCTAssertEqual(recent.photo?.metricID, "p")
        let old = build(history + [sample("p", day: -10, photo: "file:///photo.jpg")])
        XCTAssertNil(old.photo)
    }

    func testTwoWeightsAtOneTimeAreAClashWithTheirSources() throws {
        let readings = history + [sample("typed", day: 0, kilograms: 83.28, source: "Typed by you", isManual: true)]
        let clash = try XCTUnwrap(build(readings).clash)
        XCTAssertTrue(clash.title.hasPrefix("Two weights at"))
        XCTAssertEqual(Set(clash.options.map(\.id)), ["c", "typed"])
        XCTAssertEqual(Set(clash.options.map(\.value)), ["181.0", "183.6"])
        XCTAssertEqual(Set(clash.options.map(\.source)), ["Smart scale", "Typed by you"])
    }

    func testNothingInThirtyDaysIsStaleNotBrandNew() {
        let content = build([sample("ancient", day: -400, kilograms: 82.1)])
        XCTAssertEqual(content.occupancy, .stale)
        XCTAssertFalse(content.isBrandNew)
        XCTAssertEqual(content.headline?.lead, .weight)
        XCTAssertTrue(content.chart.isEmpty, "One stale point never claims a 30-day trend")
        XCTAssertTrue(HomeV2TodayContent.empty.isBrandNew)
        XCTAssertEqual(HomeV2TodayContent.empty.occupancy, .dayZero)
    }

    func testImportedOutOfRangeWeightStaysOnTodayForReview() {
        let content = build([sample("tiny", day: 0, kilograms: 17.99)])
        XCTAssertEqual(content.headline?.lead, .weight)
        XCTAssertEqual(content.headline?.sentence, HomeV2WeightQuality.reviewMessage)
        XCTAssertTrue(content.chart.isEmpty)
        XCTAssertFalse(content.isBrandNew)
        XCTAssertEqual(content.occupancy, .single)
    }

    func testProjectionNeedsAWeekOfReadings() {
        let short = [HomeV2TrendReading(date: day(-2), value: 182), HomeV2TrendReading(date: day(0), value: 181)]
        XCTAssertNil(HomeV2TodayBuilder.projectedDate(to: 175, readings: short, now: now, calendar: calendar))
        let far = [HomeV2TrendReading(date: day(-20), value: 181.2), HomeV2TrendReading(date: day(0), value: 181)]
        XCTAssertNil(HomeV2TodayBuilder.projectedDate(to: 100, readings: far, now: now, calendar: calendar))
    }

    func testSamplesKeepOnlyTheOwnersSupportedReadings() {
        let metrics = [
            metric("mine", owner: "me", kilograms: 82.1, bodyFat: 15.8, source: "manual"),
            metric("theirs", owner: "them", kilograms: 82.1, bodyFat: nil, source: "manual"),
            metric("tiny", owner: "me", kilograms: 17.99, bodyFat: nil, source: "healthkit"),
            metric("scale", owner: "me", kilograms: 83.0, bodyFat: nil, source: "healthkit")
        ]
        let samples = HomeV2TodaySample.samples(from: metrics, owner: "me", heightCm: 180, now: now, calendar: calendar)
        XCTAssertEqual(samples.map(\.id), ["mine", "tiny", "scale"])
        XCTAssertEqual(samples.first?.source, "Typed by you")
        XCTAssertEqual(samples.first?.isManual, true)
        XCTAssertNotNil(samples.first?.ffmi)
        XCTAssertTrue(samples[1].needsReview)
        XCTAssertEqual(samples[1].kilograms, 17.99)
        XCTAssertEqual(samples.last?.source, "Apple Health")
    }

    func testCopyForGoalsAndKeeping() {
        XCTAssertEqual(HomeV2TodayCopy.toGo(amount: 6.0, unit: "lb"), "6 lb to go")
        XCTAssertEqual(HomeV2TodayCopy.toGo(amount: 2.4, unit: "kg"), "2.4 kg to go")
        XCTAssertEqual(HomeV2TodayCopy.toGo(amount: 0.01, unit: "lb"), "At your goal")
        XCTAssertEqual(HomeV2TodayCopy.keep(value: "181.0", unit: "lb", source: "Smart scale"), "Keep 181.0 lb, Smart scale")
        XCTAssertEqual(HomeV2TodayPolicy.headline(hasBodyFat: true, hasWeight: true, hasWeightGoal: true), .weight)
        XCTAssertEqual(HomeV2TodayPolicy.headline(hasBodyFat: true, hasWeight: false, hasWeightGoal: true), .bodyFat)
    }

    private func metric(_ id: String, owner: String, kilograms: Double?, bodyFat: Double?, source: String) -> BodyMetrics {
        BodyMetrics(
            id: id, userId: owner, date: now, weight: kilograms, weightUnit: "kg",
            bodyFatPercentage: bodyFat, bodyFatMethod: bodyFat == nil ? nil : source,
            muscleMass: nil, boneMass: nil, waistCm: nil, hipCm: nil, waistUnit: nil, notes: nil,
            photoUrl: nil, dataSource: source, createdAt: now, updatedAt: now
        )
    }
}
