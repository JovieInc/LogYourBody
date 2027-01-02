import XCTest

final class HomeV2ShareRecoveryUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testOfflineWeightSaveFailureRetriesWithoutChangingTheDraft() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
            "-lybUITestHomeV2OfflineFixture", "-lybUITestFailFirstWeightSave",
            "-lybUITestSuppressWhatsNew", "-lybUITestDisableBiometricLock"
        ]
        app.forwardActualXCTestContext()
        app.launch()

        let logWeight = app.buttons["home_v2_log_weight"]
        XCTAssertTrue(logWeight.waitForExistence(timeout: 30))
        logWeight.tap()
        XCTAssertTrue(app.staticTexts["home_v2_log_sheet"].waitForExistence(timeout: 8))
        app.selectCheckInTab("weight")
        let draft = app.stepCheckInWeightUp()
        let save = app.buttons["home_v2_log_sheet_save"]
        save.tap()

        let receipt = app.descendants(matching: .any)["home_v2_logged_sentence"]
        let failure = app.staticTexts["Not saved yet. Your number is still here."]
        XCTAssertTrue(failure.waitForExistence(timeout: 5), "A failed save says so in place of the line")
        XCTAssertFalse(app.alerts.firstMatch.exists, "A failed save never interrupts with an alert")
        XCTAssertFalse(receipt.exists)
        capture(app, named: "weight-save-failed")
        XCTAssertEqual(app.checkInText(), draft, "The number is still here")
        XCTAssertEqual(save.label, "Try again")
        XCTAssertTrue(save.isEnabled, "The same valid draft can be saved again")
        save.tap()

        XCTAssertTrue(receipt.waitForExistence(timeout: 10))
        XCTAssertTrue(receipt.label.contains(draft))
        XCTAssertTrue(app.buttons["home_v2_undo"].exists)
        capture(app, named: "weight-save-retried")
    }

    func testLaunchJourneyAtLargestTextKeepsMenuAndOutcomeEditorReachable() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestLaunchJourneyFixture",
            "-lybUITestSuppressWhatsNew", "-lybUITestDisableBiometricLock",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ]
        app.forwardActualXCTestContext()
        app.launch()
        let directive = app.descendants(matching: .any)["launch_directive_timeline"]
        XCTAssertTrue(directive.waitForExistence(timeout: 30))
        XCTAssertLessThanOrEqual(directive.frame.height, 161)
        let menu = app.homeHeaderButton
        XCTAssertTrue(menu.isHittable)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(menu.frame))
        let scroll = app.scrollViews["launch_directive_scroll"]
        XCTAssertTrue(scroll.exists, "Large text must scroll without consuming the home")
        let next = app.buttons["launch_next_action"]
        for _ in 0..<8 {
            if next.isHittable && scroll.frame.contains(next.frame) { break }
            scroll.swipeUp()
        }
        XCTAssertTrue(next.isHittable)
        XCTAssertTrue(scroll.frame.contains(next.frame))
        next.tap()
        XCTAssertTrue(app.textFields["launch_outcome_date"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["launch_outcome_save"].exists)
        capture(app, named: "launch-journey-largest-text-outcome-editor")
    }

    func testSinglePhotoToolsSayWhatIsMissingAndReturnToViewer() {
        let app = launch(fixture: "-lybUITestHomeV2SinglePhotoFixture")
        for tool in ["compare", "share"] {
            openTool(tool, in: app)
            let words = app.descendants(matching: .any)["home_v2_photos_needed"]
            XCTAssertTrue(words.waitForExistence(timeout: 8))
            XCTAssertTrue(words.label.contains("One more to \(tool)"))
            XCTAssertTrue(app.buttons["home_v2_photos_needed_add"].isHittable, "The way to fix it is right there")
            capture(app, named: "single-photo-\(tool)")
            app.buttons["home_v2_photos_needed_back"].tap()
            XCTAssertTrue(app.buttons["home_v2_viewer_tools"].waitForExistence(timeout: 8))
        }
    }

    func testMissingSharePhotoOffersAnotherTryAndClosesInsteadOfWaitingForever() {
        let app = launch(fixture: "-lybUITestHomeV2ShareMissingPhotoFixture")
        openTool("share", in: app)
        let retry = app.buttons["home_v2_share_retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 15), "A failed load must say so and offer another try")
        XCTAssertTrue(app.staticTexts["One photo didn’t load"].exists)
        XCTAssertFalse(app.buttons["home_v2_share_action"].isHittable)
        capture(app, named: "share-photo-load-failed")
        retry.tap()
        let another = app.buttons["home_v2_share_pick_another"]
        XCTAssertTrue(another.waitForExistence(timeout: 15), "A repeated failure must end the same way")
        another.tap()
        XCTAssertTrue(app.staticTexts["home_v2_all_photos"].waitForExistence(timeout: 8), "Picking another opens the photos")
        capture(app, named: "share-pick-another")
    }

    func testShareCropsFacesFromTheStartAndKeepsEveryChoice() {
        let app = launch()
        openTool("share", in: app)
        let share = app.buttons["home_v2_share_action"]
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: share)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 20), .completed)
        let card = app.descendants(matching: .any)["home_v2_share_card"]
        XCTAssertTrue((card.value as? String ?? "").contains("Faces left out"), "Faces come off unless they say otherwise")
        XCTAssertTrue(app.frame.contains(card.frame))
        capture(app, named: "share-card")
        app.switches["home_v2_share_crop"].tap()
        XCTAssertTrue((card.value as? String ?? "").contains("Faces may show"))
        app.switches["home_v2_share_show_numbers"].tap()
        XCTAssertFalse((card.value as? String ?? "").contains("lb"), "No number on the card once they turn it off")
        app.switches["home_v2_share_show_dates"].tap()
        XCTAssertFalse((card.value as? String ?? "").contains("Before "))
        XCTAssertTrue(share.isEnabled)
        capture(app, named: "share-card-everything-off")
    }

    func testSinglePhotoPageIsReachableAtLargestText() {
        let app = launch(fixture: "-lybUITestHomeV2SinglePhotoFixture", largestText: true)
        openTool("compare", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["home_v2_photos_needed"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["home_v2_photos_needed_add"].isHittable)
        let back = app.buttons["home_v2_photos_needed_back"]
        XCTAssertTrue(back.isHittable)
        XCTAssertTrue(app.frame.contains(back.frame))
        capture(app, named: "single-photo-largest-text")
        back.tap()
        XCTAssertTrue(app.buttons["home_v2_viewer_tools"].waitForExistence(timeout: 8))
    }

    func testShareChoicesAreReachableAtLargestText() {
        let app = launch(largestText: true)
        openTool("share", in: app)
        let share = app.buttons["home_v2_share_action"]
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: share)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 20), .completed)
        let card = app.descendants(matching: .any)["home_v2_share_card"]
        let summary = card.value as? String ?? ""
        XCTAssertTrue(summary.contains("Before ") && summary.contains("after "))
        XCTAssertTrue(summary.contains("lb"), "VoiceOver must read the change that the card shows")
        let scroll = app.scrollViews["home_v2_share_scroll"]
        for identifier in ["home_v2_share_show_numbers", "home_v2_share_show_dates", "home_v2_share_crop"] {
            let option = app.switches[identifier]
            for _ in 0..<4 where !option.isHittable { scroll.swipeUp() }
            XCTAssertTrue(option.isHittable, "Every choice must stay reachable at large text sizes")
            XCTAssertTrue(app.frame.contains(option.frame))
        }
        XCTAssertTrue(share.isHittable)
        XCTAssertTrue(app.frame.contains(share.frame))
        XCTAssertTrue(app.buttons["home_v2_share_cancel"].isHittable)
        capture(app, named: "share-largest-text")
    }

    func testBodyScoreShareCardAtLargestTextStaysWholeAndExportStaysReachable() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestPhaseInsightFixture",
            "-lybUITestGlp1WeeklyCheckInFixture", "-lybUITestSuppressWhatsNew",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ]
        app.launch()

        let shareButton = app.descendants(matching: .any)["body_score_hero_share_button"]
        XCTAssertTrue(shareButton.waitForExistence(timeout: 30))
        var attempts = 0
        while !shareButton.isHittable, attempts < 8 {
            app.swipeUp()
            attempts += 1
        }
        XCTAssertTrue(shareButton.isHittable, "Share must stay reachable at the largest text size")
        shareButton.tap()

        let sheet = app.descendants(matching: .any)["body_score_share_sheet"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        let close = app.buttons["body_score_share_close_button"]
        XCTAssertTrue(close.isHittable, "Close must stay outside the safe area at the largest text size")

        let card = app.descendants(matching: .any)["body_score_share_card"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        attempts = 0
        while !app.frame.contains(card.frame), attempts < 10 {
            if card.frame.minY < app.frame.minY { card.swipeDown() } else { card.swipeUp() }
            attempts += 1
        }
        XCTAssertTrue(app.frame.contains(card.frame), "The whole preview must be reachable without clipping")
        XCTAssertGreaterThan(card.frame.width, 150)
        XCTAssertGreaterThan(card.frame.height, card.frame.width * 0.95, "The preview keeps its export shape")

        let score = app.descendants(matching: .any)["body_score_share_score"].firstMatch
        let footer = app.descendants(matching: .any)["body_score_share_footer"].firstMatch
        XCTAssertTrue(score.exists, "The score must stay in the card at the largest text size")
        XCTAssertTrue(footer.exists, "The footer must stay in the card at the largest text size")
        XCTAssertTrue(card.frame.contains(score.frame), "Bounded type must not clip the score")
        XCTAssertTrue(card.frame.contains(footer.frame), "Bounded type must not clip the footer")
        XCTAssertLessThan(score.frame.maxY, footer.frame.minY, "Bounded type must not overlap the summary rows")

        let save = app.buttons["body_score_share_save_button"]
        let share = app.buttons["body_score_share_system_button"]
        attempts = 0
        while !save.isHittable, attempts < 8 {
            card.swipeUp()
            attempts += 1
        }
        XCTAssertTrue(save.isHittable, "Save must stay reachable at the largest text size")
        XCTAssertTrue(share.exists, "Share must stay in the export row at the largest text size")
        capture(app, named: "body-score-share-largest-text")
    }

    private func launch(fixture: String? = nil, largestText: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2PhotoFixture", "-lybUITestSuppressWhatsNew"
        ]
        if let fixture { app.launchArguments.append(fixture) }
        if largestText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        let photo = app.descendants(matching: .any)["home_v2_photo_stage"]
        XCTAssertTrue(photo.waitForExistence(timeout: 30))
        photo.tap()
        XCTAssertTrue(app.buttons["home_v2_viewer_tools"].waitForExistence(timeout: 8))
        return app
    }

    private func openTool(_ tool: String, in app: XCUIApplication) {
        app.buttons["home_v2_viewer_tools"].tap()
        let action = app.buttons["home_v2_photo_tool_\(tool)"]
        XCTAssertTrue(action.waitForExistence(timeout: 8))
        action.tap()
    }

    private func capture(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
