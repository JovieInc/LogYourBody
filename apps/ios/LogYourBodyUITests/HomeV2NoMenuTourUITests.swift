import XCTest

/// Today without the side menu (LYB-433): every place the menu held is one
/// press from Today, and each one comes back to Today.
final class HomeV2NoMenuTourUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testEmptyAskHasNoInventedAnswerSessionOrHistory() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2PhotoFixture",
            "-lybUITestChatFirstFixture", "-lybUITestSuppressWhatsNew", "-lybUITestDisableBiometricLock"
        ]
        app.forwardActualXCTestContext()
        app.launch()
        assertOnToday(app)
        app.openAskFromToday()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
        let elements = app.descendants(matching: .any)
        XCTAssertTrue(elements["chat_loading_state"].waitForNonExistence(timeout: 8))
        XCTAssertFalse(elements.matching(NSPredicate(format: "label BEGINSWITH %@", "LogYourBody: ")).firstMatch.exists)
        XCTAssertFalse(elements["home_v2_ask_next_session"].exists)
        XCTAssertFalse(elements["home_v2_ask_earlier"].exists)
        XCTAssertFalse(app.buttons["How am I doing?"].exists)
    }

    func testTodayReachesEveryMenuPlaceAndComesBack() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2PhotoFixture", "-lybUITestChatFirstFixture",
            "-lybUITestHomeV2TrainingFixture", "-lybUITestSuppressWhatsNew", "-lybUITestDisableBiometricLock"
        ]
        app.forwardActualXCTestContext()
        app.launch()
        assertOnToday(app)
        XCTAssertFalse(app.descendants(matching: .any)["home_v2_sidebar"].exists, "Today has no side menu")

        visitPhotos(in: app)
        visitEntries(in: app)
        visitProgress(in: app)
        visitAsk(in: app)
        visitTraining(in: app)
        visitSettings(in: app)
        visitHelp(in: app)
    }

    private func visitPhotos(in app: XCUIApplication) {
        let photos = app.buttons["home_v2_photos"]
        XCTAssertEqual(photos.label, "Photos")
        photos.tap()
        XCTAssertTrue(app.staticTexts["home_v2_all_photos"].waitForExistence(timeout: 8), "Photos opens all photos")
        XCTAssertTrue(app.buttons["home_v2_all_photos_cell"].firstMatch.waitForExistence(timeout: 5))
        capture(app, named: "tour-photos")
        app.buttons["home_v2_all_photos_close"].tap()
        assertOnToday(app)
    }

    private func visitEntries(in app: XCUIApplication) {
        let entries = app.buttons["home_v2_calendar"]
        XCTAssertEqual(entries.label, "Entries")
        entries.tap()
        let list = app.descendants(matching: .any)["home_v2_entries"]
        XCTAssertTrue(list.waitForExistence(timeout: 8), "The calendar opens Entries")
        XCTAssertTrue(app.buttons["home_v2_entries_row"].firstMatch.waitForExistence(timeout: 5))
        capture(app, named: "tour-entries")
        app.buttons["home_v2_entries_back"].tap()
        assertOnToday(app)
    }

    private func visitProgress(in app: XCUIApplication) {
        for (target, tab) in [("home_v2_body_fat_graphic", "body_fat"), ("home_v2_weight_summary", "weight")] {
            let press = app.buttons[target]
            reveal(press, in: app)
            press.tap()
            let selected = app.buttons["home_v2_progress_tab_\(tab)"]
            XCTAssertTrue(selected.waitForExistence(timeout: 8), "\(target) opens Progress")
            XCTAssertTrue(selected.isSelected, "Progress opens on the measure that was pressed")
            let back = app.buttons["home_v2_progress_back"]
            XCTAssertEqual(back.label, "Back")
            capture(app, named: "tour-progress-\(tab)")
            back.tap()
            assertOnToday(app)
        }
    }

    private func visitAsk(in app: XCUIApplication) {
        app.openAskFromToday()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8), "Ask opens with the keyboard up")
        XCTAssertTrue(app.buttons["home_v2_ask_search"].isHittable, "Search sits at the top of Ask")
        capture(app, named: "tour-ask")
        app.closeAsk()
        assertOnToday(app)
    }

    private func visitTraining(in app: XCUIApplication) {
        app.openAskFromToday()
        let next = app.descendants(matching: .any)["home_v2_ask_next_session"]
        XCTAssertTrue(next.waitForExistence(timeout: 10), "Ask leads with the next session")
        for words in ["Next session", "Upper body A", "Week 3, five moves"] {
            let shown = next.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
            XCTAssertTrue(shown.exists, "The next session shows \(words)")
        }
        capture(app, named: "tour-training")
        app.buttons["home_v2_ask_start_session"].tap()
        let recovery = app.buttons["launch_hidden_surface_recovery"]
        XCTAssertTrue(recovery.waitForExistence(timeout: 8), "Start opens the session")
        recovery.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 8))
        app.closeAsk()
        assertOnToday(app)
    }

    private func visitSettings(in app: XCUIApplication) {
        XCTAssertEqual(app.buttons["home_v2_profile"].label, "Profile and settings")
        app.openYouPage()
        capture(app, named: "tour-settings")
        app.closeYouPage()
        assertOnToday(app)
    }

    private func visitHelp(in app: XCUIApplication) {
        app.openYouPage()
        let help = app.buttons["home_v2_you_help"]
        reveal(help, in: app)
        help.tap()
        let sheet = app.navigationBars["Report a problem"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 8), "Help and feedback opens")
        capture(app, named: "tour-help")
        // The half-height sheet closes with a tap on the dimmed page above it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 8), "Help and feedback closes back to your page")
        app.closeYouPage()
        assertOnToday(app)
    }

    private func assertOnToday(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let composer = app.buttons["home_v2_composer_field"]
        XCTAssertTrue(composer.waitForExistence(timeout: 30), "Back on Today", file: file, line: line)
        for identifier in ["home_v2_profile", "home_v2_photos", "home_v2_calendar"] {
            XCTAssertTrue(app.buttons[identifier].isHittable, "\(identifier) is one press from Today", file: file, line: line)
        }
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(element.waitForExistence(timeout: 8))
        for _ in 0..<6 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }

    private func capture(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
