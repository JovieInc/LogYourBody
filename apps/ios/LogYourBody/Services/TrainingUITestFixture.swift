//
// TrainingUITestFixture.swift
// LogYourBody
//
import Foundation

#if DEBUG
/// Made-up training so UI tests can reach Ask's next session (LYB-433)
/// without the network: week 3, five moves.
enum TrainingUITestFixture {
    static let argument = "-lybUITestHomeV2TrainingFixture"
    static let title = "Upper body A"

    static var isActive: Bool {
        ProcessInfo.processInfo.arguments.contains(argument)
    }

    static var session: TrainingSession {
        let moves = [
            ("fixture_bench", "Bench press", "chest"), ("fixture_row", "Cable row", "back"),
            ("fixture_press", "Shoulder press", "shoulders"), ("fixture_pulldown", "Lat pulldown", "back"),
            ("fixture_curl", "Curl", "biceps")
        ]
        return TrainingSession(
            id: "fixture_upper_a", week: 3, slot: 0, pattern: "A", title: title,
            exercises: moves.map { id, name, muscle in
                TrainingExercisePrescription(
                    id: id, name: name, primaryMuscle: muscle, muscleContribution: [muscle: 1], sets: 3,
                    repRange: .init(min: 8, max: 12), targetReps: 10, targetRir: 2, targetLoadKg: 40,
                    loadInstruction: nil, progression: "hold", evidenceIds: []
                )
            },
            safetyStop: false, explanation: nil, evidenceIds: []
        )
    }
}

/// Answers only the next session; every write fails rather than pretending to save.
struct FixtureTrainingService: TrainingServicing {
    func loadNext(accessToken: String) async throws -> TrainingNextResponse {
        let session = TrainingUITestFixture.session
        return TrainingNextResponse(
            version: TrainingAPIContract.version, error: nil, session: session,
            week: session.week, weekCount: 6, weeklyFractionalVolume: nil
        )
    }

    func loadProgress(accessToken: String) async throws -> TrainingProgressResponse {
        throw TrainingServiceError.invalidResponse
    }

    func enroll(accessToken: String, sessionsPerWeek: Int, equipment: String) async throws -> TrainingProgramResponse {
        throw TrainingServiceError.invalidResponse
    }

    func logSet(accessToken: String, request: TrainingSetLogRequest) async throws -> TrainingSavedSet {
        throw TrainingServiceError.invalidResponse
    }

    func correctSet(accessToken: String, request: TrainingSetCorrectionRequest) async throws -> TrainingSavedSet {
        throw TrainingServiceError.invalidResponse
    }

    func undoSet(accessToken: String, request: TrainingSetUndoRequest) async throws -> TrainingSavedSet {
        throw TrainingServiceError.invalidResponse
    }

    func applyAction(accessToken: String, request: TrainingWorkoutActionRequest) async throws -> TrainingSession {
        throw TrainingServiceError.invalidResponse
    }

    func recordFeedback(accessToken: String, request: TrainingFeedbackRequest) async throws -> TrainingFeedbackResponse {
        throw TrainingServiceError.invalidResponse
    }

    func revoke(accessToken: String) async throws -> TrainingRevokeResponse {
        throw TrainingServiceError.invalidResponse
    }
}
#endif

enum TrainingServiceRouting {
    /// The training service ChatTabView talks to, and whether the coach shows.
    static func service() -> TrainingServicing {
        #if DEBUG
        if TrainingUITestFixture.isActive { return FixtureTrainingService() }
        #endif
        return URLSessionTrainingService()
    }

    static func isCoachEnabled(checkGate: (String) -> Bool) -> Bool {
        #if DEBUG
        if TrainingUITestFixture.isActive { return true }
        #endif
        return TrainingCoachPolicy.isEnabled(checkGate: checkGate)
    }
}
