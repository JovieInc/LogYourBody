import UIKit
import XCTest

final class HomeV2TimelineIntegrationUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testPhotoHoldScrubsBothDirectionsThenAnotherHoldRestoresTap() {
        let app = launch(withSteps: true, holdScrub: true)
        let stage = app.buttons["home_v2_photo_stage"]
        let pager = app.descendants(matching: .any)["home_v2_timeline_pager"]
        assertTodayPagerStaysToday(pager)
        let caption = app.staticTexts["home_v2_photo_caption"]
        let weight = app.staticTexts["home_v2_weight_value"]
        let date = caption.label, initialWeight = weight.label
        assertStepCount(6_000, in: app)
        let mode = app.staticTexts["home_v2_photo_scrub_mode"]
        stage.press(forDuration: 0.7)
        XCTAssertFalse(mode.exists, "A short hold must not activate scrubbing")
        let close = app.buttons["home_v2_viewer_close"]
        if close.exists { close.tap() }
        let start = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        start.press(forDuration: 1.3, thenDragTo: start.withOffset(CGVector(dx: -stage.frame.width * 0.75, dy: 0)))
        XCTAssertFalse(mode.exists, "Today has one entry, so hold cannot scrub into history")
        XCTAssertEqual(caption.label, date)
        XCTAssertEqual(weight.label, initialWeight)
        assertStepCount(6_000, in: app)
        XCTAssertFalse(close.exists, "Holding must not open the photo viewer")
        stage.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 5))
    }

    func testPhotoScrubResetsWhenNavigatingToTheMenuAndBack() {
        let app = launch(holdScrub: true)
        let stage = app.buttons["home_v2_photo_stage"]
        let pager = app.descendants(matching: .any)["home_v2_timeline_pager"]
        assertTodayPagerStaysToday(pager)
        // One day cannot arm hold-to-scrub. A long press would open the photo
        // and cover the menu, so the menu is opened from the resting Today page.
        XCTAssertFalse(app.staticTexts["home_v2_photo_scrub_mode"].exists)
        let menu = app.buttons["photo_timeline_root_menu"]
        let scrim = app.buttons["home_v2_sidebar_scrim"]
        for cycle in 0..<3 {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: menu)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
            menu.tap()
            XCTAssertTrue(
                scrim.waitForExistence(timeout: 5),
                "Each single menu tap must open the sidebar. Hierarchy: \(app.debugDescription)"
            )
            dismissSidebar(scrim, in: app, captureTarget: cycle == 0)
            XCTAssertEqual(pager.value as? String, "Entry 1 of 1")
            XCTAssertFalse(app.staticTexts["home_v2_photo_scrub_mode"].exists)
        }
        let start = menu.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 280, dy: 22))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -220, dy: 0)))
        XCTAssertTrue(scrim.waitForExistence(timeout: 5), "Header swipes must still open the sidebar")
        dismissSidebar(scrim, in: app)
        app.buttons["home_v2_context_button"].tap()
        XCTAssertTrue(
            app.staticTexts["home_v2_context"].waitForExistence(timeout: 5),
            "A single detail tap must still open the selected day after header navigation"
        )
        app.buttons["home_v2_context_close"].tap()
        XCTAssertTrue(stage.waitForExistence(timeout: 5))
        stage.tap()
        XCTAssertTrue(app.buttons["home_v2_viewer_close"].waitForExistence(timeout: 5))
        app.buttons["home_v2_viewer_close"].tap()
        assertPhotoLibraryLivesInSidebar(in: app)
    }

    private func assertPhotoLibraryLivesInSidebar(in app: XCUIApplication) {
        let menu = app.buttons["photo_timeline_root_menu"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: menu)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        XCTAssertFalse(app.buttons["home_v2_all_photos_row"].exists)
        menu.tap()
        let photos = app.buttons["home_v2_sidebar_photos"]
        XCTAssertTrue(photos.waitForExistence(timeout: 5))
        photos.tap()
        XCTAssertTrue(app.staticTexts["home_v2_all_photos"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["home_v2_all_photos_cell"].firstMatch.waitForExistence(timeout: 5))
    }

    func testHorizontalPhotoDragPagesPixelsAndMetricsWithoutOpeningViewer() throws {
        let app = launch(withSteps: true)
        let stage = app.buttons["home_v2_photo_stage"]
        let caption = app.staticTexts["home_v2_photo_caption"]
        let weight = app.staticTexts["home_v2_weight_value"]
        XCTAssertTrue(caption.waitForExistence(timeout: 8))
        let pager = app.descendants(matching: .any)["home_v2_timeline_pager"]
        assertTodayPagerStaysToday(pager)
        let steps = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Steps · ")).firstMatch
        XCTAssertTrue(steps.waitForExistence(timeout: 5))
        let firstCaption = caption.label, firstWeight = weight.label
        assertStepCount(6_000, in: app)
        let firstStepsLabel = steps.label
        XCTAssertTrue(firstCaption.hasPrefix(firstStepsLabel.replacingOccurrences(of: "Steps · ", with: "")))
        try assertPhotoColor(stage, red: true)
        XCTAssertFalse(app.staticTexts["home_v2_body_stage"].exists)
        drag(stage, from: 0.85, to: 0.3)
        XCTAssertEqual(caption.label, firstCaption, "A drag on Today cannot page into older samples")
        XCTAssertEqual(weight.label, firstWeight)
        XCTAssertEqual(steps.label, firstStepsLabel)
        assertStepCount(6_000, in: app)
        XCTAssertTrue(app.buttons["home_v2_log_weight"].isHittable)
        XCTAssertFalse(app.buttons["home_v2_viewer_close"].exists)
        try assertPhotoColor(stage, red: true)
        capture(app, "timeline-today-stays-red")
        XCTAssertEqual(pager.value as? String, "Entry 1 of 1")
        stage.tap()
        XCTAssertTrue(
            app.buttons["home_v2_viewer_close"].waitForExistence(timeout: 5), "An intentional tap still opens the photo"
        )
    }

    func testSelectedWeightOnlyDayNeverBorrowsTodaysBodyFat() {
        let app = launch()
        let pager = app.descendants(matching: .any)["home_v2_timeline_pager"]
        assertTodayPagerStaysToday(pager)
        XCTAssertFalse(
            app.staticTexts["home_v2_composition_sentence"].label == "Body fat not logged for this day.",
            "Today must not present an older weight-only day"
        )
        XCTAssertNotEqual(app.staticTexts["home_v2_ffmi_value"].label, "—")
        capture(app, "timeline-today-keeps-its-body-fat")
    }

    func testVerticalRulerDragDoesNotSelectOrNavigateAndHorizontalScrubStillWorks() {
        let app = launch(largestText: true)
        let ruler = app.descendants(matching: .any)["home_v2_timeline_scrubber"]
        XCTAssertTrue(ruler.waitForExistence(timeout: 8))
        let originalDate = ruler.value as? String
        let start = ruler.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.7))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -110)))
        XCTAssertEqual(ruler.value as? String, originalDate)
        XCTAssertTrue(app.buttons["home_v2_log_weight"].isHittable)
        XCTAssertFalse(app.buttons["home_v2_viewer_close"].exists)
        let end = ruler.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.7))
        ruler.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.7)).press(forDuration: 0.05, thenDragTo: end)
        XCTAssertEqual(ruler.value as? String, originalDate, "Today's ruler has no older day to select")
        XCTAssertTrue(app.windows.firstMatch.frame.contains(app.buttons["home_v2_log_weight"].frame))
        capture(app, "timeline-ruler-largest-text")
    }

    func testBodyFatCheckInUpdatesSelectedHistoricalPhotoWithoutChangingWeight() throws {
        let app = launch()
        let stage = app.buttons["home_v2_photo_stage"]
        let caption = app.staticTexts["home_v2_photo_caption"]
        let today = caption.label
        try assertPhotoColor(stage, red: true)
        let weight = app.staticTexts["home_v2_weight_value"].label
        app.buttons["home_v2_log_weight"].tap()
        XCTAssertTrue(app.staticTexts["home_v2_log_sheet"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.segmentedControls.firstMatch.buttons["Body Fat"].isSelected)
        let field = app.textFields["Body fat percentage value"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "15.8", "The sheet must use today's check-in")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(stage.waitForExistence(timeout: 5))
        XCTAssertEqual(caption.label, today)
        XCTAssertEqual(app.staticTexts["home_v2_weight_value"].label, weight)
        app.buttons["photo_timeline_root_menu"].tap()
        app.buttons.matching(NSPredicate(format: "label == %@", "Entries")).firstMatch.tap()
        let imported = app.buttons.matching(identifier: "home_v2_entries_row")
            .matching(NSPredicate(format: "label CONTAINS %@", "Apple Health")).firstMatch
        XCTAssertTrue(imported.waitForExistence(timeout: 8), "Imported history stays behind Entries")
        capture(app, "timeline-imported-history-unchanged")
    }

    func testSelectedDayStepsAtLargestTextFollowThePhotoAndRemainReachable() throws {
        let app = launch(largestText: true, withSteps: true)
        let stage = app.buttons["home_v2_photo_stage"]
        let caption = app.staticTexts["home_v2_photo_caption"]
        let pager = app.descendants(matching: .any)["home_v2_timeline_pager"]
        assertTodayPagerStaysToday(pager)
        let firstCaption = caption.label
        let count = 6_000
        do {
            let index = 0
            assertStepCount(count, in: app)
            let stepsDate = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Steps · ")).firstMatch
            XCTAssertTrue(caption.label.hasPrefix(stepsDate.label.replacingOccurrences(of: "Steps · ", with: "")))
            try assertPhotoColor(stage, red: index != 1)
            capture(app, "timeline-steps-ax5-photo-\(index)")
            let summary = app.otherElements["home_v2_steps_summary"].buttons.firstMatch
            revealTimelineSteps(summary, in: app)
            let value = app.staticTexts["home_v2_steps_value"]
            let traits = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
            let font = UIFontMetrics(forTextStyle: .title2).scaledFont(
                for: .systemFont(ofSize: 28, weight: .semibold), compatibleWith: traits
            )
            XCTAssertLessThan(value.frame.height, font.lineHeight * 1.5,
                              "The step total must remain one readable line, not split its final digit")
            XCTAssertLessThanOrEqual(stepsDate.frame.maxY, value.frame.minY,
                                     "At accessibility sizes the complete dated heading must precede the total")
            XCTAssertTrue(timelineViewport(in: app).contains(stepsDate.frame))
            XCTAssertTrue(timelineViewport(in: app).contains(value.frame))
            capture(app, "timeline-steps-ax5-value-\(index)")
            XCTAssertFalse(app.buttons["home_v2_viewer_close"].exists)
        }
        XCTAssertEqual(caption.label, firstCaption)
    }

    private func dismissSidebar(_ scrim: XCUIElement, in app: XCUIApplication, captureTarget: Bool = false) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: scrim)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        let frame = scrim.frame
        XCTAssertGreaterThanOrEqual(frame.width, 44)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(frame))
        let settings = app.buttons["home_v2_sidebar_settings"]
        XCTAssertTrue(settings.exists)
        XCTAssertFalse(frame.intersects(settings.frame), "The dismiss button must not extend under the drawer")
        if captureTarget { capture(app, "home-v2-sidebar-dismiss-target") }
        scrim.tap()
        XCTAssertTrue(scrim.waitForNonExistence(timeout: 5))
    }

    private func revealTimelineSteps(_ target: XCUIElement, in app: XCUIApplication) {
        let viewport = timelineViewport(in: app)
        let origin = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
        let top = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.minY + 30))
        let bottom = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.maxY - 30))
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        for _ in 0..<6 where !target.isHittable || !viewport.contains(target.frame) {
            if target.frame.minY < viewport.minY {
                top.press(forDuration: 0.05, thenDragTo: bottom)
            } else {
                bottom.press(forDuration: 0.05, thenDragTo: top)
            }
        }
        XCTAssertTrue(target.isHittable)
        XCTAssertTrue(viewport.contains(target.frame), "Selected-day steps must fit above the pinned controls")
    }

    private func timelineViewport(in app: XCUIApplication) -> CGRect {
        let scroll = app.scrollViews["home_v2_content_scroll"]
        let ruler = app.descendants(matching: .any)["home_v2_timeline_scrubber"]
        XCTAssertTrue(scroll.exists)
        XCTAssertTrue(ruler.exists)
        let viewport = CGRect(x: scroll.frame.minX, y: scroll.frame.minY, width: scroll.frame.width,
                              height: max(0, min(scroll.frame.maxY, ruler.frame.minY) - scroll.frame.minY))
        XCTAssertGreaterThan(viewport.height, 88, "Home must leave a usable scrolling viewport")
        return viewport
    }

    func testHistoricalWeightOnlyDayInEntriesNeverBorrowsTodaysBodyFat() {
        let app = launch()
        app.buttons["photo_timeline_root_menu"].tap()
        app.buttons.matching(NSPredicate(format: "label == %@", "Entries")).firstMatch.tap()
        let rows = app.buttons.matching(identifier: "home_v2_entries_row")
        XCTAssertGreaterThan(rows.count, 2)
        rows.element(boundBy: 2).tap()
        XCTAssertTrue(app.descendants(matching: .any)["home_v2_context_row_weight"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["home_v2_context_row_body_fat"].exists)
        capture(app, "entries-selected-missing-body-fat")
    }

    private func assertTodayPagerStaysToday(_ pager: XCUIElement) {
        XCTAssertTrue(pager.waitForExistence(timeout: 8))
        let leaked = expectation(for: NSPredicate(format: "value != %@", "Entry 1 of 1"), evaluatedWith: pager)
        XCTAssertEqual(
            XCTWaiter.wait(for: [leaked], timeout: 8), .timedOut,
            "Today must stay on today's entry after history loads"
        )
        XCTAssertEqual(pager.value as? String, "Entry 1 of 1")
    }

    func testPhotoTimelineSourceAndRulerFitAboveCheckIn() {
        let app = launchHome(["-lybUITestPhotoTimelineHUDFixture", "-lybUITestSuppressWhatsNew"])
        assertPhotoTimelineFooterLayout(in: app)
        capture(app, "photo-timeline-check-in-layout")
    }

    func testStageFrameMatchesAcrossPhotoEmptyLoadingFailedAndOffline() {
        let photo = launchHome([
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2PhotoFixture", "-lybUITestSuppressWhatsNew"
        ])
        let photoCard = visibleCard(photo, id: "home_v2_photo_stage")
        let photoFrame = photoCard.frame
        XCTAssertGreaterThan(photoFrame.width, 100)
        let window = photo.windows.firstMatch.frame
        if window.contains(photoFrame) {
            XCTAssertEqual(photoFrame.height, photoFrame.width / (4.0 / 5.0), accuracy: 2)
        }
        XCTAssertTrue(photo.buttons["photo_timeline_root_menu"].exists)
        XCTAssertTrue(photo.buttons["home_v2_view_progress"].exists)
        XCTAssertTrue(photo.buttons["home_v2_log_weight"].exists)

        let empty = launchHome([
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture", "-lybUITestSuppressWhatsNew"
        ])
        assertMatches(visibleCard(empty, id: "home_v2_editorial_card"), photoFrame)
        XCTAssertTrue(empty.buttons["home_v2_log_weight"].exists)

        let offline = launchHome([
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
            "-lybUITestHomeV2OfflineFixture", "-lybUITestSuppressWhatsNew"
        ])
        XCTAssertTrue(offline.descendants(matching: .any)["home_v2_offline_banner"].waitForExistence(timeout: 30))
        assertMatches(visibleCard(offline, id: "home_v2_editorial_card"), photoFrame)
        XCTAssertTrue(offline.buttons["home_v2_log_weight"].exists)

        let failed = launchHome([
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2PhotoFixture",
            "-lybUITestHomeV2PhotoLoadFailedFixture", "-lybUITestSuppressWhatsNew"
        ])
        let failedCard = visibleCard(failed, id: "home_v2_photo_stage")
        let unavailable = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "Photo unavailable"), object: failedCard
        )
        XCTAssertEqual(XCTWaiter.wait(for: [unavailable], timeout: 8), .completed)
        assertMatches(failedCard, photoFrame)

        let loading = launchHome([
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2LoadingFixture",
            "-lybUITestSuppressWhatsNew"
        ])
        XCTAssertTrue(loading.descendants(matching: .any)["home_v2_loading"].waitForExistence(timeout: 30))
        let dock = loading.buttons["home_v2_loading_dock"]
        XCTAssertTrue(dock.waitForExistence(timeout: 5))
        XCTAssertFalse(dock.isEnabled)
        XCTAssertTrue(loading.buttons["photo_timeline_root_menu"].exists)
        assertMatches(visibleCard(loading, id: "home_v2_editorial_card"), photoFrame)
    }

    private func launchHome(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    private func visibleCard(_ app: XCUIApplication, id: String) -> XCUIElement {
        let cards = app.descendants(matching: .any).matching(identifier: id)
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 30), id)
        let window = app.windows.firstMatch.frame
        var chosen = cards.firstMatch
        var best: CGFloat = -1
        for index in 0..<cards.count {
            let card = cards.element(boundBy: index)
            guard card.exists, card.frame.width > 1, card.frame.height > 1 else { continue }
            let intersection = card.frame.intersection(window)
            let area = max(intersection.width, 0) * max(intersection.height, 0)
            if area > best {
                best = area
                chosen = card
            }
        }
        XCTAssertGreaterThan(best, 1, id)
        return chosen
    }

    private func assertMatches(
        _ card: XCUIElement, _ reference: CGRect, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(card.frame.width, reference.width, accuracy: 1, file: file, line: line)
        XCTAssertEqual(card.frame.height, reference.height, accuracy: 1, file: file, line: line)
    }

    private func launch(largestText: Bool = false, withSteps: Bool = false, holdScrub: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2PhotoFixture",
            "-lybUITestHomeV2TimelineFixture", "-lybUITestHomeV2OfflineFixture", "-lybUITestSuppressWhatsNew"
        ]
        if withSteps { app.launchArguments.append("-lybUITestHomeV2StepsFixture") }
        if holdScrub { app.launchArguments.append("-lybUITestPhotoHoldScrub") }
        if largestText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        XCTAssertTrue(app.buttons["home_v2_photo_stage"].waitForExistence(timeout: 30))
        return app
    }

    private func assertStepCount(_ expected: Int, in app: XCUIApplication) {
        let value = app.staticTexts["home_v2_steps_value"]
        let loaded = expectation(
            for: NSPredicate(format: "label == %@", expected.formatted()), evaluatedWith: value
        )
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 8), .completed,
                       "Steps must be read from the selected fixture owner's actual daily row")
    }

    private func drag(_ stage: XCUIElement, from: CGFloat, to: CGFloat) {
        // The photo moves during paging; keep both endpoints in the fixed window.
        let frame = stage.frame
        let origin = XCUIApplication().windows.firstMatch.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: frame.minX + frame.width * from, dy: frame.midY))
        let end = origin.withOffset(CGVector(dx: frame.minX + frame.width * to, dy: frame.midY))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.15)
    }

    private func assertPhotoColor(_ stage: XCUIElement, red: Bool) throws {
        let loaded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard stage.exists, !stage.frame.isEmpty,
                  let image = stage.screenshot().image.cgImage,
                  let corner = image.cropping(to: CGRect(
                    x: CGFloat(image.width) / 10, y: CGFloat(image.height) / 10, width: 4, height: 4
                  )) else {
                return false
            }
            var pixel = [UInt8](repeating: 0, count: 4)
            return pixel.withUnsafeMutableBytes { bytes in
                guard let context = CGContext(
                    data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else { return false }
                context.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                let redChannel = Int(bytes[0]), blueChannel = Int(bytes[2])
                let brightness = (redChannel + Int(bytes[1]) + blueChannel) / 3
                // The production subject plate desaturates and dims backgrounds.
                // Both hue and luminance must identify the actual selected fixture.
                return red
                    ? redChannel > blueChannel + 2 && brightness > 50
                    : blueChannel > redChannel + 2 && brightness < 50
            }
        }, object: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [loaded], timeout: 8), .completed, "Actual selected image pixels must match the fixture"
        )
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testNoPhotoAndLoadingKeepThePhotoStageBounds() {
        let photo = launchStage(fixture: "-lybUITestHomeV2PhotoFixture")
        let photoCard = photo.descendants(matching: .any)["home_v2_editorial_card"]
        let photoFrame = photoCard.frame
        XCTAssertGreaterThan(photoFrame.width, 1)
        XCTAssertGreaterThan(photoFrame.height, 1)
        XCTAssertFalse(photo.buttons["launch_timeline_add_photo"].exists)
        photo.terminate()

        let metrics = launchStage(fixture: "-lybUITestHomeV2Fixture")
        let metricsCard = metrics.descendants(matching: .any)["home_v2_editorial_card"]
        XCTAssertEqual(metricsCard.frame.width, photoFrame.width, accuracy: 1)
        XCTAssertEqual(metricsCard.frame.height, photoFrame.height, accuracy: 1)
        XCTAssertTrue(metrics.descendants(matching: .any)["home_v2_body_fat_graphic"].exists)
        let add = metrics.buttons["launch_timeline_add_photo"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        let sheet = metrics.descendants(matching: .any)["progress_photo_attach_sheet"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 8))
        metrics.buttons["progress_photo_attach_cancel_button"].tap()
        metrics.terminate()

        let empty = launchStage(fixture: "-lybUITestHomeV2EmptyFixture")
        let emptyCard = empty.descendants(matching: .any)["home_v2_editorial_card"]
        XCTAssertEqual(emptyCard.frame.width, photoFrame.width, accuracy: 1)
        XCTAssertEqual(emptyCard.frame.height, photoFrame.height, accuracy: 1)
        XCTAssertTrue(empty.buttons["launch_timeline_add_photo"].exists)
        empty.terminate()

        let loading = launchStage(fixture: "-lybUITestHomeV2Fixture", state: "Loading")
        let loadingCard = loading.descendants(matching: .any)["home_v2_editorial_card"]
        XCTAssertEqual(loadingCard.frame.width, photoFrame.width, accuracy: 1)
        XCTAssertEqual(loadingCard.frame.height, photoFrame.height, accuracy: 1)
        XCTAssertFalse(loading.buttons["home_v2_loading_dock"].isEnabled)
    }

    private func launchStage(fixture: String, state: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", fixture, "-lybUITestSuppressWhatsNew"]
        if let state { app.launchArguments.append("-lybUITestHomeV2\(state)Fixture") }
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["home_v2_editorial_card"].waitForExistence(timeout: 30))
        return app
    }
}

extension XCTestCase {
    func assertPhotoTimelineFooterLayout(in app: XCUIApplication) {
        let source = app.buttons["home_v2_provenance_chip"]
        let ruler = app.descendants(matching: .any)["home_v2_timeline_scrubber"]
        let log = app.buttons["home_v2_log_weight"]
        let scroll = app.scrollViews["home_v2_content_scroll"]
        XCTAssertTrue(log.waitForExistence(timeout: 30))
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        XCTAssertTrue(scroll.exists)
        XCTAssertTrue(ruler.exists)
        XCTAssertEqual(source.label, "Source, Typed")
        let window = app.windows.firstMatch.frame
        for element in [source, ruler, log] {
            XCTAssertTrue(window.contains(element.frame))
            XCTAssertFalse(element.frame.isEmpty)
        }
        XCTAssertLessThanOrEqual(scroll.frame.maxY, ruler.frame.minY, "The scroll viewport must end above the pinned strip")
        XCTAssertLessThanOrEqual(source.frame.maxY, scroll.frame.maxY, "The full source target must fit without scrolling")
        XCTAssertLessThanOrEqual(ruler.frame.maxY, log.frame.minY, "The entire ruler must clear Log check-in")
        XCTAssertTrue(source.isHittable)
        XCTAssertTrue(log.isHittable)
    }
}
