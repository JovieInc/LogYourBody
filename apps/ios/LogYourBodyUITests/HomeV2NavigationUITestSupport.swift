//
// HomeV2NavigationUITestSupport.swift
// LogYourBodyUITests
//
import XCTest

/// The ways in from Today now that the side menu is gone (LYB-433).
extension XCUIApplication {
    /// Today's photo, or the older menu button behind the Home v2 kill switch.
    var homeHeaderButton: XCUIElement {
        buttons.matching(
            NSPredicate(format: "identifier IN %@", ["home_v2_profile", "photo_timeline_root_menu"])
        ).firstMatch
    }

    /// The calendar opens Entries; its newest row opens that day.
    func openNewestDay(file: StaticString = #filePath, line: UInt = #line) {
        let calendar = buttons["home_v2_calendar"]
        XCTAssertTrue(calendar.waitForExistence(timeout: 30), "Today's calendar", file: file, line: line)
        calendar.tap()
        XCTAssertTrue(
            descendants(matching: .any)["home_v2_entries"].waitForExistence(timeout: 8), "Entries", file: file, line: line
        )
        let newest = buttons.matching(identifier: "home_v2_entries_row").firstMatch
        XCTAssertTrue(newest.waitForExistence(timeout: 8), "The newest entry", file: file, line: line)
        newest.tap()
        XCTAssertTrue(
            descendants(matching: .any)["home_v2_context"].waitForExistence(timeout: 8), "The day", file: file, line: line
        )
    }

    /// Pressing Today's composer opens Ask with the keyboard up.
    func openAskFromToday(file: StaticString = #filePath, line: UInt = #line) {
        let composer = buttons["home_v2_composer_field"]
        XCTAssertTrue(composer.waitForExistence(timeout: 30), "Today's composer", file: file, line: line)
        composer.tap()
        XCTAssertTrue(textFields["chat_composer"].waitForExistence(timeout: 8), "Ask's composer", file: file, line: line)
    }

    /// Close returns to Today.
    func closeAsk(file: StaticString = #filePath, line: UInt = #line) {
        let close = buttons["home_chat_collapse"]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Ask's close", file: file, line: line)
        close.tap()
        XCTAssertTrue(buttons["home_v2_composer_field"].waitForExistence(timeout: 8), "Back on Today", file: file, line: line)
    }
}

extension XCUIApplication {
    /// A day's close says Back to Today and goes there, even when Entries opened it.
    func closeDayToToday(file: StaticString = #filePath, line: UInt = #line) {
        let close = buttons["home_v2_context_close"]
        XCTAssertEqual(close.label, "Back to Today", file: file, line: line)
        close.tap()
        XCTAssertTrue(buttons["home_v2_composer_field"].waitForExistence(timeout: 8), "Back on Today", file: file, line: line)
        XCTAssertFalse(descendants(matching: .any)["home_v2_entries"].exists, "Not left on Entries", file: file, line: line)
    }
}

class ProgressCaptureTests: XCTestCase {
    @MainActor func testnormalweight() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-weight"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-weight-normal"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testnormalffmi() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-ffmi"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-ffmi-normal"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testnormalsteps() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-steps"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-steps-normal"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testnormalbodyFat() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-bodyFat"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-bodyFat-normal"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testnormalsparse() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-sparse"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-sparse-normal"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testnormalempty() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-empty"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-empty-normal"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testnormalselected() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-selected"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-selected-normal"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testnormalloading() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-loading"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-loading-normal"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testnormalerror() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-error"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-error-normal"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testlargestweight() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-weight",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-weight-largest"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testlargestffmi() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-ffmi",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-ffmi-largest"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testlargeststeps() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-steps",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-steps-largest"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testlargestbodyFat() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-bodyFat",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-bodyFat-largest"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testlargestsparse() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-sparse",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-sparse-largest"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testlargestempty() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-empty",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-empty-largest"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testlargestselected() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-selected",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-selected-largest"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testlargestloading() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-loading",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-loading-largest"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testlargesterror() {
        let app = XCUIApplication()
        app.launchArguments = ["-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture",
                               "-lybUITestSuppressWhatsNew", "-capture438-error",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let button = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 8))
        sleep(2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "progress-error-largest"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
