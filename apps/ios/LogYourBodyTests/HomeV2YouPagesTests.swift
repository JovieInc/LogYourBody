//
// HomeV2YouPagesTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

@MainActor
final class HomeV2YouPagesTests: XCTestCase {
    private struct Refused: Error {}

    // MARK: Goals

    func testAGoalSaysHowFarItIsInItsOwnUnit() {
        XCTAssertEqual(HomeV2GoalPolicy.comparison(175, today: 181, kind: .weight, system: .imperial), "6 lb less than today")
        XCTAssertEqual(
            HomeV2GoalPolicy.comparison(12, today: 15.5, kind: .bodyFat, system: .metric), "3.5 points less than today"
        )
        XCTAssertEqual(HomeV2GoalPolicy.comparison(23, today: 22, kind: .ffmi, system: .metric), "1 more than today")
        XCTAssertEqual(HomeV2GoalPolicy.comparison(181, today: 181, kind: .weight, system: .imperial), "The same as today")
        XCTAssertNil(HomeV2GoalPolicy.comparison(175, today: nil, kind: .weight, system: .imperial))
        XCTAssertEqual(HomeV2GoalPolicy.remaining(175, today: 181, kind: .weight, system: .imperial), "6 lb to go")
        XCTAssertEqual(HomeV2GoalPolicy.remaining(14.5, today: 15.5, kind: .bodyFat, system: .metric), "1 point to go")
        XCTAssertEqual(HomeV2GoalPolicy.remaining(175, today: 175, kind: .weight, system: .imperial), HomeV2GoalCopy.there)
    }

    func testAGoalOutOfRangeCantBeSavedAndSaysTheRange() {
        for kind in HomeV2GoalKind.allCases {
            for system in [MeasurementSystem.imperial, .metric] {
                let range = kind.range(system)
                XCTAssertNotNil(HomeV2GoalPolicy.value("\(Int(range.lowerBound.rounded(.up)))", for: kind, system: system))
                XCTAssertNil(HomeV2GoalPolicy.value("999999", for: kind, system: system), kind.rawValue)
                XCTAssertNil(HomeV2GoalPolicy.value("", for: kind, system: system))
                XCTAssertTrue(HomeV2GoalPolicy.rangeText(kind, system: system).contains("goals go from"))
            }
        }
    }

    // MARK: Healthy range

    func testTheRangeChoiceSurvivesBeingStored() {
        for choice in HealthyRangeChoice.allCases {
            XCTAssertEqual(HealthyRangeChoice(stored: choice.stored), choice)
        }
        XCTAssertNil(HealthyRangeChoice(stored: nil))
        XCTAssertNil(HealthyRangeChoice(stored: ""))
        XCTAssertEqual(HealthyRangeChoice.noRange.rowText, "None")
        XCTAssertFalse(HealthyRangeChoice.noRange.stored.isEmpty, "The account can't store an empty one")
    }

    // MARK: Connections

    func testHealthStartsFromWhatThisDeviceCanDo() {
        XCTAssertEqual(HomeV2HealthState.start(isAvailable: false, isAuthorized: true, syncEnabled: true), .unavailable)
        XCTAssertEqual(HomeV2HealthState.start(isAvailable: true, isAuthorized: true, syncEnabled: true), .on)
        XCTAssertEqual(HomeV2HealthState.start(isAvailable: true, isAuthorized: true, syncEnabled: false), .off)
        XCTAssertEqual(HomeV2HealthState.unavailable.detail, "Only on iPhone")
    }

    func testAReadThatStopsSaysSoAndOneThatBringsNothingOpensThePage() async {
        let stopped = HomeV2ConnectionsStore(
            health: .off, connection: HomeV2HealthConnection(ask: { .startSync }, bringIn: { false }, weighIns: { 0 })
        )
        let opensAfterStop = await stopped.connect()
        XCTAssertFalse(opensAfterStop)
        XCTAssertEqual(stopped.health, .incomplete)

        let empty = HomeV2ConnectionsStore(
            health: .off, connection: HomeV2HealthConnection(ask: { .startSync }, bringIn: { true }, weighIns: { 0 })
        )
        let opensAfterNothing = await empty.connect()
        XCTAssertTrue(opensAfterNothing)
    }

    func testScansAreCountedWithTheLastOnesDay() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .current
        let day = Date(timeIntervalSince1970: 1_797_465_600)
        let locale = Locale(identifier: "en_US")
        XCTAssertEqual(HomeV2ConnectionsCopy.scans(0, last: day), "No scans yet")
        XCTAssertEqual(HomeV2ConnectionsCopy.scans(1, last: nil), "1 scan")
        XCTAssertEqual(HomeV2ConnectionsCopy.scans(2, last: day, calendar: utc, locale: locale), "2 scans, last on Dec 17")
    }

    // MARK: Devices

    func testDevicesAreNamedFromTheirBrowserString() {
        XCTAssertEqual(SignedInDeviceName.name(userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X)"), "iPhone")
        XCTAssertEqual(SignedInDeviceName.name(userAgent: "Mozilla/5.0 (iPad; CPU OS 26_0 like Mac OS X)"), "iPad")
        XCTAssertEqual(SignedInDeviceName.name(userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"), "Mac or iPad")
        XCTAssertEqual(SignedInDeviceName.name(userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64)"), "Windows PC")
        XCTAssertEqual(SignedInDeviceName.name(userAgent: nil), SignedInDeviceName.unknown)
        XCTAssertEqual(DevicesCopy.signOutTitle(SignedInDeviceName.unknown), "Sign out the other device?")
        XCTAssertNil(DevicesCopy.lastUsed(.distantPast), "An unknown day is left out")
    }

    func testSigningOutADeviceTakesItOffTheListAndAFailureKeepsIt() async {
        let here = session("here", isCurrent: true)
        let pad = session("iPad Air", isCurrent: false)
        var refuses = true
        let store = DevicesStore(
            load: { SignedInDevices(sessions: [here, pad], isComplete: true) },
            signOut: { _ in if refuses { throw Refused() } }
        )
        await store.refresh()
        store.ask(about: pad)
        await store.signOutLeaving()
        XCTAssertTrue(store.hasFailed)
        XCTAssertEqual(ids(store), ["here", "iPad Air"])

        refuses = false
        await store.signOutLeaving()
        XCTAssertEqual(ids(store), ["here"])
        XCTAssertNil(store.leaving)
        XCTAssertEqual(store.note, "iPad Air is signed out")
    }

    func testAListThatDoesntLoadIsNotAnEmptyOne() async {
        let store = DevicesStore(load: { throw Refused() }, signOut: { _ in })
        await store.refresh()
        guard case .failed = store.state else { return XCTFail("A failed load must say so") }
    }

    private func ids(_ store: DevicesStore) -> [String] {
        guard case .loaded(let devices) = store.state else { return [] }
        return devices.sessions.map(\.id)
    }

    private func session(_ name: String, isCurrent: Bool) -> SessionInfo {
        SessionInfo(
            id: name, deviceName: name, deviceType: "iPhone", location: "", ipAddress: "",
            lastActiveAt: Date(), createdAt: Date(), isCurrentSession: isCurrent
        )
    }
}
