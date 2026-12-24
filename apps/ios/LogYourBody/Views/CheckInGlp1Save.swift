//
// CheckInGlp1Save.swift
// LogYourBody
//
import Foundation

/// Where one GLP-1 check-in is written. The Core Data store is the app's;
/// tests pass a fake to prove the order and the failure rule.
protocol CheckInGlp1Store {
    func saveDose(_ log: Glp1DoseLog, userId: String) async throws
    func startMedication(_ medication: Glp1Medication, userId: String, at date: Date)
}

struct CoreDataCheckInGlp1Store: CheckInGlp1Store {
    func saveDose(_ log: Glp1DoseLog, userId: String) async throws {
        try await CoreDataManager.shared.saveGlp1DoseLogsAndWait([log], userId: userId, markAsSynced: false)
    }

    func startMedication(_ medication: Glp1Medication, userId: String, at date: Date) {
        CoreDataManager.shared.endActiveGlp1Medications(for: userId, endedAt: date)
        CoreDataManager.shared.saveGlp1Medications([medication], userId: userId, markAsSynced: false)
    }
}

/// Nothing saves until Save (LYB-433). A medicine chosen on "Which one do you
/// take?" stays a draft in the sheet and is written only after its dose is.
/// A failed dose writes nothing, so Try again retries both.
enum CheckInGlp1Saver {
    /// The drafted medicine this dose belongs to, if it still needs writing.
    static func medicationToStart(draft: Glp1Medication?, for log: Glp1DoseLog) -> Glp1Medication? {
        guard let draft, draft.id == log.medicationId else { return nil }
        return draft
    }

    /// Writes the dose, then the drafted medicine. Throws before writing the
    /// medicine when the dose fails.
    static func save(
        _ log: Glp1DoseLog,
        draft: Glp1Medication?,
        userId: String,
        now: Date,
        store: CheckInGlp1Store
    ) async throws {
        try await store.saveDose(log, userId: userId)
        if let medication = medicationToStart(draft: draft, for: log) {
            store.startMedication(medication, userId: userId, at: now)
        }
    }
}
