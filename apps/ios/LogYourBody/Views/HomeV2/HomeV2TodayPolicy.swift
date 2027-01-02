//
// HomeV2TodayPolicy.swift
// LogYourBody
//
import Foundation

/// What the approved Today screen (LYB-433) shows and offers. Pure, so it can
/// run off the main actor and be tested without a view.
enum HomeV2TodayPolicy {
    enum Headline: Equatable {
        case bodyFat
        case weight
        case none
    }

    /// Body fat leads when the day has it; weight leads otherwise.
    static func headline(hasBodyFat: Bool, hasWeight: Bool) -> Headline {
        if hasBodyFat { return .bodyFat }
        if hasWeight { return .weight }
        return .none
    }

    /// Today never falls back to the latest historical row. Earlier imports stay in
    /// Entries and the selected-day Context surface.
    static func metrics(
        in metrics: [BodyMetrics],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [BodyMetrics] {
        let today = BodyMetricLocalDate.key(for: now, calendar: calendar)
        return metrics.filter { $0.localDate == today }
            .sorted { $0.date == $1.date ? $0.id > $1.id : $0.date > $1.date }
    }

    /// A weight goal puts weight first, because the goal is a weight.
    static func headline(hasBodyFat: Bool, hasWeight: Bool, hasWeightGoal: Bool) -> Headline {
        if hasWeightGoal, hasWeight { return .weight }
        return headline(hasBodyFat: hasBodyFat, hasWeight: hasWeight)
    }

    /// Today asks for a check-in only when nothing at all has arrived for the
    /// day. Any reading, steps included, removes the ask.
    static func asksForCheckIn(readingsToday: Int, stepsToday: Int?) -> Bool {
        guard readingsToday == 0 else { return false }
        guard let stepsToday else { return true }
        return stepsToday <= 0
    }

    /// What Today is looking at: day zero is the only first-check-in state.
    enum Occupancy: Equatable, Sendable {
        case dayZero
        case stale
        case nothingToday
        case single
        case populated
    }

    /// History outside the 30-day chart still counts. One point never becomes a
    /// first check-in, and never claims a trend.
    static func occupancy(historyCount: Int, recentCount: Int, todayCount: Int) -> Occupancy {
        if historyCount <= 0 { return .dayZero }
        if recentCount <= 0 { return .stale }
        if todayCount <= 0 { return .nothingToday }
        if recentCount == 1 { return .single }
        return .populated
    }

    /// One photo invitation: the weekly prompt, or the empty-library add, never both.
    static func showsWeeklyPhotoPrompt<Prompt>(_ prompt: Prompt?) -> Bool { prompt != nil }

    static func showsAddPhotoRow<Prompt>(_ prompt: Prompt?) -> Bool { prompt == nil }

    struct LogOffer: Equatable, Sendable {
        let kilograms: Double
        let displayValue: String
        let unit: String

        var sentence: String { "Logs \(displayValue) \(unit) for today" }
    }

    /// A plain number in the supported weight range becomes an offer to log it.
    /// Anything else, including a number with words, goes to Ask.
    static func logOffer(for text: String, system: MeasurementSystem, locale: Locale = .current) -> LogOffer? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 6 else { return nil }
        let separator = locale.decimalSeparator ?? "."
        let normalized = separator == "." ? trimmed : trimmed.replacingOccurrences(of: separator, with: ".")
        guard normalized.range(of: #"^[0-9]{2,3}(\.[0-9])?$"#, options: .regularExpression) != nil,
              let value = Double(normalized) else { return nil }
        let kilograms = system == .imperial ? value / poundsPerKilogram : value
        guard HomeV2WeightStepPolicy.range(unit: system == .imperial ? "lbs" : "kg").contains(value),
              HomeV2WeightQuality.isWithinSupportedLoggingRange(kilograms) else { return nil }
        return LogOffer(
            kilograms: kilograms,
            displayValue: String(format: "%.1f", value),
            unit: HomeV2Copy.displayUnit(system)
        )
    }

    struct Reading: Equatable, Identifiable, Sendable {
        let id: String
        let date: Date
        let kilograms: Double
        let source: String
    }

    /// Two different weights recorded for the same minute. The person picks
    /// which one to keep; Today never picks for them.
    static func clash(in readings: [Reading], calendar: Calendar = .current) -> [Reading]? {
        let groups = Dictionary(grouping: readings) { reading in
            calendar.dateInterval(of: .minute, for: reading.date)?.start ?? reading.date
        }
        let clashing = groups
            .filter { _, group in
                group.count > 1 && (group.map(\.kilograms).max() ?? 0) - (group.map(\.kilograms).min() ?? 0) >= 0.05
            }
            .max { $0.key < $1.key }
        return clashing?.value.sorted { $0.id < $1.id }
    }

    static let poundsPerKilogram = 2.20462
}

enum HomeV2TodayCopy {
    static let title = "Today"
    static let composerPlaceholder = "Ask, or type a number"
    static let offlinePlaceholder = "Type a number"
    static let brandNewPlaceholder = "Type your weight"
    static let brandNewTitle = "Start with one number"
    static let firstNumber = "Your first number starts the line."
    static let nothingToday = "Nothing from today yet"
    static let logWeight = "Log weight"
    static let savedForToday = "Saved for today"
    static let undo = "Undo"
    static let keep = "Keep"
    static let healthOff = "Apple Health is off"
    static let turnOn = "Turn on"
    static let turnOnHealth = "Turn on Apple Health"
    static let add = "Add"
    static let offline = "Offline. Logging still works."
    static let photos = "Photos"
    static let entries = "Entries"
    static let typedByYou = "Typed by you"
    static let yesterday = "yesterday"
    static let bodyFat = "Body fat"
    static let weight = "Weight"
    static let ffmi = "FFMI"
    static let steps = "Steps"
    static let goal = "Goal"
    static let points = "points"
    static let onPaceFor = "on pace for"
    static let atGoal = "At your goal"
    static let shortPlaceholder = "Ask, or type"
    static let undoFailed = "Couldn’t undo, it’s still saved"
    static let share = "Share"
    static let firstPhoto = "Your first photo is in. A weight starts the line."
    static let tryAgain = "Try again"
    static let logCheckIn = "Log check-in"
    static let calendarHint = "Opens every day you logged"
    static let photosHint = "Opens all your photos"
    static let openDay = "Open this day"
    static let photoLabel = "This week’s photo"
    static let openPhoto = "Opens the photo"
    static let profileHint = "Opens your profile and settings"
    static let chartHint = "Swipe up or down to hear each day. Drag along the chart to see each day."
    static let percent = "percent"
    static let opensProgress = "Opens progress"
    static let loading = "Loading your history…"

    static func notSaved(_ offer: HomeV2TodayPolicy.LogOffer) -> String {
        "\(offer.displayValue) \(offer.unit) isn’t saved yet"
    }

    static func makeCard(of title: String) -> String {
        "Make a card of your \(title == ffmi ? title : title.lowercased())"
    }

    static func toGo(amount: Double, unit: String) -> String {
        guard amount >= 0.05 else { return atGoal }
        let rounded = abs(amount.rounded() - amount) < 0.05
        return "\(String(format: rounded ? "%.0f" : "%.1f", amount)) \(unit) to go"
    }

    static func keep(value: String, unit: String, source: String) -> String {
        "Keep \(value) \(unit), \(source)"
    }

    static func chartLabel(_ title: String) -> String {
        "\(title), last 30 days"
    }

    static func clashTitle(time: String) -> String {
        "Two weights at \(time)"
    }
}
