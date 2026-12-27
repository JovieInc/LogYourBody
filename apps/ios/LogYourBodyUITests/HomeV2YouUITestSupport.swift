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
