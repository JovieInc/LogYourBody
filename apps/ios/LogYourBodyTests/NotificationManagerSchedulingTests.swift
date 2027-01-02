//
// NotificationManagerSchedulingTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

private enum StubNotificationError: Error {
    case requestAuthorizationFailed
    case addFailed
}

/// `UNNotificationSettings` has no public initializer, so a base instance is
/// decoded from an empty keyed archive and the one property
/// `NotificationManager` reads (`authorizationStatus`) is overridden.
private final class StubNotificationSettings: UNNotificationSettings {
    private let stubStatus: UNAuthorizationStatus

    init?(status: UNAuthorizationStatus) {
        stubStatus = status
        let archiver = NSKeyedArchiver(requiringSecureCoding: false)
        archiver.finishEncoding()
        guard let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: archiver.encodedData) else {
            return nil
        }
        super.init(coder: unarchiver)
        unarchiver.finishDecoding()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var authorizationStatus: UNAuthorizationStatus {
        stubStatus
    }
}

/// Records the exact sequence of scheduling calls so tests can assert
/// replace-vs-duplicate semantics, cancellation, and error paths.
private final class FakeNotificationSchedulingClient: NotificationSchedulingClient {
    enum Event: Equatable {
        case notificationSettings
        case requestAuthorization(options: UNAuthorizationOptions)
        case add(identifier: String)
        case removePending(identifiers: [String])
    }

    private(set) var events: [Event] = []
    private(set) var addedRequests: [UNNotificationRequest] = []
    /// What iOS would still have waiting.
    private(set) var pending: [String: UNNotificationRequest] = [:]
    var authorizationStatus: UNAuthorizationStatus = .authorized
    var requestAuthorizationGranted = true
    var requestAuthorizationError: Error?
    var addError: Error?

    func notificationSettings() async -> UNNotificationSettings {
        events.append(.notificationSettings)
        // The archive-decoding path above is deterministic; unwrap is confined
        // to this test fake.
        return StubNotificationSettings(status: authorizationStatus)!
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        events.append(.requestAuthorization(options: options))
        if let requestAuthorizationError {
            throw requestAuthorizationError
        }
        return requestAuthorizationGranted
    }

    func add(_ request: UNNotificationRequest) async throws {
        events.append(.add(identifier: request.identifier))
        if let addError {
            throw addError
        }
        addedRequests.append(request)
        pending[request.identifier] = request
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        events.append(.removePending(identifiers: identifiers))
        identifiers.forEach { pending[$0] = nil }
    }
}

/// Unit tests for `NotificationManager`'s scheduling side (the
/// `NotificationSchedulingClient` seam). `DailyReminderPolicy` value logic is
/// covered by `DailyReminderPolicyTests` and intentionally not repeated here.
@MainActor
final class NotificationManagerSchedulingTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var fake: FakeNotificationSchedulingClient!
    private var manager: NotificationManager!

    /// Every slot a plan can use, and the repeating request earlier versions left behind.
    private let allIdentifiers = NotificationManager.reminderIdentifiers
    private let firstSlot = NotificationManager.reminderIdentifier(slot: 0)
    private let days = DailyReminderPolicy.daysAhead
    /// Jan 2, 2027, 6 AM: before any reminder time used here.
    private var clock = Date()
    private let expectedOptions: UNAuthorizationOptions = [.alert, .badge, .sound]

    override func setUp() {
        super.setUp()
        suiteName = "NotificationManagerSchedulingTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        fake = FakeNotificationSchedulingClient()
        clock = moment(day: 2, hour: 6)
        manager = makeManager()
    }

    private func makeManager() -> NotificationManager {
        NotificationManager(center: fake, defaults: defaults, now: { [unowned self] in clock })
    }

    private func moment(day: Int, hour: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour)) ?? Date()
    }

    private func scheduledDays() -> [Int?] {
        fake.pending.values.compactMap { ($0.trigger as? UNCalendarNotificationTrigger)?.dateComponents }
            .filter { $0.month == 1 }.map(\.day).sorted { ($0 ?? 0) < ($1 ?? 0) }
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        manager = nil
        fake = nil
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testEnableWithGrantedAuthorizationSchedulesAReminderForEachComingDay() async throws {
        let granted = await manager.requestDailyWeighInReminder(hour: 7, minute: 30)

        XCTAssertTrue(granted)
        XCTAssertTrue(manager.isDailyWeighInReminderEnabled)
        XCTAssertEqual(manager.dailyWeighInHour, 7)
        XCTAssertEqual(manager.dailyWeighInMinute, 30)
        XCTAssertEqual(manager.authorizationStatus, .authorized)
        XCTAssertTrue(manager.hasCompletedDailyWeighInPrompt)
        XCTAssertEqual(
            Array(fake.events.prefix(4)),
            [
                .requestAuthorization(options: expectedOptions),
                .notificationSettings,
                .removePending(identifiers: allIdentifiers),
                .add(identifier: firstSlot)
            ]
        )
        XCTAssertEqual(fake.pending.count, days)

        let request = try XCTUnwrap(fake.addedRequests.first)
        XCTAssertEqual(request.content.categoryIdentifier, NotificationReminderKind.dailyWeighIn.rawValue)
        XCTAssertFalse(request.content.title.isEmpty)
        XCTAssertFalse(request.content.body.isEmpty)
        XCTAssertNotNil(request.content.sound)

        let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertEqual(trigger.dateComponents.hour, 7)
        XCTAssertEqual(trigger.dateComponents.minute, 30)
        // One per day, because iOS can't skip a single day of a repeating reminder.
        XCTAssertFalse(trigger.repeats)
        XCTAssertEqual(trigger.dateComponents.day, 2)

        XCTAssertTrue(defaults.bool(forKey: Constants.dailyWeighInReminderEnabledKey))
        XCTAssertEqual(defaults.integer(forKey: Constants.dailyWeighInReminderHourKey), 7)
        XCTAssertEqual(defaults.integer(forKey: Constants.dailyWeighInReminderMinuteKey), 30)
    }

    func testEnableWithDeniedAuthorizationDoesNotScheduleAndDisables() async {
        fake.requestAuthorizationGranted = false
        fake.authorizationStatus = .denied

        let granted = await manager.requestDailyWeighInReminder(hour: 7, minute: 30)

        XCTAssertFalse(granted)
        XCTAssertFalse(manager.isDailyWeighInReminderEnabled)
        XCTAssertEqual(manager.authorizationStatus, .denied)
        // Asking counts as completing the prompt even when the user declines.
        XCTAssertTrue(manager.hasCompletedDailyWeighInPrompt)
        XCTAssertEqual(
            fake.events,
            [
                .requestAuthorization(options: expectedOptions),
                .notificationSettings
            ]
        )
        XCTAssertFalse(defaults.bool(forKey: Constants.dailyWeighInReminderEnabledKey))
    }

    func testEnableWhenAuthorizationRequestThrowsDisablesAndReturnsFalse() async {
        fake.requestAuthorizationError = StubNotificationError.requestAuthorizationFailed

        let granted = await manager.requestDailyWeighInReminder(hour: 7, minute: 30)

        XCTAssertFalse(granted)
        XCTAssertFalse(manager.isDailyWeighInReminderEnabled)
        XCTAssertTrue(fake.addedRequests.isEmpty)
        XCTAssertFalse(fake.events.contains(.add(identifier: firstSlot)))
        XCTAssertFalse(defaults.bool(forKey: Constants.dailyWeighInReminderEnabledKey))
    }

    func testSchedulingFailureDisablesReminderAndReturnsFalse() async {
        fake.addError = StubNotificationError.addFailed

        let granted = await manager.requestDailyWeighInReminder(hour: 7, minute: 30)

        XCTAssertFalse(granted)
        XCTAssertFalse(manager.isDailyWeighInReminderEnabled)
        XCTAssertTrue(fake.addedRequests.isEmpty)
        // The stale pending request was cleared before the failed add, so
        // nothing half-scheduled lingers after the error.
        XCTAssertEqual(
            fake.events,
            [
                .requestAuthorization(options: expectedOptions),
                .notificationSettings,
                .removePending(identifiers: allIdentifiers),
                .add(identifier: firstSlot),
                .removePending(identifiers: allIdentifiers)
            ]
        )
        XCTAssertFalse(defaults.bool(forKey: Constants.dailyWeighInReminderEnabledKey))
    }

    func testDisableCancelsPendingRequestWithoutScheduling() async {
        let result = await manager.setDailyWeighInReminderEnabled(false)

        XCTAssertTrue(result)
        XCTAssertFalse(manager.isDailyWeighInReminderEnabled)
        XCTAssertTrue(manager.hasCompletedDailyWeighInPrompt)
        XCTAssertEqual(fake.events, [.removePending(identifiers: allIdentifiers)])
        XCTAssertFalse(defaults.bool(forKey: Constants.dailyWeighInReminderEnabledKey))
    }

    func testReschedulingReplacesExistingRequest() async throws {
        _ = await manager.requestDailyWeighInReminder(hour: 7, minute: 30)
        let newTime = try XCTUnwrap(Calendar.current.date(from: DateComponents(hour: 21, minute: 15)))

        await manager.updateDailyWeighInReminderTime(to: newTime)

        XCTAssertEqual(manager.dailyWeighInHour, 21)
        XCTAssertEqual(manager.dailyWeighInMinute, 15)
        // The new plan replaces the old one instead of stacking duplicates.
        XCTAssertEqual(fake.events.filter { $0 == .removePending(identifiers: allIdentifiers) }.count, 2)
        XCTAssertEqual(fake.pending.count, days)

        let latest = try XCTUnwrap(fake.addedRequests.last)
        let trigger = try XCTUnwrap(latest.trigger as? UNCalendarNotificationTrigger)
        XCTAssertEqual(trigger.dateComponents.hour, 21)
        XCTAssertEqual(trigger.dateComponents.minute, 15)
        XCTAssertEqual(defaults.integer(forKey: Constants.dailyWeighInReminderHourKey), 21)
        XCTAssertEqual(defaults.integer(forKey: Constants.dailyWeighInReminderMinuteKey), 15)
    }

    func testTimeUpdateWhileDisabledPersistsTimeWithoutScheduling() async throws {
        let newTime = try XCTUnwrap(Calendar.current.date(from: DateComponents(hour: 6, minute: 45)))

        await manager.updateDailyWeighInReminderTime(to: newTime)

        XCTAssertFalse(manager.isDailyWeighInReminderEnabled)
        XCTAssertEqual(manager.dailyWeighInHour, 6)
        XCTAssertEqual(manager.dailyWeighInMinute, 45)
        XCTAssertTrue(fake.events.isEmpty)
        XCTAssertEqual(defaults.integer(forKey: Constants.dailyWeighInReminderHourKey), 6)
        XCTAssertEqual(defaults.integer(forKey: Constants.dailyWeighInReminderMinuteKey), 45)
    }

    func testRefreshAuthorizationStatusDisablesEnabledReminderWhenDenied() async {
        defaults.set(true, forKey: Constants.dailyWeighInReminderEnabledKey)
        manager = makeManager()
        XCTAssertTrue(manager.isDailyWeighInReminderEnabled)
        fake.authorizationStatus = .denied

        await manager.refreshAuthorizationStatus()

        XCTAssertEqual(manager.authorizationStatus, .denied)
        XCTAssertFalse(manager.isDailyWeighInReminderEnabled)
        XCTAssertFalse(defaults.bool(forKey: Constants.dailyWeighInReminderEnabledKey))
    }

    func testRefreshAuthorizationStatusKeepsEnabledReminderWhenAuthorized() async {
        defaults.set(true, forKey: Constants.dailyWeighInReminderEnabledKey)
        manager = makeManager()
        fake.authorizationStatus = .authorized

        await manager.refreshAuthorizationStatus()

        XCTAssertEqual(manager.authorizationStatus, .authorized)
        XCTAssertTrue(manager.isDailyWeighInReminderEnabled)
        XCTAssertTrue(defaults.bool(forKey: Constants.dailyWeighInReminderEnabledKey))
    }

    func testRequestNormalizesOutOfRangeTimeBeforeScheduling() async throws {
        let granted = await manager.requestDailyWeighInReminder(hour: 25, minute: 90)

        XCTAssertTrue(granted)
        XCTAssertEqual(manager.dailyWeighInHour, 23)
        XCTAssertEqual(manager.dailyWeighInMinute, 59)
        let request = try XCTUnwrap(fake.addedRequests.first)
        let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertEqual(trigger.dateComponents.hour, 23)
        XCTAssertEqual(trigger.dateComponents.minute, 59)
        XCTAssertEqual(defaults.integer(forKey: Constants.dailyWeighInReminderHourKey), 23)
        XCTAssertEqual(defaults.integer(forKey: Constants.dailyWeighInReminderMinuteKey), 59)
    }

    func testSkipPromptDisablesReminderWithoutSchedulerCalls() {
        manager.skipDailyWeighInPrompt()

        XCTAssertFalse(manager.isDailyWeighInReminderEnabled)
        XCTAssertTrue(manager.hasCompletedDailyWeighInPrompt)
        XCTAssertTrue(fake.events.isEmpty)
    }

    func testEnabledReminderStatePersistsAcrossManagerInstances() async {
        _ = await manager.requestDailyWeighInReminder(hour: 8, minute: 5)

        let reloaded = NotificationManager(center: fake, defaults: defaults)

        XCTAssertTrue(reloaded.isDailyWeighInReminderEnabled)
        XCTAssertEqual(reloaded.dailyWeighInHour, 8)
        XCTAssertEqual(reloaded.dailyWeighInMinute, 5)
        XCTAssertTrue(reloaded.hasCompletedDailyWeighInPrompt)
    }

    func testAWeighInDropsOnlyTodaysReminder() async {
        _ = await manager.requestDailyWeighInReminder(hour: 7, minute: 30)
        XCTAssertEqual(scheduledDays().first, 2)

        manager.recordWeighInLogged(on: clock)
        await manager.refreshDailyWeighInSchedule()

        XCTAssertEqual(scheduledDays().first, 3)
        XCTAssertEqual(fake.pending.count, days)
    }

    func testAScalesWeighInCountsButDoesNotUnlockTheOffer() async {
        _ = await manager.requestDailyWeighInReminder(hour: 7, minute: 30)

        manager.recordImportedWeighIn(on: clock)
        await manager.refreshDailyWeighInSchedule()

        XCTAssertEqual(scheduledDays().first, 3)
        XCTAssertFalse(manager.hasLoggedFirstWeighIn)
    }

    func testAnOlderWeighInKeepsTodaysReminder() async {
        _ = await manager.requestDailyWeighInReminder(hour: 7, minute: 30)

        manager.recordWeighInLogged(on: moment(day: 1, hour: 20))
        await manager.refreshDailyWeighInSchedule()

        XCTAssertEqual(scheduledDays().first, 2)
    }

    func testOpeningTheAppKeepsTheComingDaysSet() async {
        _ = await manager.requestDailyWeighInReminder(hour: 7, minute: 30)
        manager.recordWeighInLogged(on: clock)
        await manager.refreshDailyWeighInSchedule()
        let settled = fake.events.count
        await manager.refreshDailyWeighInSchedule()
        XCTAssertEqual(fake.events.count, settled, "Nothing to set again on the same day")

        clock = moment(day: 9, hour: 12)
        await makeManager().refreshDailyWeighInSchedule()

        XCTAssertEqual(scheduledDays().first, 10, "Today's time has passed")
        XCTAssertEqual(fake.pending.count, days)
    }
}
