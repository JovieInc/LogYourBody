//
// HomeV2TodayOffersTests.swift
// LogYourBodyTests
//
import UserNotifications
import XCTest
@testable import LogYourBody

@MainActor
final class HomeV2TodayOffersTests: XCTestCase {
    private var defaults = UserDefaults.standard
    private var suite = ""

    override func setUp() async throws {
        suite = "offers-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private func time(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: hour, minute: minute)) ?? Date()
    }

    private func picked(_ weighIns: [Date], fallback: Date? = nil) -> String {
        let date = HomeV2OfferPolicy.reminderTime(weighIns: weighIns, fallback: fallback ?? time(7, 0))
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? -1, parts.minute ?? -1)
    }

    func testOneOfferADayInOrderAndNotForever() {
        typealias Policy = HomeV2OfferPolicy
        let both: [HomeV2Offer] = [.reminder, .actionButton]
        XCTAssertEqual(Policy.next(wanted: both, shownDays: [:], lastShownDay: nil, today: "a"), .reminder)
        XCTAssertNil(Policy.next(wanted: both, shownDays: [.reminder: 1], lastShownDay: "a", today: "a"))
        XCTAssertEqual(Policy.next(wanted: both, shownDays: [.reminder: 2], lastShownDay: "a", today: "b"), .actionButton)
        XCTAssertNil(
            Policy.next(wanted: both, shownDays: [.reminder: 2, .actionButton: 2], lastShownDay: "b", today: "c")
        )
        XCTAssertNil(Policy.next(wanted: [], shownDays: [:], lastShownDay: nil, today: "a"))
    }

    func testAnAnsweredOfferIsNotAskedAgain() {
        let record = HomeV2OfferRecord(defaults: defaults)
        record.shown(.reminder, on: "2027-01-02")
        XCTAssertEqual(record.shownDays[.reminder], 1)
        XCTAssertEqual(record.lastShownDay, "2027-01-02")
        record.answered(.reminder)
        XCTAssertNil(HomeV2OfferPolicy.next(
            wanted: [.reminder], shownDays: record.shownDays, lastShownDay: record.lastShownDay, today: "2027-01-03"
        ))
    }

    func testTheReminderStartsHalfAnHourAfterTheUsualWeighIn() {
        XCTAssertEqual(picked([time(6, 58), time(7, 2), time(21, 0)]), "07:45", "One late evening doesn't move it")
        XCTAssertEqual(picked([time(7, 0)]), "07:30")
        XCTAssertEqual(picked([time(23, 50)]), "23:45", "Never past midnight")
        XCTAssertEqual(picked([], fallback: time(7, 0)), "07:00")
    }

    func testAWeighInBringsOneOfferAndNotNowSaysWhereItIs() async {
        let model = HomeV2OfferModel(record: HomeV2OfferRecord(defaults: defaults)) { [.actionButton] }
        XCTAssertNil(model.line, "Nothing is offered before a weigh-in")
        await model.weighInSaved(pause: .zero)
        XCTAssertEqual(model.line, .ask(.actionButton))
        model.decline(.ask(.actionButton))
        XCTAssertEqual(model.line, .later(.actionButton))
        XCTAssertEqual(model.line?.title, "It’s on your page")

        let next = HomeV2OfferModel(record: HomeV2OfferRecord(defaults: defaults)) { [.actionButton] }
        await next.weighInSaved(pause: .zero)
        XCTAssertNil(next.line, "Answered once, never asked again")
    }

    func testShowMeOpensThePage() async {
        let model = HomeV2OfferModel(record: HomeV2OfferRecord(defaults: defaults)) { [.actionButton] }
        await model.weighInSaved(pause: .zero)
        model.accept(.ask(.actionButton))
        XCTAssertNil(model.line)
        XCTAssertEqual(model.page, .actionButton)
    }

    // MARK: - Apple Health, with a stand-in for the real one

    private func health(
        answers: HealthKitConnectFollowUp = .startSync, before: Int = 0, after: Int = 0, finishes: Bool = true
    ) -> HomeV2HealthConnection {
        var counts = [before, after]
        return HomeV2HealthConnection(
            ask: { answers }, bringIn: { finishes }, weighIns: { counts.isEmpty ? after : counts.removeFirst() }
        )
    }

    func testConnectingCountsWhatCameIn() async {
        var said: [String] = []
        let added = await health(before: 2, after: 216).connect { said.append("reading") }
        XCTAssertEqual(added, .added(214))
        XCTAssertEqual(said, ["reading"])
        let nothing = await health().connect {}
        XCTAssertEqual(nothing, .nothing)
        let stopped = await health(finishes: false).connect {}
        XCTAssertEqual(stopped, .failed)
        let unread = await health(answers: .showInconclusiveRead).connect { XCTFail("Nothing to read yet") }
        XCTAssertEqual(unread, .nothing)
        let closed = await health(answers: .showRequestFailure).connect { XCTFail("Nothing to read yet") }
        XCTAssertEqual(closed, .failed)
    }

    private func answered(_ health: HomeV2HealthConnection) async -> HomeV2OfferModel {
        let model = HomeV2OfferModel(record: HomeV2OfferRecord(defaults: defaults), health: health) { [.appleHealth] }
        await model.weighInSaved(pause: .zero)
        XCTAssertEqual(model.line, .ask(.appleHealth))
        model.accept(.ask(.appleHealth))
        for _ in 0..<50 where model.line == .ask(.appleHealth) || model.line == .readingHealth {
            try? await Task.sleep(for: .milliseconds(20))
        }
        return model
    }

    func testAppleHealthSaysHowManyCameAndThenGoes() async {
        let model = await answered(health(after: 1))
        XCTAssertEqual(model.line, .healthOn(1))
        XCTAssertEqual(model.line?.detail, "1 weigh-in added")
        model.leftApp()
        XCTAssertNil(model.line, "Gone at the next open")
    }

    func testNothingFromAppleHealthOpensThePageThatSaysWhatToDo() async {
        let model = await answered(health())
        XCTAssertEqual(model.page, .appleHealth)
        XCTAssertNil(model.line)
    }

    func testAppleHealthIsQuietOnlyWhenAHabitStopped() {
        typealias WeighIn = HomeV2HealthQuiet.WeighIn
        let now = time(9, 0)
        func day(_ ago: Int, health: Bool = true) -> WeighIn {
            WeighIn(date: Calendar.current.date(byAdding: .day, value: -ago, to: now) ?? now, isFromHealth: health)
        }
        let habit = [day(14), day(15), day(17)]
        XCTAssertEqual(HomeV2HealthQuiet(weighIns: habit, now: now).stopped, day(14).date)
        XCTAssertNil(HomeV2HealthQuiet(weighIns: habit + [day(3)], now: now).stopped, "Three days isn't quiet")
        XCTAssertNil(HomeV2HealthQuiet(weighIns: habit + [day(2, health: false)], now: now).stopped, "They type it now")
        XCTAssertNil(HomeV2HealthQuiet(weighIns: [day(14)], now: now).stopped, "One reading isn't a habit")
        XCTAssertEqual(HomeV2HealthQuiet(weighIns: [day(14)], now: now).last, day(14).date)
        XCTAssertNil(HomeV2HealthQuiet(weighIns: [], now: now).last)
        let today = HomeV2HealthQuiet(weighIns: [WeighIn(date: Date(), isFromHealth: true)], now: Date())
        XCTAssertNil(today.since(isHealthOff: true), "Never quiet since today")
    }

    func testNotNowSettlesOneQuietStretch() {
        let model = HomeV2OfferModel(record: HomeV2OfferRecord(defaults: defaults), health: health()) { [] }
        XCTAssertEqual(model.stillQuiet(since: time(8, 0)), time(8, 0))
        model.decline(.healthQuiet(time(8, 0)))
        XCTAssertNil(model.stillQuiet(since: time(8, 0)))
        let later = time(8, 0).addingTimeInterval(86_400 * 30)
        XCTAssertEqual(model.stillQuiet(since: later), later, "A new quiet stretch asks again")
    }

    func testAReminderTapOpensTheNumberBoxAndNothingElseDoes() {
        let kind = NotificationReminderKind.dailyWeighIn.rawValue
        XCTAssertTrue(WeighInRoute.opensNumberBox(category: kind, action: UNNotificationDefaultActionIdentifier))
        XCTAssertFalse(WeighInRoute.opensNumberBox(category: kind, action: UNNotificationDismissActionIdentifier))
        XCTAssertFalse(WeighInRoute.opensNumberBox(category: "other", action: UNNotificationDefaultActionIdentifier))

        let route = WeighInRoute()
        XCTAssertNil(route.consume())
        route.open()
        XCTAssertEqual(route.consume().flatMap(LogYourBodyDeepLink.destination), .entry(tab: 0))
        XCTAssertNil(route.consume(), "Opened once")
    }

    func testStepsPutTheWordsToTapInWhite() {
        let text = HomeV2NumberedSteps.highlighted(HomeV2ActionButtonCopy.steps[2])
        XCTAssertEqual(String(text.characters), "Pick LogYourBody, then Log Weight")
        let marked = text.runs.filter { $0.foregroundColor != nil }.map { String(text[$0.range].characters) }
        XCTAssertEqual(marked, ["LogYourBody", "Log Weight"])
    }

    func testTheShortcutNamesTheUnitAndQuestionsANumberFarOff() {
        XCTAssertEqual(WeighInShortcutCopy.question(.pounds), "What’s your weight in lb?")
        XCTAssertEqual(WeighInShortcutCopy.question(.kilograms), "What’s your weight in kg?")
        let last = 181.4 * BodyMetricLoggingService.poundsToKilograms
        XCTAssertTrue(WeighInShortcutPolicy.isFarOff(118, unit: .pounds, lastKilograms: last))
        XCTAssertFalse(WeighInShortcutPolicy.isFarOff(178, unit: .pounds, lastKilograms: last))
        XCTAssertTrue(WeighInShortcutPolicy.isFarOff(181.4, unit: .kilograms, lastKilograms: last), "Pounds typed as kilograms")
        XCTAssertEqual(
            WeighInShortcutCopy.farOff(118, unit: .pounds, lastKilograms: last),
            "Log 118.0 lb? Your last weigh-in was 181.4 lb."
        )
    }

    func testOnlyAFailedSaveOffersToOpenTheApp() {
        XCTAssertTrue(WeighInShortcutPolicy.isFailedSave(CocoaError(.fileWriteUnknown)))
        XCTAssertFalse(WeighInShortcutPolicy.isFailedSave(BodyMetricLoggingError.notAuthenticated))
        XCTAssertFalse(WeighInShortcutPolicy.isFailedSave(ValidationError.invalidWeight("Too high")))
        XCTAssertFalse(WeighInShortcutPolicy.isFailedSave(CancellationError()))
    }
}
