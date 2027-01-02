import XCTest

extension LogYourBodyUITests {
    func testDailyReminderIsOfferedAfterTheFirstLoggedWeighInNotBeforeToday() throws {
        let app = XCUIApplication()
        launch(app, with: [
            "-lybUITestPhotoTimelineHUDFixture",
            "-lybUITestHomeV2Fixture",
            "-lybUITestDailyReminderPromptFixture", "-lybUITestBeforeFirstWeighIn"
        ])

        XCTAssertTrue(
            app.buttons["home_v2_body_fat_graphic"].waitForExistence(timeout: 45),
            "A new subscriber lands on Today"
        )
        let logWeight = app.buttons["home_v2_log_weight"]
        XCTAssertTrue(logWeight.waitForExistence(timeout: 15))
        let offer = app.descendants(matching: .any)["home_v2_offer"]
        XCTAssertFalse(offer.exists, "No reminder ask before a weigh-in")

        logWeight.tap()
        XCTAssertTrue(app.descendants(matching: .any)["home_v2_log_sheet"].waitForExistence(timeout: 8))
        app.selectCheckInTab("weight")
        app.stepCheckInWeightUp()
        app.buttons["home_v2_log_sheet_save"].tap()

        XCTAssertTrue(
            offer.waitForExistence(timeout: 15),
            "The first logged weigh-in is when a reminder has a job"
        )
        attachScreenshot(named: "daily-reminder-after-first-weigh-in", from: app)
        let accept = app.buttons["home_v2_offer_accept"]
        XCTAssertTrue(accept.waitForExistence(timeout: 3))
        accept.tap()
        XCTAssertTrue(app.buttons["daily_reminder_enable_button"].waitForExistence(timeout: 8))
        app.buttons["daily_reminder_skip_button"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["home_v2_offer_words"].waitForExistence(timeout: 5),
            "Closing says where to turn it on later"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["home_v2_logged_sentence"].waitForExistence(timeout: 15),
            "The saved line and its Undo come back"
        )
    }
    func testYourPageSwitchFlipsWhenItIsTapped() throws {
        let app = XCUIApplication()
        launch(app, with: ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture"])
        app.openYouPage()
        let toggle = app.switches["home_v2_you_remove_from_photos"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        for _ in 0..<5 where !toggle.isHittable { app.swipeUp() }
        let before = try XCTUnwrap(toggle.value as? String)
        for expected in [before == "1" ? "0" : "1", before] {
            toggle.tap()
            let flipped = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: toggle)
            XCTAssertEqual(XCTWaiter.wait(for: [flipped], timeout: 5), .completed, "A tap flips the switch")
        }
    }
}
