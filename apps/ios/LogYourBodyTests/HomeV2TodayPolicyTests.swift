//
// HomeV2TodayPolicyTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

final class HomeV2TodayPolicyTests: XCTestCase {
    private let us = Locale(identifier: "en_US")

    func testBodyFatLeadsThenWeight() {
        XCTAssertEqual(HomeV2TodayPolicy.headline(hasBodyFat: true, hasWeight: true), .bodyFat)
        XCTAssertEqual(HomeV2TodayPolicy.headline(hasBodyFat: false, hasWeight: true), .weight)
        XCTAssertEqual(HomeV2TodayPolicy.headline(hasBodyFat: false, hasWeight: false), .none)
    }

    func testAsksForACheckInWhenNothingHasArrived() {
        XCTAssertTrue(HomeV2TodayPolicy.asksForCheckIn(readingsToday: 0, stepsToday: nil))
        XCTAssertTrue(HomeV2TodayPolicy.asksForCheckIn(readingsToday: 0, stepsToday: 0))
    }

    func testNoAskOnceStepsHaveSynced() {
        XCTAssertFalse(HomeV2TodayPolicy.asksForCheckIn(readingsToday: 0, stepsToday: 812))
    }

    func testNoAskOnceAnyReadingHasArrived() {
        XCTAssertFalse(HomeV2TodayPolicy.asksForCheckIn(readingsToday: 1, stepsToday: nil))
    }

    func testAPlainNumberInRangeOffersToLogIt() throws {
        let offer = try XCTUnwrap(HomeV2TodayPolicy.logOffer(for: "181.0", system: .imperial, locale: us))
        XCTAssertEqual(offer.sentence, "Logs 181.0 lb for today")
        XCTAssertEqual(offer.kilograms, 181 / HomeV2TodayPolicy.poundsPerKilogram, accuracy: 0.0001)

        let whole = try XCTUnwrap(HomeV2TodayPolicy.logOffer(for: " 82 ", system: .metric, locale: us))
        XCTAssertEqual(whole.sentence, "Logs 82.0 kg for today")
    }

    func testCommaDecimalsFollowTheLocale() throws {
        let offer = try XCTUnwrap(HomeV2TodayPolicy.logOffer(for: "82,5", system: .metric, locale: Locale(identifier: "de_DE")))
        XCTAssertEqual(offer.kilograms, 82.5, accuracy: 0.0001)
        XCTAssertNil(HomeV2TodayPolicy.logOffer(for: "82,5", system: .metric, locale: us))
    }

    func testAnythingElseGoesToAsk() {
        for text in ["", "how am I doing", "181 lb", "181.05", "-181", "1810", "18.1", "661", "69.9"] {
            XCTAssertNil(HomeV2TodayPolicy.logOffer(for: text, system: .imperial, locale: us), text)
        }
        XCTAssertNil(HomeV2TodayPolicy.logOffer(for: "301", system: .metric, locale: us))
        XCTAssertNotNil(HomeV2TodayPolicy.logOffer(for: "300", system: .metric, locale: us))
        XCTAssertNotNil(HomeV2TodayPolicy.logOffer(for: "660", system: .imperial, locale: us))
    }

    func testTwoDifferentWeightsInOneMinuteAreAClash() throws {
        let minute = Date(timeIntervalSince1970: 1_798_095_840)
        let readings = [
            HomeV2TodayPolicy.Reading(id: "a", date: minute, kilograms: 82.1, source: "Smart scale"),
            HomeV2TodayPolicy.Reading(id: "b", date: minute.addingTimeInterval(20), kilograms: 83.3, source: "Typed by you"),
            HomeV2TodayPolicy.Reading(id: "c", date: minute.addingTimeInterval(-3_600), kilograms: 82.4, source: "Smart scale")
        ]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let clash = try XCTUnwrap(HomeV2TodayPolicy.clash(in: readings, calendar: calendar))
        XCTAssertEqual(clash.map(\.id), ["a", "b"])
    }

    func testTheSameWeightTwiceIsNotAClash() {
        let minute = Date(timeIntervalSince1970: 1_798_095_840)
        let readings = [
            HomeV2TodayPolicy.Reading(id: "a", date: minute, kilograms: 82.1, source: "Smart scale"),
            HomeV2TodayPolicy.Reading(id: "b", date: minute.addingTimeInterval(5), kilograms: 82.1, source: "Apple Health")
        ]
        XCTAssertNil(HomeV2TodayPolicy.clash(in: readings))
    }

    func testOccupancyNeverTreatsHistoryOutsideTheChartAsDayZero() {
        XCTAssertEqual(HomeV2TodayPolicy.occupancy(historyCount: 0, recentCount: 0, todayCount: 0), .dayZero)
        XCTAssertEqual(HomeV2TodayPolicy.occupancy(historyCount: 1, recentCount: 0, todayCount: 0), .stale)
        XCTAssertEqual(HomeV2TodayPolicy.occupancy(historyCount: 4, recentCount: 3, todayCount: 0), .nothingToday)
        XCTAssertEqual(HomeV2TodayPolicy.occupancy(historyCount: 1, recentCount: 1, todayCount: 1), .single)
        XCTAssertEqual(HomeV2TodayPolicy.occupancy(historyCount: 8, recentCount: 5, todayCount: 1), .populated)
    }

    func testOnePhotoInvitationNeverShowsWeeklyAndEmptyAddTogether() {
        XCTAssertTrue(HomeV2TodayPolicy.showsWeeklyPhotoPrompt("this week"))
        XCTAssertFalse(HomeV2TodayPolicy.showsAddPhotoRow("this week"))
        XCTAssertFalse(HomeV2TodayPolicy.showsWeeklyPhotoPrompt(Optional<String>.none))
        XCTAssertTrue(HomeV2TodayPolicy.showsAddPhotoRow(Optional<String>.none))
    }
}
