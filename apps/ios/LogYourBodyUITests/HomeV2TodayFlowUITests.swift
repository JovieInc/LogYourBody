import XCTest

/// The approved Today flows (LYB-433): when Today asks, typing a number,
/// saving, undoing, a failed save and two readings for one time. Pressing
/// Today's composer opens Ask, where a typed number is still offered and saved.
final class HomeV2TodayFlowUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testNothingSyncedAsksForACheckInThatOpensLogging() {
        let app = launch(["-lybUITestHomeV2NoTodayFixture"])
        let ask = app.staticTexts["home_v2_checkin_ask_text"]
        XCTAssertTrue(ask.waitForExistence(timeout: 30))
        XCTAssertEqual(ask.label, "Nothing from today yet")
        capture(app, named: "today-ask")
        app.buttons["home_v2_ask_log_weight"].tap()
        XCTAssertTrue(app.staticTexts["home_v2_log_sheet"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.checkInTab("weight").isSelected, "Log weight opens the check-in on weight")
    }

    func testStepsAloneRemoveTheAsk() {
        let app = launch(["-lybUITestHomeV2TodayStepsOnlyFixture"])
        XCTAssertTrue(app.buttons["home_v2_composer_field"].waitForExistence(timeout: 30))
        let steps = app.buttons["home_v2_steps_summary"]
        XCTAssertTrue(steps.waitForExistence(timeout: 10))
        XCTAssertTrue(steps.label.contains("812"), steps.label)
        XCTAssertFalse(app.staticTexts["home_v2_checkin_ask_text"].exists, "Any arrival today, steps included, removes the ask")
        capture(app, named: "today-steps-only")
    }

    func testTypedNumberIsOfferedSavedAndUndone() {
        let app = launch(["-lybUITestHomeV2NoTodayFixture"])
        XCTAssertTrue(app.staticTexts["home_v2_checkin_ask_text"].waitForExistence(timeout: 30))
        type("182.4", in: app)
        let offer = app.staticTexts["home_v2_log_offer_text"]
        XCTAssertTrue(offer.waitForExistence(timeout: 5))
        XCTAssertEqual(offer.label, "Logs 182.4 lb for today")
        XCTAssertFalse(app.staticTexts["home_v2_checkin_ask_text"].exists, "The typed number replaces the ask")
        capture(app, named: "today-typed")

        app.buttons["chat_send_button"].tap()
        let logged = app.staticTexts["home_v2_logged_sentence"]
        XCTAssertTrue(logged.waitForExistence(timeout: 8), "Saving closes Ask to Today's receipt")
        XCTAssertTrue(logged.label.contains("182.4 lb"), logged.label)
        app.openAskFromToday()
        let field = app.textFields["chat_composer"]
        let cleared = field.value as? String ?? ""
        XCTAssertTrue(cleared.isEmpty || cleared == field.placeholderValue, "Sending clears the composer: \(cleared)")
        XCTAssertFalse(app.staticTexts["home_v2_log_offer_text"].exists)
        app.closeAsk()
        let weight = app.buttons["home_v2_weight_summary"]
        XCTAssertTrue(weight.waitForExistence(timeout: 8))
        XCTAssertTrue(weight.label.contains("182.4"), weight.label)
        capture(app, named: "today-logged")

        app.buttons["home_v2_undo"].tap()
        XCTAssertTrue(logged.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["home_v2_checkin_ask_text"].waitForExistence(timeout: 8), "Undo restores the day as it was")
        XCTAssertFalse(app.buttons["home_v2_weight_summary"].label.contains("182.4"))
    }

    func testFailedSaveKeepsTheNumberAndTryAgainSavesIt() {
        let app = launch(["-lybUITestHomeV2NoTodayFixture", "-lybUITestFailFirstWeightSave"])
        XCTAssertTrue(app.staticTexts["home_v2_checkin_ask_text"].waitForExistence(timeout: 30))
        type("182.4", in: app)
        app.buttons["chat_send_button"].tap()
        let failed = app.staticTexts["home_v2_save_failed_text"]
        XCTAssertTrue(failed.waitForExistence(timeout: 8))
        XCTAssertEqual(failed.label, "Not saved yet. Your number is still here.")
        XCTAssertEqual(app.textFields["chat_composer"].value as? String, "182.4", "A failed save keeps Ask open")
        capture(app, named: "today-save-failed")

        app.buttons["home_v2_retry_save"].tap()
        let logged = app.staticTexts["home_v2_logged_sentence"]
        XCTAssertTrue(logged.waitForExistence(timeout: 8))
        XCTAssertTrue(logged.label.contains("182.4 lb"), logged.label)
        XCTAssertFalse(failed.exists)
    }

    func testTwoReadingsForOneTimeAskWhichToKeep() {
        let app = launch(["-lybUITestHomeV2ClashFixture"])
        let clash = app.descendants(matching: .any)["home_v2_clash"]
        XCTAssertTrue(clash.waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["home_v2_clash_title"].label.hasPrefix("Two weights at"))
        let typed = app.buttons["home_v2_clash_keep_ui_test_full_dashboard_metric_0"]
        let imported = app.buttons["home_v2_clash_keep_ui_test_full_dashboard_metric_clash"]
        XCTAssertTrue(typed.exists && imported.exists, "Each reading has its own Keep; Today never picks")
        XCTAssertTrue(typed.label.contains("181.0"), typed.label)
        XCTAssertTrue(imported.label.contains("183.6"), imported.label)
        capture(app, named: "today-clash")

        typed.tap()
        XCTAssertTrue(clash.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.buttons["home_v2_weight_summary"].label.contains("181.0"))
        XCTAssertTrue(app.descendants(matching: .any)["home_v2_body_fat_graphic"].label.contains("15.8"),
                      "Keeping the typed reading keeps its body fat")
    }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture", "-lybUITestSuppressWhatsNew"
        ] + extra
        app.launch()
        return app
    }

    private func type(_ text: String, in app: XCUIApplication) {
        app.openAskFromToday()
        let field = app.textFields["chat_composer"]
        field.tap()
        field.typeText(text)
    }

    private func capture(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
