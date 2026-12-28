//
// ShareCardPartsTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

final class ShareCardPartsTests: XCTestCase {
    private let failures: [BodyScoreShareFailure] = [
        .render, .file, .photosDenied, .photosRestricted, .photosWrite, .systemShare, .sessionLimit
    ]

    func testEveryProblemSaysWhatHappenedAndHowToFixIt() {
        for failure in failures {
            let problem = ShareCardProblem(failure)
            XCTAssertFalse(problem.title.isEmpty)
            XCTAssertFalse(problem.title.hasSuffix("."), problem.title)
            XCTAssertTrue(problem.detail.hasSuffix("."), problem.detail)
            XCTAssertFalse(problem.button.isEmpty)
        }
    }

    func testOnlyAMissingPermissionLeadsToSettings() {
        XCTAssertEqual(failures.filter { ShareCardProblem($0).fix == .openSettings }, [.photosDenied])
        XCTAssertEqual(ShareCardProblem(.photosRestricted).fix, .shareInstead, "Settings can’t lift a restriction")
        XCTAssertEqual(ShareCardProblem(.sessionLimit).fix, .dismiss)
    }

    func testShapesAreNamedInWords() {
        XCTAssertEqual(BodyScoreShareAspect.allCases.map(\.shapeName), ["Square", "Portrait", "Story"])
    }
}
