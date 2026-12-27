//
// HomeV2SettingsPolicyTests.swift
// LogYourBodyTests
//
import XCTest
import UIKit
@testable import LogYourBody

final class HomeV2SettingsPolicyTests: XCTestCase {
    func testPlanTextReadsTheProductIdentifier() {
        XCTAssertEqual(HomeV2SettingsCopy.planText(isSubscribed: false, productIdentifier: "lyb_pro_annual"), "Free")
        XCTAssertEqual(HomeV2SettingsCopy.planText(isSubscribed: true, productIdentifier: "lyb_pro_annual"), "Pro, annual")
        XCTAssertEqual(HomeV2SettingsCopy.planText(isSubscribed: true, productIdentifier: "lyb_pro_monthly"), "Pro, monthly")
        XCTAssertEqual(HomeV2SettingsCopy.planText(isSubscribed: true, productIdentifier: nil), "Pro")
    }

    func testUnitTextsFollowTheMeasurementSystem() {
        XCTAssertEqual(HomeV2SettingsCopy.unitsText(.imperial), "lb, %")
        XCTAssertEqual(HomeV2SettingsCopy.unitsText(.metric), "kg, %")
        XCTAssertEqual(HomeV2SettingsCopy.heightUnitText(.imperial), "ft, in")
        XCTAssertEqual(HomeV2SettingsCopy.heightUnitText(.metric), "cm")
        XCTAssertEqual(HomeV2SettingsCopy.circumferenceUnitText(.imperial), "in")
        XCTAssertEqual(
            HomeV2SettingsCopy.renews(on: "Mar 12, 2027", price: "$69.99 a year"),
            "Renews Mar 12, 2027 for $69.99 a year"
        )
        XCTAssertEqual(HomeV2SettingsCopy.renews(on: "Mar 12, 2027", price: nil), "Renews Mar 12, 2027")
    }

    func testEveryWayInFromTodayHasATitle() {
        XCTAssertEqual(HomeV2PartsCopy.profileAndSettings, "Profile and settings")
        XCTAssertEqual(HomeV2TodayCopy.photos, "Photos")
        XCTAssertEqual(HomeV2TodayCopy.entries, "Entries")
        for hint in [HomeV2TodayCopy.profileHint, HomeV2TodayCopy.photosHint, HomeV2TodayCopy.calendarHint,
                     HomeV2PartsCopy.opensAsk, HomeV2TodayCopy.opensProgress] {
            XCTAssertFalse(hint.isEmpty)
        }
        XCTAssertEqual(HomeV2SettingsRoute.allRoutes.count, 8)
    }

    /// Home v2 has no drawer (LYB-433): a tap-sized movement never becomes
    /// navigation, and no swipe on Today opens a menu.
    func testTodaySwipesNeverSwallowATapOrOpenAMenu() {
        for translationX in [-4.0, 4.0, -90.0] {
            let destination = HomeChatChromePolicy.swipeDestination(
                translationX: translationX, translationY: 2, startX: 30,
                isOnStats: false, isChatExpanded: false, hasMenu: false
            )
            XCTAssertNotEqual(destination, .menu, "Home v2 has no menu to open")
            if abs(translationX) < 10 { XCTAssertEqual(destination, .none, "A tap stays a tap") }
        }
    }
}
