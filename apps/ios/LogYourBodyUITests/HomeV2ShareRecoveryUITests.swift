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
        app.segmentedControls.firstMatch.buttons["Weight"].tap()
        app.buttons["home_v2_log_sheet_plus"].tap()
        let field = app.textFields["home_v2_log_sheet_value"]
        let draft = try XCTUnwrap(field.value as? String)
        let save = app.buttons["home_v2_log_sheet_save"]
        save.tap()

        let receipt = app.descendants(matching: .any)["home_v2_logged_sentence"]
        let failure = app.alerts["Something went wrong"]
        XCTAssertTrue(failure.waitForExistence(timeout: 5))
        XCTAssertTrue(failure.staticTexts["Your weight could not be saved. Try again."].exists)
        XCTAssertFalse(receipt.exists)
        capture(app, named: "weight-save-failed")
        failure.buttons["OK"].tap()
        XCTAssertEqual(field.value as? String, draft)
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
        let menu = app.buttons["photo_timeline_root_menu"]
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

    func testSinglePhotoToolsExplainCompareAndShareAndReturnToViewer() {
        let app = launch(fixture: "-lybUITestHomeV2SinglePhotoFixture")
        for tool in ["compare", "share"] {
            openTool(tool, in: app)
            let explanation = app.staticTexts["home_v2_photos_needed"]
            let explained = explanation.waitForExistence(timeout: 8)
            capture(app, named: "single-photo-\(tool)-result")
            XCTAssertTrue(explained)
            XCTAssertEqual(
                explanation.label,
                tool == "share" ? "Two photos are needed to share progress." : "Two photos are needed to compare."
            )
            let back = app.buttons["home_v2_photos_needed_back"]
            XCTAssertTrue(back.waitForExistence(timeout: 8))
            XCTAssertTrue(back.isHittable)
            capture(app, named: "single-photo-\(tool)-recovery")
            back.tap()
            XCTAssertTrue(app.buttons["home_v2_viewer_tools"].waitForExistence(timeout: 8))
        }
    }

    func testSinglePhotoDetailsActionAlsoExplainsMissingPair() {
        let app = launch(fixture: "-lybUITestHomeV2SinglePhotoFixture")
        app.buttons["home_v2_viewer_details"].tap()
        XCTAssertEqual(app.staticTexts["home_v2_viewer_body_fat_change"].label, "Body fat · no comparison")
        capture(app, named: "single-photo-details-no-body-fat-comparison")
        let compare = app.buttons["home_v2_viewer_action_compare"]
        XCTAssertTrue(compare.waitForExistence(timeout: 5))
        compare.tap()
        XCTAssertTrue(app.staticTexts["home_v2_photos_needed"].waitForExistence(timeout: 8))
        app.buttons["home_v2_photos_needed_back"].tap()
        XCTAssertTrue(compare.waitForExistence(timeout: 8), "Recovery keeps the selected photo and expanded details")
    }

    func testMissingSharePhotoShowsRetryAndCancelInsteadOfPreparingForever() {
        let app = launch(fixture: "-lybUITestHomeV2ShareMissingPhotoFixture")
        openTool("share", in: app)
        XCTAssertTrue(app.staticTexts["home_v2_share"].waitForExistence(timeout: 8), "The share preview must open")
        let error = app.staticTexts["home_v2_share_error"]
        let finishedLoading = error.waitForExistence(timeout: 10)
        capture(app, named: "share-photo-load-result")
        XCTAssertTrue(finishedLoading, "A failed load must leave Preparing and show retry")
        let retry = app.buttons["home_v2_share_retry"]
        XCTAssertTrue(retry.isEnabled)
        XCTAssertFalse(app.buttons["home_v2_share_action"].exists)
        capture(app, named: "share-photo-load-failed")
        retry.tap()
        XCTAssertTrue(error.waitForExistence(timeout: 10), "A repeated failure must finish with recovery controls")
        XCTAssertTrue(retry.isEnabled)
        app.buttons["home_v2_share_cancel"].tap()
        XCTAssertTrue(app.buttons["home_v2_viewer_tools"].waitForExistence(timeout: 8))
    }

    func testShareCropRequiresReviewAndKeepsReadyCardAndOptions() {
        let app = launch()
        openTool("share", in: app)
        let share = app.buttons["home_v2_share_action"]
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: share)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        let note = app.staticTexts["home_v2_share_face_note"]
        XCTAssertEqual(note.label, "Check the preview for faces and details you don’t want to share.")
        capture(app, named: "share-preview-before-crop")
        app.buttons["home_v2_share_options"].tap()
        let crop = app.switches["home_v2_share_crop"]
        XCTAssertTrue(crop.waitForExistence(timeout: 5))
        crop.tap()
        XCTAssertEqual(note.label, "Top of each photo cropped. Your face may still be visible; check the preview.")
        XCTAssertTrue(app.switches["home_v2_share_show_numbers"].exists)
        XCTAssertTrue(app.switches["home_v2_share_show_dates"].exists)
        XCTAssertTrue(share.isEnabled)
        XCTAssertTrue(app.frame.contains(app.descendants(matching: .any)["home_v2_share_card"].frame))
        capture(app, named: "share-preview-after-crop")
    }

    func testSinglePhotoRecoveryIsReachableAtLargestText() {
        let app = launch(fixture: "-lybUITestHomeV2SinglePhotoFixture", largestText: true)
        openTool("compare", in: app)
        XCTAssertTrue(app.staticTexts["home_v2_photos_needed"].waitForExistence(timeout: 8))
        let back = app.buttons["home_v2_photos_needed_back"]
        XCTAssertTrue(back.isHittable)
        XCTAssertTrue(app.frame.contains(back.frame))
        capture(app, named: "single-photo-recovery-largest-text")
        back.tap()
        XCTAssertTrue(app.buttons["home_v2_viewer_tools"].waitForExistence(timeout: 8))
    }

    func testShareRetryAndCancelAreReachableAtLargestText() {
        let app = launch(fixture: "-lybUITestHomeV2ShareMissingPhotoFixture", largestText: true)
        openTool("share", in: app)
        XCTAssertTrue(app.staticTexts["home_v2_share_error"].waitForExistence(timeout: 10))
        let retry = app.buttons["home_v2_share_retry"]
        let cancel = app.buttons["home_v2_share_cancel"]
        XCTAssertTrue(retry.isHittable)
        XCTAssertTrue(cancel.isHittable)
        XCTAssertTrue(app.frame.contains(retry.frame))
        XCTAssertTrue(app.frame.contains(cancel.frame))
        let title = app.staticTexts["home_v2_share"]
        let error = app.staticTexts["home_v2_share_error"]
        XCTAssertGreaterThanOrEqual(title.frame.minY, cancel.frame.maxY)
        XCTAssertTrue(app.frame.contains(error.frame), "The full recovery explanation must remain readable")
        XCTAssertGreaterThan(error.frame.height, 80, "Large text must wrap instead of truncating")
        capture(app, named: "share-retry-largest-text")
        cancel.tap()
        XCTAssertTrue(app.buttons["home_v2_viewer_tools"].waitForExistence(timeout: 8))
    }

    func testSharePosterAndPrivacyRemainReadableAtLargestText() {
        let app = launch(largestText: true)
        openTool("share", in: app)
        let share = app.buttons["home_v2_share_action"]
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: share)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        let title = app.staticTexts["home_v2_share"]
        let cancel = app.buttons["home_v2_share_cancel"]
        let note = app.staticTexts["home_v2_share_face_note"]
        XCTAssertGreaterThanOrEqual(title.frame.minY, cancel.frame.maxY)
        XCTAssertTrue(app.frame.contains(note.frame))
        XCTAssertGreaterThan(note.frame.height, 80, "The privacy reminder must wrap at large text sizes")
        capture(app, named: "share-privacy-largest-text")

        let scroll = app.scrollViews["home_v2_share_scroll"]
        let card = app.descendants(matching: .any)["home_v2_share_card"]
        scroll.swipeUp()
        XCTAssertTrue(scroll.frame.contains(card.frame), "The complete poster must be reachable without clipping")
        let summary = card.value as? String ?? ""
        XCTAssertTrue(summary.contains("Before "))
        XCTAssertTrue(summary.contains("after "))
        XCTAssertTrue(summary.contains(" in "), "VoiceOver must retain the visible weight-change summary")
        XCTAssertTrue(share.isHittable)
        XCTAssertTrue(app.frame.contains(share.frame))
        capture(app, named: "share-poster-largest-text")
        app.buttons["home_v2_share_options"].tap()
        scroll.swipeUp()
        for identifier in ["home_v2_share_show_numbers", "home_v2_share_crop", "home_v2_share_show_dates"] {
            let option = app.switches[identifier]
            XCTAssertTrue(option.isHittable, "Every export option must remain reachable at large text sizes")
            XCTAssertTrue(app.frame.contains(option.frame))
        }
        app.switches["home_v2_share_crop"].tap()
        XCTAssertTrue(share.isEnabled)
        capture(app, named: "share-options-largest-text")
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

extension XCUIApplication {
    /// The Home log button opens on Body Fat, and the weight field starts with a prefilled reading.
    func selectEmptyWeightEntry() {
        let segment = segmentedControls.firstMatch.buttons["Weight"]
        XCTAssertTrue(segment.waitForExistence(timeout: 8))
        segment.tap()
        let field = textFields["home_v2_log_sheet_value"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        let prefilled = field.value as? String ?? ""
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
        XCTAssertTrue(keyboards.firstMatch.waitForExistence(timeout: 5))
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: prefilled.count))
    }
}
