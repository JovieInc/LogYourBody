import CryptoKit
import Foundation
import os

/// A submission/form journal only. Confirmed training records remain server-owned.
struct TrainingSetDraft: Codable, Equatable {
    let exerciseId: String
    let setNumber: Int
    var repsText: String
    var loadText: String
    var rir: Int
    var revision = UUID()
    var pendingRequest: TrainingSetLogRequest?
    var correctionBase: TrainingSavedSet?
    var pendingCorrection: TrainingSetCorrectionRequest?

    var key: String { "\(exerciseId)-\(setNumber)" }
}

/// Entry CTA for the coach card: continue when the session already has recorded sets.
enum TrainingCoachEntryPolicy {
    static func hasRecordedProgress(_ session: TrainingSession) -> Bool {
        !(session.loggedSets ?? []).isEmpty
    }

    static func primaryActionTitle(hasRecordedProgress: Bool) -> String {
        hasRecordedProgress ? "Continue session" : "Start session"
    }

    static func accessibilityIdentifier(hasRecordedProgress: Bool) -> String {
        hasRecordedProgress ? "training_continue_session" : "training_start_session"
    }
}

/// Keep a device cache when `/next` omits a session but unfinished local work remains.
enum TrainingActiveSessionRetentionPolicy {
    static func shouldRetainCache(
        cached: TrainingSession?,
        serverSessionPresent: Bool,
        draftRows: [String: TrainingSetDraft]
    ) -> Bool {
        guard !serverSessionPresent, cached != nil else { return false }
        if !(cached?.loggedSets ?? []).isEmpty { return true }
        return draftRows.values.contains { $0.pendingRequest != nil || $0.pendingCorrection != nil }
    }
}

struct TrainingFeedbackDraft: Codable, Equatable {
    let request: TrainingFeedbackRequest
    var response: TrainingFeedbackResponse?
    var readinessHold: TrainingFeedbackResponse?

    var recommendationReceipt: TrainingFeedbackResponse? {
        guard let response else { return readinessHold }
        if response.nextSetRecommendation.action == .symptomSafety ||
            response.nextSetRecommendation.observationIds.contains(response.feedback.id) {
            return response
        }
        // Performance-only feedback may return a decision based on an earlier readiness observation.
        guard let readinessHold,
              response.nextSetRecommendation.observationIds.contains(readinessHold.feedback.id)
        else { return nil }
        return TrainingFeedbackResponse(
            version: response.version, feedback: readinessHold.feedback,
            nextSetRecommendation: response.nextSetRecommendation
        )
    }
}

struct TrainingSetUndoReceipt: Codable, Equatable, Sendable {
    let id: String
    let sessionId: String
    let exerciseId: String
    let setNumber: Int
    let expectedRevision: Int
    let reps: Int
    let loadKg: Double?
    let rir: Int
    let restoresCorrectionId: String
    let issuedAt: Date
    var submitted: Bool
}

enum TrainingDraftError: LocalizedError {
    case unavailable
    case changed

    var errorDescription: String? {
        switch self {
        case .unavailable: "Training drafts could not be read or saved on this device. Try again."
        case .changed: "This set changed while saving. Reopen the session to review it."
        }
    }
}

@MainActor
final class TrainingDraftStore {
    static let shared = TrainingDraftStore(
        rootURL: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TrainingDrafts", isDirectory: true)
    )

    private struct Journal: Codable {
        var version: Int
        var ownerId: String
        var sessionId: String
        var rows: [String: TrainingSetDraft]
        var feedback: TrainingFeedbackDraft?
        var rest: TrainingRestDraft?
        var undoReceipt: TrainingSetUndoReceipt?

        private enum CodingKeys: String, CodingKey {
            case version, ownerId, sessionId, rows, feedback, rest, undoReceipt
        }

        init(
            version: Int,
            ownerId: String,
            sessionId: String,
            rows: [String: TrainingSetDraft],
            feedback: TrainingFeedbackDraft? = nil,
            rest: TrainingRestDraft? = nil,
            undoReceipt: TrainingSetUndoReceipt? = nil
        ) {
            self.version = version
            self.ownerId = ownerId
            self.sessionId = sessionId
            self.rows = rows
            self.feedback = feedback
            self.rest = rest
            self.undoReceipt = undoReceipt
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            version = try container.decode(Int.self, forKey: .version)
            ownerId = try container.decode(String.self, forKey: .ownerId)
            sessionId = try container.decode(String.self, forKey: .sessionId)
            rows = try container.decode([String: TrainingSetDraft].self, forKey: .rows)
            feedback = try container.decodeIfPresent(TrainingFeedbackDraft.self, forKey: .feedback)
            rest = try container.decodeIfPresent(TrainingRestDraft.self, forKey: .rest)
            // A missing or unreadable receipt is dropped. It must not fail the journal.
            undoReceipt = try? container.decode(TrainingSetUndoReceipt.self, forKey: .undoReceipt)
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(version, forKey: .version)
            try container.encode(ownerId, forKey: .ownerId)
            try container.encode(sessionId, forKey: .sessionId)
            try container.encode(rows, forKey: .rows)
            try container.encodeIfPresent(feedback, forKey: .feedback)
            try container.encodeIfPresent(rest, forKey: .rest)
            try container.encodeIfPresent(undoReceipt, forKey: .undoReceipt)
        }
    }

    private struct ActiveSession: Codable {
        let version: Int
        let ownerId: String
        var session: TrainingSession
    }

    /// A device cache for reopening the canonical session, not authority for cloud writes.
    func activeSession(ownerId: String) throws -> TrainingSession? {
        let data: Data
        do {
            data = try Data(contentsOf: activeSessionURL(ownerId))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
        let cached = try JSONDecoder().decode(ActiveSession.self, from: data)
        guard cached.version == 1, cached.ownerId == ownerId else { throw TrainingDraftError.unavailable }
        try validateCachedSession(cached.session)
        return cached.session
    }

    func cacheActiveSession(_ session: TrainingSession, ownerId: String) throws {
        try validateCachedSession(session)
        try prepareOwnerDirectory(ownerId)
        let data = try JSONEncoder().encode(ActiveSession(version: 1, ownerId: ownerId, session: session))
        try writeData(data, activeSessionURL(ownerId), [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// A delayed acknowledgement must not replace a newer active session.
    func updateCachedSession(_ session: TrainingSession, ownerId: String) throws {
        guard let cached = try activeSession(ownerId: ownerId), cached.id == session.id,
              (cached.executionRevision ?? 0) <= (session.executionRevision ?? 0) else { return }
        var merged = (cached.executionRevision ?? 0) == (session.executionRevision ?? 0) ? cached : session
        var receipts = Dictionary((cached.loggedSets ?? []).map { ("\($0.exerciseId)-\($0.setNumber)", $0) },
                                  uniquingKeysWith: { first, _ in first })
        for receipt in session.loggedSets ?? [] {
            let key = "\(receipt.exerciseId)-\(receipt.setNumber)"
            if receipts[key] == nil || (receipts[key]?.revision ?? 0) < (receipt.revision ?? 0) {
                receipts[key] = receipt
            }
        }
        merged.loggedSets = receipts.values.sorted { "\($0.exerciseId)-\($0.setNumber)" < "\($1.exerciseId)-\($1.setNumber)" }
        try cacheActiveSession(merged, ownerId: ownerId)
    }

    func clearActiveSession(ownerId: String) throws {
        do {
            try FileManager.default.removeItem(at: activeSessionURL(ownerId))
        } catch let error as CocoaError where error.code == .fileNoSuchFile { return }
    }

    /// `/next` with no session must not wipe a cache that still has logged or pending sets.
    func clearActiveSessionIfNoUnfinishedWork(ownerId: String) throws {
        let cached = try? activeSession(ownerId: ownerId)
        let rows: [String: TrainingSetDraft]
        if let cached {
            rows = (try? load(ownerId: ownerId, sessionId: cached.id)) ?? [:]
        } else {
            rows = [:]
        }
        guard !TrainingActiveSessionRetentionPolicy.shouldRetainCache(
            cached: cached,
            serverSessionPresent: false,
            draftRows: rows
        ) else { return }
        try clearActiveSession(ownerId: ownerId)
    }

    private func validateCachedSession(_ session: TrainingSession) throws {
        try TrainingCardAdapter.workout(session).validate()
        guard (1...6).contains(session.week), (0...5).contains(session.slot), session.exercises.count <= 30,
              Set(session.exercises.map(\.id)).count == session.exercises.count,
              session.exercises.allSatisfy({ exercise in
                  TrainingCardReference.validExerciseId(exercise.id) && (1...10).contains(exercise.sets) &&
                      (1...50).contains(exercise.targetReps) && (0...6).contains(exercise.targetRir) &&
                      (1...50).contains(exercise.repRange.min) &&
                      exercise.repRange.max >= exercise.repRange.min && exercise.repRange.max <= 50 &&
                      (exercise.targetLoadKg.map { $0.isFinite && (0...500).contains($0) } ?? true)
              }),
              Set((session.loggedSets ?? []).map { "\($0.exerciseId)-\($0.setNumber)" }).count == (session.loggedSets?.count ?? 0),
              (session.loggedSets ?? []).allSatisfy({ saved in
                  saved.sessionId == session.id && (saved.revision ?? 0) >= 0 && (1...50).contains(saved.reps) &&
                      (0...6).contains(saved.rir) && (saved.loadKg.map { $0.isFinite && (0...500).contains($0) } ?? true) &&
                      session.exercises.contains { $0.id == saved.exerciseId && (1...$0.sets).contains(saved.setNumber) }
              }) else { throw TrainingDraftError.unavailable }
    }

    private func activeSessionURL(_ ownerId: String) -> URL {
        ownerURL(ownerId).appendingPathComponent("active-session.json")
    }

    private let rootURL: URL
    private let writeData: (Data, URL, Data.WritingOptions) throws -> Void

    init(rootURL: URL, writeData: @escaping (Data, URL, Data.WritingOptions) throws -> Void = { data, url, options in
        try data.write(to: url, options: options)
    }) {
        self.rootURL = rootURL
        self.writeData = writeData
    }

    func load(ownerId: String, sessionId: String) throws -> [String: TrainingSetDraft] {
        try loadJournal(ownerId: ownerId, sessionId: sessionId).rows
    }

    func loadFeedback(ownerId: String, sessionId: String) throws -> TrainingFeedbackDraft? {
        try loadJournal(ownerId: ownerId, sessionId: sessionId).feedback
    }

    func loadRest(ownerId: String, sessionId: String) throws -> TrainingRestDraft {
        try loadJournal(ownerId: ownerId, sessionId: sessionId).rest ?? TrainingRestDraft()
    }

    func saveRest(_ rest: TrainingRestDraft, ownerId: String, sessionId: String) throws {
        var journal = try loadJournal(ownerId: ownerId, sessionId: sessionId)
        journal.rest = rest
        try persist(journal)
    }

    func loadUndo(ownerId: String, sessionId: String) throws -> TrainingSetUndoReceipt? {
        try loadJournal(ownerId: ownerId, sessionId: sessionId).undoReceipt
    }

    func replaceUndo(
        _ receipt: TrainingSetUndoReceipt?,
        expecting previous: TrainingSetUndoReceipt?,
        ownerId: String,
        sessionId: String
    ) throws -> Bool {
        var journal = try loadJournal(ownerId: ownerId, sessionId: sessionId)
        guard journal.undoReceipt == previous else { return false }
        journal.undoReceipt = receipt
        try persist(journal)
        return true
    }

    func replaceFeedback(
        _ feedback: TrainingFeedbackDraft,
        expecting previous: TrainingFeedbackDraft?,
        ownerId: String,
        sessionId: String
    ) throws -> Bool {
        var journal = try loadJournal(ownerId: ownerId, sessionId: sessionId)
        guard journal.feedback == previous else { return false }
        journal.feedback = feedback
        try persist(journal)
        return true
    }

    private func loadJournal(ownerId: String, sessionId: String) throws -> Journal {
        let url = journalURL(ownerId: ownerId, sessionId: sessionId)
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return Journal(version: 1, ownerId: ownerId, sessionId: sessionId, rows: [:])
        }
        var journal = try JSONDecoder().decode(Journal.self, from: data)
        guard journal.version == 1, journal.ownerId == ownerId, journal.sessionId == sessionId,
              journal.rows.allSatisfy({ $0.key == $0.value.key && validStoredRow($0.value, sessionId: sessionId) })
        else { throw TrainingDraftError.unavailable }
        if let receipt = journal.undoReceipt, !Self.validUndoReceipt(receipt, sessionId: sessionId) {
            journal.undoReceipt = nil
        }
        if let feedback = journal.feedback {
            guard feedback.request.sessionId == sessionId, feedback.request.sourceObservationId != nil,
                  feedback.response.map({ $0.matches(feedback.request) }) ?? true,
                  feedback.readinessHold.map({
                      $0.feedback.observation.sessionId == sessionId &&
                          $0.matches($0.feedback.observation) && $0.nextSetRecommendation.action != .proceed
                  }) ?? true
            else { throw TrainingDraftError.unavailable }
        }
        if let rest = journal.rest {
            guard rest.durations.values.allSatisfy(TrainingRestPolicy.durationRange.contains),
                  rest.countdown.map({ TrainingRestPolicy.durationRange.contains($0.duration) }) ?? true
            else { throw TrainingDraftError.unavailable }
        }
        return journal
    }

    func put(_ row: TrainingSetDraft, ownerId: String, sessionId: String) throws {
        var rows = try load(ownerId: ownerId, sessionId: sessionId)
        rows[row.key] = row
        try persist(rows, ownerId: ownerId, sessionId: sessionId)
    }

    /// MainActor keeps the read/compare/atomic-write indivisible between app controllers.
    func replace(
        _ row: TrainingSetDraft,
        expecting previous: TrainingSetDraft?,
        ownerId: String,
        sessionId: String
    ) throws -> Bool {
        var rows = try load(ownerId: ownerId, sessionId: sessionId)
        guard rows[row.key] == previous else { return false }
        rows[row.key] = row
        try persist(rows, ownerId: ownerId, sessionId: sessionId)
        return true
    }

    @discardableResult
    func remove(_ row: TrainingSetDraft, ownerId: String, sessionId: String) throws -> Bool {
        var rows = try load(ownerId: ownerId, sessionId: sessionId)
        guard rows[row.key] == row else { return false }
        rows.removeValue(forKey: row.key)
        try persist(rows, ownerId: ownerId, sessionId: sessionId)
        return true
    }

    // Share one lifetime across controllers opening the same account on this device.
    private static var benchmarkStores: [URL: TrainingBenchmarkStore] = [:]

    func benchmarkStore(ownerId: String) -> TrainingBenchmarkStore {
        let directory = ownerURL(ownerId).standardizedFileURL
        if let existing = Self.benchmarkStores[directory] { return existing }
        let store = TrainingBenchmarkStore(directory: directory, ownerId: ownerId)
        Self.benchmarkStores[directory] = store
        return store
    }

    func purge(ownerId: String) throws {
        let directory = ownerURL(ownerId).standardizedFileURL
        Self.benchmarkStores.removeValue(forKey: directory)?.invalidate()
        do {
            try FileManager.default.removeItem(at: directory)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        }
    }

    private func persist(_ rows: [String: TrainingSetDraft], ownerId: String, sessionId: String) throws {
        var journal = try loadJournal(ownerId: ownerId, sessionId: sessionId)
        journal.rows = rows
        try persist(journal)
    }

    private func persist(_ journal: Journal) throws {
        let ownerId = journal.ownerId
        let sessionId = journal.sessionId
        try prepareOwnerDirectory(ownerId)
        let data = try JSONEncoder().encode(journal)
        try writeData(
            data, journalURL(ownerId: ownerId, sessionId: sessionId),
            [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }

    private func prepareOwnerDirectory(_ ownerId: String) throws {
        try FileManager.default.prepareTrainingDirectory(at: ownerURL(ownerId))
    }

    private func ownerURL(_ ownerId: String) -> URL {
        rootURL.appendingPathComponent(Self.digest(ownerId), isDirectory: true)
    }

    private static func validUndoReceipt(_ receipt: TrainingSetUndoReceipt, sessionId: String) -> Bool {
        guard receipt.sessionId == sessionId,
              UUID(uuidString: receipt.id) != nil,
              !receipt.restoresCorrectionId.isEmpty,
              !receipt.exerciseId.isEmpty,
              receipt.setNumber > 0,
              receipt.expectedRevision >= 0,
              (1...50).contains(receipt.reps),
              (0...6).contains(receipt.rir),
              receipt.loadKg.map({ $0.isFinite && (0...500).contains($0) }) ?? true
        else { return false }
        return true
    }

    private func validStoredRow(_ row: TrainingSetDraft, sessionId: String) -> Bool {
        guard row.setNumber > 0, (0...6).contains(row.rir) else { return false }
        guard !(row.pendingRequest != nil && row.pendingCorrection != nil) else { return false }
        if let correction = row.pendingCorrection {
            guard let base = row.correctionBase,
                  base.sessionId == sessionId,
                  base.exerciseId == row.exerciseId,
                  base.setNumber == row.setNumber,
                  let reps = Int(row.repsText),
                  (1...50).contains(reps)
            else { return false }
            do {
                return correction == TrainingSetCorrectionRequest(
                    sessionId: sessionId,
                    exerciseId: row.exerciseId,
                    setNumber: row.setNumber,
                    reps: reps,
                    loadKg: try TrainingLoadInputPolicy.loadKg(from: row.loadText),
                    rir: row.rir,
                    correctionId: correction.correctionId,
                    expectedRevision: base.revision ?? 0
                )
            } catch {
                return false
            }
        }
        guard let pending = row.pendingRequest else { return row.correctionBase != nil || row.pendingCorrection == nil }
        guard let reps = Int(row.repsText), (1...50).contains(reps) else { return false }
        do {
            return pending == TrainingSetLogRequest(
                sessionId: sessionId, exerciseId: row.exerciseId, setNumber: row.setNumber,
                reps: reps, loadKg: try TrainingLoadInputPolicy.loadKg(from: row.loadText), rir: row.rir
            )
        } catch {
            return false
        }
    }

    private func journalURL(ownerId: String, sessionId: String) -> URL {
        ownerURL(ownerId).appendingPathComponent(Self.digest(sessionId) + ".json")
    }

    fileprivate nonisolated static func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

private extension FileManager {
    func prepareTrainingDirectory(at directory: URL) throws {
        try createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )
        var root = directory.deletingLastPathComponent()
        var resources = URLResourceValues()
        resources.isExcludedFromBackup = true
        try root.setResourceValues(resources)
    }
}

/// Immutable comparison inputs are device-only and never enter the set submission journal.
actor TrainingBenchmarkStore {
    private static let maximumBytes = 128 * 1_024
    private let directory: URL
    private nonisolated let active: OSAllocatedUnfairLock<Bool>

    fileprivate init(directory: URL, ownerId: String) {
        self.directory = directory
        active = OSAllocatedUnfairLock(initialState: Self.validIdentifier(ownerId))
    }

    // Synchronous purge must wait for a pending commit, then fence all queued calls.
    fileprivate nonisolated func invalidate() {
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

/// Fence token lookup, transport and acknowledgement with the originating account lifetime.
@MainActor
enum TrainingOwnedRequest {
    static func perform(
        isCurrent: () -> Bool,
        getToken: () async -> String?,
        send: (String) async throws -> Void
    ) async throws {
        guard isCurrent(), let token = await getToken(), isCurrent() else {
            throw TrainingServiceError.authenticationExpired
        }
        try await send(token)
        guard isCurrent() else { throw TrainingServiceError.authenticationExpired }
    }
}
