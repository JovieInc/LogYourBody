//
// CheckInPolicyTests.swift
// LogYourBodyTests
//
import SwiftUI
import XCTest
@testable import LogYourBody

/// The approved Check-in rules (LYB-433): typing, ranges, a failed save, the
/// copy under the number, and body fat sources.
@MainActor
final class CheckInPolicyTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    /// Wednesday, Dec 23 2026, 9:41 AM Pacific.
    private var now: Date {
        calendar.date(from: DateComponents(year: 2_026, month: 12, day: 23, hour: 9, minute: 41))!
    }

    private func day(_ value: Int, month: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2_026, month: month, day: value, hour: 8))!
    }

    // MARK: - Keypad

    func testTheFirstKeyReplacesAPrefilledNumberAndLaterKeysAppend() {
        var entry = CheckInNumberEntry(text: "181.0", isPristine: true)
        entry.press(.digit(1))
        XCTAssertEqual(entry.text, "1")
        XCTAssertFalse(entry.isPristine)
        for key in [CheckInKey.digit(8), .digit(2), .decimal, .digit(4)] {
            entry.press(key)
        }
        XCTAssertEqual(entry.text, "182.4")
        entry.press(.digit(9))
        XCTAssertEqual(entry.text, "182.4", "One decimal place only")
        entry.press(.decimal)
        XCTAssertEqual(entry.text, "182.4", "One decimal point only")
        entry.press(.delete)
        XCTAssertEqual(entry.text, "182.")
    }

    func testDeleteOnAPrefilledNumberEditsItInsteadOfClearing() {
        var entry = CheckInNumberEntry(text: "181.0", isPristine: true)
        entry.press(.delete)
        XCTAssertEqual(entry.text, "181.")
        XCTAssertFalse(entry.isPristine)
    }

    func testTheKeypadLimitsDigitsAndLeadingZeros() {
        var entry = CheckInNumberEntry(text: "", isPristine: false)
        entry.press(.decimal)
        XCTAssertEqual(entry.text, "0.")
        entry = CheckInNumberEntry(text: "0", isPristine: false)
        entry.press(.digit(7))
        XCTAssertEqual(entry.text, "7")
        entry = CheckInNumberEntry(text: "660", isPristine: false)
        entry.press(.digit(1))
        XCTAssertEqual(entry.text, "660", "Three whole digits at most")
        entry = CheckInNumberEntry(text: "", isPristine: false, fractionDigits: 2)
        for key in [CheckInKey.digit(0), .decimal, .digit(2), .digit(5), .digit(9)] {
            entry.press(key)
        }
        XCTAssertEqual(entry.text, "0.25", "Doses take two decimal places")
    }

    func testKeysHaveSpokenLabelsAndStableIdentifiers() {
        let keys = CheckInKey.rows.flatMap { $0 }
        XCTAssertEqual(keys.count, 12)
        XCTAssertEqual(Set(keys.map(\.identifier)).count, 12)
        XCTAssertEqual(CheckInKey.delete.spokenLabel, "Delete")
        XCTAssertEqual(CheckInKey.decimal.spokenLabel, "Decimal point")
        XCTAssertEqual(CheckInKey.digit(7).spokenLabel, "7")
    }

    // MARK: - Ranges

    func testOutOfRangeWeightsShowTheRangeInPlaceOfTheLine() {
        XCTAssertEqual(CheckInLimits.rangeMessage(tab: .weight, text: "18.1", unit: "lbs"), "Weights go from 70 to 660 lb")
        XCTAssertEqual(CheckInLimits.rangeMessage(tab: .weight, text: "999", unit: "lbs"), "Weights go from 70 to 660 lb")
        XCTAssertEqual(CheckInLimits.rangeMessage(tab: .weight, text: "30.5", unit: "kg"), "Weights go from 32 to 300 kg")
        XCTAssertEqual(CheckInLimits.rangeMessage(tab: .bodyFat, text: "2.5", unit: "lbs"), "Body fat goes from 3 to 60%")
        XCTAssertNil(CheckInLimits.rangeMessage(tab: .weight, text: "18", unit: "lbs"), "Quiet while typing 181")
        XCTAssertNil(CheckInLimits.rangeMessage(tab: .weight, text: "181.0", unit: "lbs"))
        XCTAssertNil(CheckInLimits.rangeMessage(tab: .bodyFat, text: "8", unit: "lbs"))
        XCTAssertNil(CheckInLimits.rangeMessage(tab: .weight, text: "", unit: "lbs"))
    }

    func testTheRangesMatchWhatSaveAccepts() {
        let validation = ValidationService.shared
        for (unit, range) in [("lbs", 70.0...660.0), ("kg", 32.0...300.0)] {
            XCTAssertEqual(CheckInLimits.weight(unit: unit), range)
            XCTAssertNotNil(try? validation.validateWeight(String(range.lowerBound), unit: unit))
            XCTAssertNotNil(try? validation.validateWeight(String(range.upperBound), unit: unit))
            XCTAssertNil(try? validation.validateWeight(String(range.lowerBound - 0.1), unit: unit))
            XCTAssertNil(try? validation.validateWeight(String(range.upperBound + 0.1), unit: unit))
        }
        XCTAssertNotNil(try? validation.validateBodyFat("3"))
        XCTAssertNotNil(try? validation.validateBodyFat("60"))
        XCTAssertNil(try? validation.validateBodyFat("2.9"))
        XCTAssertNil(try? validation.validateBodyFat("60.1"))
    }

    func testAnOutOfRangeWeightDisablesSaveAndDimsTheChart() {
        let sheet = AddEntrySheet(isPresented: .constant(true), initialTab: 0, initialWeight: "999")
        let model = sheet.checkInModel
        XCTAssertEqual(model.tab, .weight)
        XCTAssertEqual(model.number?.text, "999")
        XCTAssertTrue(model.caption?.text.hasPrefix("Weights go from") == true, model.caption?.text ?? "")
        XCTAssertFalse(model.action.isEnabled, "Save stays disabled while the number is out of range")
        XCTAssertEqual(model.lower, .keypad(allowsDecimal: true))
    }

    // MARK: - Failed save

    func testAFailedSaveKeepsTheNumberAndOffersTryAgain() {
        var entry = CheckInNumberEntry(text: "181.0", isPristine: true)
        let normal = CheckInCopy.weightChange(
            current: 181.0, previous: CheckInPreviousReading(date: day(22), value: 181.3),
            unit: "lbs", now: now, calendar: calendar
        )
        var saveFailed = false
        XCTAssertEqual(CheckInCopy.saveTitle(for: now, isRetry: saveFailed, now: now, calendar: calendar), "Save")

        saveFailed = true
        XCTAssertEqual(entry.text, "181.0", "The number is still here")
        XCTAssertEqual(CheckInCopy.caption(saveFailed: saveFailed, rangeMessage: nil, normal: normal), CheckInCopy.notSaved)
        XCTAssertEqual(CheckInCopy.saveTitle(for: now, isRetry: saveFailed, now: now, calendar: calendar), "Try again")

        // Retrying sends the same number; typing a new one starts a new save.
        XCTAssertEqual(entry.text, "181.0")
        entry.press(.digit(2))
        saveFailed = false
        XCTAssertEqual(CheckInCopy.caption(saveFailed: saveFailed, rangeMessage: nil, normal: normal), normal)
        XCTAssertEqual(CheckInCopy.saveTitle(for: now, isRetry: saveFailed, now: now, calendar: calendar), "Save")
    }

    func testTheSheetStartsOnThePrefilledNumber() {
        let sheet = AddEntrySheet(isPresented: .constant(true), initialTab: 0, initialWeight: "181.0", isHomeV2LogEntry: true)
        let model = sheet.checkInModel
        XCTAssertEqual(model.number?.text, "181.0")
        XCTAssertEqual(model.number?.identifier, "home_v2_log_sheet_value")
        XCTAssertEqual(model.header.titleIdentifier, "home_v2_log_sheet")
        XCTAssertEqual(model.action.identifier, "home_v2_log_sheet_save")
        XCTAssertTrue(model.action.isEnabled)
        XCTAssertTrue(model.number?.showsCaret == true)
        XCTAssertEqual(model.tabs, [.weight, .bodyFat, .photos], "GLP-1 shows only where it shows today")
    }

    // MARK: - Copy

    func testTheHeaderNamesTodayOrTheWeekday() {
        XCTAssertEqual(CheckInCopy.headerTitle(for: now, now: now, calendar: calendar), "Today")
        XCTAssertEqual(CheckInCopy.headerTitle(for: day(16), now: now, calendar: calendar), "Wednesday")
        XCTAssertEqual(CheckInCopy.saveTitle(for: day(16), isRetry: false, now: now, calendar: calendar), "Save for Dec 16")
    }

    func testTheLineUnderTheWeightComparesWithTheLastReading() {
        let yesterday = CheckInPreviousReading(date: day(22), value: 181.3)
        XCTAssertEqual(
            CheckInCopy.weightChange(current: 181.0, previous: yesterday, unit: "lbs", now: now, calendar: calendar),
            "0.3 lb less than yesterday"
        )
        XCTAssertEqual(
            CheckInCopy.weightChange(
                current: 182.0, previous: CheckInPreviousReading(date: day(14), value: 181.5),
                unit: "lbs", now: now, calendar: calendar
            ),
            "0.5 lb more than Dec 14"
        )
        XCTAssertEqual(
            CheckInCopy.weightChange(current: 181.3, previous: yesterday, unit: "lbs", now: now, calendar: calendar),
            "Same as yesterday"
        )
        XCTAssertEqual(CheckInCopy.weightChange(current: 181.0, previous: nil, unit: "lbs"), CheckInCopy.firstWeight)
    }

    // MARK: - Body fat sources

    func testAllFiveBodyFatMethodsAreSeparateChoices() {
        let choices = CheckInSource.choices(selected: BodyFatEntryMethod.bioelectrical.rawValue)
        XCTAssertEqual(choices.map(\.value), ["bia_scale", "dexa", "body_scan", "caliper", "visual_estimate"])
        XCTAssertEqual(choices.map(\.title), ["Smart scale", "DEXA", "InBody or body scan", "Calipers", "By eye"])
        XCTAssertEqual(Set(choices.compactMap(\.value)), Set(BodyFatEntryMethod.allCases.map(\.rawValue)))
        XCTAssertEqual(Set(choices.map(\.identifier)).count, choices.count)
    }

    func testASavedReadingKeepsItsSourceOnEdit() {
        for recorded in ["manual", "inbody", "DEXA", "dexa", "caliper"] {
            let initial = CheckInSource.initialMethod(existingBodyFat: 18, recordedMethod: recorded, lastMethod: "bia_scale")
            XCTAssertEqual(initial.method, recorded, "A saved reading's source is never replaced")
            XCTAssertFalse(initial.isFromLastTime)
            let choices = CheckInSource.choices(selected: recorded)
            XCTAssertTrue(choices.contains { $0.value == recorded }, "The recorded source stays selectable: \(recorded)")
            XCTAssertGreaterThanOrEqual(choices.count, 5)
        }
        let sheet = AddEntrySheet(
            isPresented: .constant(true), initialTab: 1, initialBodyFat: 17, initialBodyFatMethod: "manual",
            isHomeV2LogEntry: true
        )
        XCTAssertEqual(sheet.bodyFatMethod, "manual")
        let caption = sheet.checkInModel.caption
        XCTAssertEqual(caption?.identifier, "home_v2_body_fat_method")
        XCTAssertEqual(caption?.value, "Entered by you")
        XCTAssertEqual(caption?.text, "Entered by you")
        XCTAssertEqual(sheet.checkInModel.number?.text, "17.0")
    }

    func testANewReadingStartsOnTheLastMethod() {
        let initial = CheckInSource.initialMethod(existingBodyFat: nil, recordedMethod: nil, lastMethod: "BIA_SCALE")
        XCTAssertEqual(initial.method, "bia_scale")
        XCTAssertTrue(initial.isFromLastTime)
        XCTAssertEqual(CheckInCopy.bodyFatSource(method: initial.method, isFromLastTime: true), "Smart scale, like last time")
        let unknown = CheckInSource.initialMethod(existingBodyFat: nil, recordedMethod: nil, lastMethod: "bodyspec_dexa")
        XCTAssertEqual(unknown.method, BodyFatEntryMethod.visualEstimate.rawValue, "An import's provenance is never copied")
        XCTAssertFalse(unknown.isFromLastTime)
    }

    func testTabsKeepTheAppOrder() {
        XCTAssertEqual(CheckInTab.visible(includesGlp1: true).map(\.title), ["Weight", "Body fat", "Photos", "GLP-1"])
        XCTAssertEqual(CheckInTab.visible(includesGlp1: false).map(\.rawValue), [0, 1, 2])
    }

    func testTodayLogCheckInStartsOnWeight() {
        XCTAssertEqual(CheckInTab.todayLogCheckIn, .weight)
        XCTAssertEqual(CheckInTab.todayLogCheckIn.rawValue, 0)
    }

    func testMaximumTextStacksTheCalendarInsteadOfEllipsizingWeekdays() {
        XCTAssertFalse(CheckInLayout.usesStackedCalendar(.large))
        XCTAssertFalse(CheckInLayout.usesStackedCalendar(.xxxLarge))
        XCTAssertTrue(CheckInLayout.usesStackedCalendar(.accessibility1))
        XCTAssertTrue(CheckInLayout.usesStackedCalendar(.accessibility5))
    }
}
