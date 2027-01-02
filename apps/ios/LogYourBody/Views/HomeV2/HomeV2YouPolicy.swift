//
// HomeV2YouPolicy.swift
// LogYourBody
//
import Foundation

/// The You page behind the profile photo (LYB-433, drawings nm-you and nm-you2).
enum HomeV2YouSection: String, CaseIterable, Identifiable {
    case you
    case app
    case plan
    case data
    case account

    var id: String { rawValue }

    var title: String {
        switch self {
        case .you: "You"
        case .app: "App"
        case .plan: "Plan"
        case .data: "Data"
        case .account: "Account"
        }
    }
}

enum HomeV2YouRow: String, CaseIterable, Identifiable, Hashable {
    case birthday
    case height
    case healthyRange
    case goals
    case units
    case dailyWeighIn
    case actionButton
    case faceID
    case appleHealth
    case otherConnections
    case plan
    case restorePurchases
    case importPhotos
    case scanHistory
    case export
    case removeFromPhotos
    case activeSessions
    case help
    case legal
    case deleteAccount

    var id: String { rawValue }

    var title: String {
        switch self {
        case .birthday: "Birthday"
        case .height: "Height"
        case .healthyRange: "Healthy range"
        case .goals: "Goals"
        case .units: "Units"
        case .dailyWeighIn: "Weigh-in reminder"
        case .actionButton: "Action button"
        case .faceID: "Face ID lock"
        case .appleHealth: "Apple Health"
        case .otherConnections: "Other connections"
        case .plan: "Plan"
        case .restorePurchases: "Restore purchases"
        case .importPhotos: "Bring in old photos"
        case .scanHistory: "Scan history"
        case .export: "Export everything"
        case .removeFromPhotos: "Remove from Photos after import"
        case .activeSessions: "Active sessions"
        case .help: "Help and feedback"
        case .legal: "Terms and privacy"
        case .deleteAccount: "Delete account"
        }
    }

    /// The identifiers Settings used for the same control, so UI tests carry over.
    var identifier: String {
        switch self {
        case .birthday: SettingsSurfacePolicy.profileDateOfBirthRowIdentifier
        case .height: SettingsSurfacePolicy.profileHeightRowIdentifier
        case .healthyRange: "home_v2_you_range"
        case .goals: "settings_tracking_link"
        case .units: "home_v2_settings_units"
        case .dailyWeighIn: "settings_daily_weigh_in_reminder_toggle"
        case .actionButton: "home_v2_you_action_button"
        case .faceID: "home_v2_settings_face_id"
        case .appleHealth: "home_v2_you_health"
        case .otherConnections: "settings_integrations_link"
        case .plan: "settings_subscription_status_row"
        case .restorePurchases: "settings_restore_purchases_button"
        case .importPhotos: "home_v2_you_import"
        case .scanHistory: "home_v2_you_scans"
        case .export: "home_v2_settings_export"
        case .removeFromPhotos: "home_v2_you_remove_from_photos"
        case .activeSessions: "home_v2_you_sessions"
        case .help: "home_v2_you_help"
        case .legal: "home_v2_you_legal"
        case .deleteAccount: "home_v2_settings_delete"
        }
    }

    /// Rows that open another page or sheet show a chevron, as drawn.
    var showsChevron: Bool {
        switch self {
        case .birthday, .height, .healthyRange, .goals, .units, .dailyWeighIn, .faceID, .removeFromPhotos:
            false
        case .actionButton, .appleHealth, .otherConnections, .plan, .restorePurchases, .importPhotos, .scanHistory,
             .export, .activeSessions, .help, .legal, .deleteAccount:
            true
        }
    }
}

/// Rows that only exist where the app offers them today.
struct HomeV2YouAvailability: Equatable {
    /// Same gate as Integrations: `BulkProgressPhotoImportPolicy.isUnlocked`.
    var showsPhotoImport: Bool
    /// Only phones that have the button.
    var showsActionButton = false
    /// Opened from the plans, with no plan: the account rows and nothing that
    /// logs or imports.
    var isAccountOnly = false
}

/// The goal shown on the Goals row: "175 lb", with a date tile for a dated outcome.
struct HomeV2YouGoalSummary: Equatable {
    let value: String
    let unit: String?
    let date: Date?

    static let notSet = HomeV2YouGoalSummary(value: HomeV2SettingsCopy.notSet, unit: nil, date: nil)

    var text: String {
        guard let unit else { return value }
        return unit == "%" ? value + unit : "\(value) \(unit)"
    }
}

/// A short line under a row whose change isn't saved everywhere yet.
enum HomeV2YouRowNote: Equatable {
    case couldNotSave
    case savedOnDevice
    /// What was typed and isn't saved.
    case notSaved(String)
    case message(String)

    var text: String {
        switch self {
        case .couldNotSave: "Couldn’t save. Try again."
        case .savedOnDevice: "Saved on this iPhone for now"
        case .notSaved(let value): "\(value) isn’t saved yet"
        case .message(let text): text
        }
    }
}

/// The things on the page whose save can fail, each with its own note.
enum HomeV2YouField: Hashable {
    case name
    case row(HomeV2YouRow)
}

struct HomeV2YouNotes: Equatable {
    private var notes: [HomeV2YouField: HomeV2YouRowNote] = [:]

    subscript(field: HomeV2YouField) -> HomeV2YouRowNote? {
        notes[field]
    }

    mutating func set(_ note: HomeV2YouRowNote?, for field: HomeV2YouField) {
        notes[field] = note
    }
}

/// What a write left behind: the value to show and the note for its row.
struct HomeV2YouSaveResult<Value: Equatable>: Equatable {
    let value: Value
    let note: HomeV2YouRowNote?
}

enum HomeV2YouPolicy {
    static let sections = HomeV2YouSection.allCases
    static let accountOnlyRows: Set<HomeV2YouRow> = [
        .plan, .restorePurchases, .export, .activeSessions, .help, .legal, .deleteAccount
    ]

    static func visibleSections(availability: HomeV2YouAvailability) -> [HomeV2YouSection] {
        sections.filter { !rows(in: $0, availability: availability).isEmpty }
    }

    static func rows(in section: HomeV2YouSection, availability: HomeV2YouAvailability) -> [HomeV2YouRow] {
        let rows = allRows(in: section, availability: availability)
        return availability.isAccountOnly ? rows.filter(accountOnlyRows.contains) : rows
    }

    private static func allRows(in section: HomeV2YouSection, availability: HomeV2YouAvailability) -> [HomeV2YouRow] {
        switch section {
        case .you:
            return [.birthday, .height, .healthyRange, .goals]
        case .app:
            let rows: [HomeV2YouRow] = [.units, .dailyWeighIn, .actionButton, .faceID, .appleHealth, .otherConnections]
            return availability.showsActionButton ? rows : rows.filter { $0 != .actionButton }
        case .plan:
            return [.plan, .restorePurchases]
        case .data:
            let rows: [HomeV2YouRow] = [.importPhotos, .scanHistory, .export, .removeFromPhotos]
            return availability.showsPhotoImport ? rows : rows.filter { $0 != .importPhotos }
        case .account:
            return [.activeSessions, .help, .legal, .deleteAccount]
        }
    }

    /// A failed write puts the old value back and says so on its row.
    static func settle<Value: Equatable>(
        previous: Value,
        attempted: Value,
        didSave: Bool,
        failure: HomeV2YouRowNote = .couldNotSave
    ) -> HomeV2YouSaveResult<Value> {
        didSave
            ? HomeV2YouSaveResult(value: attempted, note: nil)
            : HomeV2YouSaveResult(value: previous, note: failure)
    }

    /// Profile fields are saved on the device and queued for sync before the
    /// account call, so a failed call is not a lost change. Only a save with no
    /// signed-in account is a failure.
    static func profileNote(for outcome: ProfileFieldSaver.Outcome?, typed: String) -> HomeV2YouRowNote? {
        switch outcome {
        case .synced: nil
        case .queued: .savedOnDevice
        case nil: .notSaved(typed)
        }
    }

    /// What was typed, for the line that says it isn't saved.
    static func typedText(_ edit: ProfileFieldEdit) -> String {
        switch edit {
        case .fullName(let name): name
        case .dateOfBirth(let date): ProfileBirthDatePolicy.formatted(date)
        case let .height(centimeters, usesMetric):
            heightText(Double(centimeters), system: usesMetric ? .metric : .imperial) ?? "Height"
        case .healthyRange(let choice): choice.rowText
        }
    }

    /// "5′ 10″" or "178 cm", the way the height page shows it.
    static func heightText(_ centimeters: Double, system: MeasurementSystem) -> String? {
        let entry = SetupHeightEntry(unit: system == .metric ? .centimeters : .inches, centimeters: centimeters)
        guard !entry.text.isEmpty else { return nil }
        return system == .metric ? "\(entry.text) cm" : entry.text
    }

    /// Where the birthday wheel starts when there is no birthday yet.
    static func birthdayStart(now: Date = Date()) -> Date {
        ProfileBirthDatePolicy.calendar.date(byAdding: .year, value: -30, to: ProfileBirthDatePolicy.today(now: now)) ?? now
    }

    /// The header title shows the name once the name has scrolled under it:
    /// `nameBottom` is the name's bottom edge in the scroll view's visible area.
    static func showsNameInTitle(nameBottom: CGFloat) -> Bool {
        nameBottom <= 0
    }

    static func displayName(fullName: String?, name: String?, email: String?) -> String {
        for candidate in [fullName, name] {
            if let trimmed = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                return trimmed
            }
        }
        return email ?? "You"
    }

    static func initials(for name: String) -> String {
        let words = name.split(separator: " ")
        let letters = [words.first, words.dropFirst().first].compactMap { $0?.first.map(String.init) }
        let joined = letters.joined().uppercased()
        return joined.isEmpty ? "Y" : joined
    }

    static func planTitle(isSubscribed: Bool) -> String {
        isSubscribed ? "Pro" : "No plan"
    }

    static func planDetail(
        isSubscribed: Bool,
        isTrial: Bool,
        willRenew: Bool,
        expiration: Date?,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String? {
        guard isSubscribed else { return "See plans" }
        guard let expiration else { return nil }
        let style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, calendar: calendar,
                                     timeZone: calendar.timeZone)
        let date = expiration.formatted(style)
        if isTrial { return "Trial ends \(date)" }
        return willRenew ? "Renews \(date)" : "Ends \(date)"
    }

    static func unitsText(_ system: MeasurementSystem) -> String {
        system == .metric ? "kg, cm" : "lb, ft"
    }

    static func countText(_ count: Int?) -> String? {
        guard let count, count > 0 else { return nil }
        return String(count)
    }

    static func appleHealthText(isAuthorized: Bool, syncEnabled: Bool) -> String {
        isAuthorized && syncEnabled ? "On" : "Off"
    }

    static func reminderDetail(isEnabled: Bool, notificationsDenied: Bool) -> String? {
        guard !isEnabled, notificationsDenied else { return nil }
        return "Notifications are off in iOS Settings."
    }

    static func goalSummary(
        datedOutcome: DatedOutcome?,
        weightGoalKilograms: Double?,
        bodyFatGoal: Double?,
        ffmiGoal: Double?,
        system: MeasurementSystem
    ) -> HomeV2YouGoalSummary {
        if let datedOutcome {
            return summary(
                metric: datedOutcome.outcome.metric,
                value: datedOutcome.outcome.targetValue,
                system: system,
                date: DatedOutcome.calendarDate(datedOutcome.outcomeDate)
            )
        }
        if let weightGoalKilograms, let goal = WeightGoal(kilograms: weightGoalKilograms) {
            return summary(metric: .weightKg, value: goal.kilograms, system: system, date: nil)
        }
        if let bodyFatGoal {
            return summary(metric: .bodyFatPercentage, value: bodyFatGoal, system: system, date: nil)
        }
        if let ffmiGoal {
            return summary(metric: .ffmi, value: ffmiGoal, system: system, date: nil)
        }
        return .notSet
    }

    private static func summary(
        metric: DatedOutcome.Metric, value: Double, system: MeasurementSystem, date: Date?
    ) -> HomeV2YouGoalSummary {
        switch metric {
        case .weightKg:
            let shown = system == .imperial ? UnitConversion.kgToLbs(value) : value
            return HomeV2YouGoalSummary(value: number(shown), unit: HomeV2Copy.displayUnit(system), date: date)
        case .bodyFatPercentage:
            return HomeV2YouGoalSummary(value: number(value), unit: "%", date: date)
        case .ffmi:
            return HomeV2YouGoalSummary(value: number(value), unit: nil, date: date)
        }
    }

    /// One decimal, without a trailing ".0": 175, 175.5.
    static func number(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(format: "%.0f", rounded) : String(format: "%.1f", rounded)
    }

    /// Outcome dates are calendar days stored at UTC; show that day.
    static var outcomeDateCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }
}
