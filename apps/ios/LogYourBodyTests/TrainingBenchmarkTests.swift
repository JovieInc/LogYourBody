import XCTest
@testable import LogYourBody

final class TrainingBenchmarkTests: XCTestCase {
    private let session = TrainingSession(
        id: "session", week: 1, slot: 0, pattern: "A", title: "Training",
        exercises: [
            TrainingExercisePrescription(
                id: "curl", name: "Curl", primaryMuscle: "biceps", muscleContribution: ["biceps": 1],
                sets: 2, repRange: .init(min: 8, max: 12), targetReps: 9, targetRir: 2,
                targetLoadKg: 9.07, loadInstruction: nil, progression: "steady", evidenceIds: []
            )
        ],
        safetyStop: false, explanation: nil, evidenceIds: []
    )

    private func input() -> TrainingBenchmarkInput {
        var row = TrainingBenchmarkInput()
        row.name = "Cable curl"
        row.exerciseId = "curl"
        row.load = "20"
        row.reps = "10"
        row.rir = "2"
        row.conditionsConfirmed = true
        return row
    }

    private func result(_ number: Int, reps: Int = 8, rir: Int = 2, sessionId: String = "session") -> TrainingSavedSet {
        TrainingSavedSet(sessionId: sessionId, exerciseId: "curl", setNumber: number, reps: reps, loadKg: 9.07, rir: rir)
    }

    func testTemplateIsBoundedAndCannotSupplyAnExerciseBindingOrAnActual() throws {
        let json = """
        {"version":1,"days":[{"title":"A","lifts":[
          {"name":"Cable curl","sets":2,"low":8,"high":12,"exerciseId":"curl","reps":9}]}]}
        """
        let plan = try TrainingBenchmarkPlan.decode(Data(json.utf8))
        let target = try TrainingBenchmarkInput(plan.days[0].lifts[0]).target(pounds: true)
        XCTAssertTrue(target.exerciseId.isEmpty)
        XCTAssertNil(target.reps)
        XCTAssertNil(target.loadKg)
        XCTAssertFalse(target.confirmed)
        for invalid in ["", "{}", json.replacingOccurrences(of: "12", with: "7"),
                        json.replacingOccurrences(of: "8", with: "99")] {
            XCTAssertThrowsError(try TrainingBenchmarkPlan.decode(Data(invalid.utf8)))
        }
        XCTAssertThrowsError(try TrainingBenchmarkPlan.decode(Data(repeating: 0, count: 65_537)))
    }

    func testFirstSetRemainsDistinctFromVolumeAndAlwaysUsesLatestAcknowledgement() throws {
        let snapshot = try TrainingBenchmark.freeze(session, inputs: [input()], pounds: true)
        let data = try JSONEncoder().encode(snapshot)
        let saved = try TrainingBenchmark.decode(data, sessionId: "session")
        XCTAssertThrowsError(try TrainingBenchmark.decode(data, sessionId: "other"))
        let sets = [result(2), result(1, reps: 10), result(3), result(1, sessionId: "other")]
        let report = try saved.report(session: session, sets: sets)
        XCTAssertEqual(report.planned, 2)
        XCTAssertEqual(report.paired, 2)
        XCTAssertEqual(report.logged, 3)
        XCTAssertEqual(report.other, 1)
        let row = try XCTUnwrap(report.rows.first)
        XCTAssertEqual(row.first?.reps, 10)
        XCTAssertEqual(row.totalReps, 26)
        XCTAssertTrue(row.comparable)
        XCTAssertEqual(row.target.reps, 10)
        XCTAssertEqual(row.original?.reps, 9)
        let corrected = try saved.report(session: session, sets: [result(1, reps: 11)])
        XCTAssertEqual(corrected.rows.first?.first?.reps, 11)
        XCTAssertEqual(corrected.rows.first?.original?.reps, 9)
        XCTAssertEqual(corrected.rows.first?.target.reps, 10)
    }

    func testMissingFirstDuplicateRecordDifferentRIRAndUnknownLoadAreNotComparable() throws {
        var row = input()
        let snapshot = try TrainingBenchmark.freeze(session, inputs: [row], pounds: true)
        for sets in [[result(2)], [result(1), result(1)], [result(1, rir: 1)]] {
            let report = try snapshot.report(session: session, sets: sets)
            XCTAssertEqual(report.rows.first?.comparable, false)
        }
        row.load = ""
        let missing = try TrainingBenchmark.freeze(session, inputs: [row], pounds: true)
        XCTAssertEqual(try missing.report(session: session, sets: [result(1)]).rows.first?.comparable, false)
        row.load = "9.07"
        row.conditionsConfirmed = false
        let changed = try TrainingBenchmark.freeze(session, inputs: [row], pounds: false)
        XCTAssertEqual(try changed.report(session: session, sets: [result(1)]).rows.first?.comparable, false)
    }

    func testRejectDuplicateMatchesInvalidLoadsAndPostHocLock() throws {
        var row = input()
        XCTAssertThrowsError(try TrainingBenchmark.freeze(session, inputs: [row, row], pounds: true))
        var started = session
        started.loggedSets = [result(1)]
        XCTAssertThrowsError(try TrainingBenchmark.freeze(started, inputs: [row], pounds: true))
        for load in ["nan", "inf", "0", "-5", "600"] {
            row.load = load
            XCTAssertThrowsError(try row.target(pounds: false))
        }
    }

    func testUnmatchedEarlierMovementInvalidatesOrder() throws {
        var other = TrainingBenchmarkInput()
        other.name = "Row"
        let snapshot = try TrainingBenchmark.freeze(session, inputs: [other, input()], pounds: true)
        let report = try snapshot.report(session: session, sets: [result(1)])
        XCTAssertEqual(report.paired, 1)
        XCTAssertEqual(report.rows.last?.comparable, false)
    }

    func testUnmatchedIsVisibleAndDoesNotCreateARecord() throws {
        var row = input()
        row.exerciseId = ""
        let plan = try TrainingBenchmark.freeze(session, inputs: [row], pounds: true)
        let report = try plan.report(session: session, sets: [result(1)])
        XCTAssertEqual(report.paired, 0)
        XCTAssertEqual(report.other, 1)
        XCTAssertEqual(report.unmatched.first?.id, "curl")
        XCTAssertNil(report.rows.first?.first)
        XCTAssertNil(session.loggedSets)
    }
}
