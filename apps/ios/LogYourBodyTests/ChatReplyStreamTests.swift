import XCTest
@testable import LogYourBody

final class ChatReplyStreamTests: XCTestCase {
    @MainActor
    func testCompletionRequiresMetadataAndVisibleReplyBeforePublishing() async {
        let meta = ChatStreamEvent.metadata(conversationId: "conversation", clientMessageId: "client", replayed: false)
        let done = ChatStreamEvent.completed(messageId: "answer", createdAt: "fixture-date", replayed: false)
        let malformed: [[ChatStreamEvent]] = [
            [done],
            [.delta("Orphan reply"), done],
            [meta, meta, .delta("Wrong turn"), done],
            [meta, .delta("Mismatched replay"), .completed(messageId: "answer", createdAt: "fixture-date", replayed: true)],
            [meta, .delta(" \n"), done]
        ]
        for events in malformed {
            var published: [ChatStreamEvent] = []
            do {
                try await ChatTurnExecutor.run(
                    accessToken: { "fixture-token" },
                    makeStream: { _ in
                        AsyncThrowingStream { continuation in
                            events.forEach { continuation.yield($0) }
                            continuation.finish()
                        }
                    },
                    isCurrent: { true },
                    receive: { published.append($0) }
                )
                XCTFail("A malformed stream must not pass as a rendered answer: \(events)")
            } catch {
                XCTAssertEqual(error as? ChatServiceError, .invalidResponse)
            }
            XCTAssertFalse(published.contains(done))
        }
    }

    @MainActor
    func testDurableCompletionDoesNotWaitForTransportTeardown() async throws {
        let streamEnded = expectation(description: "Completion published before producer teardown")
        let done = ChatStreamEvent.completed(messageId: "answer", createdAt: "fixture-date", replayed: false)
        var producer: AsyncThrowingStream<ChatStreamEvent, Error>.Continuation?
        let operation = Task { @MainActor in
            var published: [ChatStreamEvent] = []
            try await ChatTurnExecutor.run(
                accessToken: { "fixture-token" },
                makeStream: { _ in
                    AsyncThrowingStream { continuation in
                        producer = continuation
                        continuation.yield(.metadata(conversationId: "conversation", clientMessageId: "client", replayed: false))
                        continuation.yield(.delta("Complete answer"))
                        continuation.yield(done)
                    }
                },
                isCurrent: { true },
                receive: { published.append($0) }
            )
            XCTAssertEqual(published.last, done)
            streamEnded.fulfill()
        }
        await fulfillment(of: [streamEnded], timeout: 3)
        producer?.finish()
        try await operation.value
    }

    func testSSEParserRequiresVersionedMetadataAndBuildsDeltas() throws {
        var parser = ChatSSEParser()
        XCTAssertNil(try parser.consume(line: "event: meta"))
        XCTAssertNil(
            try parser.consume(
                line: """
                data: {"version":1,"conversationId":"conversation","clientMessageId":"client","replayed":false}
                """
            )
        )
        XCTAssertEqual(
            try parser.consume(line: ""),
            .metadata(conversationId: "conversation", clientMessageId: "client", replayed: false)
        )

        XCTAssertNil(try parser.consume(line: "event: delta"))
        XCTAssertNil(try parser.consume(line: "data: {\"version\":1,\"text\":\"Hello\"}"))
        XCTAssertEqual(try parser.consume(line: ""), .delta("Hello"))
    }

    func testWireDoesNotDispatchUnterminatedReceipt() throws {
        var parser = ChatSSEParser()
        let frame = "event: done\r\ndata: {\"version\":1,\"messageId\":\"reply\",\"createdAt\":\"now\",\"replayed\":false}\r\n"
        XCTAssertTrue(try frame.utf8.compactMap { try parser.consume(byte: $0) }.isEmpty)
        XCTAssertNil(try parser.consume(byte: 13))
        XCTAssertEqual(
            try parser.consume(byte: 10),
            .completed(messageId: "reply", createdAt: "now", replayed: false)
        )
    }

    func testWireProducesUnicodeDeltasAndRejectsMalformedPayloads() throws {
        var parser = ChatSSEParser()
        let valid = "event: delta\ndata: {\"version\":1,\"text\":\"Coach 💬\"}\n\n"
        XCTAssertEqual(try valid.utf8.compactMap { try parser.consume(byte: $0) }, [.delta("Coach 💬")])
        for payload in ["not JSON", "{\"version\":2,\"text\":\"Future format\"}"] {
            let invalid = "event: delta\ndata: \(payload)\n\n"
            XCTAssertThrowsError(try invalid.utf8.compactMap { try parser.consume(byte: $0) }) {
                XCTAssertEqual($0 as? ChatServiceError, .invalidResponse)
            }
        }
    }

    func testInterruptedTurnRetriesOnlyWhenItsOriginalIdentityIsNotInHistory() throws {
        let turn = ChatInterruptedTurn(conversationId: "ORIGINAL", clientMessageId: "LOCAL", message: "Question")
        func history(id: String, clientMessageId: String) throws -> ChatConversationSnapshot {
            let data = Data("""
                {"id":"\(id)","title":"Saved","createdAt":"now","updatedAt":"now","expiresAt":"later","messages":[
                  {"id":"saved","role":"user","content":"Question","clientMessageId":"\(clientMessageId)","createdAt":"now"}]}
                """.utf8)
            return try JSONDecoder().decode(ChatConversationSnapshot.self, from: data)
        }

        XCTAssertEqual(turn.reconcile(with: nil), .retry)
        XCTAssertEqual(try turn.reconcile(with: history(id: "original", clientMessageId: "other")), .retry)
        XCTAssertEqual(try turn.reconcile(with: history(id: "original", clientMessageId: "local")), .serverOwnsTurn)
        XCTAssertEqual(try turn.reconcile(with: history(id: "other", clientMessageId: "local")), .anotherConversation)
    }
}
