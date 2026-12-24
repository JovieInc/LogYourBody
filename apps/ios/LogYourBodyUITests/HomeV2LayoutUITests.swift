import XCTest

/// Guards Today's composer and rows against content that exceeds a compact viewport.
final class HomeV2LayoutUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testPhotoOfflineDockIsFullyVisibleAndOpensLogSheet() {
        let app = launch(photo: true, state: "Offline")
        assertDockVisible(in: app, identifier: "home_v2_log_weight", screenshot: "photo-offline-dock")
        XCTAssertTrue(app.descendants(matching: .any)["home_v2_offline"].exists, "Offline shows the crossed-out cloud")
        app.buttons["home_v2_log_weight"].tap()
        XCTAssertTrue(app.staticTexts["home_v2_log_sheet"].waitForExistence(timeout: 8))
    }

    func testPhotoOfflineAtLargestTextKeepsDockPinnedAndDetailsReachable() {
        let app = launch(photo: true, state: "Offline", largestText: true)
        assertDockVisible(in: app, identifier: "home_v2_log_weight", screenshot: "photo-offline-largest-text")
        assertReachableByScrolling("home_v2_weight_summary", in: app)
        assertDockVisible(in: app, identifier: "home_v2_log_weight", screenshot: "photo-offline-largest-text-scrolled")
        app.buttons["home_v2_log_weight"].tap()
        XCTAssertTrue(app.staticTexts["home_v2_log_sheet"].waitForExistence(timeout: 8))
    }

    func testPhotoHealthOffAtLargestTextKeepsConnectDockVisible() {
        let app = launch(photo: true, state: "HealthOff", largestText: true)
        assertDockVisible(in: app, identifier: "home_v2_connect_health", screenshot: "photo-health-off-largest-text")
        assertHealthLabelCanWrap(in: app)
        assertReachableByScrolling("home_v2_weight_summary", in: app)
        assertDockVisible(in: app, identifier: "home_v2_connect_health", screenshot: "photo-health-off-largest-text-scrolled")
    }

    func testMetricOfflineAtLargestTextKeepsLogDockAndDetailsReachable() {
        let app = launch(photo: false, state: "Offline", largestText: true)
        assertDockVisible(in: app, identifier: "home_v2_log_weight", screenshot: "metric-offline-largest-text")
        XCTAssertTrue(app.buttons["home_v2_context_button"].isHittable, "The calendar keeps today's details one tap away")
        assertReachableByScrolling("home_v2_ffmi_summary", in: app)
        assertDockVisible(in: app, identifier: "home_v2_log_weight", screenshot: "metric-offline-largest-text-scrolled")
        app.buttons["home_v2_log_weight"].tap()
        XCTAssertTrue(app.staticTexts["home_v2_log_sheet"].waitForExistence(timeout: 8))
    }

    func testMetricHealthOffAtLargestTextKeepsManualLoggingReachable() {
        let app = launch(photo: false, state: "HealthOff", largestText: true)
        assertDockVisible(in: app, identifier: "home_v2_connect_health", screenshot: "metric-health-off-largest-text")
        assertHealthLabelCanWrap(in: app)
        assertReachableByScrolling("home_v2_ffmi_summary", in: app)
        assertDockVisible(in: app, identifier: "home_v2_connect_health", screenshot: "metric-health-off-largest-text-scrolled")
        app.buttons["home_v2_log_weight"].tap()
        XCTAssertTrue(app.staticTexts["home_v2_log_sheet"].waitForExistence(timeout: 8))
        capture(app, named: "revealed-link-manual-log-destination")
    }

    func testLogSheetHasOneHeadingAndKeepsEntryControls() {
        let app = launch(photo: false, state: "Offline")
        app.buttons["home_v2_log_weight"].tap()
        XCTAssertTrue(app.staticTexts["home_v2_log_sheet"].waitForExistence(timeout: 8))
        selectWeightEntry(in: app)
        capture(app, named: "single-log-weight-heading")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "Log weight")).count, 1)
        XCTAssertTrue(app.segmentedControls.firstMatch.exists)
        XCTAssertTrue(app.buttons["home_v2_log_sheet_plus"].exists)
        XCTAssertTrue(app.buttons["home_v2_log_sheet_save"].exists)
    }

    func testLogSheetEditsUnitsWithKeyboardAndCancelsWithoutChangingHome() {
        let app = launch(photo: false, state: "Offline")
        let originalWeight = app.buttons["home_v2_weight_summary"].label
        app.buttons["home_v2_log_weight"].tap()
        selectWeightEntry(in: app)
        let field = app.textFields["home_v2_log_sheet_value"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        XCTAssertTrue(app.datePickers["home_v2_log_sheet_date"].exists)
        capture(app, named: "polished-log-weight-compact")

        let unit = app.buttons["home_v2_log_sheet_unit"]
        XCTAssertTrue(unit.isHittable)
        XCTAssertLessThanOrEqual(
            field.frame.maxX, unit.frame.minX + 1,
            "The value and unit must sit side by side without drawing over each other"
        )
        XCTAssertEqual(app.buttons["home_v2_log_sheet_save"].label, "Save")
        selectMenuOption("kg", from: unit, in: app)
        XCTAssertEqual(unit.value as? String, "kg")
        selectMenuOption("lbs", from: unit, in: app)
        XCTAssertEqual(unit.value as? String, "lbs")

        replacePrefilledText("182.4", in: field)
        XCTAssertEqual(field.value as? String, "182.4")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let save = app.buttons["home_v2_log_sheet_save"]
        assertSaveReady(save)
        XCTAssertLessThanOrEqual(save.frame.maxY, app.keyboards.firstMatch.frame.minY)
        capture(app, named: "polished-log-weight-keyboard")

        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["home_v2_log_weight"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["home_v2_weight_summary"].label, originalWeight)
        XCTAssertFalse(app.buttons["home_v2_undo"].exists)
    }

    func testLogSheetAtLargestTextKeepsValueAndDetailsReachable() {
        let app = launch(photo: false, state: "Offline", largestText: true)
        app.buttons["home_v2_log_weight"].tap()
        selectWeightEntry(in: app)
        let field = app.textFields["home_v2_log_sheet_value"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        XCTAssertTrue(field.isHittable)
        capture(app, named: "polished-log-weight-largest-text")

        let scroll = app.scrollViews["home_v2_log_sheet_content"]
        let details = app.buttons["home_v2_log_sheet_details"]
        for _ in 0..<6 where !details.isHittable || !scroll.frame.contains(details.frame) {
            scroll.swipeUp()
        }
        XCTAssertTrue(details.isHittable)
        XCTAssertTrue(scroll.frame.contains(details.frame))
        let save = app.buttons["home_v2_log_sheet_save"]
        XCTAssertTrue(save.isHittable)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(save.frame))
        capture(app, named: "polished-log-weight-largest-text-scrolled")
        details.tap()
        XCTAssertTrue(app.staticTexts["Enter body fat percentage"].waitForExistence(timeout: 5))
    }

    func testEditorialCardKeepsFullBleedGeometryWithPhotoDataAndNoMeasurements() {
        // Today replaced the 4:5 card: an edge-to-edge chart and one composer geometry for photo, data and nothing.
        var expected: CGRect?
        for fixture in ["-lybUITestHomeV2PhotoFixture", "-lybUITestHomeV2Fixture", "-lybUITestHomeV2EmptyFixture"] {
            let app = launchEditorial(fixture: fixture)
            let window = app.windows.firstMatch.frame
            if fixture == "-lybUITestHomeV2EmptyFixture" {
                XCTAssertTrue(app.descendants(matching: .any)["home_v2_day_zero"].waitForExistence(timeout: 30))
            } else {
                let chart = app.descendants(matching: .any)["home_v2_today_chart"]
                XCTAssertTrue(chart.waitForExistence(timeout: 30))
                XCTAssertEqual(chart.frame.minX, window.minX, accuracy: 1)
                XCTAssertEqual(chart.frame.width, window.width, accuracy: 1)
            }
            let plus = app.buttons["home_v2_log_weight"].frame
            XCTAssertEqual(plus.minY, (expected ?? plus).minY, accuracy: 1, "The composer must not move between states")
            XCTAssertEqual(plus.minX, (expected ?? plus).minX, accuracy: 1)
            expected = expected ?? plus
            assertDockVisible(in: app, identifier: "home_v2_log_weight", screenshot: "editorial-\(fixture)")
            app.terminate()
        }
    }

    func testEditorialDataHeroLabelsVisualEstimate() {
        let app = launchEditorial(extra: ["-lybUITestHomeV2EstimateHeroFixture"])
        let graphic = app.descendants(matching: .any)["home_v2_body_fat_graphic"]
        XCTAssertTrue(graphic.waitForExistence(timeout: 30))
        XCTAssertTrue(graphic.label.contains("15.8 percent"))
        XCTAssertTrue(graphic.label.contains("Visual estimate"))
        XCTAssertFalse(graphic.label.contains("muscle"))
        capture(app, named: "editorial-visual-estimate")
        graphic.tap()
        XCTAssertTrue(app.descendants(matching: .any)["home_v2_progress_value"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["home_v2_progress_tab_body_fat"].isSelected,
                      "The body-fat number opens body fat; explicit metric taps choose their own workspace")
        capture(app, named: "revealed-link-progress-destination")
    }

    func testEditorialWeightOnlyHeroShowsActualSparseReadings() {
        for largestText in [false, true] {
            let app = launchEditorial(extra: ["-lybUITestHomeV2WeightOnlyHeroFixture"], largestText: largestText)
            let graphic = app.descendants(matching: .any)["home_v2_weight_graphic"]
            XCTAssertTrue(graphic.waitForExistence(timeout: 30), app.debugDescription)
            // Four saved weights in 30 days: 185.2 lb three weeks ago to 181.0 lb today.
            XCTAssertTrue(graphic.label.contains("181.0 lb"), graphic.label)
            XCTAssertEqual(app.staticTexts["home_v2_change_sentence"].label, "Down 4.2 lb in 30 days")
            let chart = app.descendants(matching: .any)["home_v2_today_chart"]
            XCTAssertTrue(chart.exists)
            XCTAssertEqual(chart.frame.width, app.windows.firstMatch.frame.width, accuracy: 1)
            XCTAssertFalse(app.descendants(matching: .any)["home_v2_body_fat_graphic"].exists)
            capture(app, named: largestText ? "editorial-weight-only-ax5" : "editorial-weight-only")
            assertReachableByScrolling("home_v2_body_fat_summary", in: app)
            XCTAssertTrue(app.buttons["home_v2_body_fat_summary"].label.contains("Add"), "Missing body fat is never invented")
            capture(app, named: largestText ? "editorial-weight-only-ax5-scrolled" : "editorial-weight-only-scrolled")
            app.terminate()
        }
    }

    func testEditorialSingleWeightDoesNotInventAHistory() {
        let launchedAt = Date()
        let app = launchEditorial(extra: ["-lybUITestHomeV2SingleWeightHeroFixture"])
        let graphic = app.descendants(matching: .any)["home_v2_weight_graphic"]
        XCTAssertTrue(graphic.waitForExistence(timeout: 30))
        XCTAssertTrue(graphic.label.contains("181.0 lb"), graphic.label)
        XCTAssertEqual(app.staticTexts["home_v2_change_sentence"].label, "No 30-day trend yet")
        assertSingleReadingChartShowsToday(in: app, launchedAt: launchedAt)
        capture(app, named: "editorial-single-weight")
        app.buttons["home_v2_log_weight"].tap()
        XCTAssertTrue(app.staticTexts["home_v2_log_sheet"].waitForExistence(timeout: 8))
    }

    func testEditorialSingleReadingDoesNotClaimAWeightTrendBehindPhotoOrBodyFat() {
        for photo in [false, true] {
            let launchedAt = Date()
            let app = launchEditorial(
                fixture: photo ? "-lybUITestHomeV2PhotoFixture" : "-lybUITestHomeV2Fixture",
                extra: ["-lybUITestHomeV2SingleReadingFixture"]
            )
            let bodyFat = app.descendants(matching: .any)["home_v2_body_fat_graphic"]
            XCTAssertTrue(bodyFat.waitForExistence(timeout: 30))
            if photo { XCTAssertTrue(app.buttons["home_v2_photo_stage"].exists) }
            XCTAssertTrue(bodyFat.label.contains("15.8 percent"))
            XCTAssertTrue(bodyFat.label.contains("Entered by you"))
            XCTAssertTrue(app.buttons["home_v2_weight_summary"].label.contains("181.0"))
            let sentence = app.staticTexts["home_v2_change_sentence"].label
            XCTAssertEqual(sentence, "No 30-day trend yet")
            XCTAssertFalse(sentence.contains("lb"), "A body-fat-led Today must not restore the removed weight-trend headline")
            XCTAssertFalse(app.staticTexts["No change in 30 days"].exists)
            assertSingleReadingChartShowsToday(in: app, launchedAt: launchedAt)
            capture(app, named: photo ? "editorial-single-reading-photo" : "editorial-single-reading-body-fat")
            app.terminate()
        }
    }

    func testEditorialEmptyAtLargestTextKeepsHealthAndLoggingReachable() {
        let app = launchEditorial(fixture: "-lybUITestHomeV2EmptyFixture", largestText: true)
        XCTAssertTrue(app.descendants(matching: .any)["home_v2_day_zero"].waitForExistence(timeout: 30))
        assertDockVisible(in: app, identifier: "home_v2_log_weight", screenshot: "editorial-empty-largest-text")
        let field = app.textFields["home_v2_composer_field"]
        XCTAssertTrue(field.isHittable)
        field.tap()
        field.typeText("181")
        let offer = app.staticTexts["home_v2_log_offer_text"]
        XCTAssertTrue(offer.waitForExistence(timeout: 5))
        XCTAssertEqual(offer.label, "Logs 181.0 lb for today")
        XCTAssertTrue(app.windows.firstMatch.frame.contains(offer.frame))
        capture(app, named: "editorial-empty-largest-text-scrolled")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3))
        app.buttons["home_v2_log_weight"].tap()
        XCTAssertTrue(app.staticTexts["home_v2_log_sheet"].waitForExistence(timeout: 8))
    }

    func testCompositionHomeShowsBodyFatFirstAndHonestSupportingMetrics() {
        for photo in [false, true] {
            let app = launchEditorial(fixture: photo ? "-lybUITestHomeV2PhotoFixture" : "-lybUITestHomeV2Fixture")
            let primary = app.descendants(matching: .any)["home_v2_body_fat_graphic"]
            XCTAssertTrue(primary.waitForExistence(timeout: 30))
            if photo { XCTAssertTrue(app.buttons["home_v2_photo_stage"].exists, "This week's photo sits above the number") }
            XCTAssertTrue(primary.label.contains("15.8"), primary.label)
            XCTAssertTrue(primary.label.contains("Entered by you"), primary.label)
            XCTAssertFalse(app.staticTexts["home_v2_change_sentence"].label.contains("lb"))
            XCTAssertEqual(app.buttons["home_v2_log_weight"].label, "Log check-in")
            capture(app, named: photo ? "composition-photo-primary" : "composition-data-primary")

            assertReachableByScrolling("home_v2_ffmi_summary", in: app)
            XCTAssertTrue(app.buttons["home_v2_ffmi_summary"].label.contains("21.9"))
            assertReachableByScrolling("home_v2_weight_summary", in: app)
            XCTAssertTrue(app.buttons["home_v2_weight_summary"].label.contains("181.0"))
            XCTAssertFalse(app.buttons["home_v2_steps_summary"].exists,
                           "The fixture has no daily step row; missing must not become zero or another day's total")
            capture(app, named: photo ? "composition-photo-context" : "composition-data-context")
            app.buttons["home_v2_log_weight"].tap()
            assertBodyFatEntry(in: app, expected: "15.8")
            app.terminate()
        }
    }

    func testSupportingMetricTapsOpenTheirOwnProgressWorkspace() {
        for metric in ["ffmi", "weight", "steps"] {
            let app = launchEditorial(extra: ["-lybUITestHomeV2StepsFixture"])
            XCTAssertTrue(app.descendants(matching: .any)["home_v2_body_fat_graphic"].waitForExistence(timeout: 30))
            let identifier = "home_v2_\(metric)_summary"
            assertReachableByScrolling(identifier, in: app)
            detailControl(identifier, in: app).tap()
            let tab = app.buttons["home_v2_progress_tab_\(metric)"]
            XCTAssertTrue(tab.waitForExistence(timeout: 8))
            XCTAssertTrue(tab.isSelected, "The \(metric) action must not fall back to generic body-fat Progress")
            XCTAssertTrue(app.descendants(matching: .any)["home_v2_progress_value"].exists)
            capture(app, named: "composition-progress-\(metric)")
            app.terminate()
        }
    }

    func testBodyFatCheckInRefreshesDataHeroWithoutSavingWeight() {
        let app = launchEditorial()
        let graphic = app.descendants(matching: .any)["home_v2_body_fat_graphic"]
        XCTAssertTrue(graphic.waitForExistence(timeout: 30))
        let weight = app.buttons["home_v2_weight_summary"].label
        app.buttons["home_v2_log_weight"].tap()
        assertBodyFatEntry(in: app, expected: "15.8")
        let field = app.textFields["Body fat percentage value"]
        replacePrefilledText("17.0", in: field)
        let save = app.buttons["home_v2_log_sheet_save"]
        assertSaveReady(save)
        save.tap()
        let refreshed = expectation(
            for: NSPredicate(format: "label CONTAINS %@", "17.0 percent"), evaluatedWith: graphic
        )
        XCTAssertEqual(XCTWaiter.wait(for: [refreshed], timeout: 8), .completed)
        XCTAssertEqual(app.buttons["home_v2_weight_summary"].label, weight)
        XCTAssertTrue(app.buttons["home_v2_ffmi_summary"].label.contains("21.6"))
        XCTAssertTrue(graphic.label.contains("Entered by you"), "Editing a value must preserve its recorded method")
        XCTAssertFalse(app.buttons["home_v2_undo"].exists)
        XCTAssertFalse(app.staticTexts["home_v2_logged_sentence"].exists)
        capture(app, named: "composition-body-fat-save-data")
        app.buttons["home_v2_log_weight"].tap()
        assertBodyFatEntry(in: app, expected: "17.0")
        capture(app, named: "composition-body-fat-method-after-save")
    }

    func testCompositionContextAtLargestTextKeepsEachSupportingMetricReachable() {
        let cases: [(name: String, fixture: String, extra: [String], rows: [String: String])] = [
            ("data", "-lybUITestHomeV2Fixture", [], ["ffmi": "21.9", "weight": "181.0"]),
            ("photo", "-lybUITestHomeV2PhotoFixture", [], ["ffmi": "21.9", "weight": "181.0"]),
            ("estimate", "-lybUITestHomeV2Fixture", ["-lybUITestHomeV2EstimateHeroFixture"], ["ffmi": "21.9", "weight": "181.0"]),
            ("single-weight", "-lybUITestHomeV2Fixture", ["-lybUITestHomeV2SingleWeightHeroFixture"], ["body_fat": "Add"])
        ]
        for item in cases {
            let app = launchEditorial(fixture: item.fixture, extra: item.extra, largestText: true)
            XCTAssertTrue(app.scrollViews["home_v2_content_scroll"].waitForExistence(timeout: 30))
            assertDockVisible(in: app, identifier: "home_v2_log_weight", screenshot: "composition-ax5-\(item.name)-primary")
            for (metric, expected) in item.rows.sorted(by: { $0.key < $1.key }) {
                assertReachableByScrolling("home_v2_\(metric)_summary", in: app)
                XCTAssertTrue(app.buttons["home_v2_\(metric)_summary"].label.contains(expected))
                capture(app, named: "composition-ax5-\(item.name)-\(metric)")
            }
            XCTAssertFalse(app.buttons["home_v2_steps_summary"].exists, "No step row is ever drawn as zero")
            app.terminate()
        }
    }

    func testBodyFatEditorAtLargestTextPreservesMethodUntilExplicitSelection() {
        let app = launchEditorial(fixture: "-lybUITestHomeV2PhotoFixture", largestText: true)
        XCTAssertTrue(app.buttons["home_v2_photo_stage"].waitForExistence(timeout: 30))
        let stage = app.descendants(matching: .any)["home_v2_body_fat_graphic"]
        let weight = app.buttons["home_v2_weight_summary"].label
        for (value, changesMethod) in [("17.0", false), ("18.0", true)] {
            app.buttons["home_v2_log_weight"].tap()
            XCTAssertTrue(app.staticTexts["home_v2_log_sheet"].waitForExistence(timeout: 8))
            if !changesMethod {
                assertBodyFatDateCanOpenWithoutChangingValue(in: app)
            }
            let method = app.descendants(matching: .any).matching(identifier: "home_v2_body_fat_method").firstMatch
            assertSheetControlReachable(method, in: app, screenshot: "body-fat-ax5-method-before-\(value)")
            XCTAssertEqual(method.value as? String, "Entered by you")
            if changesMethod {
                selectMenuOption("DEXA", from: method, in: app)
                XCTAssertEqual(method.value as? String, "DEXA")
            }
            let field = app.textFields["Body fat percentage value"]
            assertSheetControlReachable(field, in: app, screenshot: "body-fat-ax5-value-\(value)")
            replacePrefilledText(value, in: field)
            capture(app, named: "body-fat-ax5-keyboard-\(value)")
            let save = app.buttons["home_v2_log_sheet_save"]
            XCTAssertEqual(save.label, "Save Body Fat")
            assertSaveReady(save)
            XCTAssertTrue(app.windows.firstMatch.frame.contains(save.frame))
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
            XCTAssertLessThanOrEqual(save.frame.maxY, app.keyboards.firstMatch.frame.minY)
            XCTAssertLessThanOrEqual(field.frame.maxY, app.keyboards.firstMatch.frame.minY)
            XCTAssertLessThanOrEqual(field.frame.maxY, save.frame.minY, "Save must not cover the edited reading")
            let viewport = app.scrollViews["add_entry_content"].frame
            XCTAssertTrue(viewport.contains(field.frame), "The full styled field must be inside the scroll viewport: \(field.frame), \(viewport)")
            save.tap()
            let updated = expectation(for: NSPredicate(format: "label CONTAINS %@", value), evaluatedWith: stage)
            XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 8), .completed)
            XCTAssertTrue(stage.label.contains(changesMethod ? "From your DEXA scan" : "Entered by you"))
            XCTAssertEqual(app.buttons["home_v2_weight_summary"].label, weight)
            capture(app, named: "body-fat-ax5-saved-\(value)")
        }
        app.buttons["home_v2_log_weight"].tap()
        let method = app.descendants(matching: .any).matching(identifier: "home_v2_body_fat_method").firstMatch
        assertSheetControlReachable(method, in: app, screenshot: "body-fat-ax5-method-reopened")
        XCTAssertEqual(method.value as? String, "DEXA")
    }

    private func assertBodyFatDateCanOpenWithoutChangingValue(in app: XCUIApplication) {
        // The opened calendar must dismiss when the sheet title is tapped.
        // The date picker's own frame must then fit above Save. The modal
        // calendar container is not the Save button, and it must not remain
        // the date picker's frame.
        let picker = app.datePickers.firstMatch
        assertSheetControlReachable(picker, in: app, screenshot: "body-fat-ax5-date-before")
        let originalValue = picker.value as? String
        XCTAssertNotNil(originalValue)
        picker.tap()
        capture(app, named: "body-fat-ax5-date-open")
        app.staticTexts["home_v2_log_sheet"].tap()
        XCTAssertEqual(picker.value as? String, originalValue, "Opening the calendar must preserve the selected day")
        assertSheetControlReachable(picker, in: app, screenshot: "body-fat-ax5-date-dismissed")
    }

    private func assertSheetControlReachable(_ target: XCUIElement, in app: XCUIApplication, screenshot: String) {
        let scroll = app.scrollViews["add_entry_content"]
        XCTAssertTrue(scroll.exists || scroll.waitForExistence(timeout: 8))
        XCTAssertTrue(target.exists || target.waitForExistence(timeout: 5))
        let frame = scroll.frame
        let viewport = CGRect(x: frame.minX, y: frame.minY, width: frame.width,
                              height: max(0, min(frame.maxY, app.buttons["home_v2_log_sheet_save"].frame.minY) - frame.minY))
        XCTAssertGreaterThan(viewport.height, 88)
        let attempts = scrollToContain(target, in: viewport, app: app)
        let geometry = XCTAttachment(string: attempts.joined(separator: "\n"))
        geometry.name = "sheet-control-geometry-\(screenshot)"
        geometry.lifetime = .keepAlways
        add(geometry)
        capture(app, named: screenshot)
        XCTAssertTrue(target.isHittable)
        XCTAssertTrue(viewport.contains(target.frame), "The complete control must be above Save: \(target.frame), \(viewport)")
    }

    private func assertBodyFatEntry(in app: XCUIApplication, expected: String) {
        XCTAssertTrue(app.staticTexts["home_v2_log_sheet"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.segmentedControls.firstMatch.buttons["Body Fat"].isSelected)
        let field = app.textFields["Body fat percentage value"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, expected)
        let method = app.descendants(matching: .any).matching(identifier: "home_v2_body_fat_method").firstMatch
        XCTAssertTrue(method.waitForExistence(timeout: 5))
        XCTAssertEqual(method.value as? String, "Entered by you")
    }

    private func selectWeightEntry(in app: XCUIApplication) {
        let segment = app.segmentedControls.firstMatch.buttons["Weight"]
        XCTAssertTrue(segment.waitForExistence(timeout: 8))
        segment.tap()
        XCTAssertTrue(segment.isSelected)
    }

    private func selectMenuOption(_ label: String, from control: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(control.isHittable)
        // Accessibility text lists every method in the sheet. A popover menu
        // at that size only showed the current value, then a scroll dismissed it.
        let sheetChoice = app.scrollViews["add_entry_content"].buttons[label]
        if sheetChoice.exists {
            selectSheetChoice(sheetChoice, in: app)
            return
        }
        control.tap()
        let menu = app.collectionViews.containing(.button, identifier: label).firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        let option = menu.buttons[label]
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        // Native menus can extend below the window at large text sizes. Scroll
        // inside their visible bounds before acting on the complete option.
        let viewport = menu.frame.intersection(app.windows.firstMatch.frame).insetBy(dx: 0, dy: 8)
        XCTAssertGreaterThan(viewport.height, 88)
        let attempts = scrollToContain(option, in: viewport, app: app)
        XCTAssertTrue(option.isEnabled)
        XCTAssertGreaterThan(option.frame.width, 0)
        XCTAssertGreaterThan(option.frame.height, 0)
        XCTAssertTrue(viewport.contains(option.frame), attempts.joined(separator: "\n"))
        // iOS 26 can vend an invalid activation point for a visible menu item.
        // Use its verified native frame; the caller still checks the selection.
        option.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
    }

    private func selectSheetChoice(_ option: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(option.exists || option.waitForExistence(timeout: 5))
        let scroll = app.scrollViews["add_entry_content"]
        let save = app.buttons["home_v2_log_sheet_save"]
        XCTAssertTrue(scroll.exists || scroll.waitForExistence(timeout: 5))
        let frame = scroll.frame
        let lowerBound = save.exists ? save.frame.minY : frame.maxY
        let viewport = CGRect(
            x: frame.minX, y: frame.minY, width: frame.width,
            height: max(0, min(frame.maxY, lowerBound) - frame.minY))
        XCTAssertGreaterThan(viewport.height, 88)
        let attempts = scrollToContain(option, in: viewport, app: app)
        XCTAssertTrue(option.isEnabled)
        XCTAssertGreaterThan(option.frame.width, 0)
        XCTAssertGreaterThan(option.frame.height, 0)
        XCTAssertTrue(option.isHittable, attempts.joined(separator: "\n"))
        XCTAssertTrue(viewport.contains(option.frame), attempts.joined(separator: "\n"))
        option.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func replacePrefilledText(_ replacement: String, in field: XCUIElement) {
        let existing = field.value as? String ?? ""
        let trailing = field.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5))
        trailing.tap()
        let focused = XCUIApplication().descendants(matching: field.elementType)
            .matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        if !focused.waitForExistence(timeout: 1) { field.tap() }
        XCTAssertTrue(focused.waitForExistence(timeout: 5))
        deletePrefilledText(existing, in: field)
        if !isFieldCleared(field), !existing.isEmpty {
            let leading = field.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
            trailing.press(forDuration: 0.4, thenDragTo: leading)
            deletePrefilledText(existing, in: field)
        }
        XCTAssertTrue(isFieldCleared(field), "The prefilled reading must be removed before typing: \(field.value ?? "")")
        field.typeText(replacement)
        let entered = expectation(for: NSPredicate(format: "value == %@", replacement), evaluatedWith: field)
        XCTAssertEqual(XCTWaiter.wait(for: [entered], timeout: 5), .completed)
    }

    private func assertSaveReady(_ save: XCUIElement) {
        let ready = expectation(for: NSPredicate(format: "enabled == true AND hittable == true"), evaluatedWith: save)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
    }

    private func deletePrefilledText(_ existing: String, in field: XCUIElement) {
        guard !existing.isEmpty, existing != field.placeholderValue else { return }
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: max(existing.count, 8)))
    }

    private func isFieldCleared(_ field: XCUIElement) -> Bool {
        let cleared = field.value as? String ?? ""
        return cleared.isEmpty || cleared == field.placeholderValue
    }

    func testEditorialUnsupportedWeightKeepsRawValueAndReviewVisible() {
        for largestText in [false, true] {
            let app = launchEditorial(extra: ["-lybUITestHomeV2HistoricalOnlyFixture"], largestText: largestText)
            XCTAssertTrue(app.descendants(matching: .any)["home_v2_day_zero"].waitForExistence(timeout: 30))
            XCTAssertFalse(app.descendants(matching: .any)["home_v2_weight_review_graphic"].exists,
                           "A 2018 import must not be drawn as Today")
            XCTAssertFalse(app.descendants(matching: .any)["home_v2_weight_graphic"].exists)
            XCTAssertFalse(app.descendants(matching: .any)["home_v2_today_chart"].exists,
                           "An unsupported source value must not be rendered as a supported trend")
            assertDockVisible(in: app, identifier: "home_v2_log_weight", screenshot: "weight-review-dock-\(largestText)")
            // Today's details is empty for this historical import. Open the
            // exact saved entry to inspect its original value and provenance.
            app.buttons["photo_timeline_root_menu"].tap()
            app.buttons.matching(NSPredicate(format: "label == %@", "Entries")).firstMatch.tap()
            let rows = app.buttons.matching(identifier: "home_v2_entries_row")
            let imported = rows.matching(NSPredicate(format: "label CONTAINS %@", "17.99 kg")).firstMatch
            XCTAssertTrue(imported.waitForExistence(timeout: 8))
            imported.tap()
            let rawWeight = app.descendants(matching: .any).matching(identifier: "home_v2_context_row_weight")
            XCTAssertTrue(rawWeight.element.waitForExistence(timeout: 8))
            XCTAssertEqual(rawWeight.count, 1)
            XCTAssertTrue(rawWeight.element.label.contains("17.99 kg"), rawWeight.element.label)
            XCTAssertTrue(rawWeight.element.label.contains("Withings via Apple Health"), rawWeight.element.label)
            XCTAssertTrue(rawWeight.element.label.contains(
                "Outside the supported logging range. Source value kept unchanged."
            ), rawWeight.element.label)
            capture(app, named: "weight-review-context-\(largestText)")
            app.terminate()
        }
    }

    func testHistoricalOnlyDataKeepsSourceReadingsReachableAtLargestText() {
        let app = launchEditorial(extra: ["-lybUITestHomeV2HistoricalOnlyFixture"], largestText: true)

        XCTAssertTrue(app.descendants(matching: .any)["home_v2_day_zero"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.descendants(matching: .any)["home_v2_today_chart"].exists, "Today does not chart 2018 samples")
        assertDockVisible(in: app, identifier: "home_v2_log_weight", screenshot: "historical-only-today-empty")

        app.buttons["photo_timeline_root_menu"].tap()
        app.buttons.matching(NSPredicate(format: "label == %@", "Entries")).firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["home_v2_entries"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["November 2018"].exists)
        let rows = app.buttons.matching(identifier: "home_v2_entries_row")
        XCTAssertEqual(rows.count, 2)
        let sourceSample = rows.matching(NSPredicate(format: "label CONTAINS %@", "17.99 kg")).firstMatch
        XCTAssertTrue(sourceSample.exists)
        XCTAssertTrue(sourceSample.label.contains("Withings via Apple Health"))
        XCTAssertTrue(sourceSample.label.contains("Source value kept unchanged"))
        sourceSample.tap()

        let contextWeight = app.descendants(matching: .any)["home_v2_context_row_weight"]
        XCTAssertTrue(contextWeight.waitForExistence(timeout: 8))
        XCTAssertTrue(contextWeight.label.contains("17.99 kg"))
        XCTAssertTrue(contextWeight.label.contains("Withings via Apple Health"))
    }

    private func launchEditorial(
        fixture: String = "-lybUITestHomeV2Fixture", extra: [String] = [], largestText: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", fixture, "-lybUITestSuppressWhatsNew"] + extra
        if largestText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        return app
    }

    private func launch(photo: Bool, state: String, largestText: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-lybUITestPhotoTimelineHUDFixture",
            photo ? "-lybUITestHomeV2PhotoFixture" : "-lybUITestHomeV2Fixture",
            "-lybUITestHomeV2\(state)Fixture",
            "-lybUITestSuppressWhatsNew"
        ]
        if largestText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        let marker = photo ? "home_v2_photo_stage" : "home_v2_today_chart"
        XCTAssertTrue(app.descendants(matching: .any)[marker].waitForExistence(timeout: 30))
        return app
    }

    private func assertSingleReadingChartShowsToday(in app: XCUIApplication, launchedAt: Date) {
        let chart = app.descendants(matching: .any)["home_v2_today_chart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        let value = chart.value as? String ?? ""
        let days = [launchedAt, Date()].map { $0.formatted(.dateTime.month(.wide).day()) }
        XCTAssertTrue(days.contains { value.hasSuffix(", \($0)") }, "The one dot must be the saved day: \(value)")
        XCTAssertTrue(app.windows.firstMatch.frame.contains(chart.frame), "The complete chart must remain visible")
    }

    private func assertDockVisible(in app: XCUIApplication, identifier: String, screenshot: String) {
        let dock = app.buttons[identifier]
        XCTAssertTrue(dock.waitForExistence(timeout: 5))
        capture(app, named: screenshot)
        XCTAssertGreaterThanOrEqual(dock.frame.height, 44)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(dock.frame), "The complete dock must fit: \(dock.frame)")
        XCTAssertTrue(dock.isHittable, "The pinned dock must be tappable without scrolling")
    }

    private func detailControl(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        if identifier.hasSuffix("_summary") {
            // SwiftUI exposes the contained summary as an Other wrapping its real button.
            return app.otherElements[identifier].buttons.firstMatch
        }
        return app.buttons[identifier]
    }

    private func assertReachableByScrolling(_ identifier: String, in app: XCUIApplication) {
        let scroll = app.scrollViews["home_v2_content_scroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
        let target = detailControl(identifier, in: app)
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        // XCUI includes the covered safe-area inset in ScrollView.frame. A tappable
        // point there can hit the composer instead of the intended content row.
        let pinned = [app.textFields["home_v2_composer_field"], app.buttons["home_v2_log_weight"],
                      app.buttons["home_v2_connect_health"], app.staticTexts["home_v2_health_off"]]
        let bottom = pinned.filter(\.exists).map { $0.frame.minY }.min() ?? scroll.frame.maxY
        let viewport = CGRect(x: scroll.frame.minX, y: scroll.frame.minY, width: scroll.frame.width,
                              height: max(0, min(bottom, scroll.frame.maxY) - scroll.frame.minY))
        XCTAssertGreaterThan(viewport.height, 88, "Home must leave a usable scrolling viewport")
        let attempts = scrollToContain(target, in: viewport, app: app)
        let frames = "target=\(target.frame), viewport=\(viewport), pinned=\(pinned.filter(\.exists).map { $0.frame })" +
            "\n" + attempts.joined(separator: "\n")
        let geometry = XCTAttachment(string: frames)
        geometry.name = "visible-link-geometry-\(identifier)"
        geometry.lifetime = .keepAlways
        add(geometry)
        capture(app, named: "reachable-\(identifier)")
        XCTAssertTrue(target.isHittable, "Home details must remain reachable with large text: \(frames)")
        XCTAssertTrue(viewport.contains(target.frame), "The complete target must scroll above the pinned controls: \(frames)")
    }

    private func scrollToContain(_ target: XCUIElement, in viewport: CGRect, app: XCUIApplication) -> [String] {
        let origin = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
        var attempts: [String] = []
        for attempt in 0..<6 {
            let frame = target.frame
            let hittable = target.isHittable
            attempts.append("attempt=\(attempt), target=\(frame), viewport=\(viewport), hittable=\(hittable)")
            if hittable && viewport.contains(frame) { break }
            if frame.height > viewport.height { break }
            let below = max(0, frame.maxY - viewport.maxY)
            let above = max(0, viewport.minY - frame.minY)
            if below == 0 && above == 0 { break }
            let upward = below > 0
            let margin = min(CGFloat(12), max(0, (viewport.height - frame.height) / 2))
            let distance = min(viewport.height - 80, (upward ? below : above) + margin)
            let startY = upward ? viewport.maxY - 12 : viewport.minY + 40 // Drag below the rotating avatar.
            let endY = startY + (upward ? -distance : distance)
            attempts.append("distance=\(distance), startY=\(startY), endY=\(endY)")
            let start = origin.withOffset(CGVector(dx: viewport.midX, dy: startY))
            let end = origin.withOffset(CGVector(dx: viewport.midX, dy: endY))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.15)
        }
        return attempts
    }

    private func assertHealthLabelCanWrap(in app: XCUIApplication) {
        XCTAssertEqual(app.buttons["home_v2_connect_health"].label, "Turn on Apple Health")
        let line = app.staticTexts["home_v2_health_off"]
        XCTAssertEqual(line.label, "Apple Health is off")
        XCTAssertTrue(app.windows.firstMatch.frame.contains(line.frame), "The full Health line must fit without an ellipsis")
    }

    private func capture(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
