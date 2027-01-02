//
// HomeV2TodayComposerTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

/// The composer saves a plain number only on send, keeps it after a failed
/// save, and hands everything else to Ask.
@MainActor
final class HomeV2TodayComposerTests: XCTestCase {
    private let offer = HomeV2TodayPolicy.LogOffer(kilograms: 82.1, displayValue: "181.0", unit: "lb")

    func testANumberTypedThenSentThenUndone() async {
        let model = HomeV2TodayComposerModel(text: "181")
        guard case .save(let typed) = model.route(system: .imperial) else {
            return XCTFail("A plain weight must offer to log, not go to Ask")
        }
        XCTAssertEqual(typed.sentence, "Logs 181.0 lb for today")
        XCTAssertEqual(prompt(model, logged: nil), .offer(typed))

        var writes: [Double] = []
        let saved = await model.save(typed) { offer in
            writes.append(offer.kilograms)
            return true
        }
        XCTAssertTrue(saved)
        XCTAssertEqual(writes.count, 1, "Send writes exactly once")
        XCTAssertEqual(model.text, "")
        XCTAssertFalse(model.saveFailed)

        let receipt = HomeV2LoggedEntry(
            metricId: "m", userId: "u", date: Date(), previousMetric: nil, valueText: "181.0", unit: "lb"
        ).confirmationText
        XCTAssertEqual(prompt(model, logged: receipt), .saved(receipt))

        // Undo returns Today to the ask once the receipt is gone.
        XCTAssertEqual(prompt(model, logged: nil, asks: true), .nothingToday)
    }

    func testAFailedSaveKeepsTheNumberThenRetrySaves() async {
        let model = HomeV2TodayComposerModel(text: "181.0")
        guard case .save(let typed) = model.route(system: .imperial) else { return XCTFail("Expected a log offer") }
        let failed = await model.save(typed) { _ in false }
        XCTAssertFalse(failed)
        XCTAssertEqual(model.text, "181.0", "The number is still here after a failed save")
        XCTAssertTrue(model.saveFailed)
        XCTAssertEqual(prompt(model, logged: nil), .failed(typed))
        XCTAssertEqual(HomeV2TodayCopy.notSaved(typed), "181.0 lb isn’t saved yet")

        let retried = await model.save(typed) { _ in true }
        XCTAssertTrue(retried)
        XCTAssertEqual(model.text, "")
        XCTAssertFalse(model.saveFailed)
    }

    func testEditingAfterAFailureReturnsToTheOffer() async {
        let model = HomeV2TodayComposerModel(text: "181.0")
        await model.save(offer) { _ in false }
        model.text = "182.0"
        XCTAssertFalse(model.saveFailed)
        guard case .offer = prompt(model, logged: nil) else { return XCTFail("A new number is a new offer") }
    }

    func testAnythingElseGoesToAsk() {
        let model = HomeV2TodayComposerModel(text: "  how is my week?  ")
        XCTAssertEqual(model.route(system: .imperial), .ask("how is my week?"))
        XCTAssertEqual(model.takeQuestion(), "how is my week?")
        XCTAssertEqual(model.text, "")
        XCTAssertEqual(HomeV2TodayComposerModel(text: "   ").route(system: .imperial), .ignore)
        XCTAssertEqual(HomeV2TodayComposerModel(text: "181 lb").route(system: .imperial), .ask("181 lb"))
    }

    func testPromptOrderPutsTheTypedNumberAndClashFirst() {
        typealias Policy = HomeV2TodayComposerPolicy
        XCTAssertEqual(Policy.prompt(offer: nil, saveFailed: false, logged: nil, hasClash: true,
                                     isHealthOff: true, asksForCheckIn: true), .clash)
        XCTAssertEqual(Policy.prompt(offer: offer, saveFailed: false, logged: "Saved", hasClash: true,
                                     isHealthOff: true, asksForCheckIn: true), .offer(offer))
        XCTAssertEqual(Policy.prompt(offer: nil, saveFailed: false, logged: nil, hasClash: false,
                                     isHealthOff: true, asksForCheckIn: true), .healthOff)
        XCTAssertEqual(Policy.prompt(offer: nil, saveFailed: true, logged: nil, hasClash: false,
                                     isHealthOff: false, asksForCheckIn: false), .none)
        XCTAssertEqual(Policy.prompt(offer: nil, saveFailed: false, logged: nil, hasClash: false,
                                     isHealthOff: false, asksForCheckIn: false), .none)
        XCTAssertEqual(Policy.prompt(offer: nil, saveFailed: false, logged: "Saved", hasClash: false, isHealthOff: true,
                                     asksForCheckIn: false, offerLine: .ask(.reminder)), .setUp(.ask(.reminder)))
        XCTAssertEqual(Policy.prompt(offer: nil, saveFailed: false, logged: nil, hasClash: true, isHealthOff: false,
                                     asksForCheckIn: false, offerLine: .ask(.reminder)), .clash)
    }

    func testPlaceholdersFollowTheState() {
        typealias Policy = HomeV2TodayComposerPolicy
        XCTAssertEqual(Policy.placeholder(isOffline: false, isBrandNew: true, isAccessibilitySize: false), "Type your weight")
        XCTAssertEqual(Policy.placeholder(isOffline: true, isBrandNew: false, isAccessibilitySize: false), "Type a number")
        XCTAssertEqual(Policy.placeholder(isOffline: false, isBrandNew: false, isAccessibilitySize: true), "Ask, or type")
        XCTAssertEqual(Policy.placeholder(isOffline: false, isBrandNew: false, isAccessibilitySize: false),
                       "Ask, or type a number")
        for offline in [false, true] {
            for brandNew in [false, true] {
                let short = Policy.placeholder(isOffline: offline, isBrandNew: brandNew, isAccessibilitySize: true)
                XCTAssertTrue(["Ask, or type", "Type a number", "Type your weight"].contains(short), short)
            }
        }
    }

    func testASecondSendWhileSavingIsIgnored() async {
        let model = HomeV2TodayComposerModel(text: "181")
        let gate = AsyncStream<Void>.makeStream()
        let first = Task {
            await model.save(self.offer) { _ in
                for await _ in gate.stream { break }
                return true
            }
        }
        for _ in 0..<100 where !model.isSaving { await Task.yield() }
        XCTAssertTrue(model.isSaving)
        XCTAssertEqual(model.route(system: .imperial), .ignore)
        let second = await model.save(offer) { _ in true }
        XCTAssertFalse(second)
        gate.continuation.yield()
        gate.continuation.finish()
        let firstResult = await first.value
        XCTAssertTrue(firstResult)
    }

    private func prompt(_ model: HomeV2TodayComposerModel, logged: String?, asks: Bool = false) -> HomeV2TodayPrompt {
        HomeV2TodayComposerPolicy.prompt(
            offer: model.offer(system: .imperial), saveFailed: model.saveFailed, logged: model.text.isEmpty ? logged : nil,
            hasClash: false, isHealthOff: false, asksForCheckIn: asks
        )
    }
}
