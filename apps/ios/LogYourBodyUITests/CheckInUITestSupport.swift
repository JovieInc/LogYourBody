//
// CheckInUITestSupport.swift
// LogYourBodyUITests
//
import XCTest

/// Drives the Check-in sheet (LYB-433): its tabs, the keypad and the big number.
extension XCUIApplication {
    static let checkInValueIdentifier = "home_v2_log_sheet_value"

    func checkInTab(_ tab: String) -> XCUIElement {
        buttons["checkin_tab_\(tab)"]
    }

    func selectCheckInTab(_ tab: String) {
        let button = checkInTab(tab)
        XCTAssertTrue(button.waitForExistence(timeout: 8), "Check-in tab \(tab)")
        button.tap()
    }

    func checkInValue(_ identifier: String = checkInValueIdentifier) -> XCUIElement {
        descendants(matching: .any)[identifier]
    }

    /// The typed number, or "" while it is empty.
    func checkInText(_ identifier: String = checkInValueIdentifier) -> String {
        let value = checkInValue(identifier).value as? String ?? ""
        return value == "Empty" ? "" : value
    }

    func pressCheckInKeys(_ text: String) {
        for character in text {
            let identifier = character == "." ? "checkin_key_decimal" : "checkin_key_\(character)"
            let key = buttons[identifier]
            XCTAssertTrue(key.waitForExistence(timeout: 5), identifier)
            key.tap()
        }
    }

    func clearCheckInValue(_ identifier: String = checkInValueIdentifier) {
        let delete = buttons["checkin_key_delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        for _ in 0..<checkInText(identifier).count {
            delete.tap()
        }
        XCTAssertEqual(checkInText(identifier), "")
    }

    /// Types a new number over the current one.
    func replaceCheckInValue(with text: String, identifier: String = checkInValueIdentifier) {
        XCTAssertTrue(checkInValue(identifier).waitForExistence(timeout: 8))
        clearCheckInValue(identifier)
        pressCheckInKeys(text)
        XCTAssertEqual(checkInText(identifier), text)
    }

    /// One 0.1 step above the prefilled weight, typed on the keypad.
    @discardableResult
    func stepCheckInWeightUp() -> String {
        XCTAssertTrue(checkInValue().waitForExistence(timeout: 8))
        let next = String(format: "%.1f", (Double(checkInText()) ?? 0) + 0.1)
        replaceCheckInValue(with: next)
        return next
    }

    /// The Home log button can open on Body fat, and weight starts on a prefilled reading.
    func selectEmptyWeightEntry() {
        selectCheckInTab("weight")
        XCTAssertTrue(checkInValue().waitForExistence(timeout: 8))
        clearCheckInValue()
    }
}
