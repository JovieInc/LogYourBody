//
// SetupFlowTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

/// The redrawn setup screens: one body fat question, fixing imported numbers,
/// scan problems and the scan-to-scan change.
@MainActor
final class SetupFlowTests: XCTestCase {
    func testNotKnowingBodyFatDropsAnEarlierAnswerInsteadOfUsingIt() {
        let viewModel = OnboardingFlowViewModel(healthKitManager: HealthKitManager())
        viewModel.bodyScoreInput.weight = WeightValue(value: 182, unit: .pounds)
        viewModel.bodyScoreInput.bodyFat = BodyFatValue(percentage: 24, source: .manualValue)
        viewModel.bodyFatPercentageText = "24"
        viewModel.currentStep = .bodyFatChoice

        viewModel.skipBodyFat()

        XCTAssertNil(viewModel.bodyScoreInput.bodyFat.percentage)
        XCTAssertEqual(viewModel.bodyFatPercentageText, "")
        XCTAssertTrue([.emailCapture, .profileDetails].contains(viewModel.currentStep), "\(viewModel.currentStep)")
    }

    func testTypedBodyFatGoesStraightToTheResultFromTheOneBodyFatScreen() {
        let viewModel = OnboardingFlowViewModel(healthKitManager: HealthKitManager())
        viewModel.bodyScoreInput.weight = WeightValue(value: 182, unit: .pounds)
        viewModel.currentStep = .bodyFatChoice
        viewModel.bodyFatPercentageText = "18"

        viewModel.commitBodyFatEntry()
        viewModel.goToNextStep()

        XCTAssertEqual(viewModel.bodyScoreInput.bodyFat, BodyFatValue(percentage: 18, source: .manualValue))
        XCTAssertEqual(viewModel.currentStep, .loading)
    }

    func testFixingImportedNumbersAsksWeightThenBodyFatAndBackReturnsToTheImport() {
        let viewModel = OnboardingFlowViewModel(healthKitManager: HealthKitManager())
        viewModel.setWeightUnit(.pounds)
        viewModel.bodyScoreInput.weight = WeightValue(value: 182, unit: .pounds)
        viewModel.bodyScoreInput.weightSource = .healthKit
        viewModel.bodyScoreInput.bodyFat = BodyFatValue(percentage: 18, source: .healthKit)
        viewModel.bodyScoreInput.healthSnapshot.weightKg = 82.55
        viewModel.manualWeightText = "182"
        viewModel.currentStep = .healthConfirmation

        viewModel.changeNumbers()
        XCTAssertEqual(viewModel.currentStep, .manualWeight)
        viewModel.goBack()
        XCTAssertEqual(viewModel.currentStep, .healthConfirmation)

        viewModel.changeNumbers()
        viewModel.commitWeightEntry()
        XCTAssertEqual(viewModel.bodyScoreInput.weightSource, .healthKit, "An unchanged import keeps its source")
        viewModel.goToNextStep()
        XCTAssertEqual(viewModel.currentStep, .bodyFatChoice, "Both numbers are asked again")

        viewModel.seedBodyFatText()
        XCTAssertEqual(viewModel.bodyFatPercentageText, "18")
        viewModel.commitBodyFatEntry()
        XCTAssertEqual(viewModel.bodyScoreInput.bodyFat.source, .healthKit)
        viewModel.bodyFatPercentageText = "17"
        viewModel.commitBodyFatEntry()
        XCTAssertEqual(viewModel.bodyScoreInput.bodyFat, BodyFatValue(percentage: 17, source: .manualValue))
        viewModel.goToNextStep()
        XCTAssertEqual(viewModel.currentStep, .loading)
    }

    func testALateHealthReadDoesNotPullSomeoneBackFromAnotherScreen() {
        let viewModel = OnboardingFlowViewModel(healthKitManager: HealthKitManager())
        viewModel.currentStep = .hook
        viewModel.finishHealthImport(at: .healthConfirmation)
        XCTAssertEqual(viewModel.currentStep, .hook)

        viewModel.currentStep = .healthConnect
        viewModel.finishHealthImport(at: .healthConfirmation)
        XCTAssertEqual(viewModel.currentStep, .healthConfirmation)
    }

    func testScanComparisonSaysTheChangeAndScalesTheBars() throws {
        let latest = Date(timeIntervalSince1970: 1_788_220_800) // Sep 1, 2026 GMT
        let comparison = try XCTUnwrap(ScanComparison(
            scanImport: OnboardingScanImport(
                latest: .init(date: latest, weightKg: 80, bodyFatPercentage: 20),
                previous: .init(date: latest.addingTimeInterval(-86_400 * 90), weightKg: 84, bodyFatPercentage: 25)
            ),
            system: .metric
        ))
        XCTAssertEqual(comparison.fatChange, "5.0 kg less than your last scan")
        XCTAssertEqual(comparison.leanChange, "1.0 kg more")
        XCTAssertEqual(comparison.bars.map(\.fat), ["21.0", "16.0"])
        XCTAssertEqual(comparison.bars[0].share, 1, accuracy: 0.0001)
        XCTAssertEqual(comparison.bars[1].share, 16.0 / 21.0, accuracy: 0.0001)
        XCTAssertEqual(comparison.bars.map(\.isLatest), [false, true])
    }

    func testScanFailuresSayHowToFixThem() {
        XCTAssertEqual(SetupScanFailure(DexaPDFImportError.fileTooLarge), .tooLarge)
        XCTAssertEqual(SetupScanFailure(URLError(.notConnectedToInternet)), .connection)
        XCTAssertEqual(SetupScanFailure(DexaPDFImportError.server("No scan data was found.")), .unreadable)
        XCTAssertFalse(SetupScanFailure.unreadable.retriesSameFile, "The same file would fail the same way")
        XCTAssertEqual(SetupScanFailure.unreadable.mainTitle, "Pick another PDF")
        XCTAssertEqual(SetupScanFailure.connection.mainTitle, "Try again")
    }

    func testShortHeightShowsOnlyThePersonsOwnUnit() {
        XCTAssertEqual(HealthConfirmationDisplayPolicy.shortHeight(centimeters: 178, system: .imperial), "5′ 10″")
        XCTAssertEqual(HealthConfirmationDisplayPolicy.shortHeight(centimeters: 178, system: .metric), "178 cm")
        XCTAssertNil(HealthConfirmationDisplayPolicy.shortHeight(centimeters: nil, system: .metric))
        XCTAssertNil(HealthConfirmationDisplayPolicy.shortHeight(centimeters: .infinity, system: .metric))
    }

    // MARK: - Profile

    func testNameAndBirthdayShareOneScreen() {
        XCTAssertEqual(
            ProfileDetailsSubstepPlanPolicy.substeps(
                askFirstName: true, askDateOfBirth: true, askSex: true, askHeight: false
            ),
            [.firstName, .sex],
            "The name and the birthday share one screen"
        )
        XCTAssertEqual(
            ProfileDetailsSubstepPlanPolicy.next(after: .dateOfBirth, in: [.firstName, .sex, .height]), .sex,
            "A draft parked on the birthday carries on instead of finishing early"
        )
    }

    func testSkippingTheChartDoesNotBringSetupBack() {
        let profile = UserProfile(
            id: "profile-skipped-chart", email: "chart@example.com", username: nil, fullName: "Chart User",
            dateOfBirth: Date(timeIntervalSince1970: 631_152_000), height: 180, heightUnit: "cm", gender: nil,
            activityLevel: nil, goalWeight: nil, goalWeightUnit: nil, onboardingCompleted: true
        )
        XCTAssertTrue(ProfileCompletionPolicy.isComplete(profile: profile, fallbackName: nil))
    }

    // MARK: - Height

    func testHeightReadsAsFeetThenInches() {
        var entry = SetupHeightEntry(unit: .inches)
        XCTAssertEqual(entry.text, "")
        XCTAssertNil(entry.problem, "Nothing typed is not a mistake")

        entry.press(.digit(5))
        XCTAssertEqual(entry.text, "5′")
        entry.press(.digit(1))
        entry.press(.digit(0))
        XCTAssertEqual(entry.text, "5′ 10″")
        XCTAssertEqual(entry.centimeters ?? 0, 177.8, accuracy: 0.01)

        entry.press(.digit(4))
        XCTAssertEqual(entry.text, "5′ 10″", "There is no 104th inch")
        entry.press(.delete)
        entry.press(.digit(2))
        XCTAssertEqual(entry.text, "5′ 1″", "Twelve inches is another foot")
    }

    func testHeightKeepsAnInchAfterAZero() {
        var entry = SetupHeightEntry(unit: .inches)
        [6, 0, 2].forEach { entry.press(.digit($0)) }
        XCTAssertEqual(entry.text, "6′ 2″")
    }

    func testFinishedHeightCarriesOverToTheOtherUnit() {
        var entry = SetupHeightEntry(unit: .centimeters, centimeters: 178)
        entry.change(to: .inches)
        XCTAssertEqual(entry.text, "5′ 10″")
        entry.press(.digit(6))
        XCTAssertEqual(entry.text, "6′", "The first key replaces a number that was already there")

        entry.press(.delete)
        entry.press(.digit(2))
        XCTAssertEqual(entry.problem, "Enter 4′ 0″ to 8′ 0″")
        entry.change(to: .centimeters)
        XCTAssertEqual(entry.text, "", "A height that can't be right starts again")
    }

    func testHeightInCentimetersStaysInRange() {
        var entry = SetupHeightEntry(unit: .centimeters)
        [9, 9, 9, 9].forEach { entry.press(.digit($0)) }
        XCTAssertEqual(entry.text, "999")
        XCTAssertNil(entry.centimeters)
        XCTAssertEqual(entry.problem, "Enter 100 to 250 cm")

        entry = SetupHeightEntry(unit: .centimeters, centimeters: 250)
        entry.nudge(1)
        XCTAssertEqual(entry.text, "250")
        entry.nudge(-1)
        XCTAssertEqual(entry.text, "249")
    }

    func testBirthdayWheelsCoverTheAgesTheAppAccepts() {
        let range = ProfileDetailsValidationPolicy.birthdays()
        XCTAssertTrue(ProfileDetailsValidationPolicy.isDateOfBirthWithinValidRange(range.lowerBound))
        XCTAssertTrue(ProfileDetailsValidationPolicy.isDateOfBirthWithinValidRange(range.upperBound))
    }

    // MARK: - First photo

    func testPhotoStepSaysWhatDidNotSave() {
        XCTAssertEqual(SetupPhotoFailure.photo.title, "Your photo didn’t save")
        XCTAssertTrue(SetupPhotoFailure.photo.canSkip)
        XCTAssertEqual(SetupPhotoFailure.finish.title, "That didn’t save")
        XCTAssertFalse(SetupPhotoFailure.finish.canSkip, "Skipping is what didn't save")
    }
}
