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
        app.buttons["home_v2_photo_tools_done"].tap()
        XCTAssertFalse(mode.exists)
        stage.press(forDuration: 1.3)
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        app.buttons["home_v2_viewer_close"].tap()
        app.buttons["home_v2_photo_stage"].tap()
        XCTAssertTrue(app.buttons["home_v2_viewer_close"].waitForExistence(timeout: 5))
        XCTAssertFalse(mode.exists, "Reopening the viewer starts in normal photo mode")
        assertGlassFilmstripKeepsPhotoDateAndWeightTogether(in: app)
    }

    private func assertGlassFilmstripKeepsPhotoDateAndWeightTogether(in app: XCUIApplication) {
        app.buttons["home_v2_viewer_details"].tap()
        let ruler = app.descendants(matching: .any)["home_v2_photo_ruler"]
        reveal(ruler, in: app)
        XCTAssertTrue(ruler.label.contains("thumbnail strip"), "The default-off fixture must exercise the glass strip")
        XCTAssertGreaterThanOrEqual(ruler.frame.height, 44)
        let heading = app.staticTexts["home_v2_viewer_date"]
        let weight = app.staticTexts["home_v2_viewer_weight"]
        let start = ruler.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
        let end = ruler.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        let oldest = expectation(for: NSPredicate(format: "label == %@", "186.7 lb"), evaluatedWith: weight)
        XCTAssertEqual(XCTWaiter.wait(for: [oldest], timeout: 5), .completed)
        XCTAssertTrue(app.staticTexts["Photo 1 of 5"].exists)
        let oldestDate = heading.label
        capture(app, named: "glass-filmstrip-oldest-photo-and-metrics")
        ruler.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let latest = expectation(for: NSPredicate(format: "label == %@", "181.0 lb"), evaluatedWith: weight)
        XCTAssertEqual(XCTWaiter.wait(for: [latest], timeout: 5), .completed)
        XCTAssertTrue(app.staticTexts["Photo 5 of 5"].exists)
        XCTAssertNotEqual(heading.label, oldestDate)
        capture(app, named: "glass-filmstrip-latest-photo-and-metrics")
    }

    func testExpandedDetailsDisplaysTheFullComparisonDate() throws {
        let app = launch()
        app.buttons["home_v2_viewer_details"].tap()
        let since = app.staticTexts["home_v2_viewer_since"]
        XCTAssertTrue(since.waitForExistence(timeout: 5))
        capture(app, named: "viewer-full-comparison-date")
        XCTAssertTrue(since.label.contains("since"), "The fixture must exercise a comparison date")
        try assertRenderedDate(since, in: app)
        XCTAssertTrue(app.buttons["home_v2_viewer_details_hide"].isHittable)
    }

    func testLargestTextDetailsScrollWithoutChangingThePhotoAndCanCollapse() throws {
        let app = launch(largestText: true)
        let heading = app.staticTexts["home_v2_viewer_date"]
        let selectedDate = heading.label
        capture(app, named: "viewer-largest-text-collapsed")
        try assertRenderedDate(heading, in: app)
        let disclosure = app.buttons["home_v2_viewer_details"]
        reveal(disclosure, in: app)
        disclosure.tap()
        let since = app.staticTexts["home_v2_viewer_since"]
        XCTAssertTrue(since.waitForExistence(timeout: 5))
        reveal(since, in: app)
        capture(app, named: "viewer-largest-text-measurements")
        try assertRenderedDate(since, in: app)
        for name in ["compare", "timelapse", "all_photos", "share"] {
            let button = app.buttons["home_v2_viewer_action_\(name)"]
            reveal(button, in: app)
            XCTAssertTrue(button.isHittable)
            XCTAssertTrue(app.frame.contains(button.frame))
        }
        let hide = app.buttons["home_v2_viewer_details_hide"]
        reveal(hide, in: app)
        capture(app, named: "viewer-largest-text-actions")
        XCTAssertEqual(heading.label, selectedDate, "Vertical details scrolling must not page to another photo")
        XCTAssertTrue(app.buttons["home_v2_viewer_close"].isHittable, "Close stays pinned while details scroll")
        hide.tap()
        XCTAssertTrue(disclosure.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["home_v2_viewer_action_compare"].exists)
        XCTAssertEqual(heading.label, selectedDate, "Collapsing must retain the selected day")
        capture(app, named: "viewer-largest-text-collapsed-again")
        app.buttons["home_v2_viewer_close"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["home_v2_photo_stage"].waitForExistence(timeout: 5))
    }

    func testVerticalRulerDragScrollsWithoutSelectingAndTapStillSelects() {
        let app = launch(largestText: true)
        app.buttons["home_v2_viewer_details"].tap()
        let ruler = app.descendants(matching: .any)["home_v2_photo_ruler"]
        XCTAssertTrue(ruler.waitForExistence(timeout: 5))
        reveal(ruler, in: app)
        let heading = app.staticTexts["home_v2_viewer_date"]
        let selectedDate = heading.label
        let originalY = ruler.frame.minY
        capture(app, named: "viewer-ruler-before-vertical-scroll")
        // Start far from the selected (latest) tick to expose touch-down selection.
        let start = ruler.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.75))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -120)))
        capture(app, named: "viewer-ruler-after-vertical-scroll")
        XCTAssertEqual(heading.label, selectedDate, "A vertical gesture on the ruler must not select another photo")
        XCTAssertLessThan(ruler.frame.minY, originalY - 20, "The ruler must yield to vertical details scrolling")
        ruler.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.75)).tap()
        let tapChanged = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@", selectedDate), object: heading
        )
        XCTAssertEqual(XCTWaiter.wait(for: [tapChanged], timeout: 5), .completed, "Intentional ruler taps still select")
        capture(app, named: "viewer-ruler-after-intentional-tap")
    }

    func testPhotoPagingAndRulerRemainIndependentOfDetailsScrolling() {
        let app = launch()
        let heading = app.staticTexts["home_v2_viewer_date"]
        let firstDate = heading.label
        let stage = app.descendants(matching: .any)["home_v2_viewer_stage"]
        stage.swipeLeft()
        let pageChanged = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@", firstDate), object: heading
        )
        XCTAssertEqual(XCTWaiter.wait(for: [pageChanged], timeout: 5), .completed)
        let pagedDate = heading.label
        app.buttons["home_v2_viewer_details"].tap()
        let ruler = app.descendants(matching: .any)["home_v2_photo_ruler"]
        XCTAssertTrue(ruler.waitForExistence(timeout: 5))
        let start = ruler.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.7))
        let end = ruler.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.7))
        start.press(forDuration: 0.05, thenDragTo: end)
        let rulerChanged = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@", pagedDate), object: heading
        )
        XCTAssertEqual(XCTWaiter.wait(for: [rulerChanged], timeout: 5), .completed)
        let selectedDate = heading.label
        stage.swipeUp()
        XCTAssertEqual(heading.label, selectedDate)
        app.buttons["home_v2_viewer_details_hide"].tap()
        XCTAssertTrue(app.buttons["home_v2_viewer_details"].waitForExistence(timeout: 5))
        XCTAssertEqual(heading.label, selectedDate)
        capture(app, named: "viewer-selected-date-after-ruler-and-collapse")
    }

    private func launch(largestText: Bool = false, holdScrub: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2PhotoFixture", "-lybUITestSuppressWhatsNew",
            "-UIPreferredContentSizeCategoryName",
            largestText ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"
        ]
        if holdScrub {
            app.launchArguments += ["-lybUITestPhotoHoldScrub", "-lybUITestGlassFilmstrip"]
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
        app.buttons["photo_timeline_root_menu"].tap()
        let entries = app.buttons["home_v2_sidebar_entries"]
        guard entries.waitForExistence(timeout: 8) else {
            XCTFail("The sidebar must expose Entries before opening imported history")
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
        let expectedDate = text.label.components(separatedBy: " since ").last ?? text.label
        try assertRenderedText(expectedDate, at: text, in: app)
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
        let composer = app.textFields["home_v2_composer_field"]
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
        app.buttons["home_v2_context_button"].tap()
        XCTAssertTrue(app.buttons["home_v2_context_add_photo"].waitForExistence(timeout: 5))
        app.buttons["home_v2_context_close"].tap()
        XCTAssertTrue(headline.waitForExistence(timeout: 5))
        attachScreenshot(named: "launch-quality-home-illustrative-torso", from: app)
    }
}
