//
// HomeV2AskPolicy.swift
// LogYourBody
//
import Foundation

enum HomeV2AskCopy {
    static let title = "Ask"
    static let deleteChat = "Delete chat"
    static let composerPlaceholder = "Ask, or type a number"

    /// The field's placeholder keeps to one line, so the largest text sizes use Today's short words.
    static func placeholder(isAccessibilitySize: Bool) -> String {
        isAccessibilitySize ? HomeV2TodayCopy.shortPlaceholder : composerPlaceholder
    }
    static let proofMarker = "Proof"
    static let close = "Close"
    static let back = "Back"
    static let search = "Search"
    static let searchPrompt = "Search earlier questions"
    static let noMatches = "No earlier question matches"
    static let noQuestions = "No earlier questions yet"
    static let earlier = "Earlier"
    static let nextSession = "Next session"
    static let start = "Start"

    /// "Week 3, five moves" under the next session's title.
    static func sessionDetail(week: Int, moves: Int) -> String {
        let count = moves < numberWords.count ? numberWords[moves] : "\(moves)"
        return "Week \(week), \(count) \(moves == 1 ? "move" : "moves")"
    }

    private static let numberWords = [
        "no", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"
    ]
}

/// What Home v2 hands Ask (LYB-433): a typed number logs as it did on Today.
struct HomeV2AskLogging {
    var system: MeasurementSystem
    var save: (HomeV2TodayPolicy.LogOffer) async -> Bool
}

/// Earlier questions are the person's own saved questions, newest first,
/// once each. Search narrows them; nothing is ever made up to fill the list.
enum HomeV2AskEarlierPolicy {
    struct Question: Equatable, Identifiable {
        let id: String
        let text: String
    }

    static func questions(from messages: [ChatMessage], matching query: String = "") -> [Question] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<String>()
        return messages.reversed().compactMap { message in
            let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard message.role == .user, message.delivery == .complete, !text.isEmpty,
                  seen.insert(text.lowercased()).inserted else { return nil }
            guard needle.isEmpty || text.localizedCaseInsensitiveContains(needle) else { return nil }
            return Question(id: message.id, text: text)
        }
    }
}

/// A reply is prose plus, when the assistant gives one, a proof line that
/// says what is measured and what is estimated (Pencil C4/C5). The proof
/// renders quieter, never hidden.
struct HomeV2AskReply: Equatable {
    let body: String
    let proof: String?

    static func split(_ text: String) -> HomeV2AskReply {
        let paragraphs = text
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard let index = paragraphs.firstIndex(where: isProof) else {
            return HomeV2AskReply(body: text.trimmingCharacters(in: .whitespacesAndNewlines), proof: nil)
        }
        let proof = paragraphs[index...]
            .map { paragraph -> String in
                if paragraph.lowercased() == HomeV2AskCopy.proofMarker.lowercased() { return "" }
                let stripped = paragraph
                    .replacingOccurrences(of: "\(HomeV2AskCopy.proofMarker):", with: "", options: [.caseInsensitive, .anchored])
                return stripped.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        let body = paragraphs[..<index].joined(separator: "\n\n")
        return HomeV2AskReply(body: body, proof: proof.isEmpty ? nil : proof)
    }

    private static func isProof(_ paragraph: String) -> Bool {
        let lowered = paragraph.lowercased()
        return lowered == HomeV2AskCopy.proofMarker.lowercased() || lowered.hasPrefix("\(HomeV2AskCopy.proofMarker.lowercased()):")
    }
}
