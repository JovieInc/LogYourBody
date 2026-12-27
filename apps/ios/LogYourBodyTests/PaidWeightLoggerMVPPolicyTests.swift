//
// CoreDataAndPhotoPolicyTests.swift
// LogYourBodyTests
//
import XCTest
import AVFoundation
import CoreData
import HealthKit
import RevenueCat
import SwiftUI
import UIKit
@testable import LogYourBody

final class PaidWeightLoggerMVPPolicyTests: XCTestCase {
    func testWeightSaveRequiresValidInput() {
        for weight in ["", "12", "999"] {
            XCTAssertFalse(LogWeightFormValidator.validate(weight: weight, bodyFat: "", unit: "lbs").isValid, weight)
        }
        XCTAssertTrue(LogWeightFormValidator.validate(weight: "182.4", bodyFat: "", unit: "lbs").isValid)
    }

    func testWeightValidationMessageExplainsInvalidRange() {
        XCTAssertEqual(
            LogWeightFormValidator.fieldError(for: "12", field: .weight, unit: "lbs"),
            "Enter a weight between 70 and 660 lbs"
        )
        XCTAssertNil(LogWeightFormValidator.fieldError(for: "182.4", field: .weight, unit: "lbs"))
    }
}
