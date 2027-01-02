//
// CheckInPolicy.swift
// LogYourBody
//
import Foundation

// Pure rules for the approved Check-in sheet (LYB-433). The views only render
// what these return, so every drawn state is covered by unit tests.

/// The check-in tabs in the app's order. Raw values match `AddEntrySheet.selectedTab`.
enum CheckInTab: Int, CaseIterable, Identifiable {
    case weight = 0
    case bodyFat = 1
    case photos = 2
    case glp1 = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .weight: "Weight"
        case .bodyFat: "Body fat"
        case .photos: "Photos"
        case .glp1: "GLP-1"
        }
    }

    var identifier: String {
        switch self {
        case .weight: "checkin_tab_weight"
        case .bodyFat: "checkin_tab_body_fat"
        case .photos: "checkin_tab_photos"
        case .glp1: "checkin_tab_glp1"
        }
    }

    /// GLP-1 shows only where the person tracks it today.
    static func visible(includesGlp1: Bool) -> [CheckInTab] {
        includesGlp1 ? allCases : [.weight, .bodyFat, .photos]
    }

    /// Today's Log check-in starts on Weight. Body fat is one tab away.
    static let todayLogCheckIn: CheckInTab = .weight
}

/// What sits under the chart: the keypad, or a list that replaces it.
enum CheckInPanel: Equatable {
    case keypad
    case sources
    case calendar
    case medicines
}

/// One key on the check-in keypad.
enum CheckInKey: Hashable {
    case digit(Int)
    case decimal
    case delete

    static let rows: [[CheckInKey]] = [
        [.digit(1), .digit(2), .digit(3)],
        [.digit(4), .digit(5), .digit(6)],
        [.digit(7), .digit(8), .digit(9)],
        [.decimal, .digit(0), .delete]
    ]

    var identifier: String {
        switch self {
        case .digit(let value): "checkin_key_\(value)"
        case .decimal: "checkin_key_decimal"
        case .delete: "checkin_key_delete"
        }
    }

    var spokenLabel: String {
        switch self {
        case .digit(let value): String(value)
        case .decimal: CheckInCopy.decimalPoint
        case .delete: CheckInCopy.deleteKey
        }
    }
}

/// The typed number. A prefilled number is pristine: the first digit replaces
/// it, so a new reading never mixes with the last one.
struct CheckInNumberEntry: Equatable {
    var text: String
    var isPristine: Bool
    var fractionDigits = 1
    var integerDigits = 3

    mutating func press(_ key: CheckInKey) {
        switch key {
        case .digit(let value):
            clearIfPristine()
            appendDigit(value)
        case .decimal:
            clearIfPristine()
            guard fractionDigits > 0, !text.contains(".") else { return }
            text = text.isEmpty ? "0." : text + "."
        case .delete:
            isPristine = false
            if !text.isEmpty { text.removeLast() }
        }
    }

    private mutating func clearIfPristine() {
        guard isPristine else { return }
        text = ""
        isPristine = false
    }

    private mutating func appendDigit(_ value: Int) {
        guard (0...9).contains(value) else { return }
        if let dot = text.firstIndex(of: ".") {
            guard text[text.index(after: dot)...].count < fractionDigits else { return }
            text.append(String(value))
        } else if text == "0" {
            text = String(value)
        } else {
            guard text.count < integerDigits else { return }
            text.append(String(value))
        }
    }
}

/// The supported ranges. Weight keeps the logging limits (70 to 660 lb, 32 to
/// 300 kg); body fat mirrors `ValidationService.validateBodyFat`.
enum CheckInLimits {
    static let bodyFat: ClosedRange<Double> = 3...60

    static func weight(unit: String) -> ClosedRange<Double> {
        HomeV2WeightStepPolicy.range(unit: unit)
    }

    /// The range message that replaces the line under the number, once the
    /// typed number is finished enough to judge. Mid-typing ("18" on the way to
    /// "181") stays quiet; Save is disabled either way.
    static func rangeMessage(tab: CheckInTab, text: String, unit: String) -> String? {
        guard !text.isEmpty, let value = HomeV2WeightStepPolicy.parse(text) else { return nil }
        let range: ClosedRange<Double>
        switch tab {
        case .weight: range = weight(unit: unit)
        case .bodyFat: range = bodyFat
        case .photos, .glp1: return nil
        }
        guard !range.contains(value) else { return nil }
        let hasFraction = text.contains(".") && !text.hasSuffix(".")
        let integerCount = text.split(separator: ".", omittingEmptySubsequences: false).first?.count ?? 0
        let isFinished = hasFraction || value > range.upperBound
            || integerCount >= String(Int(range.upperBound)).count
        guard isFinished else { return nil }
        return tab == .weight ? CheckInCopy.weightRange(range, unit: unit) : CheckInCopy.bodyFatRange(range)
    }
}

/// The last reading before the day being logged, in kilograms or percent.
struct CheckInPreviousReading: Equatable, Sendable {
    let date: Date
    let value: Double
}

enum CheckInCopy {
    static let today = "Today"
    static let save = "Save"
    static let tryAgain = "Try again"
    static let next = "Next"
    static let close = "Cancel"
    static let notSaved = "Not saved yet. Your number is still here."
    static let whereFrom = "Where did it come from?"
    static let whichMedicine = "Which one do you take?"
    static let somethingElse = "Something else"
    static let firstWeight = "Type the number on your scale"
    static let loadingMedicines = "Loading your medicines"
    static let typeAnotherDose = "Type another dose"
    static let pickFromDoses = "Pick from your doses"
    static let stopEditing = "Stop editing this dose"
    static let restDay = "Rest day"
    static let other = "Other"
    static let decimalPoint = "Decimal point"
    static let deleteKey = "Delete"
    static let previousMonth = "Previous month"
    static let nextMonth = "Next month"
    static let chooseDay = "Choose a day"
    static let changeUnit = "Change unit"
    static let weightValue = "Weight value"
    static let bodyFatValue = "Body fat percentage value"
    static let doseValue = "GLP-1 dose"
    static let empty = "Empty"
    static let saving = "Saving"
    static let doseNotes = "GLP-1 dose notes"
    static let notesPlaceholder = "Add a note"
    static let recentDoses = "Recent doses"
    static let edit = "Edit"
    static let deleteDose = "Delete dose"
    static let weightTrend = "Weight trend"
    static let bodyFatTrend = "Body fat trend"
    static let doseHistory = "Dose history"
    static let logged = "Logged"
    static let lastLogged = "Last logged"
    static let methodLabel = "Body fat measurement method"
    static let changeMedicine = "Change medicine"
    static let takePhoto = "Take a photo"
    static let pickPhotos = "Pick from Photos"
    static let addPhotos = "Add photos"
    static let addingPhotos = "Adding"
    static let leaveOut = "Leave it out"
    static let leaveThemOut = "Leave them out"
    static let lastPhoto = "Your last one"
    static let firstPhoto = "Your first one goes here"
    static let photoNotSaved = "Not saved"
    static let originalsAsk = "Take the originals out of Photos? iPhone keeps them in Recently Deleted for 30 days."
    static let originalAsk = "Take the original out of Photos? iPhone keeps it in Recently Deleted for 30 days."
    static let originalsStay = "The originals are still in Photos"
    static let originalsAccess = "To take them out, let LogYourBody into all your photos in Settings."

    static func photoState(_ state: CheckInPhoto.State) -> String {
        switch state {
        case .picked: "Picked"
        case .waiting: "Waiting"
        case .saving: saving
        case .saved: "Saved"
        case .failed: photoNotSaved
        }
    }

    static func unitLabel(_ unit: String) -> String {
        unit.lowercased() == "lbs" ? "lb" : unit
    }

    static func weightRange(_ range: ClosedRange<Double>, unit: String) -> String {
        "Weights go from \(Int(range.lowerBound)) to \(Int(range.upperBound)) \(unitLabel(unit))"
    }

    static func bodyFatRange(_ range: ClosedRange<Double>) -> String {
        "Body fat goes from \(Int(range.lowerBound)) to \(Int(range.upperBound))%"
    }

    /// "Today" for today, the weekday ("Wednesday") for any other day.
    static func headerTitle(for date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return today }
        return date.formatted(style(calendar).weekday(.wide))
    }

    /// "Dec 16".
    static func shortDay(_ date: Date, calendar: Calendar = .current) -> String {
        date.formatted(style(calendar).month(.abbreviated).day())
    }

    /// "Save", "Save for Dec 16", or "Try again" after a failed save.
    static func saveTitle(for date: Date, isRetry: Bool, now: Date = Date(), calendar: Calendar = .current) -> String {
        if isRetry { return tryAgain }
        if calendar.isDate(date, inSameDayAs: now) { return save }
        return "Save for \(shortDay(date, calendar: calendar))"
    }

    /// "0.3 lb less than yesterday". Values are in the display unit.
    static func weightChange(
        current: Double?,
        previous: CheckInPreviousReading?,
        unit: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        guard let current, let previous else { return firstWeight }
        let when = relativeDay(previous.date, now: now, calendar: calendar)
        let difference = HomeV2WeightStepPolicy.rounded(current - previous.value)
        guard difference != 0 else { return "Same as \(when)" }
        let amount = abs(difference).formatted(
            .number.precision(.fractionLength(1)).locale(calendar.locale ?? .current)
        )
        let direction = difference < 0 ? "less" : "more"
        return "\(amount) \(unitLabel(unit)) \(direction) than \(when)"
    }

    /// A failed save, then an out-of-range number, replace the usual line.
    static func caption(saveFailed: Bool, rangeMessage: String?, normal: String) -> String {
        if saveFailed { return notSaved }
        return rangeMessage ?? normal
    }

    /// "Smart scale, like last time", or the method alone.
    static func bodyFatSource(method raw: String?, isFromLastTime: Bool) -> String {
        let title = CheckInSource.title(for: raw)
        return isFromLastTime ? "\(title), like last time" : title
    }

    static func relativeDay(_ date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "earlier today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "yesterday"
        }
        return shortDay(date, calendar: calendar)
    }

    private static func style(_ calendar: Calendar) -> Date.FormatStyle {
        Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
    }
}

/// One row in "Where did it come from?".
struct CheckInSourceChoice: Equatable, Identifiable {
    let title: String
    let value: String?

    var id: String { "\(title)|\(value ?? "")" }
    var identifier: String { "checkin_source_\(value ?? "unspecified")" }
}

/// Body fat sources. All five `BodyFatEntryMethod` cases stay separate
/// choices; a saved reading's own source is listed first and kept as is.
enum CheckInSource {
    static let order: [BodyFatEntryMethod] = [.bioelectrical, .dexa, .bodyScan, .calipers, .visualEstimate]
    /// Sources measured on a date worth showing beside the row.
    static let datedMethods: Set<BodyFatEntryMethod> = [.dexa, .bodyScan]

    static func title(for method: BodyFatEntryMethod) -> String {
        switch method {
        case .bioelectrical: "Smart scale"
        case .dexa: "DEXA"
        case .bodyScan: "InBody or body scan"
        case .calipers: "Calipers"
        case .visualEstimate: "By eye"
        }
    }

    static func title(for raw: String?) -> String {
        if let raw, let method = BodyFatEntryMethod(rawValue: raw) { return title(for: method) }
        return BodyFatEntryMethod.selectionTitle(raw)
    }

    /// A known method for a stored value written in any case ("DEXA", "dexa").
    static func knownMethod(_ raw: String?) -> BodyFatEntryMethod? {
        guard let raw else { return nil }
        return BodyFatEntryMethod(rawValue: raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    static func choices(selected raw: String?) -> [CheckInSourceChoice] {
        var choices: [CheckInSourceChoice] = []
        var seen = Set<String>()
        func append(_ choice: CheckInSourceChoice) {
            guard seen.insert(choice.title).inserted else { return }
            choices.append(choice)
        }
        if BodyFatEntryMethod.needsPreservedOption(raw) {
            append(CheckInSourceChoice(title: BodyFatEntryMethod.selectionTitle(raw), value: raw))
        }
        for method in order {
            append(CheckInSourceChoice(title: title(for: method), value: method.rawValue))
        }
        return choices
    }

    /// A saved reading keeps its recorded source. A new reading starts on the
    /// person's last known method ("like last time"), else by eye.
    static func initialMethod(
        existingBodyFat: Double?,
        recordedMethod: String?,
        lastMethod: String?
    ) -> (method: String?, isFromLastTime: Bool) {
        if existingBodyFat != nil { return (recordedMethod, false) }
        if let last = knownMethod(lastMethod) { return (last.rawValue, true) }
        return (BodyFatEntryMethod.visualEstimate.rawValue, false)
    }
}
