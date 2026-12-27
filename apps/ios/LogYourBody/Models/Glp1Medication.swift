//
// Glp1Medication.swift
// LogYourBody
//

import Foundation

struct Glp1Medication: Identifiable, Codable {
    let id: String
    let userId: String
    let displayName: String
    let genericName: String?
    let drugClass: String?
    let brand: String?
    let route: String?
    let frequency: String?
    let doseUnit: String?
    let isCompounded: Bool
    let hkIdentifier: String?
    let startedAt: Date
    let endedAt: Date?
    let notes: String?
    let createdAt: Date
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case displayName = "display_name"
        case genericName = "generic_name"
        case drugClass = "drug_class"
        case brand
        case route
        case frequency
        case doseUnit = "dose_unit"
        case isCompounded = "is_compounded"
        case hkIdentifier = "hk_identifier"
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case notes
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

enum Glp1WeeklyCheckInStatus: Equatable {
    case setup
    case due
    case logged
}

struct Glp1WeeklyCheckInSummary: Equatable {
    let status: Glp1WeeklyCheckInStatus
    let title: String
    let message: String
    let actionTitle: String
    let medicationName: String?
    let latestDoseText: String?
    let daysSinceLastDose: Int?
}

enum Glp1WeeklyCheckInPolicy {
    static let defaultShowsWeeklyCheckIn = true

    private static let weeklyDueDays = 6

    static func shouldShowWeeklyCheckIn() -> Bool {
        true
    }

    static func summary(
        medications: [Glp1Medication],
        doseLogs: [Glp1DoseLog],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Glp1WeeklyCheckInSummary {
        let activeMedication = medications
            .filter { $0.endedAt == nil }
            .max { $0.startedAt < $1.startedAt } ?? medications.max { $0.startedAt < $1.startedAt }
        let latestDose = doseLogs.max { $0.takenAt < $1.takenAt }
        let medicationName = activeMedication?.displayName ?? latestDose?.brand
        let latestDoseText = formattedDose(latestDose)

        guard let latestDose else {
            return Glp1WeeklyCheckInSummary(
                status: .setup,
                title: "Weekly GLP-1 check-in",
                message: "Add your medication once, then log dose changes beside your timeline.",
                actionTitle: "Set up",
                medicationName: medicationName,
                latestDoseText: nil,
                daysSinceLastDose: nil
            )
        }

        let elapsedDays = daysBetween(
            latestDose.takenAt,
            now,
            calendar: calendar
        )
        let relativeText = relativeDoseText(days: elapsedDays)
        let name = medicationName ?? "GLP-1"

        if elapsedDays >= weeklyDueDays {
            return Glp1WeeklyCheckInSummary(
                status: .due,
                title: "Weekly GLP-1 check-in",
                message: "\(name) was last logged \(relativeText). Keep dose history aligned with weight and photos.",
                actionTitle: "Log dose",
                medicationName: medicationName,
                latestDoseText: latestDoseText,
                daysSinceLastDose: elapsedDays
            )
        }

        return Glp1WeeklyCheckInSummary(
            status: .logged,
            title: "GLP-1 checked in",
            message: "\(name) was last logged \(relativeText).",
            actionTitle: "Log dose",
            medicationName: medicationName,
            latestDoseText: latestDoseText,
            daysSinceLastDose: elapsedDays
        )
    }

    private static func daysBetween(
        _ start: Date,
        _ end: Date,
        calendar: Calendar
    ) -> Int {
        let startOfStart = calendar.startOfDay(for: start)
        let startOfEnd = calendar.startOfDay(for: end)
        return max(calendar.dateComponents([.day], from: startOfStart, to: startOfEnd).day ?? 0, 0)
    }

    private static func relativeDoseText(days: Int) -> String {
        switch days {
        case 0:
            return "today"
        case 1:
            return "yesterday"
        default:
            return "\(days) days ago"
        }
    }

    private static func formattedDose(_ log: Glp1DoseLog?) -> String? {
        guard let amount = log?.doseAmount else { return nil }
        let unit = log?.doseUnit ?? "mg"
        return "\(String(format: "%.1f", amount)) \(unit)"
    }
}

// Catalog of common GLP-1 and related medications and their typical dose ladders.
// This is used to power fast logging UIs (preset lists + dose wheels).

struct Glp1MedicationDoseConfig {
    let unit: String
    let doses: [Double]
}

struct Glp1MedicationPreset {
    let displayName: String
    let genericName: String
    let brand: String
    let drugClass: String
    let route: String
    let frequency: String
    let doseUnit: String
    let doses: [Double]
    let isCompounded: Bool
    let hkIdentifier: String?
}

enum Glp1MedicationCatalog {
    // Subset of the JSON list focused on common GLP-1 and related injectables.
    // Units are encoded into doseUnit for clarity (e.g. "mg/week", "mg/day", "mcg/day").

    private static let presets: [Glp1MedicationPreset] = [
        // Semaglutide (weekly, weight management)
        Glp1MedicationPreset(
            displayName: "Wegovy",
            genericName: "semaglutide",
            brand: "Wegovy",
            drugClass: "GLP-1 receptor agonist",
            route: "subcutaneous",
            frequency: "once weekly",
            doseUnit: "mg/week",
            doses: [0.25, 0.5, 1.0, 1.7, 2.4],
            isCompounded: false,
            hkIdentifier: "hk.glp1.semaglutide.wegovy.weekly"
        ),
        Glp1MedicationPreset(
            displayName: "Ozempic",
            genericName: "semaglutide",
            brand: "Ozempic",
            drugClass: "GLP-1 receptor agonist",
            route: "subcutaneous",
            frequency: "once weekly",
            doseUnit: "mg/week",
            doses: [0.25, 0.5, 1.0, 2.0],
            isCompounded: false,
            hkIdentifier: "hk.glp1.semaglutide.ozempic.weekly"
        ),
        // Oral semaglutide
        Glp1MedicationPreset(
            displayName: "Rybelsus",
            genericName: "semaglutide",
            brand: "Rybelsus",
            drugClass: "GLP-1 receptor agonist",
            route: "oral",
            frequency: "once daily",
            doseUnit: "mg/day",
            doses: [3, 7, 14],
            isCompounded: false,
            hkIdentifier: "hk.glp1.semaglutide.rybelsus.daily"
        ),
        // Tirzepatide (weekly)
        Glp1MedicationPreset(
            displayName: "Mounjaro",
            genericName: "tirzepatide",
            brand: "Mounjaro",
            drugClass: "dual GIP/GLP-1 receptor agonist",
            route: "subcutaneous",
            frequency: "once weekly",
            doseUnit: "mg/week",
            doses: [2.5, 5, 7.5, 10, 12.5, 15],
            isCompounded: false,
            hkIdentifier: "hk.glp1.tirzepatide.mounjaro.weekly"
        ),
        Glp1MedicationPreset(
            displayName: "Zepbound",
            genericName: "tirzepatide",
            brand: "Zepbound",
            drugClass: "dual GIP/GLP-1 receptor agonist",
            route: "subcutaneous",
            frequency: "once weekly",
            doseUnit: "mg/week",
            doses: [2.5, 5, 7.5, 10, 12.5, 15],
            isCompounded: false,
            hkIdentifier: "hk.glp1.tirzepatide.zepbound.weekly"
        ),
        // Liraglutide (daily)
        Glp1MedicationPreset(
            displayName: "Saxenda",
            genericName: "liraglutide",
            brand: "Saxenda",
            drugClass: "GLP-1 receptor agonist",
            route: "subcutaneous",
            frequency: "once daily",
            doseUnit: "mg/day",
            doses: [0.6, 1.2, 1.8, 2.4, 3.0],
            isCompounded: false,
            hkIdentifier: "hk.glp1.liraglutide.saxenda.daily"
        ),
        Glp1MedicationPreset(
            displayName: "Victoza",
            genericName: "liraglutide",
            brand: "Victoza",
            drugClass: "GLP-1 receptor agonist",
            route: "subcutaneous",
            frequency: "once daily",
            doseUnit: "mg/day",
            doses: [0.6, 1.2, 1.8],
            isCompounded: false,
            hkIdentifier: "hk.glp1.liraglutide.victoza.daily"
        ),
        // Dulaglutide (weekly)
        Glp1MedicationPreset(
            displayName: "Trulicity",
            genericName: "dulaglutide",
            brand: "Trulicity",
            drugClass: "GLP-1 receptor agonist",
            route: "subcutaneous",
            frequency: "once weekly",
            doseUnit: "mg/week",
            doses: [0.75, 1.5, 3.0, 4.5],
            isCompounded: false,
            hkIdentifier: "hk.glp1.dulaglutide.trulicity.weekly"
        ),
        // Exenatide
        Glp1MedicationPreset(
            displayName: "Byetta",
            genericName: "exenatide",
            brand: "Byetta",
            drugClass: "GLP-1 receptor agonist",
            route: "subcutaneous",
            frequency: "twice daily",
            doseUnit: "mcg/dose",
            doses: [5, 10],
            isCompounded: false,
            hkIdentifier: "hk.glp1.exenatide.byetta.bid"
        ),
        Glp1MedicationPreset(
            displayName: "Bydureon BCise",
            genericName: "exenatide",
            brand: "Bydureon BCise",
            drugClass: "GLP-1 receptor agonist",
            route: "subcutaneous",
            frequency: "once weekly",
            doseUnit: "mg/week",
            doses: [2.0],
            isCompounded: false,
            hkIdentifier: "hk.glp1.exenatide.bydureon.weekly"
        ),
        // Lixisenatide
        Glp1MedicationPreset(
            displayName: "Adlyxin",
            genericName: "lixisenatide",
            brand: "Adlyxin",
            drugClass: "GLP-1 receptor agonist",
            route: "subcutaneous",
            frequency: "once daily",
            doseUnit: "mcg/day",
            doses: [10, 20],
            isCompounded: false,
            hkIdentifier: "hk.glp1.lixisenatide.adlyxin.daily"
        ),
        // Compounded semaglutide / tirzepatide (common templates)
        Glp1MedicationPreset(
            displayName: "Compounded semaglutide",
            genericName: "semaglutide (compounded)",
            brand: "Compounded semaglutide",
            drugClass: "GLP-1 receptor agonist",
            route: "subcutaneous",
            frequency: "once weekly",
            doseUnit: "mg/week",
            doses: [0.25, 0.5, 1.0, 1.5, 2.0, 2.5],
            isCompounded: true,
            hkIdentifier: "hk.glp1.semaglutide.compounded.weekly"
        ),
        Glp1MedicationPreset(
            displayName: "Compounded tirzepatide",
            genericName: "tirzepatide (compounded)",
            brand: "Compounded tirzepatide",
            drugClass: "dual GIP/GLP-1 receptor agonist",
            route: "subcutaneous",
            frequency: "once weekly",
            doseUnit: "mg/week",
            doses: [2.5, 5, 7.5, 10, 12.5, 15],
            isCompounded: true,
            hkIdentifier: "hk.glp1.tirzepatide.compounded.weekly"
        )
    ]

    static var allPresets: [Glp1MedicationPreset] {
        presets
    }

    static func preset(forBrand brand: String) -> Glp1MedicationPreset? {
        presets.first { $0.brand.caseInsensitiveCompare(brand) == .orderedSame }
    }

    /// The catalog entry for a medicine: its brand, else its generic name on the
    /// same route (a semaglutide tablet is Rybelsus, not a weekly injection).
    static func matchedPreset(for medication: Glp1Medication) -> Glp1MedicationPreset? {
        if let brand = medication.brand, let preset = preset(forBrand: brand) { return preset }
        guard let generic = medication.genericName?.lowercased() else { return nil }
        let matches = presets.filter { $0.genericName.lowercased() == generic }
        let route = medication.route?.lowercased()
        return matches.first { $0.route.lowercased() == route } ?? matches.first
    }

    static func doseConfig(for medication: Glp1Medication) -> Glp1MedicationDoseConfig {
        if let preset = matchedPreset(for: medication) {
            return Glp1MedicationDoseConfig(unit: preset.doseUnit, doses: preset.doses)
        }

        // Fallback: weekly mg ladder
        return Glp1MedicationDoseConfig(
            unit: medication.doseUnit ?? "mg/week",
            doses: [0.25, 0.5, 1.0, 1.5, 2.0, 2.5]
        )
    }
}

enum Glp1DoseDraftSource: Equatable {
    case latestLog
    case noHistory
}

enum Glp1DoseLogCopy {
    static let trackingNotice = "Tracking and reminders only. Dose guidance isn’t included."
    static let noDoseTaken = "Log a date when you did not take a dose."
    static let enterRecordedDose = "Enter the dose you took for this log."
    static let usePreviousDose = "Choose a previous logged dose or enter the amount you took."
}

struct Glp1DoseDraft: Equatable {
    let doseText: String
    let doseUnit: String
    let selectedDoseIndex: Int?
    let usesCustomDose: Bool
    let source: Glp1DoseDraftSource
    let lastLoggedDoseText: String?
}

/// Resolves the initial dose shown when someone starts a new GLP-1 log.
///
/// A matching medication ID is authoritative. Brand matching is a fallback for
/// legacy or re-created medication records.
enum Glp1DoseDraftResolver {
    static func options(for medication: Glp1Medication, doseLogs: [Glp1DoseLog]) -> [Double] {
        guard let amount = latestCompatibleLog(for: medication, in: doseLogs)?.doseAmount else {
            return []
        }
        return [amount]
    }

    static func resolve(
        for medication: Glp1Medication,
        doseLogs: [Glp1DoseLog]
    ) -> Glp1DoseDraft {
        let config = Glp1MedicationCatalog.doseConfig(for: medication)

        guard let latestLog = latestCompatibleLog(for: medication, in: doseLogs),
              let amount = latestLog.doseAmount else {
            return Glp1DoseDraft(
                doseText: "",
                doseUnit: config.unit,
                selectedDoseIndex: nil,
                usesCustomDose: true,
                source: .noHistory,
                lastLoggedDoseText: nil
            )
        }

        let unit = nonEmptyString(latestLog.doseUnit) ?? config.unit

        return Glp1DoseDraft(
            doseText: Glp1DoseHistoryFormatter.numberText(amount),
            doseUnit: unit,
            selectedDoseIndex: 0,
            usesCustomDose: false,
            source: .latestLog,
            lastLoggedDoseText: "\(Glp1DoseHistoryFormatter.numberText(amount)) \(unit)"
        )
    }

    private static func latestCompatibleLog(
        for medication: Glp1Medication,
        in doseLogs: [Glp1DoseLog]
    ) -> Glp1DoseLog? {
        let doseLogsWithAmounts = doseLogs.filter { ($0.doseAmount ?? 0) > 0 }
        let matchingIDs = doseLogsWithAmounts.filter { $0.medicationId == medication.id }

        if let latestIDMatch = latestLog(in: matchingIDs) {
            return latestIDMatch
        }

        let medicationNames = Set(
            [medication.brand, medication.displayName]
                .compactMap(normalized)
        )
        let matchingBrands = doseLogsWithAmounts.filter { log in
            guard let brand = normalized(log.brand) else { return false }
            return medicationNames.contains(brand)
        }

        return latestLog(in: matchingBrands)
    }

    private static func latestLog(in logs: [Glp1DoseLog]) -> Glp1DoseLog? {
        logs.max { lhs, rhs in
            if lhs.takenAt != rhs.takenAt {
                return lhs.takenAt < rhs.takenAt
            }

            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt < rhs.updatedAt
            }

            return lhs.createdAt < rhs.createdAt
        }
    }

    private static func nonEmptyString(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func normalized(_ value: String?) -> String? {
        nonEmptyString(value)?.lowercased()
    }
}
