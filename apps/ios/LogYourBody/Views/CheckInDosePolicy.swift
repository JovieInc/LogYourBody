//
// CheckInDosePolicy.swift
// LogYourBody
//
import Foundation

/// One logged dose, for the dose bars.
struct CheckInDosePoint: Equatable, Sendable {
    let date: Date
    let amount: Double
}

/// One bar in the weekly dose chart. The dose being logged now is the bright one.
struct CheckInDoseBar: Equatable, Identifiable {
    let id: Int
    let date: Date
    let fraction: Double
    let isCurrent: Bool
}

/// What the dose caption needs to know about the medicine.
struct CheckInDoseContext: Equatable {
    let name: String
    let unit: String
    let isWeekly: Bool

    init(name: String, unit: String, isWeekly: Bool) {
        self.name = name
        self.unit = unit
        self.isWeekly = isWeekly
    }

    init(medication: Glp1Medication, doseUnit: String) {
        name = medication.displayName
        unit = CheckInDosePolicy.displayUnit(doseUnit)
        isWeekly = medication.frequency?.lowercased().contains("week") ?? true
    }
}

/// Dose history for one medicine, derived once per data change.
struct CheckInDoseDerived {
    var chips: [Double]
    var points: [CheckInDosePoint]
    var lastLogged: Double?
    var recent: [Glp1DoseLog]

    static var empty: CheckInDoseDerived {
        CheckInDoseDerived(chips: [], points: [], lastLogged: nil, recent: [])
    }
}

/// The dose tab starts on the person's last logged dose and never picks one
/// for them: with no history nothing is chosen and Save waits for a choice.
enum CheckInDosePolicy {
    static let barLimit = 9

    /// The medicine's label strengths plus any dose the person has logged,
    /// smallest first. None is preselected here.
    static func chips(catalog: [Double], logged: [Double]) -> [Double] {
        var seen = Set<Int>()
        var result: [Double] = []
        for dose in catalog + logged where dose.isFinite && dose > 0 {
            if seen.insert(Int((dose * 1_000).rounded())).inserted {
                result.append(dose)
            }
        }
        return result.sorted()
    }

    static let recentLimit = 5

    /// Chips come from the matched catalog medicine and the person's own logs;
    /// an unknown medicine offers only what was logged, else the keypad.
    static func derive(medication: Glp1Medication?, logs: [Glp1DoseLog]) -> CheckInDoseDerived {
        let logged = Self.points(from: logs, medication: medication)
        let catalog = medication.flatMap { Glp1MedicationCatalog.matchedPreset(for: $0)?.doses } ?? []
        return CheckInDoseDerived(
            chips: medication == nil ? [] : Self.chips(catalog: catalog, logged: logged.map(\.amount)),
            points: logged,
            lastLogged: logged.last?.amount,
            recent: Array(logs.sorted { $0.takenAt > $1.takenAt }.prefix(recentLimit))
        )
    }

    static func isSameDose(_ lhs: Double?, _ rhs: Double?) -> Bool {
        guard let lhs, let rhs else { return false }
        return abs(lhs - rhs) < 1e-4
    }

    /// "mg/week" reads as "mg" beside the big number.
    static func displayUnit(_ doseUnit: String) -> String {
        let unit = doseUnit.split(separator: "/").first.map(String.init) ?? doseUnit
        return unit.trimmingCharacters(in: .whitespaces)
    }

    /// Logged doses for one medicine, oldest first. Rest days carry no amount.
    static func points(from logs: [Glp1DoseLog], medication: Glp1Medication?) -> [CheckInDosePoint] {
        let names = Set([medication?.brand, medication?.displayName].compactMap { $0?.lowercased() })
        return logs
            .filter { log in
                guard let amount = log.doseAmount, amount > 0 else { return false }
                guard let medication else { return true }
                if log.medicationId == medication.id { return true }
                return log.brand.map { names.contains($0.lowercased()) } ?? false
            }
            .sorted { $0.takenAt < $1.takenAt }
            .compactMap { log in log.doseAmount.map { CheckInDosePoint(date: log.takenAt, amount: $0) } }
    }

    static func bars(points: [CheckInDosePoint], current: Double?, now: Date) -> [CheckInDoseBar] {
        let currentAmount = current.flatMap { $0 > 0 ? $0 : nil }
        let past = points.suffix(currentAmount == nil ? barLimit : barLimit - 1)
        var entries = past.map { (date: $0.date, amount: $0.amount, isCurrent: false) }
        if let currentAmount {
            entries.append((date: now, amount: currentAmount, isCurrent: true))
        }
        let peak = entries.map(\.amount).max() ?? 0
        guard peak > 0 else { return [] }
        return entries.enumerated().map { index, entry in
            CheckInDoseBar(id: index, date: entry.date, fraction: entry.amount / peak, isCurrent: entry.isCurrent)
        }
    }

    /// First, middle and last dates under the bars; the current bar reads "Today".
    static func axisLabels(_ bars: [CheckInDoseBar], now: Date = Date(), calendar: Calendar = .current) -> [String] {
        func text(_ bar: CheckInDoseBar) -> String {
            calendar.isDate(bar.date, inSameDayAs: now) ? CheckInCopy.today : CheckInCopy.shortDay(bar.date, calendar: calendar)
        }
        guard let first = bars.first, let last = bars.last else { return [] }
        switch bars.count {
        case 1: return [text(last)]
        case 2: return [text(first), text(last)]
        default: return [text(first), text(bars[bars.count / 2]), text(last)]
        }
    }

    /// "Semaglutide, same as last week".
    static func caption(context: CheckInDoseContext, selected: Double?, lastLogged: Double?, isRestDay: Bool) -> String {
        if isRestDay { return "\(context.name), no dose this time" }
        guard let lastLogged else { return context.name }
        if isSameDose(selected, lastLogged) {
            return "\(context.name), same as \(context.isWeekly ? "last week" : "last time")"
        }
        let last = Glp1DoseHistoryFormatter.numberText(lastLogged)
        return "\(context.name), last time \(last) \(context.unit)"
    }
}

/// One row in "Which one do you take?".
struct CheckInMedicineChoice: Equatable, Identifiable {
    let title: String
    let schedule: String
    let genericName: String
    let route: String

    var id: String { title }
    var identifier: String {
        "checkin_medicine_" + title.lowercased().replacingOccurrences(of: " ", with: "_")
    }

    static let somethingElseIdentifier = "checkin_medicine_something_else"

    static let all: [CheckInMedicineChoice] = [
        CheckInMedicineChoice(title: "Semaglutide", schedule: "Weekly", genericName: "semaglutide", route: "subcutaneous"),
        CheckInMedicineChoice(title: "Tirzepatide", schedule: "Weekly", genericName: "tirzepatide", route: "subcutaneous"),
        CheckInMedicineChoice(title: "Liraglutide", schedule: "Daily", genericName: "liraglutide", route: "subcutaneous"),
        CheckInMedicineChoice(title: "Semaglutide tablet", schedule: "Daily", genericName: "semaglutide", route: "oral")
    ]

    var preset: Glp1MedicationPreset? {
        Glp1MedicationCatalog.allPresets.first {
            $0.genericName.lowercased() == genericName && $0.route.lowercased() == route
        }
    }

    func matches(_ medication: Glp1Medication) -> Bool {
        guard medication.genericName?.lowercased() == genericName else { return false }
        return (medication.route?.lowercased() ?? "subcutaneous") == route
    }

    /// A medicine by its generic name only; the person never picks a brand here.
    func medication(userId: String, now: Date, id: String = UUID().uuidString) -> Glp1Medication {
        let preset = self.preset
        return Glp1Medication(
            id: id,
            userId: userId,
            displayName: title,
            genericName: genericName,
            drugClass: preset?.drugClass ?? "GLP-1 receptor agonist",
            brand: nil,
            route: route,
            frequency: preset?.frequency ?? (schedule == "Weekly" ? "once weekly" : "once daily"),
            doseUnit: preset?.doseUnit ?? "mg/week",
            isCompounded: false,
            hkIdentifier: nil,
            startedAt: now,
            endedAt: nil,
            notes: nil,
            createdAt: now,
            updatedAt: now
        )
    }
}

/// One month for the "another day" calendar. Future days cannot be chosen.
struct CheckInCalendarMonth: Equatable {
    struct Day: Equatable, Identifiable {
        let date: Date
        let number: Int
        let key: String
        let isFuture: Bool

        var id: String { key }
    }

    let start: Date
    let title: String
    let weekdaySymbols: [String]
    let leadingBlanks: Int
    let days: [Day]
    let canGoForward: Bool

    static func make(containing date: Date, now: Date = Date(), calendar: Calendar = .current) -> CheckInCalendarMonth {
        let start = calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
        let count = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        let leading = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let pivot = min(max(calendar.firstWeekday - 1, 0), symbols.count)
        let today = calendar.startOfDay(for: now)
        let days = (0..<count).compactMap { offset -> Day? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            return Day(
                date: day,
                number: offset + 1,
                key: BodyMetricLocalDate.key(for: day, calendar: calendar),
                isFuture: calendar.startOfDay(for: day) > today
            )
        }
        let style = Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
        let sameYear = calendar.component(.year, from: start) == calendar.component(.year, from: now)
        let title = start.formatted(sameYear ? style.month(.wide) : style.month(.wide).year())
        let thisMonth = calendar.dateInterval(of: .month, for: now)?.start ?? today
        return CheckInCalendarMonth(
            start: start,
            title: title,
            weekdaySymbols: Array(symbols[pivot...] + symbols[..<pivot]),
            leadingBlanks: leading,
            days: days,
            canGoForward: start < thisMonth
        )
    }

    func shifted(by months: Int, now: Date = Date(), calendar: Calendar = .current) -> CheckInCalendarMonth {
        let target = calendar.date(byAdding: .month, value: months, to: start) ?? start
        return Self.make(containing: target, now: now, calendar: calendar)
    }
}
