//
// IPadColumnUITests.swift
// LogYourBodyUITests
//
import XCTest

/// On a wide iPad every main screen keeps to a centered column, upright and sideways.
final class IPadColumnUITests: XCTestCase {
    private let home = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture"]
    private let page: CGFloat = 600
    private let form: CGFloat = 480

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Requires an iPad simulator")
        continueAfterFailure = true
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    func testTodayKeepsItsColumn() {
        check("today", within: page, arguments: home) { $0.buttons["home_v2_composer_field"] }
    }

    func testProgressKeepsItsColumn() {
        check("progress", within: page, arguments: home) { app in
            self.press(app.buttons["home_v2_body_fat_graphic"])
            return app.scrollViews["home_v2_progress_scroll"]
        }
    }

    func testYourPageKeepsItsColumn() {
        check("your-page", within: page, arguments: home) { app in
            self.press(app.homeHeaderButton)
            return app.descendants(matching: .any)["settings_profile_name_row"].firstMatch
        }
    }

    func testAskKeepsItsColumn() {
        check("ask", within: page, arguments: home + ["-lybUITestChatFirstFixture"]) { app in
            self.press(app.buttons["home_v2_composer_field"])
            return app.descendants(matching: .any)["chat_composer_shell"].firstMatch
        }
    }

    func testCheckInKeepsItsColumn() {
        check("check-in", within: form, arguments: home) { app in
            self.press(app.buttons["home_v2_log_weight"])
            return app.checkInValue()
        }
    }

    func testSignInKeepsItsColumn() {
        check("sign-in", within: form, arguments: ["-lybUITestSignedOutFixture"]) { $0.buttons["continueWithAppleButton"] }
    }

    private func press(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "\(element)")
        element.tap()
    }

    /// Opens the screen fresh each way up, because a simulator booted without a display can ignore a turn mid-run.
    private func check(
        _ name: String, within width: CGFloat, arguments: [String], reach: (XCUIApplication) -> XCUIElement
    ) {
        for (orientation, suffix) in [(UIDeviceOrientation.portrait, "upright"), (.landscapeLeft, "sideways")] {
            let app = XCUIApplication()
            app.launchArguments = arguments + ["-lybUITestSuppressWhatsNew"]
                + (orientation == .portrait ? [] : ["-lybUITestSideways"])
            XCUIDevice.shared.orientation = orientation
            app.launch()
            XCTAssertTrue(turn(app, to: orientation), "\(name) \(suffix)")
            let element = reach(app)
            XCTAssertTrue(element.waitForExistence(timeout: 20), "\(name) \(suffix)")
            XCTAssertLessThanOrEqual(element.frame.width, width + 1, "\(name) \(suffix)")
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "\(name)-\(suffix)"
            picture.lifetime = .keepAlways
            add(picture)
        }
    }

    private func turn(_ app: XCUIApplication, to orientation: UIDeviceOrientation) -> Bool {
        let window = app.windows.firstMatch
        let isSideways = orientation == .landscapeLeft
        for attempt in 0..<3 {
            let turned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                (window.frame.width > window.frame.height) == isSideways
            }, object: window)
            if XCTWaiter.wait(for: [turned], timeout: 8) == .completed { return true }
            if attempt == 0 {
                // The home screen has to take the turn before an app can follow it.
                XCUIDevice.shared.press(.home)
                XCUIDevice.shared.orientation = .portrait
                XCUIDevice.shared.orientation = orientation
                app.activate()
            } else if isSideways {
                XCUIDevice.shared.orientation = .landscapeRight
            }
        }
        return false
    }
}
