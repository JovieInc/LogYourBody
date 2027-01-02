import XCTest
@testable import LogYourBody

@MainActor
final class TrainingProgressTests: XCTestCase {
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
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

    private func cleanup(_ drafts: TrainingDraftStore) {
        try? drafts.purge(ownerId: "owner-a")
        try? drafts.purge(ownerId: "owner-b")
        try? FileManager.default.removeItem(at: root)
    }

    func testSeparateOwnersAndSessionsShareNoPlansOrJournalRows() async throws {
        let drafts = TrainingDraftStore(rootURL: root)
        defer { cleanup(drafts) }
        let first = drafts.benchmarkStore(ownerId: "owner-a")
        let second = drafts.benchmarkStore(ownerId: "owner-b")
        try await first.lock(Data([1]), sessionId: "same")
        let missing = try await second.load(sessionId: "same")
        XCTAssertNil(missing)
        try await second.lock(Data([2]), sessionId: "same")
        try await first.lock(Data([3]), sessionId: "other")
        let original = try await first.load(sessionId: "same")
        let alternate = try await first.load(sessionId: "other")
        XCTAssertEqual(original, Data([1]))
        XCTAssertEqual(alternate, Data([3]))
        XCTAssertTrue(try drafts.load(ownerId: "owner-a", sessionId: "same").isEmpty)
        let resources = try root.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(resources.isExcludedFromBackup, true)
        try drafts.purge(ownerId: "owner-a")
        let retained = try await second.load(sessionId: "same")
        XCTAssertEqual(retained, Data([2]))
    }

    func testPurgeFencesOldWritersEvenAfterReopeningTheOwner() async throws {
        let drafts = TrainingDraftStore(rootURL: root)
        defer { cleanup(drafts) }
        let old = drafts.benchmarkStore(ownerId: "owner-a")
        try await old.lock(Data([1]), sessionId: "first")
        let otherController = TrainingDraftStore(rootURL: root)
        try otherController.purge(ownerId: "owner-a")
        let fresh = otherController.benchmarkStore(ownerId: "owner-a")
        let removed = try await fresh.load(sessionId: "first")
        XCTAssertNil(removed)
        try await fresh.lock(Data([2]), sessionId: "first")
        do {
            _ = try await old.load(sessionId: "first")
            XCTFail("A purged handle must not read the next account lifetime.")
        } catch TrainingDraftError.unavailable {}
        do {
            try await old.lock(Data([3]), sessionId: "second")
            XCTFail("A purged handle must not recreate a snapshot.")
        } catch TrainingDraftError.unavailable {}
        let absent = try await fresh.load(sessionId: "second")
        XCTAssertNil(absent)
    }

    func testConcurrentLocksHaveExactlyOneWinnerAndCannotBeOverwritten() async throws {
        let drafts = TrainingDraftStore(rootURL: root)
        defer { cleanup(drafts) }
        let first = drafts.benchmarkStore(ownerId: "owner-a")
        let second = TrainingDraftStore(rootURL: root).benchmarkStore(ownerId: "owner-a")
        async let left: Void? = try? first.lock(Data([1]), sessionId: "one")
        async let right: Void? = try? second.lock(Data([2]), sessionId: "one")
        let successes = await (left != nil, right != nil)
        XCTAssertNotEqual(successes.0, successes.1)
        let replacement: Void? = try? await second.lock(Data([3]), sessionId: "one")
        XCTAssertNil(replacement)
        let stored = try await first.load(sessionId: "one")
        XCTAssertEqual(stored, Data([successes.0 ? 1 : 2]))
    }

    func testLimitsRejectInvalidWritesAndOversizedOnDiskData() async throws {
        let drafts = TrainingDraftStore(rootURL: root)
        defer { cleanup(drafts) }
        let store = drafts.benchmarkStore(ownerId: "owner-a")
        let maximum = Data(repeating: 7, count: 128 * 1_024)
        let excessive = maximum + Data([7])
        let empty: Void? = try? await store.lock(Data(), sessionId: "one")
        let oversized: Void? = try? await store.lock(excessive, sessionId: "one")
        let blank: Void? = try? await store.lock(maximum, sessionId: " ")
        let unknown = drafts.benchmarkStore(ownerId: " ")
        defer { try? drafts.purge(ownerId: " ") }
        let invalidOwner: Void? = try? await unknown.lock(maximum, sessionId: "one")
        XCTAssertNil(empty)
        XCTAssertNil(oversized)
        XCTAssertNil(blank)
        XCTAssertNil(invalidOwner)
        try await store.lock(maximum, sessionId: "one")
        let stored = try await store.load(sessionId: "one")
        XCTAssertEqual(stored?.count, maximum.count)
        let contents = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        let files = (contents?.allObjects as? [URL]) ?? []
        let snapshot = try XCTUnwrap(files.first { $0.pathExtension == "bin" })
        try excessive.write(to: snapshot)
        do {
            _ = try await store.load(sessionId: "one")
            XCTFail("Invalid on-disk data must be rejected.")
        } catch TrainingDraftError.unavailable {}
    }
    private func payload(version: Int = 1) -> Data {
        Data("""
        {"version":\(version),"progress":{"enrolled":true,"completedSessions":2,
        "setsLast7Days":4,"exercises":[],"latestCheckIn":null,"sessions":[]}}
        """.utf8)
    }

    private func response() throws -> TrainingProgressResponse {
        try JSONDecoder().decode(TrainingProgressResponse.self, from: payload())
    }

    func testRecordedSetRetainsIdentityAndCorrectedPerformance() throws {
        let data = Data("""
        {"id":"set-a","sessionId":"session-a","exerciseId":"variant-a","setNumber":1,
        "reps":8,"loadKg":12.5,"rir":2,"completedAt":"2026-10-25T10:00:00.000Z","revision":1,
        "corrections":[{"id":"correction-a","correctedAt":"2026-10-25T11:00:00.000Z",
        "previous":{"reps":10,"loadKg":125,"rir":3}}]}
        """.utf8)
        let set = try JSONDecoder().decode(TrainingProgress.RecordedSet.self, from: data)
        XCTAssertEqual(set.id, "set-a")
        XCTAssertEqual(set.sessionId, "session-a")
        XCTAssertEqual(set.exerciseId, "variant-a")
        XCTAssertEqual(set.loadKg, 12.5)
        XCTAssertEqual(set.revision, 1)
        XCTAssertEqual(set.corrections?.first?.previous.loadKg, 125)
        XCTAssertTrue(set.performanceText.contains("8 reps"))
        XCTAssertTrue(set.performanceText.contains("2 RIR"))
    }

    func testFeedbackRetainsCorrectionAndSourceProvenanceWithoutInferringGrowth() throws {
        let data = Data("""
        {"id":"feedback-a","sessionId":"session-a","pump":9,"trunkFatigue":1,
        "source":"voice","sourceObservationId":"voice-a","correctsObservationId":"feedback-old",
        "originalStatement":"Less back fatigue today","createdAt":"2026-10-25T10:00:00.000Z",
        "context":{"exerciseId":"variant-a","setId":"set-a","setNumber":1}}
        """.utf8)
        let feedback = try JSONDecoder().decode(TrainingProgress.Feedback.self, from: data)
        XCTAssertEqual(feedback.pump, 9)
        XCTAssertEqual(feedback.trunkFatigue, 1)
        XCTAssertEqual(feedback.sourceObservationId, "voice-a")
        XCTAssertEqual(feedback.correctsObservationId, "feedback-old")
        XCTAssertEqual(feedback.context?.setId, "set-a")
        XCTAssertEqual(feedback.originalStatement, "Less back fatigue today")
    }

    func testMovementResponsePreservesIndependentDimensionsAndUnknownValues() throws {
        var request = TrainingFeedbackRequest(sessionId: "session-a")
        request.context = .init(exerciseId: "cable_curl", setNumber: 1, gymId: "Gym", romRestriction: "blocked")
        request.trunkFatigue = 6
        request.generalExhaustion = 1
        request.targetMuscleQuality = "good"
        request.stability = "unstable"
        let data = try JSONEncoder().encode(request)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(payload["trunkFatigue"] as? Int, 6)
        XCTAssertEqual(payload["generalExhaustion"] as? Int, 1)
        XCTAssertNil(payload["jointPain"])
        XCTAssertNil(payload["symptomFlags"])
        XCTAssertEqual(try JSONDecoder().decode(TrainingFeedbackRequest.self, from: data), request)
    }

    func testSelectionReviewUsesAuthenticatedRequestAndRejectsMismatchedContext() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TrainingProgressURLProtocol.self]
        let urlSession = URLSession(configuration: configuration)
        defer { urlSession.invalidateAndCancel() }
        let service = URLSessionTrainingService(urlSession: urlSession, baseURL: URL(string: "https://training.example"))
        let context = TrainingSelectionContext(gymId: "Gym", availableEquipment: ["cable"], excludedConcerns: [])
        let request = TrainingSelectionRequest(sessionId: "session-a", exerciseId: "cable_curl", context: context)
        func payload(gym: String = "Gym", version: Int = 1, sessionId: String = "session-a",
                     exerciseId: String = "cable_curl", optionCount: Int = 0) -> Data {
            let option = """
            {"variantId":"supported_cable_curl","reason":"supported_setup_trial","name":"Supported curl",
            "setup":{"requires":["cable"],"bodyPosition":"seated","torsoSupport":"bench",
            "trunkDemand":{"level":"low","basis":"setup","note":"Supported"},"cues":[]}}
            """
            let options = Array(repeating: option, count: optionCount).joined(separator: ",")
            let status = optionCount == 0 ? "no_eligible_alternative" : "suggested"
            return Data("""
            {"version":\(version),"review":{"sessionId":"\(sessionId)","exerciseId":"\(exerciseId)","revision":0,
            "status":"\(status)","context":{"gymId":"\(gym)","availableEquipment":["cable"],
            "excludedConcerns":[]},"options":[\(options)],"message":"Check the current station."}}
            """.utf8)
        }
        let response = payload()
        TrainingProgressURLProtocol.install { request in
            XCTAssertEqual(request.url?.path, TrainingAPIContract.rootPath + "/alternatives")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Cache-Control"), "no-store")
            return (200, response)
        }
        let loaded = try await service.reviewSelection(accessToken: "test-token", request: request)
        XCTAssertTrue(loaded.review.options.isEmpty)
        XCTAssertEqual(loaded.review.context, context)
        let suggested = payload(optionCount: 2)
        TrainingProgressURLProtocol.install { _ in (200, suggested) }
        let options = try await service.reviewSelection(accessToken: "test-token", request: request)
        XCTAssertEqual(options.review.options.count, 2)
        for invalid in [payload(gym: "Old gym"), payload(version: 2), payload(sessionId: "other"),
                        payload(exerciseId: "other"), payload(optionCount: 3)] {
            TrainingProgressURLProtocol.install { _ in (200, invalid) }
            do {
                _ = try await service.reviewSelection(accessToken: "test-token", request: request)
                XCTFail("Only a current version, matching context and at most two options can authorize a review")
            } catch { XCTAssertEqual(error as? TrainingServiceError, .invalidResponse) }
        }
    }

    func testSharedTransportValidatesVersionOutsideThePlanningPayload() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TrainingProgressURLProtocol.self]
        let urlSession = URLSession(configuration: configuration)
        defer { urlSession.invalidateAndCancel() }
        let service = URLSessionTrainingService(urlSession: urlSession, baseURL: URL(string: "https://training.example"))
        let response = Data(#"{"version":1,"generation":3}"#.utf8)
        TrainingProgressURLProtocol.install { _ in (200, response) }
        let context = try await service.planningContext(accessToken: "test-token")
        XCTAssertEqual(context.generation, 3)
        let unsupported = Data(#"{"version":2,"generation":3}"#.utf8)
        TrainingProgressURLProtocol.install { _ in (200, unsupported) }
        do {
            _ = try await service.planningContext(accessToken: "test-token")
            XCTFail("Payloads without a version property still require the supported API envelope")
        } catch { XCTAssertEqual(error as? TrainingServiceError, .invalidResponse) }
    }

    func testSessionReviewRetainsOriginalVariantAndExplicitSkip() {
        let exercise = TrainingExercisePrescription(
            id: "exact-variant", name: "Recorded curl", primaryMuscle: "biceps",
            muscleContribution: ["biceps": 1], sets: 2, repRange: .init(min: 8, max: 12),
            targetReps: 10, targetRir: 3, targetLoadKg: 12, loadInstruction: nil,
            progression: "hold", evidenceIds: []
        )
        let initial = TrainingSession(
            id: "session-a", week: 1, slot: 0, pattern: "A", title: "Recorded session",
            exercises: [exercise], safetyStop: false, explanation: nil, evidenceIds: [], loggedSets: nil
        )
        let current = TrainingSession(
            id: "session-a", week: 1, slot: 0, pattern: "A", title: "Recorded session",
            exercises: [], safetyStop: false, explanation: nil, evidenceIds: [], loggedSets: nil,
            executionEvents: [.init(id: "skip-a", kind: "skipped", createdAt: "2026-10-25T10:00:00Z",
                                    exerciseId: "exact-variant", replacementExerciseId: nil, minutes: nil)]
        )
        let history = TrainingProgress.SessionHistory(
            sessionId: "session-a", programSetupId: "setup-a", programRevisionId: "revision-a", blockId: "block-a",
            status: "paused", startedAt: nil, completedAt: nil, initialPrescription: initial,
            prescription: current, sets: [], feedback: []
        )
        XCTAssertEqual(history.initialPrescription?.exercises.first?.id, "exact-variant")
        XCTAssertEqual(history.programRevisionId, "revision-a")
        XCTAssertEqual(history.skippedExerciseNames, ["Recorded curl"])
        XCTAssertEqual(history.statusText, "Session paused")
    }

    func testOnlyMeaningfulEngineChangesHaveBeforeAndAfterExplanations() throws {
        for (kind, before, after, expected) in [
            ("hold", "same", "same", false),
            ("ask_question", "plan", "pending answer", false),
            ("recovery_proposal", "plan", "proposed deload", true),
            ("adjust_training", "plan", "plan", false)
        ] {
            let data = try JSONSerialization.data(withJSONObject: [
                "decision": ["kind": kind], "before": before, "after": after,
                "rationale": "Engine reason", "nextAction": "Engine action",
                "reviewPoint": "Next session", "evidenceIds": ["k:engine"]
            ])
            let receipt = try JSONDecoder().decode(TrainingProgressDecision.self, from: data)
            XCTAssertEqual(receipt.hasMeaningfulChange, expected)
            XCTAssertEqual(receipt.nextAction, "Engine action")
        }
    }

    func testHistoryFailureCanRetryWithoutLosingTheWorkout() async throws {
        let model = TrainingProgressModel(isCurrent: { true })
        await model.load { throw URLError(.notConnectedToInternet) }
        XCTAssertNotNil(model.errorMessage)
        XCTAssertNil(model.response)
        XCTAssertFalse(model.isLoading)
        let expected = try response()
        await model.load { expected }
        XCTAssertEqual(model.response, expected)
        XCTAssertNil(model.errorMessage)
        await model.load { throw URLError(.notConnectedToInternet) }
        XCTAssertEqual(model.response, expected)
        XCTAssertNotNil(model.errorMessage)
    }

    func testHistoryFromAnExpiredOwnerIsDiscarded() async throws {
        var current = true
        let model = TrainingProgressModel(isCurrent: { current })
        let expected = try response()
        await model.load {
            current = false
            return expected
        }
        XCTAssertNil(model.response)
        XCTAssertNil(model.errorMessage)
        XCTAssertFalse(model.isLoading)
    }

    func testOlderHistoryResponseCannotOverwriteACompletedRefresh() async throws {
        let model = TrainingProgressModel(isCurrent: { true })
        let expected = try response()
        let older = try JSONDecoder().decode(TrainingProgressResponse.self, from: Data("""
        {"version":1,"progress":{"enrolled":true,"completedSessions":0,
        "setsLast7Days":0,"exercises":[],"latestCheckIn":null,"sessions":[]}}
        """.utf8))
        await model.load {
            await model.load { expected }
            return older
        }
        XCTAssertEqual(model.response, expected)
        XCTAssertFalse(model.isLoading)
    }

    func testProgressServiceUsesAuthenticatedReadAndValidatesResponseVersion() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TrainingProgressURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let service = URLSessionTrainingService(urlSession: session, baseURL: URL(string: "https://training.example"))
        let body = payload()
        TrainingProgressURLProtocol.install { request in
            XCTAssertEqual(request.url?.path, TrainingAPIContract.rootPath + "/progress")
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Cache-Control"), "no-store")
            XCTAssertNil(request.httpBody)
            return (200, body)
        }
        let loaded = try await service.loadProgress(accessToken: "test-token")
        XCTAssertEqual(loaded.progress.completedSessions, 2)
        let invalid = payload(version: 2)
        TrainingProgressURLProtocol.install { _ in (200, invalid) }
        do {
            _ = try await service.loadProgress(accessToken: "test-token")
            XCTFail("Unsupported versions must be rejected")
        } catch {
            XCTAssertEqual(error as? TrainingServiceError, .invalidResponse)
        }
        TrainingProgressURLProtocol.install { _ in (401, Data()) }
        do {
            _ = try await service.loadProgress(accessToken: "test-token")
            XCTFail("Expired authentication must be rejected")
        } catch {
            XCTAssertEqual(error as? TrainingServiceError, .authenticationExpired)
        }
    }
}

private final class TrainingProgressURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var handler: ((URLRequest) -> (Int, Data))?

    static func install(_ value: @escaping (URLRequest) -> (Int, Data)) {
        lock.lock()
        handler = value
        lock.unlock()
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        let respond = Self.handler
        Self.lock.unlock()
        guard let respond, let url = request.url else { return }
        let (status, body) = respond(request)
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
