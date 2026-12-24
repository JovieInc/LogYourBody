//
// HomeV2AskPolicyTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

final class HomeV2AskPolicyTests: XCTestCase {
    func testAReplyWithoutAProofIsAllBody() {
        let reply = HomeV2AskReply.split("Nine weeks so far, losing 0.6% a week.\n\nCuts past 12 weeks tend to stall.")
        XCTAssertEqual(reply.body, "Nine weeks so far, losing 0.6% a week.\n\nCuts past 12 weeks tend to stall.")
        XCTAssertNil(reply.proof)
    }

    func testAProofParagraphSplitsOffAndKeepsItsWords() {
        let text = "Nine weeks so far.\n\nProof: Weight is measured, from Apple Health. Body fat is estimated."
        let reply = HomeV2AskReply.split(text)
        XCTAssertEqual(reply.body, "Nine weeks so far.")
        XCTAssertEqual(reply.proof, "Weight is measured, from Apple Health. Body fat is estimated.")

        let headed = HomeV2AskReply.split("Body.\n\nproof\n\nWeight is measured.\n\nLean mass is estimated.")
        XCTAssertEqual(headed.body, "Body.")
        XCTAssertEqual(headed.proof, "Weight is measured.\n\nLean mass is estimated.")
    }

    func testAnEmptyProofDoesNotCount() {
        let reply = HomeV2AskReply.split("Body.\n\nProof:")
        XCTAssertEqual(reply.body, "Body.")
        XCTAssertNil(reply.proof)
    }

    func testEarlierListsOnlyThePersonsOwnSavedQuestionsNewestFirst() {
        let messages = [
            ChatMessage(id: "a1", role: .assistant, text: "Ask me anything about your trend."),
            ChatMessage(id: "q1", role: .user, text: "Am I losing fat or muscle?"),
            ChatMessage(id: "r1", role: .assistant, text: "Mostly fat."),
            ChatMessage(id: "q2", role: .user, text: "Why did my weight jump?"),
            ChatMessage(id: "q3", role: .user, text: "  am i losing fat or MUSCLE?  "),
            ChatMessage(id: "q4", role: .user, text: "Compare my last two scans", delivery: .failed),
            ChatMessage(id: "q5", role: .user, text: "   ")
        ]
        let questions = HomeV2AskEarlierPolicy.questions(from: messages)
        XCTAssertEqual(questions.map(\.id), ["q3", "q2"], "Newest first, once each, saved questions only")
        XCTAssertEqual(questions.first?.text, "am i losing fat or MUSCLE?")
        XCTAssertTrue(HomeV2AskEarlierPolicy.questions(from: []).isEmpty, "No history means no Earlier, never samples")
        XCTAssertTrue(HomeV2AskEarlierPolicy.questions(from: [messages[0], messages[2]]).isEmpty)
    }

    func testSearchNarrowsEarlierQuestions() {
        let messages = [
            ChatMessage(id: "q1", role: .user, text: "Am I losing fat or muscle?"),
            ChatMessage(id: "q2", role: .user, text: "Why did my weight jump?")
        ]
        XCTAssertEqual(HomeV2AskEarlierPolicy.questions(from: messages, matching: "WEIGHT").map(\.id), ["q2"])
        XCTAssertEqual(HomeV2AskEarlierPolicy.questions(from: messages, matching: "  ").map(\.id), ["q2", "q1"])
        XCTAssertTrue(HomeV2AskEarlierPolicy.questions(from: messages, matching: "sleep").isEmpty)
    }

    func testNextSessionDetailReadsAsDrawn() {
        XCTAssertEqual(HomeV2AskCopy.sessionDetail(week: 3, moves: 5), "Week 3, five moves")
        XCTAssertEqual(HomeV2AskCopy.sessionDetail(week: 1, moves: 1), "Week 1, one move")
        XCTAssertEqual(HomeV2AskCopy.sessionDetail(week: 12, moves: 14), "Week 12, 14 moves")
    }

    func testAskOffersToLogATypedNumber() {
        XCTAssertEqual(HomeV2AskCopy.composerPlaceholder, "Ask, or type a number")
        XCTAssertEqual(HomeV2AskCopy.placeholder(isAccessibilitySize: false), "Ask, or type a number")
        XCTAssertEqual(HomeV2AskCopy.placeholder(isAccessibilitySize: true), "Ask, or type",
                       "The one-line placeholder is never cut off at the largest text sizes")
        XCTAssertNotNil(HomeV2TodayPolicy.logOffer(for: "181.4", system: .imperial, locale: Locale(identifier: "en_US")))
        XCTAssertNil(HomeV2TodayPolicy.logOffer(for: "how is my week?", system: .imperial))
    }
}
