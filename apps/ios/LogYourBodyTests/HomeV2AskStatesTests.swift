//
// HomeV2AskStatesTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

final class HomeV2AskStatesTests: XCTestCase {
    private func next(
        _ message: String?, failed: Bool = false, access: ChatHistoryAccess = .ready
    ) -> HomeV2AskRecovery? {
        .next(hasFailedTurn: failed, access: access, presentation: ChatRecoveryPresentation(message: message))
    }

    func testEachProblemOffersTheOneStepThatFixesIt() {
        XCTAssertEqual(next(HomeV2AskCopy.noAnswer, failed: true), .retry)
        XCTAssertEqual(next(HomeV2AskCopy.notLoaded, access: .reloadRequired), .reload)
        XCTAssertEqual(next(ChatServiceError.authenticationExpired.errorDescription), .signIn)
        XCTAssertEqual(next(VoiceCaptureError.microphoneDenied.askMessage), .openSettings)
        XCTAssertEqual(next(VoiceCaptureError.speechDenied.askMessage), .openSettings)
        XCTAssertNil(next(HomeV2AskCopy.tooLong), "Shortening it is the fix, and only the person can")
    }

    func testAnAnswerStillOnItsWayIsCheckedAndNeverResent() {
        var presentation = ChatRecoveryPresentation()
        presentation.restore(ChatHistoryRecovery(
            message: "How am I doing?", clientMessageId: "client-1", status: "pending", retryable: false
        ))
        XCTAssertEqual(
            HomeV2AskRecovery.next(hasFailedTurn: false, access: .reloadRequired, presentation: presentation), .checkAgain
        )
        XCTAssertEqual(HomeV2AskRecovery.checkAgain.identifier, "chat_reload_button")
    }

    func testProblemsStayShortEnoughToSitBesideTheirButton() {
        let lines = [
            ChatServiceError.offline.errorDescription, ChatServiceError.authenticationExpired.errorDescription,
            HomeV2AskCopy.notLoaded, HomeV2AskCopy.noAnswer, HomeV2AskCopy.stopped, HomeV2AskCopy.notSent,
            HomeV2AskCopy.microphoneOff, HomeV2AskCopy.speechOff
        ]
        for line in lines {
            let line = line ?? ""
            XCTAssertFalse(line.isEmpty)
            XCTAssertLessThanOrEqual(line.count, 32, line)
            XCTAssertFalse(line.hasSuffix("."), line)
        }
    }

    func testASearchPicksOutTheMatchingWordsWhateverTheirCase() {
        let text = "Is Creatine worth it?"
        let styled = HomeV2AskQuestionText.styled(text, match: "creatine")
        XCTAssertEqual(String(styled.characters), text)
        let strong = styled.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
        XCTAssertEqual(strong.map { String(styled[$0.range].characters) }, ["Creatine"])
        XCTAssertTrue(HomeV2AskQuestionText.styled(text, match: "").runs.allSatisfy { $0.inlinePresentationIntent == nil })
        XCTAssertTrue(HomeV2AskQuestionText.styled(text, match: "sleep").runs.allSatisfy { $0.inlinePresentationIntent == nil })
    }

    func testEarlierQuestionsKeepTheDayTheyWereAsked() {
        let asked = Date(timeIntervalSince1970: 1_700_000_000)
        let questions = HomeV2AskEarlierPolicy.questions(from: [
            ChatMessage(id: "1", role: .user, text: "Am I losing muscle?", askedAt: asked),
            ChatMessage(id: "2", role: .assistant, text: "No.")
        ])
        XCTAssertEqual(questions.map(\.date), [asked])
    }

    func testASlowPressOnThePlusLeavesTheMenuUpForATap() {
        var selector = LoggingSelectorPrototypeState()

        selector.beginDragSelection()
        XCTAssertNil(selector.finishDragSelection(over: nil))
        selector.keepOpenForTap()
        XCTAssertEqual(selector.phase, .tapSelection)
        XCTAssertEqual(selector.selectFromTap(.weight), .weight)
    }
}
