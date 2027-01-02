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

extension XCUIApplication {
    /// Types a new number over the one in the day's editor.
    func retype(_ identifier: String, _ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let field = textFields[identifier]
        XCTAssertTrue(field.waitForExistence(timeout: 8), identifier, file: file, line: line)
        let old = (field.value as? String).flatMap { $0 == "Add" ? nil : $0 } ?? ""
        // A tap on a number already being typed moves the cursor in front of it.
        if field.value(forKey: "hasKeyboardFocus") as? Bool != true {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        }
        XCTAssertTrue(keyboards.firstMatch.waitForExistence(timeout: 5), "The keypad", file: file, line: line)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + text)
        XCTAssertEqual(field.value as? String, text, file: file, line: line)
    }
}
