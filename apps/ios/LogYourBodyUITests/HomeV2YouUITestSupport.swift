//
// HomeV2YouUITestSupport.swift
// LogYourBodyUITests
//
import XCTest

extension XCUIApplication {
    /// Opens the You page from Today's profile photo (LYB-433).
    func openYouPage(file: StaticString = #filePath, line: UInt = #line) {
        let profile = buttons["home_v2_profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 30), "Today shows the profile photo", file: file, line: line)
        profile.tap()
        XCTAssertTrue(
            descendants(matching: .any)["home_v2_you"].waitForExistence(timeout: 8),
            "The profile photo opens the You page", file: file, line: line
        )
        XCTAssertTrue(
            descendants(matching: .any)["world_class_screen_settings"].exists,
            "The You page carries the settings screen marker", file: file, line: line
        )
    }

    /// Closes the You page and returns to Today.
    func closeYouPage(file: StaticString = #filePath, line: UInt = #line) {
        let close = buttons["home_v2_you_close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "The You page has a Close control", file: file, line: line)
        close.tap()
        XCTAssertTrue(
            descendants(matching: .any)["home_v2_you"].waitForNonExistence(timeout: 8),
            "Close dismisses the You page", file: file, line: line
        )
    }

    /// With no plan, Close on the plans leads to the You page.
    func openYouPageFromPlans(file: StaticString = #filePath, line: UInt = #line) {
        let close = buttons["paywall_close_button"]
        XCTAssertTrue(close.waitForExistence(timeout: 15), "The plans have a Close control", file: file, line: line)
        close.tap()
        XCTAssertTrue(
            descendants(matching: .any)["home_v2_you"].waitForExistence(timeout: 8),
            "Close opens the You page", file: file, line: line
        )
    }
}

/// Capture branch only. Photographs built screens with made-up readings.
final class BuiltScreensCaptureTests: XCTestCase {
    @MainActor
    func testProgressYear() {
        let app = openProgress()
        for tab in ["body_fat", "weight", "ffmi", "steps"] {
            app.buttons["home_v2_progress_tab_\(tab)"].tap()
            app.buttons["home_v2_range_1Y"].tap()
            sleep(3)
            keep(app, "progress-\(tab.replacingOccurrences(of: "_", with: "-"))-year")
        }
    }

    @MainActor
    func testProgressRanges() {
        let app = openProgress()
        app.buttons["home_v2_progress_tab_weight"].tap()
        for range in ["1M", "6M", "All"] {
            app.buttons["home_v2_range_\(range)"].tap()
            sleep(3)
            keep(app, "progress-weight-\(range.lowercased())")
        }
    }

    @MainActor
    func testPlans() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-lybUITestPaywallPlansFixture", "-lybUITestOnboardingV2Fixture",
            "-lybUITestSuppressWhatsNew", "-lybUITestDisableBiometricLock"
        ]
        app.launch()
        XCTAssertTrue(app.staticTexts["paywall_title"].waitForExistence(timeout: 30))
        sleep(3)
        keep(app, "plans-yearly")
        app.buttons["Monthly plan"].tap()
        sleep(1)
        keep(app, "plans-monthly")
    }

    @MainActor
    private func openProgress() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-lybUITestPhotoTimelineHUDFixture", "-lybUITestHomeV2Fixture", "-lybUITestHomeV2StepsFixture",
            "-lybUITestSuppressWhatsNew", "-lybUITestDisableBiometricLock", "-lybCaptureYear"
        ]
        app.launch()
        let graphic = app.buttons["home_v2_body_fat_graphic"]
        XCTAssertTrue(graphic.waitForExistence(timeout: 40))
        sleep(3)
        keep(app, "today-year-\(name.contains("Ranges") ? "b" : "a")")
        graphic.tap()
        XCTAssertTrue(app.buttons["home_v2_progress_back"].waitForExistence(timeout: 10))
        return app
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
