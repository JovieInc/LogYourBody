import Foundation

enum ChatStreamEvent: Equatable, Sendable {
    case metadata(conversationId: String, clientMessageId: String, replayed: Bool)
    case delta(String)
    case completed(messageId: String, createdAt: String, replayed: Bool)
    case failure(code: String, message: String, retryable: Bool)

    var isTerminal: Bool {
        switch self {
        case .completed, .failure: return true
        case .metadata, .delta: return false
        }
    }
}

@MainActor
enum ChatTurnExecutor {
    static func run(
        accessToken: () async -> String?,
        makeStream: (String) -> AsyncThrowingStream<ChatStreamEvent, Error>,
        isCurrent: () -> Bool,
        receive: (ChatStreamEvent) throws -> Void
    ) async throws {
        func requireCurrent() throws {
            try Task.checkCancellation()
            guard isCurrent() else { throw CancellationError() }
        }
        try requireCurrent()
        let token = await accessToken()
        try requireCurrent()
        guard let token else { throw ChatServiceError.authenticationExpired }
        do {
            var metadataReplay: Bool?
            var hasReply = false
            for try await event in makeStream(token) {
                try requireCurrent()
                switch event {
                case .metadata(let conversationId, let clientMessageId, let replayed):
                    guard metadataReplay == nil, !conversationId.isEmpty, !clientMessageId.isEmpty else {
                        throw ChatServiceError.invalidResponse
                    }
                    metadataReplay = replayed
                case .delta(let text):
                    guard metadataReplay != nil else { throw ChatServiceError.invalidResponse }
                    hasReply = hasReply || text.contains { !$0.isWhitespace }
                case .completed(let messageId, let createdAt, let replayed):
                    guard metadataReplay == replayed, hasReply, !messageId.isEmpty, !createdAt.isEmpty else {
                        throw ChatServiceError.invalidResponse
                    }
                    try receive(event)
                    return
                case .failure(_, let message, let retryable):
                    throw ChatServiceError.server(message: message, retryable: retryable)
                }
                try receive(event)
            }
            throw ChatServiceError.invalidResponse
        } catch {
            try requireCurrent()
            throw error
        }
    }
}

struct ChatSSEParser {
    private var eventName = ""
    private var dataLines: [String] = []
    private var lineBytes: [UInt8] = []
    private var frameSize = 0

    mutating func consume(byte: UInt8) throws -> ChatStreamEvent? {
        frameSize += 1
        guard frameSize <= 128_000 else { throw ChatServiceError.invalidResponse }
        guard byte == 10 else {
            lineBytes.append(byte)
            return nil
        }
        if lineBytes.last == 13 { lineBytes.removeLast() }
        guard let line = String(bytes: lineBytes, encoding: .utf8) else {
            throw ChatServiceError.invalidResponse
        }
        lineBytes.removeAll(keepingCapacity: true)
        return try consume(line: line)
    }

    mutating func consume(line: String) throws -> ChatStreamEvent? {
        if line.hasPrefix("event:") {
            guard eventName.isEmpty else { throw ChatServiceError.invalidResponse }
            eventName = String(line.dropFirst("event:".count)).trimmingCharacters(in: .whitespaces)
            return nil
        }
        if line.hasPrefix("data:") {
            dataLines.append(String(line.dropFirst("data:".count)).trimmingCharacters(in: .whitespaces))
            return nil
        }
        guard line.isEmpty else { return nil }
        defer {
            eventName = ""
            dataLines = []
            frameSize = 0
        }
        guard !eventName.isEmpty else { return nil }
        let payload = Data(dataLines.joined(separator: "\n").utf8)
        let decoder = JSONDecoder()

        switch eventName {
        case "meta":
            let value = try decode(MetadataPayload.self, from: payload, using: decoder)
            return .metadata(
                conversationId: value.conversationId,
                clientMessageId: value.clientMessageId,
                replayed: value.replayed
            )
        case "delta":
            let value = try decode(DeltaPayload.self, from: payload, using: decoder)
            return .delta(value.text)
        case "done":
            let value = try decode(DonePayload.self, from: payload, using: decoder)
            return .completed(messageId: value.messageId, createdAt: value.createdAt, replayed: value.replayed)
        case "error":
            let value = try decode(ErrorEventPayload.self, from: payload, using: decoder)
            return .failure(code: value.code, message: value.message, retryable: value.retryable)
        default:
            return nil
        }
    }

    private func decode<T: ChatSSEPayload>(_ type: T.Type, from data: Data, using decoder: JSONDecoder) throws -> T {
        guard let value = try? decoder.decode(type, from: data), value.version == ChatAPIContract.protocolVersion else {
            throw ChatServiceError.invalidResponse
        }
        return value
    }
}

private protocol ChatSSEPayload: Decodable {
    var version: Int { get }
}

private struct MetadataPayload: ChatSSEPayload {
    let version: Int
    let conversationId: String
    let clientMessageId: String
    let replayed: Bool
}

private struct DeltaPayload: ChatSSEPayload {
    let version: Int
    let text: String
}

private struct DonePayload: ChatSSEPayload {
    let version: Int
    let messageId: String
    let createdAt: String
    let replayed: Bool
}

private struct ErrorEventPayload: ChatSSEPayload {
    let version: Int
    let code: String
    let message: String
    let retryable: Bool
}
