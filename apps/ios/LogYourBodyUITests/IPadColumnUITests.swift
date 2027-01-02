//
// IPadColumnUITests.swift
// LogYourBodyUITests
//
import XCTest

/// On a wide iPad every main screen keeps to a centered column, upright and sideways.
final class IPadColumnUITests: XCTestCase {
    private let home = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture", "-lybCaptureReadings"]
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
        let app = open(home)
        check(app.buttons["home_v2_composer_field"], within: page, named: "today", in: app)
    }

    func testProgressKeepsItsColumn() {
        let app = open(home)
        press(app.buttons["home_v2_body_fat_graphic"])
        check(app.scrollViews["home_v2_progress_scroll"], within: page, named: "progress", in: app)
    }

    func testYourPageKeepsItsColumn() {
        let app = open(home)
        press(app.homeHeaderButton)
        check(app.descendants(matching: .any)["settings_profile_name_row"].firstMatch, within: page, named: "your-page", in: app)
    }

    func testAskKeepsItsColumn() {
        let app = open(home + ["-lybUITestChatFirstFixture"])
        press(app.buttons["home_v2_composer_field"])
        check(app.descendants(matching: .any)["chat_composer_shell"].firstMatch, within: page, named: "ask", in: app)
    }

    func testCheckInKeepsItsColumn() {
        let app = open(home)
        press(app.buttons["home_v2_log_weight"])
        check(app.checkInValue(), within: form, named: "check-in", in: app)
    }

    func testSignInKeepsItsColumn() {
        let app = open(["-lybUITestSignedOutFixture"])
        check(app.buttons["continueWithAppleButton"], within: form, named: "sign-in", in: app)
    }

    private func open(_ arguments: [String]) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = arguments + ["-lybUITestSuppressWhatsNew"]
        app.launch()
        return app
    }

    private func press(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "\(element)")
        element.tap()
    }

    private func check(_ element: XCUIElement, within width: CGFloat, named name: String, in app: XCUIApplication) {
        let window = app.windows.firstMatch
        for (orientation, suffix) in [(UIDeviceOrientation.portrait, "upright"), (.landscapeLeft, "sideways")] {
            XCUIDevice.shared.orientation = orientation
            let isSideways = orientation == .landscapeLeft
            let turned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                (window.frame.width > window.frame.height) == isSideways
            }, object: window)
            XCTAssertEqual(XCTWaiter.wait(for: [turned], timeout: 10), .completed, "\(name) \(suffix)")
            XCTAssertTrue(element.waitForExistence(timeout: 20), "\(name) \(suffix)")
            XCTAssertLessThanOrEqual(element.frame.width, width + 1, "\(name) \(suffix)")
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "\(name)-\(suffix)"
            picture.lifetime = .keepAlways
            add(picture)
        }
    }
}
