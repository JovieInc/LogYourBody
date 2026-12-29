import Foundation
import os

/// Immutable comparison inputs are device-only and never enter the set submission journal.
actor TrainingBenchmarkStore {
    private static let maximumBytes = 128 * 1_024
    private let directory: URL
    private nonisolated let active: OSAllocatedUnfairLock<Bool>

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
            do {
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                let size = try file.seekToEnd()
                guard size > 0, size <= UInt64(Self.maximumBytes) else { throw TrainingDraftError.unavailable }
                try file.seek(toOffset: 0)
                guard let data = try file.read(upToCount: Int(size)), data.count == Int(size)
                else { throw TrainingDraftError.unavailable }
                return data
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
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

/// A comparison template contains no executable LYB prescriptions or workout records.
struct TrainingBenchmarkPlan: Codable, Sendable {
    struct Day: Codable, Identifiable, Sendable {
        var id: String { title }
        let title: String
        let lifts: [Lift]
    }

    struct Lift: Codable, Sendable {
        let name: String
        let sets: Int
        let low: Int
        let high: Int
    }

    let version: Int
    let days: [Day]

    static func read(_ url: URL) throws -> Self {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw TrainingBenchmarkError.invalidPlan
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return try decode(file.read(upToCount: 65_537) ?? Data())
    }

    static func validName(_ text: String) -> Bool {
        (1...80).contains(text.count) && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            text.rangeOfCharacter(from: .controlCharacters) == nil
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= 65_536, let plan = try? JSONDecoder().decode(Self.self, from: data),
              plan.version == 1, (1...7).contains(plan.days.count),
              Set(plan.days.map(\.title)).count == plan.days.count else { throw TrainingBenchmarkError.invalidPlan }
        for day in plan.days {
            guard validName(day.title), (1...16).contains(day.lifts.count) else { throw TrainingBenchmarkError.invalidPlan }
            for lift in day.lifts {
                guard validName(lift.name), (1...20).contains(lift.sets), (1...50).contains(lift.low),
                      (lift.low...50).contains(lift.high) else { throw TrainingBenchmarkError.invalidPlan }
            }
        }
        return plan
    }
}

enum TrainingBenchmarkError: LocalizedError {
    case invalidPlan, invalidTarget, duplicate, tooLate, changed

    var errorDescription: String? {
        switch self {
        case .invalidPlan: "Choose a valid comparison template in JSON format."
        case .invalidTarget: "Check movement names, targets and loads. Leave unknown values blank."
        case .duplicate: "Match each LYB exercise only once."
        case .tooLate: "Save both plans before entering the first set. This session can still be logged."
        case .changed: "This workout changed. Close the comparison and open it again."
        }
    }
}

/// Values copied from RP before training. A blank load is unknown and differs from bodyweight.
struct TrainingBenchmarkInput: Identifiable, Sendable {
    let id = UUID()
    var name = ""
    var exerciseId = ""
    var sets = 2
    var range = ""
    var reps = ""
    var rir = ""
    var load = ""
    var bodyweight = false
    var conditionsConfirmed = false

    init() {}

    init(_ lift: TrainingBenchmarkPlan.Lift) {
        name = lift.name
        sets = lift.sets
        range = "\(lift.low)–\(lift.high)"
    }

    func target(pounds: Bool) throws -> TrainingBenchmark.Target {
        let amount = Double(load.replacingOccurrences(of: ",", with: "."))
        let kilos = bodyweight ? nil : amount.map { pounds ? $0 * 0.45359237 : $0 }
        guard TrainingBenchmarkPlan.validName(name), (1...20).contains(sets),
              reps.isEmpty || (1...50).contains(Int(reps) ?? -1),
              rir.isEmpty || (0...6).contains(Int(rir) ?? -1),
              bodyweight || load.isEmpty || kilos.map({ $0.isFinite && $0 > 0 && $0 <= 500 }) == true else {
            throw TrainingBenchmarkError.invalidTarget
        }
        return TrainingBenchmark.Target(
            name: name, exerciseId: exerciseId, sets: sets, reps: Int(reps), rir: Int(rir),
            loadKg: kilos, bodyweight: bodyweight, confirmed: conditionsConfirmed
        )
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
