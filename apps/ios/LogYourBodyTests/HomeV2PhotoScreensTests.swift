//
// HomeV2PhotoScreensTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

final class HomeV2PhotoScreensTests: XCTestCase {
    private func rulerCalendar() throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        return calendar
    }

    private func rulerDate(year: Int, month: Int, day: Int, calendar: Calendar) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day)))
    }

    func testPhotoDaysShowTheYearOnlyOnceItHasPassed() throws {
        let calendar = try rulerCalendar()
        let locale = Locale(identifier: "en_US")
        let now = try rulerDate(year: 2_027, month: 1, day: 2, calendar: calendar)
        let old = try rulerDate(year: 2_026, month: 12, day: 23, calendar: calendar)
        XCTAssertEqual(HomeV2PhotoDate.text(now, now: now, calendar: calendar, locale: locale), "Jan 2")
        XCTAssertEqual(HomeV2PhotoDate.text(old, now: now, calendar: calendar, locale: locale), "Dec 23, 2026")
        XCTAssertEqual(HomeV2PhotoDate.month(old, against: now, calendar: calendar, locale: locale), "Dec")
        let sameMonth = try rulerDate(year: 2_027, month: 1, day: 20, calendar: calendar)
        XCTAssertEqual(HomeV2PhotoDate.month(now, against: sameMonth, calendar: calendar, locale: locale), "Jan 2")
    }

    func testPhotoStageKeepsTheDrawingsShapeAndLeavesRoomForTheControls() {
        let tall = HomeV2PhotoLayout.stage(width: 393, height: 766, below: 200)
        XCTAssertEqual(tall.height, 524, accuracy: 0.5)
        XCTAssertEqual(HomeV2PhotoLayout.stage(width: 375, height: 600, below: 200).height, 400)
        XCTAssertEqual(HomeV2PhotoLayout.stage(width: 375, height: 300, below: 200).height, HomeV2PhotoLayout.minimumStage)
        for width: CGFloat in [0, -1, .nan, .infinity] {
            XCTAssertEqual(HomeV2PhotoLayout.stage(width: width, height: 700, below: 200), .zero)
        }
    }

    func testPosesCountAsDifferentOnlyWhenBothAreClear() {
        XCTAssertEqual(HomeV2PosePolicy.mismatch(before: .side, after: .front), .front)
        XCTAssertEqual(HomeV2PosePolicy.mismatch(before: .front, after: .side), .side)
        XCTAssertNil(HomeV2PosePolicy.mismatch(before: .front, after: .front))
        XCTAssertNil(HomeV2PosePolicy.mismatch(before: .unknown, after: .front))
        XCTAssertNil(HomeV2PosePolicy.mismatch(before: .side, after: .unknown))
        XCTAssertEqual(HomeV2PhotoCopy.pickMatching(.front), "Pick a front one")
    }

    func testFaceCropEndsUnderTheChinAndLeavesAHeadlessPhotoWhole() {
        XCTAssertEqual(HomeV2ShareCropPolicy.fraction(chin: 0.3, neck: nil, foundBody: false), 0.32, accuracy: 0.001)
        XCTAssertEqual(HomeV2ShareCropPolicy.fraction(chin: 0.2, neck: 0.28, foundBody: false), 0.28, accuracy: 0.001)
        XCTAssertEqual(HomeV2ShareCropPolicy.fraction(chin: nil, neck: nil, foundBody: true), 0, "No head, nothing to remove")
        XCTAssertEqual(
            HomeV2ShareCropPolicy.fraction(chin: nil, neck: nil, foundBody: false), HomeV2ShareCropPolicy.topFraction,
            "A photo nobody could read still loses its top"
        )
        XCTAssertEqual(
            HomeV2ShareCropPolicy.fraction(chin: 0.95, neck: nil, foundBody: false), HomeV2ShareCropPolicy.mostRemoved
        )
    }

    func testShareCardSaysTheDaysOrOnlyHowManyPassed() throws {
        let first = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2_026, month: 9, day: 16)))
        let last = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2_026, month: 12, day: 23)))
        XCTAssertEqual(HomeV2ShareCard.detail(from: first, to: last, showsDates: false, now: last), "98 days")
        let dated = HomeV2ShareCard.detail(from: first, to: last, showsDates: true, now: last)
        XCTAssertEqual(dated, "\(HomeV2PhotoDate.text(first, now: last)) to \(HomeV2PhotoDate.text(last, now: last))")
        XCTAssertEqual(HomeV2ShareCard.detail(from: nil, to: last, showsDates: true), "")
    }

    func testPickingASideKeepsTheOlderPhotoFirst() {
        let days = [30.0, 20, 10, 0].map { Date(timeIntervalSince1970: 1_790_000_000 - $0 * 86_400) }
        let pair = HomeV2PhotoPair(before: 1, after: 2)
        XCTAssertEqual(HomeV2PhotoRoute.swapping(.first, of: pair, to: 0, days: days), .init(before: 0, after: 2))
        XCTAssertEqual(HomeV2PhotoRoute.swapping(.second, of: pair, to: 3, days: days), .init(before: 1, after: 3))
        XCTAssertEqual(
            HomeV2PhotoRoute.swapping(.second, of: pair, to: 0, days: days), .init(before: 0, after: 1),
            "An older second photo becomes the first"
        )
        XCTAssertEqual(HomeV2PhotoRoute.swapping(.first, of: pair, to: 2, days: days), pair, "One photo can't be both")
        XCTAssertEqual(HomeV2PhotoRoute.swapping(.first, of: pair, to: 9, days: days), pair)
    }
}
