import UIKit
import Vision
import XCTest

final class HomeV2TimelineIntegrationUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testPhotoHoldScrubsBothDirectionsThenAnotherHoldRestoresTap() {
        let app = launch(withSteps: true)
        let stage = app.buttons["home_v2_photo_stage"]
        let chart = todayChart(in: app)
        let today = assertRestingChart(chart)
        let caption = app.staticTexts["home_v2_photo_caption"]
        let headline = app.buttons["home_v2_body_fat_graphic"]
        let date = caption.label, initialValue = headline.label
        assertStepCount(6_000, in: app)
        let close = app.buttons["home_v2_viewer_close"]
        // The weekly photo no longer scrubs; both hold-drag directions must leave the chart alone.
        let directions: [(CGFloat, CGFloat)] = [(0.9, 0.15), (0.15, 0.9)]
        for (from, to) in directions {
            point(stage, at: from).press(forDuration: 1.3, thenDragTo: point(stage, at: to))
            XCTAssertFalse(close.exists)
            XCTAssertEqual(chart.value as? String, today)
            XCTAssertEqual(caption.label, date)
            XCTAssertEqual(headline.label, initialValue)
            assertStepCount(6_000, in: app)
        }
        stage.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 5))
    }

    func testPhotoScrubResetsWhenNavigatingAwayAndBack() {
        let app = launch()
        let stage = app.buttons["home_v2_photo_stage"]
        let chart = todayChart(in: app)
        let today = assertRestingChart(chart)
        // Historical Context and every header way out must return to the chart's resting day.
        openChartDay(at: 0.03, in: app)
        app.buttons["home_v2_context_close"].tap()
        openChartDay(at: 0.12, in: app)
        XCTAssertTrue(contextRow("body_fat", in: app).label.contains("16.9"))
        app.buttons["home_v2_context_close"].tap()
        let you = app.buttons["home_v2_profile"]
        for cycle in 0..<3 {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: you)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
            you.tap()
            let page = app.descendants(matching: .any)["home_v2_you"]
            XCTAssertTrue(page.waitForExistence(timeout: 5), "Each single photo tap must open your page. \(app.debugDescription)")
            closeYouPage(page, in: app, captureTarget: cycle == 0)
            XCTAssertEqual(chart.value as? String, today)
            XCTAssertFalse(app.buttons["home_v2_viewer_close"].exists)
        }
        let start = you.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 280, dy: 22))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -220, dy: 0)))
        XCTAssertFalse(app.descendants(matching: .any)["home_v2_you"].waitForExistence(timeout: 2))
        XCTAssertTrue(you.isHittable, "A leftward swipe on Today opens nothing now that the menu is gone")
        XCTAssertEqual(chart.value as? String, today)
        app.openNewestDay()
        XCTAssertTrue(contextRow("body_fat", in: app).label.contains("15.8"), "A single tap still opens the day")
        app.buttons["home_v2_context_close"].tap()
        app.buttons["home_v2_entries_back"].tap()
        reveal(stage, in: app.scrollViews["home_v2_content_scroll"])
        stage.tap()
        XCTAssertTrue(app.buttons["home_v2_viewer_close"].waitForExistence(timeout: 5))
        app.buttons["home_v2_viewer_close"].tap()
        assertPhotoLibraryLivesBehindThePhotosIcon(in: app)
    }

    private func closeYouPage(_ page: XCUIElement, in app: XCUIApplication, captureTarget: Bool = false) {
        let close = app.buttons["home_v2_you_close"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: close)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        let frame = close.frame
        XCTAssertGreaterThanOrEqual(frame.width, 44)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(frame))
        let photo = app.buttons["home_v2_you_photo"]
        XCTAssertTrue(photo.exists)
        XCTAssertFalse(frame.intersects(photo.frame), "The close button must not extend under the page's photo")
        if captureTarget { capture(app, "home-v2-you-from-today") }
        close.tap()
        XCTAssertTrue(page.waitForNonExistence(timeout: 5))
    }

    private func assertPhotoLibraryLivesBehindThePhotosIcon(in app: XCUIApplication) {
        let photos = app.buttons["home_v2_photos"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: photos)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        XCTAssertEqual(photos.label, "Photos")
        XCTAssertFalse(app.buttons["home_v2_all_photos_row"].exists)
        photos.tap()
        XCTAssertTrue(app.staticTexts["home_v2_all_photos"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["home_v2_all_photos_cell"].firstMatch.waitForExistence(timeout: 5))
    }

    func testHorizontalPhotoDragPagesPixelsAndMetricsWithoutOpeningViewer() throws {
        let app = launch(withSteps: true)
        let stage = app.buttons["home_v2_photo_stage"]
        let caption = app.staticTexts["home_v2_photo_caption"]
        let weight = app.buttons["home_v2_weight_summary"]
        XCTAssertTrue(caption.waitForExistence(timeout: 8))
        let chart = todayChart(in: app)
        let today = assertRestingChart(chart)
        let firstCaption = caption.label, firstWeight = weight.label
        XCTAssertTrue(firstWeight.contains("181.0"), firstWeight)
        assertStepCount(6_000, in: app)
        assertPhotoColor(stage, red: true)
        point(stage, at: 0.85).press(forDuration: 0.05, thenDragTo: point(stage, at: 0.3))
        XCTAssertEqual(caption.label, firstCaption, "A drag on Today cannot page into older samples")
        XCTAssertEqual(weight.label, firstWeight)
        assertStepCount(6_000, in: app)
        XCTAssertTrue(app.buttons["home_v2_log_weight"].isHittable)
        XCTAssertFalse(app.buttons["home_v2_viewer_close"].exists)
        assertPhotoColor(stage, red: true)
        capture(app, "timeline-today-stays-red")
        XCTAssertEqual(chart.value as? String, today)
        stage.tap()
        XCTAssertTrue(
            app.buttons["home_v2_viewer_close"].waitForExistence(timeout: 5), "An intentional tap still opens the photo"
        )
    }

    func testSelectedWeightOnlyDayNeverBorrowsTodaysBodyFat() {
        let app = launch()
        let chart = todayChart(in: app)
        let today = assertRestingChart(chart)
        reveal(chart, in: app.scrollViews["home_v2_content_scroll"])
        point(chart, at: 0.95).press(forDuration: 0.05, thenDragTo: point(chart, at: 0.63))
        XCTAssertEqual(chart.value as? String, today, "Releasing the scrub restores today's body fat")
        openChartDay(at: 0.63, in: app)
        XCTAssertTrue(contextRow("body_fat", in: app).label.contains("16.2"), "The chart opens the older reading")
        let calendar = Calendar.current
        let prior = calendar.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        let day = app.buttons["home_v2_context_day_\(calendar.component(.day, from: prior))"]
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: window.frame.width / 2 - 60, dy: day.frame.midY - window.frame.minY))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 125, dy: 0)))
        XCTAssertTrue(contextRow("weight", in: app).label.contains("183.9"))
        XCTAssertFalse(app.descendants(matching: .any)["home_v2_context_row_body_fat"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["home_v2_context_row_ffmi"].exists)
        app.buttons["home_v2_context_close"].tap()
        XCTAssertEqual(chart.value as? String, today)
        XCTAssertTrue(app.buttons["home_v2_ffmi_summary"].exists)
        capture(app, "timeline-today-keeps-its-body-fat")
    }

    func testVerticalRulerDragDoesNotSelectOrNavigateAndHorizontalScrubStillWorks() {
        let app = launch(largestText: true)
        let chart = todayChart(in: app)
        let scroll = app.scrollViews["home_v2_content_scroll"]
        reveal(chart, in: scroll)
        let originalDate = assertRestingChart(chart)
        let originalY = chart.frame.minY
        let start = point(chart, at: 0.12)
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -110)))
        XCTAssertLessThan(chart.frame.minY, originalY - 10, "A vertical chart gesture must scroll Today")
        XCTAssertEqual(chart.value as? String, originalDate)
        XCTAssertFalse(app.staticTexts["home_v2_context"].exists)
        XCTAssertTrue(app.buttons["home_v2_log_weight"].isHittable)
        XCTAssertFalse(app.buttons["home_v2_viewer_close"].exists)
        reveal(chart, in: scroll)
        point(chart, at: 0.95).press(forDuration: 0.05, thenDragTo: point(chart, at: 0.05))
        XCTAssertEqual(chart.value as? String, originalDate, "The headline returns to Today when scrubbing ends")
        XCTAssertTrue(app.windows.firstMatch.frame.contains(app.buttons["home_v2_log_weight"].frame))
        capture(app, "timeline-ruler-largest-text")
        openChartDay(at: 0.12, in: app)
        XCTAssertTrue(contextRow("body_fat", in: app).label.contains("16.9"), "The chart still opens historical Context")
    }

    func testBodyFatCheckInUpdatesSelectedHistoricalPhotoWithoutChangingWeight() throws {
        let app = launch(extra: ["-lybUITestEntryBodyFatPrimary", "-lybUITestHomeEntryEditPreservation"])
        assertPhotoColor(app.buttons["home_v2_photo_stage"], red: true)
        openHistoricalWeightOnlyDay(in: app)
        let weight = contextRow("weight", in: app)
        XCTAssertTrue(weight.label.contains("183.9"))
        XCTAssertTrue(app.buttons["home_v2_context_photo"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["home_v2_context_row_body_fat"].exists)
        app.buttons["home_v2_edit_entry"].tap()
        let field = app.textFields["home_v2_log_sheet_body_fat"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        XCTAssertNotEqual(field.value as? String, "15.8", "Historical editing must not preload today's body fat")
        field.tap()
        field.typeText("17.5")
        app.buttons["home_v2_edit_done_editing"].tap()
        app.buttons["home_v2_log_sheet_save"].tap()
        XCTAssertTrue(app.buttons["home_v2_edit_entry"].waitForExistence(timeout: 8))
        XCTAssertTrue(contextRow("body_fat", in: app).label.contains("17.5"))
        XCTAssertTrue(weight.label.contains("183.9"), "Saving body fat must not change the historical weight")
        XCTAssertTrue(app.buttons["home_v2_context_photo"].exists)
        capture(app, "timeline-imported-history-unchanged")
        app.buttons["home_v2_context_close"].tap()
        app.buttons["home_v2_entries_back"].tap()
        let today = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(today.waitForExistence(timeout: 8))
        XCTAssertTrue(today.label.contains("15.8 percent"))
        XCTAssertFalse(app.staticTexts["home_v2_logged_sentence"].exists, "A historical edit is not a check-in for today")
    }

    func testSelectedDayStepsAtLargestTextFollowThePhotoAndRemainReachable() throws {
        let app = launch(largestText: true, withSteps: true)
        let stage = app.buttons["home_v2_photo_stage"]
        let caption = app.staticTexts["home_v2_photo_caption"]
        let chart = todayChart(in: app)
        let today = assertRestingChart(chart)
        let firstCaption = caption.label
        assertPhotoColor(stage, red: true)
        capture(app, "timeline-steps-ax5-photo-0")
        let summary = app.buttons["home_v2_steps_summary"]
        reveal(summary, in: app.scrollViews["home_v2_content_scroll"])
        assertStepCount(6_000, in: app)
        try assertRenderedSteps("6,000", in: summary)
        capture(app, "timeline-steps-ax5-value-0")
        XCTAssertFalse(app.buttons["home_v2_viewer_close"].exists)
        openChartDay(at: 0.63, in: app)
        let steps = contextRow("steps", in: app)
        reveal(steps, in: app.scrollViews.firstMatch)
        XCTAssertTrue(steps.label.contains("8,000"), steps.label)
        try assertRenderedSteps("8,000", in: steps)
        XCTAssertTrue(app.buttons["home_v2_context_photo"].exists, "The selected date keeps its own photo")
        app.buttons["home_v2_context_close"].tap()
        XCTAssertEqual(caption.label, firstCaption)
        XCTAssertEqual(chart.value as? String, today)
    }

    private func assertRenderedSteps(_ value: String, in element: XCUIElement) throws {
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = ["en-US"]
        try VNImageRequestHandler(data: element.screenshot().pngRepresentation).perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        XCTAssertTrue(lines.contains { $0.contains(value) }, "\(value) must render in one line, got \(lines)")
    }

    private func reveal(_ target: XCUIElement, in scroll: XCUIElement) {
        XCTAssertTrue(scroll.exists)
        let viewport = scroll.frame
        XCTAssertGreaterThan(viewport.height, 88)
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        for _ in 0..<8 where !target.isHittable || !viewport.contains(target.frame) {
            if target.frame.minY < viewport.minY { scroll.swipeDown() } else { scroll.swipeUp() }
        }
        XCTAssertTrue(target.isHittable)
        XCTAssertTrue(viewport.contains(target.frame), "The entire element must fit in the visible scrolling area")
    }

    func testHistoricalWeightOnlyDayInEntriesNeverBorrowsTodaysBodyFat() {
        let app = launch()
        openHistoricalWeightOnlyDay(in: app)
        XCTAssertTrue(contextRow("weight", in: app).label.contains("183.9"))
        XCTAssertFalse(app.descendants(matching: .any)["home_v2_context_row_body_fat"].exists)
        capture(app, "entries-selected-missing-body-fat")
    }

    private func openHistoricalWeightOnlyDay(in app: XCUIApplication) {
        let entries = app.buttons["home_v2_calendar"]
        XCTAssertTrue(entries.waitForExistence(timeout: 30))
        XCTAssertEqual(entries.label, "Entries")
        entries.tap()
        let rows = app.buttons.matching(identifier: "home_v2_entries_row")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 8))
        XCTAssertGreaterThan(rows.count, 2)
        let historical = rows.matching(NSPredicate(format: "label CONTAINS %@", "183.9")).firstMatch
        XCTAssertTrue(historical.exists)
        historical.tap()
    }

    private func todayChart(in app: XCUIApplication) -> XCUIElement {
        let chart = app.descendants(matching: .any)["home_v2_today_chart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 8))
        return chart
    }

    private func assertRestingChart(_ chart: XCUIElement) -> String {
        let today = "15.8 percent, \(Date().formatted(.dateTime.month(.wide).day()))"
        let loaded = expectation(for: NSPredicate(format: "value == %@", today), evaluatedWith: chart)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 8), .completed)
        return today
    }

    /// Without the menu's edge strip, a day tap anywhere on the chart opens that day.
    private func openChartDay(at fraction: CGFloat, in app: XCUIApplication) {
        let chart = todayChart(in: app)
        reveal(chart, in: app.scrollViews["home_v2_content_scroll"])
        point(chart, at: fraction).tap()
        XCTAssertTrue(app.staticTexts["home_v2_context"].waitForExistence(timeout: 5))
    }

    private func contextRow(_ metric: String, in app: XCUIApplication) -> XCUIElement {
        let row = app.descendants(matching: .any)["home_v2_context_row_\(metric)"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        return row
    }

    func testPhotoTimelineSourceAndRulerFitAboveCheckIn() {
        let app = launchHome(["-lybUITestHomeV2Fixture"])
        assertPhotoTimelineFooterLayout(in: app)
        capture(app, "photo-timeline-check-in-layout")
        app.openAskFromToday()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "Today's composer opens Ask with the keyboard up")
        let composer = app.descendants(matching: .any)["chat_composer_shell"]
        XCTAssertLessThanOrEqual(composer.frame.maxY, keyboard.frame.minY)
        app.closeAsk()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        assertPhotoTimelineFooterLayout(in: app)
    }

    func testStageFrameMatchesAcrossPhotoEmptyLoadingFailedAndOffline() {
        let photoFixtures = ["-lybUITestHomeV2PhotoFixture", "-lybUITestHomeV2TimelineFixture"]
        let photo = launchHome(photoFixtures)
        let photoStage = photo.buttons["home_v2_photo_stage"]
        assertPhotoColor(photoStage, red: true)
        let photoFrame = photoStage.frame
        XCTAssertGreaterThan(photoFrame.width, 100)
        XCTAssertEqual(photoFrame.width / photoFrame.height, 1.25, accuracy: 0.02)
        XCTAssertTrue(photo.windows.firstMatch.frame.contains(photoFrame))
        let plus = photo.buttons["home_v2_log_weight"]
        let checkInFrame = plus.frame
        XCTAssertTrue(plus.isHittable)
        XCTAssertTrue(photo.buttons["home_v2_body_fat_graphic"].exists)

        for argument in ["-lybUITestHomeV2OfflineFixture", "-lybUITestHomeV2PhotoLoadFailedFixture"] {
            let app = launchHome(photoFixtures + [argument])
            let stage = app.buttons["home_v2_photo_stage"]
            XCTAssertTrue(stage.waitForExistence(timeout: 30))
            assertSameFrame(stage, as: photoFrame)
            assertSameFrame(app.buttons["home_v2_log_weight"], as: checkInFrame)
            if argument == "-lybUITestHomeV2OfflineFixture" {
                XCTAssertEqual(app.descendants(matching: .any)["home_v2_offline"].label, "Offline. Logging still works.")
                assertPhotoColor(stage, red: true)
            } else {
                assertPhotoColor(stage, red: false)
            }
        }
        // Empty Today and the loading skeleton have no photo slot. Their pinned composer must not move.
        assertNoPhotoState("-lybUITestHomeV2EmptyFixture", marker: "home_v2_day_zero", checkInFrame: checkInFrame)
        assertNoPhotoState("-lybUITestHomeV2LoadingFixture", marker: "home_v2_loading", checkInFrame: checkInFrame)
    }

    private func assertSameFrame(_ element: XCUIElement, as reference: CGRect) {
        XCTAssertTrue(element.exists)
        let frame = element.frame
        XCTAssertEqual(frame.minX, reference.minX, accuracy: 1)
        XCTAssertEqual(frame.minY, reference.minY, accuracy: 1)
        XCTAssertEqual(frame.width, reference.width, accuracy: 1)
        XCTAssertEqual(frame.height, reference.height, accuracy: 1)
    }

    private func assertNoPhotoState(_ fixture: String, marker: String, checkInFrame: CGRect) {
        let app = launchHome([fixture])
        XCTAssertTrue(app.descendants(matching: .any)[marker].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["home_v2_photo_stage"].exists)
        let plus = app.buttons["home_v2_log_weight"]
        assertSameFrame(plus, as: checkInFrame)
        XCTAssertTrue(plus.isEnabled && plus.isHittable)
        for header in ["home_v2_profile", "home_v2_photos", "home_v2_calendar"] {
            XCTAssertTrue(app.buttons[header].isHittable, header)
        }
    }

    private func launchHome(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestSuppressWhatsNew"] + arguments
        app.forwardActualXCTestContext()
        app.launch()
        return app
    }

    private func launch(largestText: Bool = false, withSteps: Bool = false, extra: [String] = []) -> XCUIApplication {
        var arguments = ["-lybUITestHomeV2PhotoFixture", "-lybUITestHomeV2TimelineFixture", "-lybUITestHomeV2OfflineFixture"]
        if withSteps { arguments.append("-lybUITestHomeV2StepsFixture") }
        if largestText {
            arguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        let app = launchHome(arguments + extra)
        XCTAssertTrue(app.buttons["home_v2_photo_stage"].waitForExistence(timeout: 30))
        return app
    }

    private func assertStepCount(_ expected: Int, in app: XCUIApplication) {
        let value = app.buttons["home_v2_steps_summary"]
        let loaded = expectation(
            for: NSPredicate(format: "label CONTAINS %@", expected.formatted()), evaluatedWith: value
        )
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 8), .completed,
                       "Steps must be read from the selected fixture owner's actual daily row")
    }

    private func point(_ element: XCUIElement, at fraction: CGFloat) -> XCUICoordinate {
        element.coordinate(withNormalizedOffset: CGVector(dx: fraction, dy: 0.5))
    }

    private func assertPhotoColor(_ stage: XCUIElement, red: Bool) {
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
                let greenChannel = Int(bytes[1])
                return redChannel > max(greenChannel, blueChannel) + 20
            }
        }, object: nil)
        loaded.isInverted = !red
        XCTAssertEqual(
            XCTWaiter.wait(for: [loaded], timeout: red ? 8 : 3), .completed,
            "Expected \(red ? "the red fixture to load" : "the placeholder to remain without red fixture pixels")"
        )
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testNoPhotoAndLoadingKeepThePhotoStageBounds() {
        let photo = launchHome(["-lybUITestHomeV2PhotoFixture"])
        XCTAssertTrue(photo.buttons["home_v2_photo_stage"].waitForExistence(timeout: 30))
        let viewport = photo.scrollViews["home_v2_content_scroll"].frame
        let checkInFrame = photo.buttons["home_v2_log_weight"].frame
        XCTAssertFalse(photo.buttons["launch_timeline_add_photo"].exists)

        // The non-photo states no longer reserve a photo-sized gap. Check the shared viewport and photo entry paths.
        let metrics = launchHome(["-lybUITestHomeV2Fixture"])
        XCTAssertTrue(metrics.buttons["home_v2_body_fat_graphic"].waitForExistence(timeout: 30))
        XCTAssertFalse(metrics.buttons["home_v2_photo_stage"].exists)
        assertSameFrame(metrics.scrollViews["home_v2_content_scroll"], as: viewport)
        metrics.openNewestDay()
        let add = metrics.buttons["home_v2_context_add_photo"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        let sheet = metrics.descendants(matching: .any)["progress_photo_attach_sheet"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 8))
        metrics.buttons["progress_photo_attach_cancel_button"].tap()

        let empty = launchHome(["-lybUITestHomeV2EmptyFixture"])
        XCTAssertTrue(empty.staticTexts["home_v2_day_zero"].waitForExistence(timeout: 30))
        XCTAssertFalse(empty.buttons["home_v2_photo_stage"].exists)
        let checkIn = empty.buttons["home_v2_log_weight"]
        assertSameFrame(checkIn, as: checkInFrame)
        checkIn.tap()
        empty.selectCheckInTab("photos")
        XCTAssertTrue(empty.buttons["Choose Photos"].waitForExistence(timeout: 8))

        let loading = launchHome(["-lybUITestHomeV2LoadingFixture"])
        XCTAssertTrue(loading.descendants(matching: .any)["home_v2_loading"].waitForExistence(timeout: 30))
        assertSameFrame(loading.scrollViews["home_v2_content_scroll"], as: viewport)
        XCTAssertTrue(loading.buttons["home_v2_log_weight"].isEnabled)
    }
}

extension XCTestCase {
    func assertPhotoTimelineFooterLayout(in app: XCUIApplication) {
        let headline = app.buttons["home_v2_body_fat_graphic"]
        let chart = app.descendants(matching: .any)["home_v2_today_chart"]
        let log = app.buttons["home_v2_log_weight"]
        let composer = app.buttons["home_v2_composer_field"]
        let scroll = app.scrollViews["home_v2_content_scroll"]
        XCTAssertTrue(headline.waitForExistence(timeout: 30))
        XCTAssertTrue(chart.waitForExistence(timeout: 8))
        XCTAssertTrue(scroll.exists)
        XCTAssertTrue(headline.label.contains("Entered by you"), headline.label)
        let window = app.windows.firstMatch.frame
        for element in [headline, chart, log, composer] {
            XCTAssertTrue(window.contains(element.frame))
            XCTAssertFalse(element.frame.isEmpty)
        }
        XCTAssertLessThanOrEqual(headline.frame.maxY, chart.frame.minY)
        XCTAssertTrue(scroll.frame.contains(chart.frame), "The full chart must fit above the composer")
        XCTAssertLessThanOrEqual(scroll.frame.maxY, min(log.frame.minY, composer.frame.minY))
        XCTAssertTrue(headline.isHittable && log.isHittable && composer.isHittable)
    }
}
