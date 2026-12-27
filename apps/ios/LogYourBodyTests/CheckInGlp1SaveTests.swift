//
// CheckInGlp1SaveTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

/// Nothing saves until Save (LYB-433): a medicine chosen in the check-in sheet
/// is written only with its dose, and a failed dose writes neither.
@MainActor
final class CheckInGlp1SaveTests: XCTestCase {
    private final class FakeStore: CheckInGlp1Store {
        var failuresLeft = 0
        var events: [String] = []

        func saveDose(_ log: Glp1DoseLog, userId: String) async throws {
            if failuresLeft > 0 {
                failuresLeft -= 1
                throw URLError(.cannotWriteToFile)
            }
            events.append("dose:\(log.id)")
        }

        func startMedication(_ medication: Glp1Medication, userId: String, at date: Date) {
            events.append("medication:\(medication.id)")
        }
    }

    private let now = Date(timeIntervalSince1970: 1_798_070_400)

    private var draft: Glp1Medication {
        CheckInMedicineChoice.all[0].medication(userId: "user", now: now, id: "draft-med")
    }

    private func dose(for medicationId: String) -> Glp1DoseLog {
        Glp1DoseLog(
            id: "dose", userId: "user", takenAt: now, medicationId: medicationId, doseAmount: 2.4,
            doseUnit: "mg/week", drugClass: "GLP-1 receptor agonist", brand: "Semaglutide",
            isCompounded: false, supplierType: nil, supplierName: nil, notes: nil,
            createdAt: now, updatedAt: now
        )
    }

    func testSaveWritesTheDoseThenTheChosenMedicine() async throws {
        let store = FakeStore()
        try await CheckInGlp1Saver.save(dose(for: "draft-med"), draft: draft, userId: "user", now: now, store: store)
        XCTAssertEqual(store.events, ["dose:dose", "medication:draft-med"])
    }

    func testAFailedDoseWritesNoMedicineAndTryAgainWritesBoth() async throws {
        let store = FakeStore()
        store.failuresLeft = 1
        do {
            try await CheckInGlp1Saver.save(dose(for: "draft-med"), draft: draft, userId: "user", now: now, store: store)
            XCTFail("The first save fails")
        } catch {
            XCTAssertTrue(store.events.isEmpty, "Nothing about the medicine is written when the dose fails")
        }
        try await CheckInGlp1Saver.save(dose(for: "draft-med"), draft: draft, userId: "user", now: now, store: store)
        XCTAssertEqual(store.events, ["dose:dose", "medication:draft-med"], "Try again retries both")
    }

    func testAMedicineAlreadySavedIsNotWrittenAgain() async throws {
        let store = FakeStore()
        try await CheckInGlp1Saver.save(dose(for: "saved-med"), draft: nil, userId: "user", now: now, store: store)
        try await CheckInGlp1Saver.save(dose(for: "saved-med"), draft: draft, userId: "user", now: now, store: store)
        XCTAssertEqual(store.events, ["dose:dose", "dose:dose"], "Only a draft the dose belongs to is written")
        XCTAssertNil(CheckInGlp1Saver.medicationToStart(draft: draft, for: dose(for: "saved-med")))
        XCTAssertEqual(CheckInGlp1Saver.medicationToStart(draft: draft, for: dose(for: "draft-med"))?.id, "draft-med")
    }

    func testChoosingAMedicineBuildsADraftWithoutABrand() {
        let medication = CheckInMedicineChoice.all[1].medication(userId: "user", now: now, id: "draft-med")
        XCTAssertNil(medication.brand)
        XCTAssertNil(medication.endedAt)
        XCTAssertEqual(medication.genericName, "tirzepatide")
    }
}
