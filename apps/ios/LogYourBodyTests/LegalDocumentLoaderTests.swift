import XCTest
@testable import LogYourBody

final class LegalDocumentLoaderTests: XCTestCase {
    private typealias DocumentType = LegalDocumentView.LegalDocumentType

    func testEveryAdvertisedDocumentShipsNonEmptyInAppBundle() {
        for documentType in DocumentType.allCases {
            let content = LegalDocumentLoader.loadMarkdown(for: documentType, in: .main) ?? ""
            XCTAssertFalse(
                content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "\(documentType.filename) must ship non-empty markdown"
            )
        }
    }

    func testEachDocumentTypeMapsToDistinctContent() {
        var seen: Set<String> = []
        for documentType in DocumentType.allCases {
            let content = LegalDocumentLoader.loadMarkdown(for: documentType, in: .main) ?? ""
            XCTAssertTrue(
                seen.insert(content).inserted,
                "\(documentType) serves the same content as another document"
            )
        }
        XCTAssertEqual(seen.count, DocumentType.allCases.count)
    }

    /// The page says so and points to the site. It never shows words that aren't the document's.
    func testAMissingDocumentIsNothingRatherThanMadeUpWords() {
        for documentType in DocumentType.allCases {
            XCTAssertNil(LegalDocumentLoader.loadMarkdown(for: documentType, in: Bundle(for: BundleToken.self)))
        }
        XCTAssertEqual(DocumentType.terms.siteURL?.path, "/terms")
        XCTAssertEqual(DocumentType.privacy.siteURL?.path, "/privacy")
    }
}

private final class BundleToken { }
