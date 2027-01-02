import XCTest
@testable import LogYourBody

final class AccountDeletionConfirmationPolicyTests: XCTestCase {
    func testConfirmationPhraseIsDelete() {
        XCTAssertEqual(AccountDeletionConfirmationPolicy.confirmationPhrase, "DELETE")
    }

    func testExactPhraseArmsDeletion() {
        XCTAssertTrue(AccountDeletionConfirmationPolicy.isValidConfirmation("DELETE"))
    }

    func testNearMissesDoNotArmDeletion() {
        XCTAssertFalse(AccountDeletionConfirmationPolicy.isValidConfirmation("delete"))
        XCTAssertFalse(AccountDeletionConfirmationPolicy.isValidConfirmation("Delete"))
        XCTAssertFalse(AccountDeletionConfirmationPolicy.isValidConfirmation("DELET"))
        XCTAssertFalse(AccountDeletionConfirmationPolicy.isValidConfirmation("DELETEE"))
        XCTAssertFalse(AccountDeletionConfirmationPolicy.isValidConfirmation("DELETE "))
        XCTAssertFalse(AccountDeletionConfirmationPolicy.isValidConfirmation(" DELETE"))
        XCTAssertFalse(AccountDeletionConfirmationPolicy.isValidConfirmation(""))
    }

    func testValidationMessageHiddenWhenFieldEmpty() {
        XCTAssertNil(AccountDeletionConfirmationPolicy.validationMessage(for: ""))
    }

    func testValidationMessageHiddenWhenPhraseMatches() {
        XCTAssertNil(AccountDeletionConfirmationPolicy.validationMessage(for: "DELETE"))
    }

    func testValidationMessageShownForNonMatchingInput() {
        XCTAssertEqual(AccountDeletionConfirmationPolicy.validationMessage(for: "dele"), "Use capitals: DELETE")
        XCTAssertEqual(AccountDeletionConfirmationPolicy.validationMessage(for: "Delete"), "Use capitals: DELETE")
        XCTAssertEqual(AccountDeletionConfirmationPolicy.validationMessage(for: "remove"), "Type DELETE to go on")
        XCTAssertNil(AccountDeletionConfirmationPolicy.validationMessage(for: "DELET"), "Still typing says nothing")
    }

    func testTheWordsNameWhatGoesAndOnlyMentionAPlanThereIs() {
        let counts = LoggedCounts(days: 214, photos: 38)
        XCTAssertEqual(DeleteAccountCopy.headline(counts), "This deletes 214 days and 38 photos")
        XCTAssertEqual(DeleteAccountCopy.headline(nil), "This deletes your account")
        XCTAssertEqual(
            DeleteAccountCopy.lastDetail(counts, hasPlan: true),
            "214 days and 38 photos go for good. Your plan keeps renewing until you cancel it in the App Store."
        )
        let nothing = LoggedCounts(days: 0, photos: 0)
        XCTAssertEqual(DeleteAccountCopy.lastDetail(nothing, hasPlan: false), "Your account goes for good.")
    }
}
