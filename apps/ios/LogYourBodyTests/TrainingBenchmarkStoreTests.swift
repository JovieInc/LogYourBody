import XCTest
@testable import LogYourBody

@MainActor
final class TrainingBenchmarkStoreTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

    private func cleanup(_ drafts: TrainingDraftStore) {
        try? drafts.purge(ownerId: "owner-a")
        try? drafts.purge(ownerId: "owner-b")
        try? drafts.purge(ownerId: " ")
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
}
