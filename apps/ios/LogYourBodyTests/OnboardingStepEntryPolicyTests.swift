//
// OnboardingStepEntryPolicyTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

@MainActor
final class OnboardingStepEntryPolicyTests: XCTestCase {
    private typealias HeightInput = ProfileDetailsValidationPolicy.ProfileHeightInput

    // MARK: - Height entry (BodyScoreHeightView)

    func testHeightCentimetersErrorOnlyFlagsBelowFloorEntries() {
        XCTAssertNil(HeightEntryPolicy.centimetersError(for: ""))
        XCTAssertNil(HeightEntryPolicy.centimetersError(for: "100"))
        XCTAssertNil(HeightEntryPolicy.centimetersError(for: "250.4"))
        XCTAssertEqual(HeightEntryPolicy.centimetersError(for: "99.9"), "Enter at least 100 cm.")
        // Unparseable text reads as 0 and hits the same floor message.
        XCTAssertEqual(HeightEntryPolicy.centimetersError(for: "abc"), "Enter at least 100 cm.")
    }

    // MARK: - Manual weight entry (BodyScoreManualWeightView)

    func testWeightValidationErrorEnforcesSeventyPoundFloorInBothUnits() {
        XCTAssertNil(ManualWeightEntryPolicy.validationError(for: "", unit: .pounds))
        XCTAssertEqual(
            ManualWeightEntryPolicy.validationError(for: "abc", unit: .pounds),
            "Enter a number"
        )
        XCTAssertEqual(
            ManualWeightEntryPolicy.validationError(for: "69.9", unit: .pounds),
            "Enter 70 lb or more"
        )
        XCTAssertNil(ManualWeightEntryPolicy.validationError(for: "70", unit: .pounds))
        // 31.7 kg ≈ 69.9 lbs (blocked); 31.8 kg ≈ 70.1 lbs (allowed).
        XCTAssertEqual(
            ManualWeightEntryPolicy.validationError(for: "31.7", unit: .kilograms),
            "Enter 32 kg or more"
        )
        XCTAssertNil(ManualWeightEntryPolicy.validationError(for: "31.8", unit: .kilograms))
    }

    func testWeightNudgeUsesUnitStepsTextFirstAndNeverBelowZero() {
        XCTAssertEqual(ManualWeightEntryPolicy.stepAmount(for: .kilograms), 0.5)
        XCTAssertEqual(ManualWeightEntryPolicy.stepAmount(for: .pounds), 1)

        XCTAssertEqual(
            ManualWeightEntryPolicy.nudgeText(currentText: "180", storedValue: nil, amount: 1),
            "181"
        )
        XCTAssertEqual(
            ManualWeightEntryPolicy.nudgeText(currentText: "abc", storedValue: 175, amount: -1),
            "174"
        )
        XCTAssertEqual(
            ManualWeightEntryPolicy.nudgeText(currentText: "", storedValue: 80, amount: 0.5),
            "80.5"
        )
        XCTAssertEqual(
            ManualWeightEntryPolicy.nudgeText(currentText: "0.5", storedValue: nil, amount: -1),
            "0"
        )
    }

    func testWeightValidationRejectsNonfiniteNumbersAndUnitConversionOverflow() {
        for unit in WeightUnit.allCases {
            for text in ["inf", "-inf", "nan", "1e309"] {
                XCTAssertEqual(ManualWeightEntryPolicy.validationError(for: text, unit: unit), "Enter a number")
            }
        }
        XCTAssertEqual(
            ManualWeightEntryPolicy.validationError(for: "1e308", unit: .kilograms),
            "Enter a number"
        )
    }

    func testWeightNudgeRecoversNonfiniteDraftWithoutPropagatingIt() {
        for text in ["inf", "-inf", "nan", "1e309"] {
            XCTAssertEqual(ManualWeightEntryPolicy.nudgeText(currentText: text, storedValue: 175, amount: 1), "176")
        }
        XCTAssertEqual(ManualWeightEntryPolicy.nudgeText(currentText: "", storedValue: .infinity, amount: 1), "1")
    }

    func testProfileHeightConversionRejectsInvalidValuesBeforePersistence() {
        for text in ["inf", "-inf", "nan", "1e309", "1e308", "999", "-1"] {
            let height = HeightInput(unit: .centimeters, centimetersText: text, feet: 5, inches: 10)
            XCTAssertFalse(ProfileDetailsValidationPolicy.isHeightValid(height), text)
            XCTAssertNil(ProfileDetailsValidationPolicy.heightInCentimeters(height), text)
        }
    }

    // MARK: - Body fat numeric entry (BodyScoreBodyFatNumericView)

    func testBodyFatValidationErrorEnforcesPlausibleBand() {
        XCTAssertNil(BodyFatEntryPolicy.validationError(for: ""))
        XCTAssertEqual(BodyFatEntryPolicy.validationError(for: "abc"), "Enter a number from 4 to 60")
        XCTAssertEqual(BodyFatEntryPolicy.validationError(for: "3.9"), "Enter a number from 4 to 60")
        XCTAssertNil(BodyFatEntryPolicy.validationError(for: "4"))
        XCTAssertNil(BodyFatEntryPolicy.validationError(for: "60"))
        XCTAssertEqual(BodyFatEntryPolicy.validationError(for: "60.1"), "Enter a number from 4 to 60")
    }

    // MARK: - Profile details (BodyScoreProfileDetailsView)

    func testProfileNameValidationIgnoresWhitespaceOnlyInput() {
        XCTAssertFalse(ProfileDetailsValidationPolicy.isNameValid(""))
        XCTAssertFalse(ProfileDetailsValidationPolicy.isNameValid("   "))
        XCTAssertTrue(ProfileDetailsValidationPolicy.isNameValid(" Avery "))
    }

    func testProfileDateOfBirthRestrictsAgeToSixteenThroughEighty() throws {
        let calendar = Calendar.current
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2_026, month: 7, day: 20)))
        func dob(_ yearsAgo: Int) -> Date {
            calendar.date(byAdding: .year, value: -yearsAgo, to: now) ?? now
        }

        XCTAssertTrue(ProfileDetailsValidationPolicy.isDateOfBirthWithinValidRange(dob(16), now: now, calendar: calendar))
        XCTAssertFalse(ProfileDetailsValidationPolicy.isDateOfBirthWithinValidRange(dob(15), now: now, calendar: calendar))
        XCTAssertTrue(ProfileDetailsValidationPolicy.isDateOfBirthWithinValidRange(dob(80), now: now, calendar: calendar))
        XCTAssertFalse(ProfileDetailsValidationPolicy.isDateOfBirthWithinValidRange(dob(81), now: now, calendar: calendar))
    }

    func testProfileHeightValidationAndConversion() {
        func input(unit: HeightUnit, text: String = "", feet: Int, inches: Int) -> HeightInput {
            HeightInput(unit: unit, centimetersText: text, feet: feet, inches: inches)
        }

        XCTAssertFalse(ProfileDetailsValidationPolicy.isHeightValid(input(unit: .centimeters, text: "99", feet: 5, inches: 10)))
        XCTAssertTrue(ProfileDetailsValidationPolicy.isHeightValid(input(unit: .centimeters, text: "100", feet: 5, inches: 10)))
        XCTAssertTrue(ProfileDetailsValidationPolicy.isHeightValid(input(unit: .centimeters, text: "250", feet: 5, inches: 10)))
        XCTAssertFalse(ProfileDetailsValidationPolicy.isHeightValid(input(unit: .centimeters, text: "251", feet: 5, inches: 10)))
        XCTAssertFalse(ProfileDetailsValidationPolicy.isHeightValid(input(unit: .centimeters, text: "abc", feet: 5, inches: 10)))
        XCTAssertFalse(ProfileDetailsValidationPolicy.isHeightValid(input(unit: .inches, feet: 3, inches: 11)))
        XCTAssertTrue(ProfileDetailsValidationPolicy.isHeightValid(input(unit: .inches, feet: 4, inches: 0)))
        XCTAssertTrue(ProfileDetailsValidationPolicy.isHeightValid(input(unit: .inches, feet: 8, inches: 0)))
        XCTAssertFalse(ProfileDetailsValidationPolicy.isHeightValid(input(unit: .inches, feet: 8, inches: 1)))

        XCTAssertEqual(
            ProfileDetailsValidationPolicy.heightInCentimeters(input(unit: .centimeters, text: "178", feet: 5, inches: 10)),
            178
        )
        let imperial = ProfileDetailsValidationPolicy.heightInCentimeters(input(unit: .inches, feet: 5, inches: 10))
        XCTAssertEqual(imperial ?? 0, 177.8, accuracy: 0.01)
        XCTAssertNil(
            ProfileDetailsValidationPolicy.heightInCentimeters(input(unit: .centimeters, text: "abc", feet: 5, inches: 10))
        )
        XCTAssertNil(
            ProfileDetailsValidationPolicy.heightInCentimeters(input(unit: .inches, feet: 0, inches: 0))
        )
    }

    func testProfileDetailsCanContinueFollowsActiveSubstep() {
        func canContinue(
            _ substep: OnboardingFlowViewModel.ProfileDetailsSubstep,
            firstName: String = "Avery",
            lastName: String = "Stone",
            yearsAgo: Int = 20,
            sex: BiologicalSex? = .male,
            heightText: String = "178"
        ) -> Bool {
            let dateOfBirth = Calendar.current.date(byAdding: .year, value: -yearsAgo, to: Date()) ?? Date()
            let height = ProfileDetailsValidationPolicy.ProfileHeightInput(
                unit: .centimeters,
                centimetersText: heightText,
                feet: 5,
                inches: 10
            )
            return ProfileDetailsValidationPolicy.canContinue(
                substep: substep,
                firstName: firstName,
                lastName: lastName,
                dateOfBirth: dateOfBirth,
                biologicalSex: sex,
                height: height
            )
        }

        XCTAssertFalse(canContinue(.firstName, firstName: " "))
        XCTAssertTrue(canContinue(.firstName, lastName: ""), "The last name can stay empty")
        XCTAssertFalse(canContinue(.firstName, yearsAgo: 15), "The birthday shares the name's screen")
        XCTAssertFalse(canContinue(.lastName, lastName: ""))
        XCTAssertTrue(canContinue(.lastName))
        XCTAssertTrue(canContinue(.dateOfBirth, lastName: ""), "The last name is never required")
        XCTAssertFalse(canContinue(.dateOfBirth, yearsAgo: 15))
        XCTAssertTrue(canContinue(.dateOfBirth))
        XCTAssertFalse(canContinue(.sex, sex: nil))
        XCTAssertTrue(canContinue(.sex))
        XCTAssertFalse(canContinue(.height, heightText: "99"))
        XCTAssertTrue(canContinue(.height))
    }

    func testLastStepInvariantKeepsPaywallDestinationAndDraftName() {
        XCTAssertEqual(OnboardingTerminalStepPolicy.destinationAfterSuccessfulCompletion, .paywall)
        XCTAssertEqual(
            OnboardingTerminalStepPolicy.resolvedFullName(
                firstName: " Avery ",
                lastName: " Stone ",
                existingFullName: nil,
                fallbackName: nil
            ),
            "Avery Stone"
        )
        XCTAssertEqual(
            OnboardingTerminalStepPolicy.resolvedFullName(
                firstName: " ",
                lastName: "",
                existingFullName: nil,
                fallbackName: "Hidden Apple Name"
            ),
            "Hidden Apple Name"
        )
        XCTAssertEqual(
            OnboardingTerminalStepPolicy.durableSaveErrorMessage,
            "That didn’t save. Check your connection, then try again."
        )
        XCTAssertEqual(
            WorldClassScreen.firstProgressPhoto.accessibilityIdentifier,
            "world_class_screen_firstProgressPhoto"
        )
        XCTAssertEqual(
            WorldClassScreen.completeProfile.accessibilityIdentifier,
            "world_class_screen_completeProfile"
        )
    }

    func testLegacyHeightErrorRejectsNonfiniteAndUnrepresentableValues() {
        for text in ["inf", "nan", "1e309", "1e308"] {
            XCTAssertNotNil(HeightEntryPolicy.centimetersError(for: text), text)
        }
        XCTAssertNil(HeightEntryPolicy.centimetersError(for: "250.4"), "Keep the existing legacy domain")
    }

    func testRequiredProgressCompletesAtProfileWhenPhotoIsSkippable() throws {
        let withPhoto = OnboardingFlowViewModel(includesFirstPhotoStep: true)
        let profile = try XCTUnwrap(withPhoto.progress(for: .profileDetails))
        XCTAssertEqual(profile.currentIndex, profile.totalCount)
        XCTAssertEqual(profile.fractionComplete, 1)
        XCTAssertEqual(profile.label, "Profile")
        let photo = try XCTUnwrap(withPhoto.progress(for: .firstPhoto))
        XCTAssertEqual(photo.fractionComplete, 1, "Optional photo does not reopen remaining required work")
        XCTAssertEqual(photo.totalCount, profile.totalCount)

        let withoutPhoto = OnboardingFlowViewModel(includesFirstPhotoStep: false)
        XCTAssertEqual(withoutPhoto.progress(for: .profileDetails)?.fractionComplete, 1)
        XCTAssertNil(withoutPhoto.progress(for: .firstPhoto))
    }
}
