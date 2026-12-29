import Combine
import Foundation
import os

enum TrainingProgressPolicy {
    static let featureGate = "training_progress_history_v1"
}

struct TrainingProgressResponse: Decodable, Equatable, Sendable {
    let version: Int
    let progress: TrainingProgress
}

struct TrainingProgress: Decodable, Equatable, Sendable {
    let enrolled: Bool
    let completedSessions: Int
    let setsLast7Days: Int
    let exercises: [Exercise]
    let latestCheckIn: Feedback?
    let sessions: [SessionHistory]

    struct Exercise: Decodable, Equatable, Identifiable, Sendable {
        var id: String { exerciseId }
        let exerciseId: String
        let name: String
        let lastPerformedAt: String
        let lastSession: [RecordedSet]
        let heaviestSet: RecordedSet?
        let totalSets: Int
    }

    struct RecordedSet: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        let sessionId: String
        let exerciseId: String
        let setNumber: Int
        let reps: Int
        let loadKg: Double?
        let rir: Int
        let completedAt: String
        let revision: Int?
        let corrections: [TrainingSetCorrectionAudit]?

        var performanceText: String {
            let load = loadKg.map { "\($0.formatted(.number.precision(.fractionLength(0...2)))) kg" }
                ?? "bodyweight"
            return "\(reps) reps · \(load) · \(rir) RIR"
        }
    }

    struct SessionHistory: Decodable, Equatable, Identifiable, Sendable {
        var id: String { sessionId }
        let sessionId: String
        let programSetupId: String
        let programRevisionId: String?
        let blockId: String?
        let status: String
        let startedAt: String?
        let completedAt: String?
        let initialPrescription: TrainingSession?
        let prescription: TrainingSession?
        let sets: [RecordedSet]
        let feedback: [Feedback]

        var statusText: String {
            switch status {
            case "completed": "Session completed"
            case "paused": "Session paused"
            case "in_progress": "Session in progress"
            default: "Session status unknown"
            }
        }

        var skippedExerciseNames: [String] {
            (prescription?.executionEvents ?? []).filter { $0.kind == "skipped" }.compactMap { event in
                guard let exerciseId = event.exerciseId else { return nil }
                return initialPrescription?.exercises.first { $0.id == exerciseId }?.name ?? exerciseId
            }
        }
    }

    struct Feedback: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        let sessionId: String
        let soreness: Int?
        let pump: Int?
        let performance: String?
        let jointPain: Int?
        let muscles: [String: TrainingMuscleFeedbackRequest]?
        let targetMuscle: String?
        let targetMuscleReadiness: String?
        let breathingReadiness: String?
        let generalReadiness: String?
        let supportingReadiness: SupportingReadiness?
        let trunkFatigue: Int?
        let generalExhaustion: Int?
        let symptomFlags: [String]?
        let symptomNote: String?
        let originalStatement: String?
        let transcriptionUncertain: Bool?
        let source: String?
        let observedAt: String?
        let sourceObservationId: String?
        let correctsObservationId: String?
        let context: Context?
        let interpretations: [Interpretation]?
        let createdAt: String

        struct Context: Decodable, Equatable, Sendable {
            let exerciseId: String?
            let setId: String?
            let setNumber: Int?
            let setOrder: Int?
            let reps: Int?
            let loadKg: Double?
            let rir: Int?
            let restSeconds: Int?
            let setup: String?
            let rangeOfMotion: String?
            let setFormat: String?
        }

        struct SupportingReadiness: Decodable, Equatable, Sendable {
            let grip: String?
            let trunk: String?
            let muscles: [String: String]?
        }

        struct Interpretation: Decodable, Equatable, Sendable {
            let claim: String
            let timeframe: String
            let confidence: String
            let corroboratesObservationIds: [String]?
            let conflictsWithObservationIds: [String]?
            let proposedExplanation: String?
        }
    }
}

/// An engine receipt already returned by /next. The native surface only renders it.
struct TrainingProgressDecision: Decodable, Equatable, Sendable {
    struct Decision: Decodable, Equatable, Sendable {
        let kind: String
        let requiresConfirmation: Bool?
    }

    let decision: Decision
    let rationale: String
    let evidenceIds: [String]
    let before: String
    let after: String
    let reviewPoint: String
    let nextAction: String

    var hasMeaningfulChange: Bool {
        ["adjust_training", "adjust_activity", "recovery_proposal", "reschedule"].contains(decision.kind)
            && before != after
    }
}

@MainActor
final class TrainingProgressModel: ObservableObject {
    @Published private(set) var response: TrainingProgressResponse?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    private var requestId: UUID?
    private let isCurrent: () -> Bool

    init(isCurrent: @escaping () -> Bool) {
        self.isCurrent = isCurrent
    }

    func load(using fetch: () async throws -> TrainingProgressResponse) async {
        let identifier = UUID()
        requestId = identifier
        guard isCurrent() else {
            response = nil
            errorMessage = nil
            isLoading = false
            return
        }
        isLoading = true
        errorMessage = nil
        defer { if requestId == identifier { isLoading = false } }
        do {
            let result = try await fetch()
            guard requestId == identifier else { return }
            guard isCurrent() else { response = nil; return }
            guard result.version == TrainingAPIContract.version else { throw TrainingServiceError.invalidResponse }
            response = result
        } catch {
            guard requestId == identifier else { return }
            guard isCurrent() else { response = nil; return }
            errorMessage = "History could not be refreshed. Your workout is still available."
        }
    }
}

/// Immutable comparison inputs are device-only and never enter the set submission journal.
actor TrainingBenchmarkStore {
    private static let maximumBytes = 128 * 1_024
    private let directory: URL
    nonisolated private let active: OSAllocatedUnfairLock<Bool>

    init(directory: URL, ownerId: String) {
        self.directory = directory
        active = OSAllocatedUnfairLock(initialState: Self.validIdentifier(ownerId))
    }

    // Synchronous purge must wait for a pending commit, then fence all queued calls.
    nonisolated func invalidate() {
        active.withLock { $0 = false }
    }

    func load(sessionId: String) async throws -> Data? {
        let url = try snapshotURL(sessionId)
        return try active.withLock { isActive in
            guard isActive else { throw TrainingDraftError.unavailable }
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            do {
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                let size = try file.seekToEnd()
                guard size > 0, size <= UInt64(Self.maximumBytes) else { throw TrainingDraftError.unavailable }
                try file.seek(toOffset: 0)
                guard let data = try file.read(upToCount: Int(size)), data.count == Int(size)
                else { throw TrainingDraftError.unavailable }
                return data
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                return nil
            } catch let error as POSIXError where error.code == .ENOENT {
                return nil
            }
        }
    }

    func lock(_ data: Data, sessionId: String) async throws {
        let destination = try snapshotURL(sessionId)
        guard !data.isEmpty, data.count <= Self.maximumBytes else { throw TrainingDraftError.unavailable }
        let directory = self.directory
        try active.withLock { isActive in
            guard isActive else { throw TrainingDraftError.unavailable }
            try Task.checkCancellation()
            let manager = FileManager.default
            try manager.prepareTrainingDirectory(at: directory)
            // Publish a finished file with a non-replacing move. A duplicate can never overwrite the first plan.
            let temporary = directory.appendingPathComponent(UUID().uuidString + ".tmp")
            defer { try? manager.removeItem(at: temporary) }
            try data.write(to: temporary, options: [.withoutOverwriting, .completeFileProtectionUntilFirstUserAuthentication])
            try manager.moveItem(at: temporary, to: destination)
        }
    }

    private func snapshotURL(_ sessionId: String) throws -> URL {
        guard Self.validIdentifier(sessionId) else { throw TrainingDraftError.unavailable }
        return directory.appendingPathComponent("benchmark-" + TrainingDraftStore.digest(sessionId) + ".bin")
    }

    private static func validIdentifier(_ value: String) -> Bool {
        value.utf8.count <= 512 && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct TrainingBenchmark: Codable, Sendable {
    struct Target: Codable, Sendable {
        let name: String
        let exerciseId: String
        let sets: Int
        let reps: Int?
        let rir: Int?
        let loadKg: Double?
        let bodyweight: Bool
        let confirmed: Bool
    }

    struct Prescription: Codable, Equatable, Identifiable, Sendable {
        let id: String
        let name: String
        let sets: Int
        let reps: Int
        let rir: Int
        let loadKg: Double?

        init(_ exercise: TrainingExercisePrescription) {
            id = exercise.id
            name = exercise.name
            sets = exercise.sets
            reps = exercise.targetReps
            rir = exercise.targetRir
            loadKg = exercise.targetLoadKg
        }
    }

    let version: Int
    let sessionId: String
    let revision: Int
    let createdAt: Date
    let rp: [Target]
    let lyb: [Prescription]

    static func freeze(_ session: TrainingSession, inputs: [TrainingBenchmarkInput], pounds: Bool) throws -> Self {
        guard !session.safetyStop, session.executionPaused != true, session.executionEvents?.last?.kind != "ended",
              (session.loggedSets ?? []).isEmpty else {
            throw TrainingBenchmarkError.tooLate
        }
        guard (1...16).contains(inputs.count) else { throw TrainingBenchmarkError.invalidTarget }
        let targets = try inputs.map { try $0.target(pounds: pounds) }
        let identifiers = targets.map(\.exerciseId).filter { !$0.isEmpty }
        let available = Set(session.exercises.map(\.id))
        guard available.count == session.exercises.count, Set(identifiers).isSubset(of: available) else {
            throw TrainingBenchmarkError.changed
        }
        guard Set(identifiers).count == identifiers.count else { throw TrainingBenchmarkError.duplicate }
        return Self(
            version: 1, sessionId: session.id, revision: session.executionRevision ?? 0, createdAt: Date(),
            rp: targets, lyb: session.exercises.map(Prescription.init)
        )
    }

    static func decode(_ data: Data, sessionId: String) throws -> Self {
        let saved = try JSONDecoder().decode(Self.self, from: data)
        guard saved.version == 1, saved.sessionId == sessionId else { throw TrainingBenchmarkError.changed }
        return saved
    }

    struct Row: Identifiable, Sendable {
        let id: Int
        let target: Target
        let original: Prescription?
        let latest: Prescription?
        let first: TrainingSavedSet?
        let logged: Int
        let totalReps: Int
        let comparable: Bool
    }

    struct Report: Sendable {
        let rows: [Row]
        let unmatched: [Prescription]
        let paired: Int
        let planned: Int
        let logged: Int
        let other: Int
    }

    /// Count acknowledged identities only. Set two can never stand in for an absent set one.
    func report(session: TrainingSession, sets: [TrainingSavedSet]) throws -> Report {
        guard session.id == sessionId else { throw TrainingBenchmarkError.changed }
        let actual = sets.filter { $0.sessionId == sessionId && $0.setNumber > 0 }
        let byExercise = Dictionary(grouping: actual, by: \.exerciseId)
        var rows = [Row]()
        let current = session.exercises.map(Prescription.init)
        var paired = 0
        var aligned = true
        for (index, target) in rp.enumerated() {
            let original = lyb.first { $0.id == target.exerciseId }
            let latest = session.exercises.first { $0.id == target.exerciseId }.map(Prescription.init)
            let entries = original == nil ? [] : byExercise[target.exerciseId] ?? []
            let grouped = Dictionary(grouping: entries, by: \.setNumber)
            let unique = grouped.values.compactMap { $0.count == 1 ? $0.first : nil }
            let first = unique.first { $0.setNumber == 1 }
            paired += unique.filter { $0.setNumber <= target.sets }.count
            aligned = aligned && lyb.indices.contains(index) && current.indices.contains(index) &&
                lyb[index].id == target.exerciseId && lyb[index] == current[index]
            let eligible = aligned && Self.matches(target: target, original: original, actual: first)
            rows.append(Row(
                id: index, target: target, original: original, latest: latest, first: first,
                logged: unique.count, totalReps: unique.reduce(0) { $0 + $1.reps }, comparable: eligible
            ))
        }
        let unmatched = lyb.filter { lift in !rp.contains { $0.exerciseId == lift.id } }
        return Report(
            rows: rows, unmatched: unmatched, paired: paired, planned: rp.reduce(0) { $0 + $1.sets },
            logged: actual.count, other: actual.count - paired
        )
    }

    private static func matches(target: Target, original: Prescription?, actual: TrainingSavedSet?) -> Bool {
        guard let original, let actual, target.confirmed, target.reps != nil,
              target.rir == original.rir, actual.rir == original.rir,
              let prescribed = original.loadKg, let performed = actual.loadKg, let rpLoad = target.loadKg else {
            return false
        }
        // Allow display rounding on lb to kg conversion. Unknown loads and bodyweight remain descriptive.
        return abs(prescribed - rpLoad) <= 0.01 && abs(performed - rpLoad) <= 0.01
    }
}

struct TrainingBenchmarkReview: Identifiable, Sendable {
    let id: String
    let title: String
    let createdAt: Date
    let report: TrainingBenchmark.Report

    struct Batch: Sendable {
        let reviews: [TrainingBenchmarkReview]
        let incomplete: Bool
    }

    static func load(
        session: TrainingSession, saved: [String: TrainingSavedSet],
        history: [TrainingProgress.SessionHistory], store: TrainingBenchmarkStore
    ) async throws -> Batch {
        var incomplete = false
        var reviews = [Self]()
        if let data = try await store.load(sessionId: session.id) {
            let snapshot = try TrainingBenchmark.decode(data, sessionId: session.id)
            reviews.append(Self(
                id: session.id, title: "This session", createdAt: snapshot.createdAt,
                report: try snapshot.report(session: session, sets: Array(saved.values))
            ))
        }
        var visited: Set<String> = [session.id]
        for item in history.prefix(30) {
            guard visited.insert(item.sessionId).inserted,
                  let prior = item.prescription ?? item.initialPrescription,
                  prior.id == item.sessionId else { continue }
            do {
                guard let data = try await store.load(sessionId: prior.id) else { continue }
                let snapshot = try TrainingBenchmark.decode(data, sessionId: prior.id)
                let actual = item.sets.map { set in
                    TrainingSavedSet(
                        sessionId: set.sessionId, exerciseId: set.exerciseId, setNumber: set.setNumber,
                        reps: set.reps, loadKg: set.loadKg, rir: set.rir
                    )
                }
                reviews.append(Self(
                    id: prior.id, title: prior.title, createdAt: snapshot.createdAt,
                    report: try snapshot.report(session: prior, sets: actual)
                ))
            } catch {
                incomplete = true
            }
        }
        return Batch(reviews: reviews, incomplete: incomplete)
    }

    static func loadLabel(_ kg: Double?) -> String {
        guard let kg else { return "no load specified" }
        return "\(kg.formatted(.number.precision(.fractionLength(0...2)))) kg"
    }

    static func describe(_ lift: TrainingBenchmark.Prescription) -> String {
        "\(lift.sets) sets · \(lift.reps) reps · \(loadLabel(lift.loadKg)) · \(lift.rir) RIR"
    }

    static func describe(_ target: TrainingBenchmark.Target) -> String {
        let load = target.bodyweight ? "bodyweight" : loadLabel(target.loadKg)
        let reps = target.reps.map { String($0) } ?? "—"
        let rir = target.rir.map { String($0) } ?? "—"
        return "RP · \(target.sets) sets · \(reps) reps · \(load) · \(rir) RIR"
    }
}
