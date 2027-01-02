import UIKit
import Vision
import XCTest

final class HomeV2PhotoViewerLayoutUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testPhotoViewerHoldScrubsAndResetsAfterToolsNavigation() {
        let app = launch(holdScrub: true)
        let stage = app.descendants(matching: .any)["home_v2_viewer_stage"]
        let heading = app.staticTexts["home_v2_viewer_date"]
        let selectedDate = heading.label
        let mode = app.staticTexts["home_v2_viewer_scrub_mode"]
        stage.press(forDuration: 1.3)
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        XCTAssertEqual(heading.label, selectedDate, "Activation must not jump to the finger's position")
        let start = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: stage.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)))
        XCTAssertNotEqual(heading.label, selectedDate)
        let scrubbedDate = heading.label
        stage.press(forDuration: 1.3)
        XCTAssertFalse(mode.exists)
        XCTAssertEqual(heading.label, scrubbedDate, "Exiting scrub mode must retain the selected photo")
        stage.press(forDuration: 1.3)
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        app.buttons["home_v2_viewer_tools"].tap()
        app.buttons["home_v2_photo_tools_close"].tap()
        XCTAssertFalse(mode.exists)
        stage.press(forDuration: 1.3)
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        app.buttons["home_v2_viewer_close"].tap()
        app.buttons["home_v2_photo_stage"].tap()
        XCTAssertTrue(app.buttons["home_v2_viewer_close"].waitForExistence(timeout: 5))
        XCTAssertFalse(mode.exists, "Reopening the viewer starts in normal photo mode")
        assertStripKeepsPhotoDateAndWeightTogether(in: app)
    }

    private func assertStripKeepsPhotoDateAndWeightTogether(in app: XCUIApplication) {
        let strip = app.descendants(matching: .any)["home_v2_photo_strip"]
        reveal(strip, in: app)
        XCTAssertGreaterThanOrEqual(strip.frame.height, 44)
        let stage = app.descendants(matching: .any)["home_v2_viewer_stage"]
        let heading = app.staticTexts["home_v2_viewer_date"]
        let weight = app.staticTexts["home_v2_viewer_weight"]
        let start = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
        let end = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        let oldest = expectation(for: NSPredicate(format: "label == %@", "186.7 lb"), evaluatedWith: weight)
        XCTAssertEqual(XCTWaiter.wait(for: [oldest], timeout: 5), .completed)
        XCTAssertEqual(stage.value as? String, "Photo 1 of 5")
        let oldestDate = heading.label
        capture(app, named: "photo-strip-oldest-photo-and-numbers")
        strip.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let latest = expectation(for: NSPredicate(format: "label == %@", "181.0 lb"), evaluatedWith: weight)
        XCTAssertEqual(XCTWaiter.wait(for: [latest], timeout: 5), .completed)
        XCTAssertEqual(stage.value as? String, "Photo 5 of 5")
        XCTAssertNotEqual(heading.label, oldestDate)
        capture(app, named: "photo-strip-latest-photo-and-numbers")
    }

    func testTheDaysNumbersSitUnderThePhotoWithoutAPress() throws {
        let app = launch()
        let stage = app.descendants(matching: .any)["home_v2_viewer_stage"]
        for name in ["weight", "body_fat"] {
            let number = app.staticTexts["home_v2_viewer_\(name)"]
            XCTAssertTrue(number.waitForExistence(timeout: 5))
            XCTAssertGreaterThanOrEqual(number.frame.minY, stage.frame.maxY - 1, "Nothing is drawn over the person")
            XCTAssertTrue(app.frame.contains(number.frame))
        }
        try assertRenderedDate(app.staticTexts["home_v2_viewer_date"], in: app)
        capture(app, named: "viewer-numbers")
    }

    func testLargestTextKeepsTheNumbersAndTheStripReachable() throws {
        let app = launch(largestText: true)
        let heading = app.staticTexts["home_v2_viewer_date"]
        let selectedDate = heading.label
        try assertRenderedDate(heading, in: app)
        for name in ["weight", "body_fat"] {
            let number = app.staticTexts["home_v2_viewer_\(name)"]
            reveal(number, in: app)
            try assertRenderedText(number.label, at: number, in: app)
        }
        reveal(app.descendants(matching: .any)["home_v2_photo_strip"], in: app)
        capture(app, named: "viewer-largest-text")
        XCTAssertEqual(heading.label, selectedDate, "Scrolling up and down must not page to another photo")
        XCTAssertTrue(app.buttons["home_v2_viewer_close"].isHittable, "Back stays in place")
        app.buttons["home_v2_viewer_tools"].tap()
        for name in ["compare", "timelapse", "all_photos", "share"] {
            let tool = app.buttons["home_v2_photo_tool_\(name)"]
            XCTAssertTrue(tool.waitForExistence(timeout: 5))
            for _ in 0..<4 where !tool.isHittable { app.swipeUp() }
            XCTAssertTrue(tool.isHittable)
        }
        capture(app, named: "photo-tools-largest-text")
    }

    func testAnUpOrDownDragOnTheStripNeverPicksAPhotoAndATapDoes() {
        let app = launch(largestText: true)
        let strip = app.descendants(matching: .any)["home_v2_photo_strip"]
        XCTAssertTrue(strip.waitForExistence(timeout: 5))
        reveal(strip, in: app)
        let heading = app.staticTexts["home_v2_viewer_date"]
        let selectedDate = heading.label
        // Start far from the chosen photo to expose a pick on touch-down.
        let start = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.75))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -120)))
        XCTAssertEqual(heading.label, selectedDate, "An up or down drag on the strip must not pick another photo")
        reveal(strip, in: app)
        strip.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        let tapChanged = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@", selectedDate), object: heading
        )
        XCTAssertEqual(XCTWaiter.wait(for: [tapChanged], timeout: 5), .completed, "A tap still picks")
    }

    func testPagingAndTheStripPickTheSamePhoto() {
        let app = launch()
        let heading = app.staticTexts["home_v2_viewer_date"]
        let firstDate = heading.label
        app.descendants(matching: .any)["home_v2_viewer_stage"].swipeLeft()
        let pageChanged = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@", firstDate), object: heading
        )
        XCTAssertEqual(XCTWaiter.wait(for: [pageChanged], timeout: 5), .completed)
        let pagedDate = heading.label
        let strip = app.descendants(matching: .any)["home_v2_photo_strip"]
        XCTAssertEqual(strip.value as? String, pagedDate)
        let start = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.7))
        let end = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.7))
        start.press(forDuration: 0.05, thenDragTo: end)
        let stripChanged = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@", pagedDate), object: heading
        )
        XCTAssertEqual(XCTWaiter.wait(for: [stripChanged], timeout: 5), .completed)
        capture(app, named: "viewer-after-strip-drag")
    }

    private func launch(largestText: Bool = false, holdScrub: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2PhotoFixture", "-lybUITestSuppressWhatsNew",
            "-UIPreferredContentSizeCategoryName",
            largestText ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"
        ]
        if holdScrub {
            app.launchArguments += ["-lybUITestPhotoHoldScrub"]
            for key in ["XCTestSessionIdentifier", "XCTestBundlePath"] {
                app.launchEnvironment[key] = ProcessInfo.processInfo.environment[key]
            }
        }
        app.launch()
        let photo = app.descendants(matching: .any)["home_v2_photo_stage"]
        XCTAssertTrue(photo.waitForExistence(timeout: 30))
        let today = Date().formatted(.dateTime.month(.abbreviated).day())
        XCTAssertEqual(photo.label, "This week’s photo, \(today)", "Today shows the latest weekly photo")
        XCTAssertEqual(app.buttons.matching(identifier: "home_v2_photo_stage").count, 1)
        // History still has to finish loading before the viewer can scrub it.
        let entries = app.buttons["home_v2_calendar"]
        guard entries.waitForExistence(timeout: 8) else {
            XCTFail("Today's calendar must expose Entries before opening imported history")
            return app
        }
        entries.tap()
        XCTAssertTrue(app.descendants(matching: .any)["home_v2_entries"].waitForExistence(timeout: 8))
        let rows = app.buttons.matching(identifier: "home_v2_entries_row")
        let loaded = expectation(for: NSPredicate(format: "count == 5"), evaluatedWith: rows)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 8), .completed, "Imported history stays behind Entries")
        app.buttons["home_v2_entries_back"].tap()
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        photo.tap()
        XCTAssertTrue(app.buttons["home_v2_viewer_tools"].waitForExistence(timeout: 8))
        return app
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        let scroll = app.scrollViews["home_v2_viewer_scroll"]
        for _ in 0..<6 {
            let bounds = scroll.exists ? scroll.frame : app.frame
            if element.isHittable && bounds.contains(element.frame) { return }
            let surface = scroll.exists ? scroll : app
            if element.exists && element.frame.minY < bounds.minY {
                surface.swipeDown()
            } else {
                surface.swipeUp()
            }
        }
        XCTAssertTrue(element.isHittable, "Details and actions must be reachable by scrolling")
        XCTAssertTrue(app.frame.contains(element.frame))
    }

    /// Accessibility labels remain complete even when SwiftUI renders an ellipsis.
    /// Read the actual pixels in the text's frame to detect that visible regression.
    private func assertRenderedDate(_ text: XCUIElement, in app: XCUIApplication) throws {
        try assertRenderedText(text.label, at: text, in: app)
    }

    private func assertRenderedText(_ expected: String, at element: XCUIElement, in app: XCUIApplication) throws {
        XCTAssertTrue(app.frame.contains(element.frame))
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.minimumTextHeight = 0
        request.recognitionLanguages = ["en-US"]
        let frame = element.frame.insetBy(dx: -2, dy: -2).intersection(app.frame)
        request.regionOfInterest = CGRect(
            x: frame.minX / app.frame.width,
            y: 1 - frame.maxY / app.frame.height,
            width: frame.width / app.frame.width,
            height: frame.height / app.frame.height
        )
        try VNImageRequestHandler(data: app.screenshot().pngRepresentation).perform([request])
        let visible = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined()
        let normalize: (String) -> String = { $0.lowercased().filter { $0.isLetter || $0.isNumber } }
        XCTAssertTrue(
            normalize(visible).contains(normalize(expected)),
            "Expected \(expected) to render without ellipsis; visible text: \(visible)"
        )
    }

    private func capture(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testIPadHomeKeepsItsStageAndDockInAReaderColumnWhenRotated() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Requires an iPad simulator")
        continueAfterFailure = false

        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication()
        app.launchArguments = [
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2PhotoFixture",
            "-lybUITestHomeV2OfflineFixture", "-lybUITestSuppressWhatsNew"
        ]
        app.launch()

        let window = app.windows.firstMatch
        let photo = app.buttons["home_v2_photo_stage"]
        let scroll = app.scrollViews["home_v2_content_scroll"]
        let checkIn = app.buttons["home_v2_log_weight"]
        let composer = app.buttons["home_v2_composer_field"]
        XCTAssertTrue(photo.waitForExistence(timeout: 30))

        assertReaderColumn(photo: photo, scroll: scroll, checkIn: checkIn, composer: composer, in: window)
        let offline = app.descendants(matching: .any)["home_v2_offline"]
        XCTAssertEqual(offline.label, "Offline. Logging still works.")
        let headline = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(headline.isHittable && headline.label.contains("Entered by you"))
        let change = app.staticTexts["home_v2_change_sentence"]
        try assertRenderedText("Down 1.1 points in 30 days", at: change, in: app)
        capture(app, named: "iPad Home portrait")

        XCUIDevice.shared.orientation = .landscapeLeft
        let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            window.frame.width > window.frame.height
        }, object: window)
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 10), .completed)

        assertReaderColumn(photo: photo, scroll: scroll, checkIn: checkIn, composer: composer, in: window)
        capture(app, named: "iPad Home landscape")
    }

    @MainActor
    private func assertReaderColumn(
        photo: XCUIElement, scroll: XCUIElement, checkIn: XCUIElement, composer: XCUIElement, in window: XCUIElement
    ) {
        XCTAssertGreaterThan(window.frame.width, 648)
        XCTAssertEqual(scroll.frame.width, 600, accuracy: 1)
        XCTAssertEqual(scroll.frame.midX, window.frame.midX, accuracy: 1)
        XCTAssertEqual(photo.frame.midX, scroll.frame.midX, accuracy: 1)
        XCTAssertEqual(photo.frame.width / photo.frame.height, 1.25, accuracy: 0.02)
        XCTAssertLessThan(photo.frame.width, scroll.frame.width)
        let controls = checkIn.frame.union(composer.frame)
        XCTAssertTrue(checkIn.isHittable && composer.isHittable)
        XCTAssertGreaterThan(controls.minX, scroll.frame.minX)
        XCTAssertLessThan(controls.maxX, scroll.frame.maxX)
        XCTAssertGreaterThanOrEqual(controls.minY, scroll.frame.maxY)
        XCTAssertTrue(window.frame.contains(controls))
    }
}

extension LogYourBodyUITests {
    func assertAndCaptureHomeTorsoStage(in app: XCUIApplication) {
        // Today no longer draws a torso when there's no photo. The number and trend own this space.
        let headline = app.buttons["home_v2_body_fat_graphic"]
        let chart = app.descendants(matching: .any)["home_v2_today_chart"]
        XCTAssertTrue(headline.waitForExistence(timeout: 5))
        XCTAssertTrue(chart.exists)
        XCTAssertFalse(app.descendants(matching: .any)["launch_timeline_surface"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["home_chat_composer_dock"].exists)
        let content = app.scrollViews["home_v2_content_scroll"]
        XCTAssertTrue(content.frame.contains(headline.frame))
        XCTAssertTrue(content.frame.contains(chart.frame))
        XCTAssertFalse(app.descendants(matching: .any)["home_wireframe_avatar"].exists)
        XCTAssertFalse(app.buttons["home_v2_photo_stage"].exists)
        app.openNewestDay()
        XCTAssertTrue(app.buttons["home_v2_context_add_photo"].waitForExistence(timeout: 5))
        app.closeDayToToday()
        XCTAssertTrue(headline.waitForExistence(timeout: 5))
        attachScreenshot(named: "launch-quality-home-illustrative-torso", from: app)
    }
}

extension HomeV2PhotoViewerLayoutUITests {
    func testPictureAddPhoto() {
        let app = openAdd("camera")
        sleep(3)
        capture(app, named: "add-camera")
        app.buttons["progress_photo_camera_settings"].tap()
        sleep(1)
        capture(app, named: "add-camera-settings")
        app.buttons["progress_photo_camera_timer_Off"].tap()
        app.descendants(matching: .any)["progress_photo_camera_last"].tap()
        sleep(1)
        app.buttons["progress_photo_camera_shutter"].tap()
        XCTAssertTrue(app.buttons["progress_photo_review_save"].waitForExistence(timeout: 8))
        sleep(1)
        capture(app, named: "add-review")
        app.buttons["progress_photo_review_retake"].tap()
        app.buttons["progress_photo_camera_library"].tap()
        XCTAssertTrue(app.buttons["progress_photo_attach_submit_button"].waitForExistence(timeout: 8))
        sleep(1)
        capture(app, named: "add-ready")
        app.buttons["weekly_photo_date"].tap()
        sleep(2)
        capture(app, named: "add-day")
        app.buttons["checkin_day_1"].tap()
        sleep(1)
        app.buttons["progress_photo_attach_submit_button"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["world_class_screen_addProgressPhoto"].waitForNonExistence(timeout: 15))
        sleep(2)
        capture(app, named: "add-saved")
    }

    func testPictureSavedThenOutline() {
        let app = openAdd("camera")
        app.buttons["progress_photo_camera_shutter"].tap()
        XCTAssertTrue(app.buttons["progress_photo_review_save"].waitForExistence(timeout: 8))
        app.buttons["progress_photo_review_save"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["world_class_screen_addProgressPhoto"].waitForNonExistence(timeout: 15))
        sleep(2)
        capture(app, named: "add-saved-today")
        let photo = app.descendants(matching: .any)["home_v2_photo_stage"]
        XCTAssertTrue(photo.waitForExistence(timeout: 15))
        photo.tap()
        XCTAssertTrue(app.buttons["personal_body_draw"].waitForExistence(timeout: 15))
        sleep(1)
        capture(app, named: "outline-offer")
        app.buttons["personal_body_label_back"].tap()
        app.buttons["personal_body_draw"].tap()
        XCTAssertTrue(app.buttons["personal_body_got_it"].waitForExistence(timeout: 15))
        sleep(1)
        capture(app, named: "outline-stays-photo")
    }

    func testPictureSaving() {
        let app = openAdd("saving")
        app.buttons["progress_photo_camera_library"].tap()
        app.buttons["progress_photo_attach_submit_button"].tap()
        sleep(3)
        capture(app, named: "add-saving")
    }

    func testPictureNotSaved() {
        let app = openAdd("fails")
        app.buttons["progress_photo_camera_library"].tap()
        app.buttons["progress_photo_attach_submit_button"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["progress_photo_attach_status"].waitForExistence(timeout: 10))
        sleep(1)
        capture(app, named: "add-not-saved")
    }

    func testPictureCameraOff() {
        let app = openAdd("off")
        XCTAssertTrue(app.buttons["progress_photo_camera_open_settings"].waitForExistence(timeout: 8))
        sleep(1)
        capture(app, named: "add-camera-off")
    }

    private func openAdd(_ part: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2PhotoFixture", "-lybUITestSuppressWhatsNew",
            "-lybUITestDisableBiometricLock", "-lybUITestHomeV2SinglePhotoFixture", "-lybUITestAddPhoto", part
        ]
        app.launch()
        let photo = app.descendants(matching: .any)["home_v2_photo_stage"]
        XCTAssertTrue(photo.waitForExistence(timeout: 30))
        photo.tap()
        XCTAssertTrue(app.buttons["home_v2_viewer_tools"].waitForExistence(timeout: 8))
        app.buttons["home_v2_viewer_tools"].tap()
        let compare = app.buttons["home_v2_photo_tool_compare"]
        XCTAssertTrue(compare.waitForExistence(timeout: 8))
        compare.tap()
        let add = app.buttons["home_v2_photos_needed_add"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        add.tap()
        let sheet = app.descendants(matching: .any)["world_class_screen_addProgressPhoto"]
        if !sheet.waitForExistence(timeout: 10) {
            print("LYBTREE\n" + app.debugDescription)
            capture(app, named: "add-did-not-open")
            XCTFail("The add photo page did not open")
        }
        return app
    }
}
