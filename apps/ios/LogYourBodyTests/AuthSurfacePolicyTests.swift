import XCTest
import AVFoundation
import CoreData
import HealthKit
import RevenueCat
import SwiftUI
import UIKit
@testable import LogYourBody

final class AuthSurfacePolicyTests: XCTestCase {
    func testAppleIsTheOnlyPrimarySignInMethod() {
        XCTAssertEqual(AuthSurfacePolicy.primarySignInMethod, "apple")
    }

    func testAFailedSignInSaysWhatToDoNext() {
        XCTAssertEqual(SignInProblem(AuthError.networkError), .notFinished)
        XCTAssertEqual(SignInProblem(KeychainError.invalidData), .locked)
        XCTAssertEqual(SignInProblem.notFinished.detail, "Check your connection, then try Apple again.")
        XCTAssertEqual(SignInProblem.locked.detail, "Unlock your iPhone, then try Apple again.")
    }

    /// When our side is down, trying Apple again can't help, so the screen never suggests it.
    func testOurOwnOutageNeverAsksForApple() {
        XCTAssertEqual(SignInProblem.notReady.title, "Sign-in isn’t ready")
        XCTAssertFalse(SignInProblem.notReady.detail.contains("Apple"))
    }
}
