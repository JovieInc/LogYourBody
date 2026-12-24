//
// CheckInDosePolicyTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

/// The weekly dose tab, the medicine choice, the another-day calendar and the
/// check-in history (LYB-433).
@MainActor
final class CheckInDosePolicyTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.locale = Locale(identifier: "en_US")
        calendar.firstWeekday = 1
        return calendar
    }

    private var now: Date {
        calendar.date(from: DateComponents(year: 2_026, month: 12, day: 23, hour: 9, minute: 41))!
    }

    private func weeksAgo(_ weeks: Int) -> Date {
        calendar.date(byAdding: .day, value: -7 * weeks, to: now)!
    }

    private let medication = Glp1Medication(
        id: "med", userId: "user", displayName: "Semaglutide", genericName: "semaglutide",
        drugClass: "GLP-1 receptor agonist", brand: nil, route: "subcutaneous", frequency: "once weekly",
        doseUnit: "mg/week", isCompounded: false, hkIdentifier: nil, startedAt: Date(timeIntervalSince1970: 0),
        endedAt: nil, notes: nil, createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0)
    )

    private func log(_ id: String, _ amount: Double?, _ date: Date) -> Glp1DoseLog {
        Glp1DoseLog(
            id: id, userId: "user", takenAt: date, medicationId: "med", doseAmount: amount,
            doseUnit: amount == nil ? nil : "mg/week", drugClass: "GLP-1 receptor agonist", brand: "Semaglutide",
            isCompounded: false, supplierType: nil, supplierName: nil, notes: amount == nil ? "Rest day" : nil,
            createdAt: date, updatedAt: date
        )
    }

    private var logs: [Glp1DoseLog] {
        [log("a", 1.0, weeksAgo(4)), log("b", 1.7, weeksAgo(3)), log("rest", nil, weeksAgo(2)), log("c", 1.7, weeksAgo(1))]
    }

    // MARK: - Dose tab

    func testTheDoseTabStartsOnTheLastLoggedDose() {
        let draft = Glp1DoseDraftResolver.resolve(for: medication, doseLogs: logs)
        XCTAssertEqual(draft.doseText, "1.7")
        XCTAssertEqual(draft.source, .latestLog)
        let derived = CheckInDosePolicy.derive(medication: medication, logs: logs)
        XCTAssertEqual(derived.lastLogged, 1.7)
        XCTAssertEqual(derived.points.map(\.amount), [1.0, 1.7, 1.7], "Rest days carry no dose")
        XCTAssertEqual(derived.chips, [0.25, 0.5, 1.0, 1.7, 2.4])
        XCTAssertEqual(derived.recent.first?.id, "c")
        XCTAssertEqual(
            CheckInDosePolicy.caption(
                context: CheckInDoseContext(medication: medication, doseUnit: "mg/week"),
                selected: 1.7, lastLogged: derived.lastLogged, isRestDay: false
            ),
            "Semaglutide, same as last week"
        )
    }

    func testTheDoseTabNeverPicksADoseWithoutHistory() {
        let draft = Glp1DoseDraftResolver.resolve(for: medication, doseLogs: [])
        XCTAssertEqual(draft.doseText, "", "Nothing is chosen for the person")
        let derived = CheckInDosePolicy.derive(medication: medication, logs: [])
        XCTAssertNil(derived.lastLogged)
        XCTAssertFalse(derived.chips.contains { CheckInDosePolicy.isSameDose($0, Double(draft.doseText)) })
        XCTAssertTrue(CheckInDosePolicy.bars(points: derived.points, current: nil, now: now).isEmpty)
        let custom = Glp1Medication(
            id: "x", userId: "user", displayName: "Peptide", genericName: "made-up", drugClass: nil, brand: nil,
            route: nil, frequency: nil, doseUnit: "mg/week", isCompounded: true, hkIdentifier: nil,
            startedAt: now, endedAt: nil, notes: nil, createdAt: now, updatedAt: now
        )
        XCTAssertTrue(CheckInDosePolicy.derive(medication: custom, logs: []).chips.isEmpty, "No invented ladder: the keypad")
    }

    func testChoosingADoseIsADraftUntilSave() {
        let derived = CheckInDosePolicy.derive(medication: medication, logs: logs)
        let chosen = 2.4
        let bars = CheckInDosePolicy.bars(points: derived.points, current: chosen, now: now)
        XCTAssertEqual(bars.last?.isCurrent, true)
        XCTAssertEqual(bars.last?.fraction, 1)
        XCTAssertEqual(bars.filter(\.isCurrent).count, 1)
        XCTAssertEqual(
            CheckInDosePolicy.derive(medication: medication, logs: logs).points, derived.points,
            "Choosing a dose writes nothing; history changes only after Save"
        )
        XCTAssertEqual(
            CheckInDosePolicy.caption(
                context: CheckInDoseContext(medication: medication, doseUnit: "mg/week"),
                selected: chosen, lastLogged: derived.lastLogged, isRestDay: false
            ),
            "Semaglutide, last time 1.7 mg"
        )
        XCTAssertEqual(CheckInDosePolicy.axisLabels(bars, now: now, calendar: calendar), ["Nov 25", "Dec 16", "Today"])
    }

    func testBarsKeepTheLatestNineAndDimEarlierDoses() {
        let points = (0..<12).map { CheckInDosePoint(date: weeksAgo(12 - $0), amount: Double($0 + 1)) }
        let bars = CheckInDosePolicy.bars(points: points, current: 6, now: now)
        XCTAssertEqual(bars.count, CheckInDosePolicy.barLimit)
        XCTAssertEqual(bars.filter(\.isCurrent).map(\.id), [8])
        XCTAssertEqual(bars.map(\.fraction).max(), 1)
    }

    func testDoseUnitsAndChipsReadCleanly() {
        XCTAssertEqual(CheckInDosePolicy.displayUnit("mg/week"), "mg")
        XCTAssertEqual(CheckInDosePolicy.displayUnit("mcg"), "mcg")
        XCTAssertEqual(CheckInDosePolicy.chips(catalog: [1, 0.5], logged: [0.5, 3.0, -1]), [0.5, 1, 3])
    }

    // MARK: - Medicines

    func testTheMedicineChoicesUseGenericNamesAndTheRightLadders() {
        XCTAssertEqual(
            CheckInMedicineChoice.all.map(\.title),
            ["Semaglutide", "Tirzepatide", "Liraglutide", "Semaglutide tablet"]
        )
        let tablet = CheckInMedicineChoice.all[3].medication(userId: "user", now: now, id: "tablet")
        XCTAssertNil(tablet.brand, "The person never picks a brand here")
        XCTAssertEqual(tablet.route, "oral")
        XCTAssertEqual(Glp1MedicationCatalog.doseConfig(for: tablet).doses, [3, 7, 14])
        XCTAssertEqual(tablet.doseUnit, "mg/day")
        let weekly = CheckInMedicineChoice.all[0].medication(userId: "user", now: now, id: "weekly")
        XCTAssertEqual(Glp1MedicationCatalog.doseConfig(for: weekly).doses, [0.25, 0.5, 1.0, 1.7, 2.4])
        XCTAssertTrue(CheckInMedicineChoice.all[0].matches(weekly))
        XCTAssertFalse(CheckInMedicineChoice.all[3].matches(weekly))
        XCTAssertEqual(Set(CheckInMedicineChoice.all.map(\.identifier)).count, 4)
    }

    // MARK: - Calendar

    func testTheCalendarShowsTheMonthAndBlocksFutureDays() {
        let month = CheckInCalendarMonth.make(containing: now, now: now, calendar: calendar)
        XCTAssertEqual(month.title, "December")
        XCTAssertEqual(month.weekdaySymbols, ["S", "M", "T", "W", "T", "F", "S"])
        XCTAssertEqual(month.leadingBlanks, 2, "December 1 2026 is a Tuesday")
        XCTAssertEqual(month.days.count, 31)
        XCTAssertFalse(month.days[22].isFuture)
        XCTAssertTrue(month.days[23].isFuture)
        XCTAssertEqual(month.days[15].key, "2026-12-16")
        XCTAssertFalse(month.canGoForward)
        let november = month.shifted(by: -1, now: now, calendar: calendar)
        XCTAssertEqual(november.title, "November")
        XCTAssertTrue(november.canGoForward)
        XCTAssertEqual(month.shifted(by: -12, now: now, calendar: calendar).title, "December 2025")
    }

    // MARK: - History

    func testHistoryFindsTheReadingBeforeAndOnADay() {
        let readings = [
            CheckInReading(
                date: weeksAgo(2), localDate: "2026-12-09", weightKilograms: 82.5, bodyFat: 16.4, bodyFatMethod: "dexa"
            ),
            CheckInReading(date: weeksAgo(1), localDate: "2026-12-16", weightKilograms: 82.3, bodyFat: nil, bodyFatMethod: nil),
            CheckInReading(date: now, localDate: "2026-12-23", weightKilograms: nil, bodyFat: 15.8, bodyFatMethod: "bia_scale")
        ]
        let history = CheckInHistory.prepare(readings: readings, now: now, calendar: calendar)
        XCTAssertEqual(history.latest(before: now, with: \.weightKilograms, calendar: calendar)?.weightKilograms, 82.3)
        XCTAssertEqual(history.latest(before: now, with: \.bodyFat, calendar: calendar)?.bodyFatMethod, "dexa")
        XCTAssertEqual(history.latest(on: now, with: \.bodyFat, calendar: calendar)?.bodyFat, 15.8)
        XCTAssertNil(history.latest(on: now, with: \.weightKilograms, calendar: calendar))
        XCTAssertEqual(history.lastBodyFatMethod, "bia_scale")
        XCTAssertEqual(history.lastDateByMethod["dexa"], weeksAgo(2))
        XCTAssertEqual(history.loggedDays, ["2026-12-09", "2026-12-16", "2026-12-23"])
        XCTAssertFalse(history.weightTrend.isEmpty)
        XCTAssertFalse(history.bodyFatTrend.isEmpty)
        XCTAssertTrue(CheckInHistory.empty.weightTrend.isEmpty)
    }
}
