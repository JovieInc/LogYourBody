//
// OnboardingFlowViewModelTests.swift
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

@MainActor
final class OnboardingFlowViewModelTests: XCTestCase {
    override func setUp() {
        super.setUp()
        Self.clearPersistedOnboardingCompletion()
    }

    override func tearDown() {
        Self.clearPersistedOnboardingCompletion()
        super.tearDown()
    }

    // updateCompletionStatus(false) is deliberately ignored while a completed
    // userId is persisted (stale-false protection), so another suite's leftover
    // completion state survives it. Clear the raw keys instead.
    private static func clearPersistedOnboardingCompletion() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Constants.hasCompletedOnboardingKey)
        defaults.removeObject(forKey: Constants.onboardingCompletedVersionKey)
        defaults.removeObject(forKey: Constants.onboardingCompletedUserIdKey)
    }

    func testAdvanceAfterHealthConfirmationSkipsToLoadingWhenMetricsExist() {
        let viewModel = OnboardingFlowViewModel()
        viewModel.bodyScoreInput.weight = WeightValue(value: 185, unit: .pounds)
        viewModel.bodyScoreInput.bodyFat = BodyFatValue(percentage: 18, source: .healthKit)
        viewModel.currentStep = .healthConfirmation

        viewModel.goToNextStep()

        XCTAssertEqual(viewModel.currentStep, .loading)
    }

    func testDraftParkedOnRetiredHomeModeStepResumesAtTheReveal() {
        let userId = "onboarding-default-mode-\(UUID().uuidString)"
        let previousUser = AuthManager.shared.currentUser
        let previousSession = AuthManager.shared.authSession
        let previousDefaultHomeMode = UserDefaults.standard.string(forKey: Constants.defaultHomeModeKey)

        defer {
            AuthManager.shared.currentUser = previousUser
            AuthManager.shared.authSession = previousSession
            if let previousDefaultHomeMode {
                UserDefaults.standard.set(previousDefaultHomeMode, forKey: Constants.defaultHomeModeKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Constants.defaultHomeModeKey)
            }
            OnboardingProgressStore.shared.clearProgress(for: userId)
        }

        AuthManager.shared.currentUser = User(
            id: userId,
            email: "default-mode@example.com",
            name: "Default Mode"
        )
        AuthManager.shared.authSession = .localFixture(
            subject: userId,
            email: AuthManager.shared.currentUser?.email ?? "onboarding@example.com",
            name: AuthManager.shared.currentUser?.name
        )
        UserDefaults.standard.set(DefaultHomeMode.avatar.rawValue, forKey: Constants.defaultHomeModeKey)

        let viewModel = OnboardingFlowViewModel()
        viewModel.currentStep = .defaultHomeMode
        viewModel.updateDefaultHomeMode(.photo)

        let savedSnapshot = OnboardingProgressStore.shared.snapshotForTesting(for: userId)
        XCTAssertEqual(savedSnapshot?.currentStep, .defaultHomeMode)
        XCTAssertEqual(savedSnapshot?.defaultHomeMode, .photo)

        UserDefaults.standard.set(DefaultHomeMode.avatar.rawValue, forKey: Constants.defaultHomeModeKey)
        let restoredViewModel = OnboardingFlowViewModel()

        XCTAssertEqual(restoredViewModel.currentStep, .bodyScore)
        XCTAssertEqual(restoredViewModel.defaultHomeMode, .photo)
    }

    func testAuthenticatedFlowConsumesPreAuthDefaultHomeModeChoice() {
        let userId = "preauth-default-mode-\(UUID().uuidString)"
        let previousUser = AuthManager.shared.currentUser
        let previousSession = AuthManager.shared.authSession
        let previousDefaultHomeMode = UserDefaults.standard.string(forKey: Constants.defaultHomeModeKey)

        defer {
            AuthManager.shared.currentUser = previousUser
            AuthManager.shared.authSession = previousSession
            if let previousDefaultHomeMode {
                UserDefaults.standard.set(previousDefaultHomeMode, forKey: Constants.defaultHomeModeKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Constants.defaultHomeModeKey)
            }
            OnboardingProgressStore.shared.clearProgress(for: userId)
            PreAuthOnboardingStore.shared.clear()
        }

        PreAuthOnboardingStore.shared.clear()
        AuthManager.shared.currentUser = User(
            id: userId,
            email: "preauth-default-mode@example.com",
            name: "Pre Auth"
        )
        AuthManager.shared.authSession = .localFixture(
            subject: userId,
            email: AuthManager.shared.currentUser?.email ?? "onboarding@example.com",
            name: AuthManager.shared.currentUser?.name
        )
        UserDefaults.standard.set(DefaultHomeMode.avatar.rawValue, forKey: Constants.defaultHomeModeKey)

        let input = BodyScoreInput(
            sex: .male,
            birthYear: 1_990,
            height: HeightValue(value: 70, unit: .inches),
            weight: WeightValue(value: 185, unit: .pounds),
            bodyFat: BodyFatValue(percentage: 18, source: .manualValue)
        )
        let result = BodyScoreResult(
            score: 82,
            ffmi: 21.4,
            leanPercentile: 0.72,
            ffmiStatus: "Strong",
            bodyFatReferenceRange: .init(lowerBound: 10, upperBound: 15, label: "Athletic"),
            statusTagline: "Strong base"
        )

        PreAuthOnboardingStore.shared.save(
            input: input,
            result: result,
            defaultHomeMode: .photo
        )

        let viewModel = OnboardingFlowViewModel()

        XCTAssertEqual(viewModel.currentStep, .profileDetails)
        XCTAssertEqual(viewModel.bodyScoreInput, input)
        XCTAssertEqual(viewModel.bodyScoreResult, result)
        XCTAssertEqual(viewModel.defaultHomeMode, .photo)
        XCTAssertEqual(UserDefaults.standard.string(forKey: Constants.defaultHomeModeKey), DefaultHomeMode.photo.rawValue)

        let savedSnapshot = OnboardingProgressStore.shared.snapshotForTesting(for: userId)
        XCTAssertEqual(savedSnapshot?.currentStep, .profileDetails)
        XCTAssertEqual(savedSnapshot?.defaultHomeMode, .photo)
        XCTAssertNil(PreAuthOnboardingStore.shared.load())
    }

    func testPreAuthRevealWithoutScoreSurvivesAuthenticatedHandoff() async throws {
        let userId = "preauth-insight-\(UUID().uuidString)"
        let previousUser = AuthManager.shared.currentUser
        let previousSession = AuthManager.shared.authSession
        let previousMode = UserDefaults.standard.string(forKey: Constants.defaultHomeModeKey)
        defer {
            AuthManager.shared.currentUser = previousUser
            AuthManager.shared.authSession = previousSession
            UserDefaults.standard.set(previousMode, forKey: Constants.defaultHomeModeKey)
            OnboardingProgressStore.shared.clearProgress(for: userId)
            PreAuthOnboardingStore.shared.clear()
        }
        AuthManager.shared.currentUser = nil
        AuthManager.shared.authSession = nil
        PreAuthOnboardingStore.shared.clear()
        let input = BodyScoreInput(
            sex: nil,
            birthYear: nil,
            height: HeightValue(value: nil, unit: .centimeters),
            weight: WeightValue(value: 82, unit: .kilograms),
            bodyFat: BodyFatValue(percentage: 18, source: .manualValue)
        )
        let beforeSignIn = OnboardingFlowViewModel(entryContext: .preAuth)
        beforeSignIn.bodyScoreInput = input
        await beforeSignIn.calculateScore()
        XCTAssertEqual(beforeSignIn.currentStep, .bodyScore)
        XCTAssertNil(beforeSignIn.bodyScoreResult, "The first insight must not wait for profile-only inputs")
        beforeSignIn.goToNextStep()
        XCTAssertEqual(beforeSignIn.currentStep, .emailCapture)
        XCTAssertEqual(PreAuthOnboardingStore.shared.load()?.input, input)

        AuthManager.shared.currentUser = User(id: userId, email: "insight@example.com", name: "Insight")
        AuthManager.shared.authSession = .localFixture(subject: userId, email: "insight@example.com", name: "Insight")
        XCTAssertEqual(AuthManager.shared.currentUser?.id, userId)
        XCTAssertEqual(AuthManager.shared.authSession?.subject, userId)
        XCTAssertFalse(
            OnboardingStateManager.shared.hasCompletedCurrentVersion(for: userId),
            "A new account must not inherit a previous test's onboarding completion"
        )
        XCTAssertNil(
            OnboardingProgressStore.shared.loadProgress(for: userId),
            "A new account must restore the pre-auth snapshot without an existing authenticated draft"
        )
        let afterSignIn = OnboardingFlowViewModel()
        XCTAssertEqual(afterSignIn.currentStep, .profileDetails)
        XCTAssertEqual(afterSignIn.bodyScoreInput, input, "Sign-in must retain the numbers already entered")
        XCTAssertNil(afterSignIn.bodyScoreResult)
        XCTAssertNil(PreAuthOnboardingStore.shared.load())
    }

    func testPersistedProgressRestoresProfileDetailsDraft() throws {
        let userId = "onboarding-profile-draft-\(UUID().uuidString)"
        let previousUser = AuthManager.shared.currentUser
        let previousSession = AuthManager.shared.authSession
        let dateOfBirth = try XCTUnwrap(
            Calendar.current.date(from: DateComponents(year: 1_992, month: 7, day: 4))
        )

        defer {
            AuthManager.shared.currentUser = previousUser
            AuthManager.shared.authSession = previousSession
            OnboardingProgressStore.shared.clearProgress(for: userId)
        }

        let initialUser = User(
            id: userId,
            email: "profile-draft@example.com",
            name: "Seed User"
        )
        AuthManager.shared.currentUser = initialUser
        AuthManager.shared.authSession = .localFixture(
            subject: userId,
            email: AuthManager.shared.currentUser?.email ?? "onboarding@example.com",
            name: AuthManager.shared.currentUser?.name
        )

        let viewModel = OnboardingFlowViewModel()
        viewModel.currentStep = .profileDetails
        viewModel.hydrateProfileDetailsDraftIfNeeded(from: initialUser)
        viewModel.profileFirstName = "Avery"
        viewModel.profileLastName = "Stone"
        viewModel.profileDateOfBirth = dateOfBirth
        viewModel.updateProfileBiologicalSex(.female)
        viewModel.profileHeightUnit = .inches
        viewModel.profileHeightFeet = 5
        viewModel.profileHeightInches = 7
        viewModel.profileHeightCentimetersText = "170"
        viewModel.profileDetailsActiveSubstep = .height

        let savedSnapshot = OnboardingProgressStore.shared.snapshotForTesting(for: userId)
        XCTAssertEqual(savedSnapshot?.currentStep, .profileDetails)
        XCTAssertEqual(savedSnapshot?.profileFirstName, "Avery")
        XCTAssertEqual(savedSnapshot?.profileLastName, "Stone")
        XCTAssertEqual(savedSnapshot?.profileDateOfBirth, dateOfBirth)
        XCTAssertEqual(savedSnapshot?.profileBiologicalSex, .female)
        XCTAssertEqual(savedSnapshot?.profileHeightUnit, .inches)
        XCTAssertEqual(savedSnapshot?.profileHeightFeet, 5)
        XCTAssertEqual(savedSnapshot?.profileHeightInches, 7)
        XCTAssertEqual(savedSnapshot?.profileDetailsActiveSubstep, .height)

        let restoredViewModel = OnboardingFlowViewModel()

        XCTAssertEqual(restoredViewModel.currentStep, .profileDetails)
        XCTAssertEqual(restoredViewModel.profileFirstName, "Avery")
        XCTAssertEqual(restoredViewModel.profileLastName, "Stone")
        XCTAssertEqual(restoredViewModel.profileDateOfBirth, dateOfBirth)
        XCTAssertEqual(restoredViewModel.profileBiologicalSex, .female)
        XCTAssertEqual(restoredViewModel.profileHeightUnit, .inches)
        XCTAssertEqual(restoredViewModel.profileHeightFeet, 5)
        XCTAssertEqual(restoredViewModel.profileHeightInches, 7)
        XCTAssertEqual(restoredViewModel.profileHeightCentimetersText, "170")
        XCTAssertEqual(restoredViewModel.profileDetailsActiveSubstep, .height)

        let laterUserSnapshot = User(
            id: userId,
            email: "profile-draft@example.com",
            name: "Server Override"
        )
        restoredViewModel.hydrateProfileDetailsDraftIfNeeded(from: laterUserSnapshot)

        XCTAssertEqual(restoredViewModel.profileFirstName, "Avery")
        XCTAssertEqual(restoredViewModel.profileLastName, "Stone")
        XCTAssertEqual(restoredViewModel.profileDetailsActiveSubstep, .height)
    }

    func testAdvanceAfterHealthConfirmationRequestsBodyFatWhenMissing() {
        let viewModel = OnboardingFlowViewModel()
        viewModel.bodyScoreInput.weight = WeightValue(value: 185, unit: .pounds)
        viewModel.bodyScoreInput.bodyFat = BodyFatValue()
        viewModel.currentStep = .healthConfirmation

        viewModel.goToNextStep()

        XCTAssertEqual(viewModel.currentStep, .bodyFatChoice)
    }

    func testAdvanceAfterHealthConfirmationRequiresWeightWhenMissing() {
        let viewModel = OnboardingFlowViewModel()
        viewModel.bodyScoreInput.weight = WeightValue()
        viewModel.bodyScoreInput.bodyFat = BodyFatValue(percentage: 18, source: .healthKit)
        viewModel.currentStep = .healthConfirmation

        viewModel.goToNextStep()

        XCTAssertEqual(viewModel.currentStep, .manualWeight)
    }

    func testManualWeightStepContinuesToBodyFatChoiceWhenNeeded() {
        let viewModel = OnboardingFlowViewModel()
        viewModel.bodyScoreInput.weight = WeightValue(value: 180, unit: .pounds)
        viewModel.bodyScoreInput.bodyFat = BodyFatValue()
        viewModel.currentStep = .manualWeight

        viewModel.goToNextStep()

        XCTAssertEqual(viewModel.currentStep, .bodyFatChoice)
    }

    func testManualWeightStepSkipsBodyFatWhenAlreadyEntered() {
        let viewModel = OnboardingFlowViewModel()
        viewModel.bodyScoreInput.weight = WeightValue(value: 180, unit: .pounds)
        viewModel.bodyScoreInput.bodyFat = BodyFatValue(percentage: 17.5, source: .manualValue)
        viewModel.currentStep = .manualWeight

        viewModel.goToNextStep()

        XCTAssertEqual(viewModel.currentStep, .loading)
    }

    func testProfileDetailsAdvancesToFirstPhotoWhenEnabled() {
        let viewModel = OnboardingFlowViewModel(includesFirstPhotoStep: true)
        viewModel.currentStep = .profileDetails

        viewModel.goToNextStep()

        XCTAssertEqual(viewModel.currentStep, .firstPhoto)
        XCTAssertFalse(OnboardingStateManager.shared.hasCompletedCurrentVersion)
    }

    func testProfileCompletionGateSkipsFirstPhotoOnSubmit() {
        let viewModel = ProfileCompletionGatePolicy.makeViewModel()

        XCTAssertFalse(viewModel.includesFirstPhotoStep)
    }

    func testLastStepDoesNotRewriteProfileAfterSuccessfulCompletion() async {
        var updateAttempts = 0
        let viewModel = OnboardingFlowViewModel(
            includesFirstPhotoStep: false,
            profileUpdateHandler: { _ in
                updateAttempts += 1
            }
        )
        viewModel.currentStep = .profileDetails
        viewModel.hasMarkedOnboardingComplete = true

        // Await the completion path once so no unstructured task can outlive
        // this test and mark a later test's account as completed.
        await viewModel.finishOnboardingAndShowPaywall()

        XCTAssertEqual(viewModel.currentStep, OnboardingTerminalStepPolicy.destinationAfterSuccessfulCompletion)
        XCTAssertEqual(updateAttempts, 0)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertNil(viewModel.firstPhotoErrorMessage)
    }

    func testLastStepCompletionAppliesDraftFullNameSoProfileGateDoesNotReopen() async {
        let userId = "onboarding-last-step-name-\(UUID().uuidString)"
        let previousUser = AuthManager.shared.currentUser
        let previousSession = AuthManager.shared.authSession

        defer {
            AuthManager.shared.currentUser = previousUser
            AuthManager.shared.authSession = previousSession
            OnboardingProgressStore.shared.clearProgress(for: userId)
        }

        AuthManager.shared.currentUser = User(
            id: userId,
            email: "last-step@example.com",
            name: nil,
            profile: UserProfile(
                id: userId,
                email: "last-step@example.com",
                username: nil,
                fullName: nil,
                dateOfBirth: nil,
                height: nil,
                heightUnit: nil,
                gender: nil,
                activityLevel: nil,
                goalWeight: nil,
                goalWeightUnit: nil,
                onboardingCompleted: false
            ),
            onboardingCompleted: false
        )
        AuthManager.shared.authSession = .localFixture(
            subject: userId,
            email: AuthManager.shared.currentUser?.email ?? "onboarding@example.com",
            name: AuthManager.shared.currentUser?.name
        )

        let viewModel = OnboardingFlowViewModel(
            includesFirstPhotoStep: true,
            profileUpdateHandler: { _ in }
        )
        viewModel.currentStep = .firstPhoto
        viewModel.hasHydratedProfileDetailsDraft = true
        viewModel.profileFirstName = "Avery"
        viewModel.profileLastName = "Stone"
        viewModel.profileDateOfBirth = Date(timeIntervalSince1970: 631_152_000)
        viewModel.profileBiologicalSex = .female
        viewModel.profileHeightUnit = .centimeters
        viewModel.profileHeightCentimetersText = "170"

        await viewModel.completeFirstPhotoStep()

        XCTAssertEqual(viewModel.currentStep, OnboardingTerminalStepPolicy.destinationAfterSuccessfulCompletion)
        XCTAssertEqual(AuthManager.shared.currentUser?.name, "Avery Stone")
        XCTAssertEqual(AuthManager.shared.currentUser?.profile?.fullName, "Avery Stone")
        XCTAssertTrue(AuthManager.shared.currentUser?.onboardingCompleted == true)
        XCTAssertTrue(ProfileCompletionPolicy.isComplete(user: AuthManager.shared.currentUser))
        XCTAssertEqual(
            WorldClassScreen.firstProgressPhoto.accessibilityIdentifier,
            "world_class_screen_firstProgressPhoto"
        )
        XCTAssertEqual(
            WorldClassScreen.completeProfile.accessibilityIdentifier,
            "world_class_screen_completeProfile"
        )
        XCTAssertEqual(WorldClassScreen.paywall.accessibilityIdentifier, "world_class_screen_paywall")
    }

    func testProfileDetailsCompletesOnboardingWhenFirstPhotoDisabled() async {
        let viewModel = OnboardingFlowViewModel(
            includesFirstPhotoStep: false,
            profileUpdateHandler: { _ in }
        )
        viewModel.currentStep = .profileDetails

        await viewModel.finishOnboardingAndShowPaywall()

        XCTAssertEqual(viewModel.currentStep, .paywall)
        XCTAssertTrue(OnboardingStateManager.shared.hasCompletedCurrentVersion)
    }

    func testProfileDetailsDoesNotCompleteWhenDurableProfileWriteFails() async {
        let viewModel = OnboardingFlowViewModel(
            includesFirstPhotoStep: false,
            profileUpdateHandler: { _ in throw ProductAPIError.requestFailed }
        )
        viewModel.currentStep = .profileDetails

        await viewModel.finishOnboardingAndShowPaywall()

        XCTAssertEqual(viewModel.currentStep, .profileDetails)
        XCTAssertFalse(OnboardingStateManager.shared.hasCompletedCurrentVersion)
        XCTAssertEqual(
            viewModel.errorMessage,
            "That didn’t save. Check your connection, then try again."
        )
    }

    func testFirstPhotoStepCanCompleteToPaywall() async {
        let viewModel = OnboardingFlowViewModel(
            includesFirstPhotoStep: true,
            profileUpdateHandler: { _ in }
        )
        viewModel.currentStep = .firstPhoto

        await viewModel.completeFirstPhotoStep()

        XCTAssertEqual(viewModel.currentStep, .paywall)
        XCTAssertTrue(OnboardingStateManager.shared.hasCompletedCurrentVersion)
    }

    func testFirstPhotoStepDoesNotAdvanceDuringConcurrentCompletionSave() async {
        var releaseSave: CheckedContinuation<Void, Never>?
        var updateAttempts = 0
        let viewModel = OnboardingFlowViewModel(
            includesFirstPhotoStep: true,
            profileUpdateHandler: { _ in
                updateAttempts += 1
                await withCheckedContinuation { continuation in
                    releaseSave = continuation
                }
                throw ProductAPIError.requestFailed
            }
        )
        viewModel.currentStep = .firstPhoto

        let firstCompletion = Task {
            await viewModel.completeFirstPhotoStep()
        }
        while releaseSave == nil {
            await Task.yield()
        }

        await viewModel.completeFirstPhotoStep()

        XCTAssertEqual(updateAttempts, 1)
        XCTAssertEqual(viewModel.currentStep, .firstPhoto)
        XCTAssertTrue(viewModel.isCompletingOnboarding)
        XCTAssertFalse(OnboardingStateManager.shared.hasCompletedCurrentVersion)

        releaseSave?.resume()
        await firstCompletion.value

        XCTAssertEqual(updateAttempts, 1)
        XCTAssertEqual(viewModel.currentStep, .firstPhoto)
        XCTAssertFalse(viewModel.isCompletingOnboarding)
        XCTAssertFalse(OnboardingStateManager.shared.hasCompletedCurrentVersion)
        XCTAssertEqual(
            viewModel.firstPhotoErrorMessage,
            "That didn’t save. Check your connection, then try again."
        )
    }

    func testFirstPhotoCompletionMarksLocalUserComplete() async {
        let userId = "onboarding-first-photo-complete-\(UUID().uuidString)"
        let previousUser = AuthManager.shared.currentUser
        let previousSession = AuthManager.shared.authSession

        defer {
            AuthManager.shared.currentUser = previousUser
            AuthManager.shared.authSession = previousSession
            OnboardingProgressStore.shared.clearProgress(for: userId)
        }

        AuthManager.shared.currentUser = User(
            id: userId,
            email: "first-photo-complete@example.com",
            name: "First Photo",
            profile: UserProfile(
                id: userId,
                email: "first-photo-complete@example.com",
                username: nil,
                fullName: "First Photo",
                dateOfBirth: nil,
                height: nil,
                heightUnit: nil,
                gender: nil,
                activityLevel: nil,
                goalWeight: nil,
                goalWeightUnit: nil,
                onboardingCompleted: false
            ),
            onboardingCompleted: false
        )
        AuthManager.shared.authSession = .localFixture(
            subject: userId,
            email: AuthManager.shared.currentUser?.email ?? "onboarding@example.com",
            name: AuthManager.shared.currentUser?.name
        )

        let viewModel = OnboardingFlowViewModel(
            includesFirstPhotoStep: true,
            profileUpdateHandler: { _ in }
        )
        viewModel.currentStep = .firstPhoto

        await viewModel.completeFirstPhotoStep()

        XCTAssertEqual(viewModel.currentStep, .paywall)
        XCTAssertTrue(OnboardingStateManager.shared.hasCompletedCurrentVersion)
        XCTAssertTrue(AuthManager.shared.currentUser?.onboardingCompleted == true)
        XCTAssertEqual(AuthManager.shared.currentUser?.profile?.onboardingCompleted, true)
        XCTAssertNil(OnboardingProgressStore.shared.snapshotForTesting(for: userId))
    }

    func testProfileCompletionSyncPersistsCurrentOnboardingVersion() {
        let suiteName = "onboarding-profile-sync-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let manager = OnboardingStateManager(defaults: defaults, currentVersion: 2)

        manager.syncCompletionFlagFromProfile(true)

        XCTAssertTrue(manager.hasCompletedCurrentVersion)
        XCTAssertEqual(defaults.integer(forKey: Constants.onboardingCompletedVersionKey), 2)
    }

    func testProfileCompletionSyncIgnoresStaleFalseForSameCompletedUser() {
        let suiteName = "onboarding-profile-stale-false-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let manager = OnboardingStateManager(defaults: defaults, currentVersion: 1)

        manager.markCompleted(userId: "same-user")
        manager.syncCompletionFlagFromProfile(false, userId: "same-user")

        XCTAssertTrue(manager.hasCompletedCurrentVersion)
        XCTAssertTrue(manager.hasCompletedCurrentVersion(for: "same-user"))
        XCTAssertEqual(defaults.string(forKey: Constants.onboardingCompletedUserIdKey), "same-user")
    }

    func testCompletionUpdateIgnoresUnauthenticatedFalseForCompletedUser() {
        let suiteName = "onboarding-auth-refresh-false-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let manager = OnboardingStateManager(defaults: defaults, currentVersion: 1)

        manager.markCompleted(userId: "same-user")
        manager.updateCompletionStatus(false)

        XCTAssertTrue(manager.hasCompletedCurrentVersion)
        XCTAssertTrue(manager.hasCompletedCurrentVersion(for: "same-user"))
        XCTAssertEqual(defaults.string(forKey: Constants.onboardingCompletedUserIdKey), "same-user")
        XCTAssertEqual(defaults.integer(forKey: Constants.onboardingCompletedVersionKey), 1)
    }

    func testProfileCompletionSyncClearsInheritedCompletionForDifferentUser() {
        let suiteName = "onboarding-profile-user-switch-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let manager = OnboardingStateManager(defaults: defaults, currentVersion: 1)

        manager.markCompleted(userId: "previous-user")
        XCTAssertFalse(manager.hasCompletedCurrentVersion(for: "new-user"))

        manager.syncCompletionFlagFromProfile(false, userId: "new-user")

        XCTAssertFalse(manager.hasCompletedCurrentVersion)
        XCTAssertFalse(manager.hasCompletedCurrentVersion(for: "previous-user"))
        XCTAssertNil(defaults.string(forKey: Constants.onboardingCompletedUserIdKey))
    }

    func testFirstPhotoBackNavigationAndPaywallBackNavigation() {
        let viewModel = OnboardingFlowViewModel(includesFirstPhotoStep: true)
        viewModel.currentStep = .firstPhoto

        viewModel.goBack()
        XCTAssertEqual(viewModel.currentStep, .profileDetails)

        viewModel.currentStep = .paywall
        viewModel.goBack()
        XCTAssertEqual(viewModel.currentStep, .firstPhoto)
    }

    func testRevealGoesStraightToProfileWithoutTheHomeModeQuestion() {
        let userId = "onboarding-reveal-next-\(UUID().uuidString)"
        let previousUser = AuthManager.shared.currentUser
        let previousSession = AuthManager.shared.authSession
        defer {
            AuthManager.shared.currentUser = previousUser
            AuthManager.shared.authSession = previousSession
            OnboardingProgressStore.shared.clearProgress(for: userId)
        }
        AuthManager.shared.currentUser = User(id: userId, email: "reveal@example.com", name: "Reveal")
        AuthManager.shared.authSession = .localFixture(subject: userId, email: "reveal@example.com", name: "Reveal")

        let viewModel = OnboardingFlowViewModel(includesFirstPhotoStep: false)
        viewModel.currentStep = .bodyScore
        viewModel.goToNextStep()
        XCTAssertEqual(viewModel.currentStep, .profileDetails)

        viewModel.goBack()
        XCTAssertEqual(viewModel.currentStep, .bodyScore)
        XCTAssertEqual(viewModel.progress(for: .bodyScore)?.label, "Body composition")
        XCTAssertEqual(viewModel.progressMilestonePlan.count, 5, "Welcome, Basics, Measurements, Body composition, Profile")
    }

    func testFatVsMuscleSummarySplitsWeightInTheUsersUnits() throws {
        let imperial = try XCTUnwrap(FatVsMuscleSummary(input: BodyScoreInput(
            weight: WeightValue(value: 182, unit: .pounds),
            bodyFat: BodyFatValue(percentage: 18, source: .manualValue),
            measurementPreference: .imperial
        )))
        XCTAssertEqual(imperial.fatText, "33")
        XCTAssertEqual(imperial.leanText, "149")
        XCTAssertEqual(imperial.unitText, "lb")
        XCTAssertEqual(imperial.bodyFatPercentText, "18%")
        XCTAssertEqual(imperial.sourceText, "Body fat you entered")
        XCTAssertEqual(imperial.fatFraction, 0.18, accuracy: 0.0001)

        let metric = try XCTUnwrap(FatVsMuscleSummary(input: BodyScoreInput(
            weight: WeightValue(value: 80, unit: .kilograms),
            bodyFat: BodyFatValue(percentage: 25, source: .healthKit),
            measurementPreference: .metric
        )))
        XCTAssertEqual(metric.fatText, "20")
        XCTAssertEqual(metric.leanText, "60")
        XCTAssertEqual(metric.unitText, "kg")
        XCTAssertEqual(metric.sourceText, "Body fat from Apple Health")
        XCTAssertTrue(metric.accessibilityLabel.contains("Lean mass 60 kg"))

        XCTAssertEqual(FatVsMuscleSummary.sourceText(for: .visualEstimate), "Body fat is a visual estimate")
    }

    func testFirstScreenPathsAndBackReturnToIt() {
        let viewModel = OnboardingFlowViewModel(healthKitManager: HealthKitManager())
        XCTAssertEqual(viewModel.currentStep, .hook)

        viewModel.chooseHealthPath()
        XCTAssertEqual(viewModel.currentStep, .healthConnect)
        viewModel.goBack()
        XCTAssertEqual(viewModel.currentStep, .hook)

        viewModel.chooseManualPath()
        XCTAssertEqual(viewModel.currentStep, .manualWeight)
        viewModel.goBack()
        XCTAssertEqual(viewModel.currentStep, .hook)
    }

    func testImportedScansFillTheRevealAndSkipTyping() throws {
        let viewModel = OnboardingFlowViewModel(healthKitManager: HealthKitManager())
        viewModel.setWeightUnit(.pounds)
        viewModel.applyImportedScans([
            DexaPDFScan(date: "2026-09-01", weight: 180, weightUnit: "lbs", bodyFatPercentage: 19,
                        muscleMass: nil, boneMass: nil, source: "BodySpec"),
            DexaPDFScan(date: "2026-06-02", weight: 186, weightUnit: "lbs", bodyFatPercentage: 22,
                        muscleMass: nil, boneMass: nil, source: "BodySpec")
        ])

        XCTAssertEqual(viewModel.currentStep, .loading)
        XCTAssertEqual(viewModel.bodyScoreInput.bodyFat, BodyFatValue(percentage: 19, source: .scan))
        XCTAssertEqual(try XCTUnwrap(viewModel.bodyScoreInput.weight.inPounds), 180, accuracy: 0.01)
        let scanImport = try XCTUnwrap(viewModel.scanImport)
        XCTAssertEqual(scanImport.previous?.bodyFatPercentage, 22, "The latest scan is compared with the one before it")
        XCTAssertEqual(
            ScanChangePolicy.changeText(for: scanImport, system: .imperial),
            "Since Jun 2, 2026: 7 lb less fat, 1 lb more lean mass."
        )

        viewModel.currentStep = .bodyScore
        viewModel.goBack()
        XCTAssertEqual(viewModel.currentStep, .hook, "Editing a scan's numbers means importing again")
    }

    func testChoosingHealthAfterScanDropsThePreviousScanComparison() throws {
        let viewModel = OnboardingFlowViewModel(healthKitManager: HealthKitManager())
        viewModel.applyImportedScans([
            DexaPDFScan(date: "2026-09-01", weight: 80, weightUnit: "kg", bodyFatPercentage: 19,
                        muscleMass: nil, boneMass: nil, source: "BodySpec"),
            DexaPDFScan(date: "2026-06-02", weight: 84, weightUnit: "kg", bodyFatPercentage: 22,
                        muscleMass: nil, boneMass: nil, source: "BodySpec")
        ])
        XCTAssertNotNil(try XCTUnwrap(viewModel.scanImport).previous)
        viewModel.currentStep = .bodyScore
        viewModel.goBack()
        viewModel.chooseHealthPath()
        XCTAssertEqual(viewModel.currentStep, .healthConnect)
        XCTAssertNil(viewModel.scanImport, "The Health path must not present a comparison from an abandoned scan import")
    }

    func testNewScanWithoutBodyFatDoesNotReuseThePreviousScansValue() {
        let viewModel = OnboardingFlowViewModel(healthKitManager: HealthKitManager())
        viewModel.applyImportedScans([
            DexaPDFScan(date: "2026-09-01", weight: 80, weightUnit: "kg", bodyFatPercentage: 19,
                        muscleMass: nil, boneMass: nil, source: "BodySpec")
        ])
        viewModel.selectedVisualBodyFat = 31
        viewModel.applyImportedScans([
            DexaPDFScan(date: "2026-10-01", weight: 82, weightUnit: "kg", bodyFatPercentage: nil,
                        muscleMass: nil, boneMass: nil, source: "InBody")
        ])
        XCTAssertEqual(viewModel.currentStep, .bodyFatChoice)
        XCTAssertNil(viewModel.bodyScoreInput.bodyFat.percentage)
        XCTAssertEqual(viewModel.bodyFatPercentageText, "")
        XCTAssertNil(viewModel.selectedVisualBodyFat)
        XCTAssertNil(FatVsMuscleSummary(input: viewModel.bodyScoreInput), "Missing scan data must remain missing")
        viewModel.updateBodyFatSource(.unspecified)
        viewModel.advanceFromBodyFatChoice()
        XCTAssertNotEqual(viewModel.currentStep, .loading, "Skipping must not calculate with the abandoned value")
    }

    func testScanWithoutBodyFatAsksForBodyFatNext() {
        let viewModel = OnboardingFlowViewModel(healthKitManager: HealthKitManager())
        viewModel.applyImportedScans([
            DexaPDFScan(date: "2026-09-01", weight: 82, weightUnit: "kg", bodyFatPercentage: nil,
                        muscleMass: nil, boneMass: nil, source: "InBody")
        ])
        XCTAssertEqual(viewModel.currentStep, .bodyFatChoice)
        XCTAssertNil(viewModel.scanImport?.previous)
    }

    func testUnusableScansLeaveTheFirstScreenAlone() {
        let viewModel = OnboardingFlowViewModel(healthKitManager: HealthKitManager())
        viewModel.applyImportedScans([
            DexaPDFScan(date: "not a date", weight: 82, weightUnit: "kg", bodyFatPercentage: 20,
                        muscleMass: nil, boneMass: nil, source: nil),
            DexaPDFScan(date: "2026-09-01", weight: 82, weightUnit: "stone", bodyFatPercentage: 20,
                        muscleMass: nil, boneMass: nil, source: nil)
        ])
        XCTAssertEqual(viewModel.currentStep, .hook)
        XCTAssertNil(viewModel.scanImport)
    }

    func testScanChangeSaysAboutTheSameForTinyChanges() {
        let day = Date(timeIntervalSince1970: 1_780_000_000)
        let scanImport = OnboardingScanImport(
            latest: .init(date: day, weightKg: 80, bodyFatPercentage: 20),
            previous: .init(date: day.addingTimeInterval(-86_400 * 60), weightKg: 80.2, bodyFatPercentage: 20)
        )
        XCTAssertEqual(
            ScanChangePolicy.changeText(for: scanImport, system: .metric)?.hasSuffix(
                "fat about the same, lean mass about the same."
            ),
            true
        )
    }

    func testFatVsMuscleSummaryNeedsWeightAndBodyFat() {
        XCTAssertNil(FatVsMuscleSummary(input: BodyScoreInput(
            weight: WeightValue(value: 80, unit: .kilograms)
        )))
        XCTAssertNil(FatVsMuscleSummary(input: BodyScoreInput(
            bodyFat: BodyFatValue(percentage: 20, source: .manualValue)
        )))
    }

    func testFirstPhotoProgressOnlyAppearsWhenEnabled() {
        let enabledViewModel = OnboardingFlowViewModel(includesFirstPhotoStep: true)
        let disabledViewModel = OnboardingFlowViewModel(includesFirstPhotoStep: false)

        XCTAssertNotNil(enabledViewModel.progress(for: .firstPhoto))
        XCTAssertNil(disabledViewModel.progress(for: .firstPhoto))
    }

    func testProgressUsesStableMilestonesAcrossConditionalMeasurementBranches() throws {
        let viewModel = OnboardingFlowViewModel(includesFirstPhotoStep: true)

        let health = try XCTUnwrap(viewModel.progress(for: .healthConnect))
        let manualWeight = try XCTUnwrap(viewModel.progress(for: .manualWeight))
        let visualBodyFat = try XCTUnwrap(viewModel.progress(for: .bodyFatVisual))
        let finalPhoto = try XCTUnwrap(viewModel.progress(for: .firstPhoto))

        XCTAssertEqual(health.label, "Basics", "Apple Health is one bar before the numbers")
        XCTAssertEqual(health.currentIndex + 1, manualWeight.currentIndex)
        XCTAssertEqual(manualWeight.currentIndex, visualBodyFat.currentIndex)
        XCTAssertEqual(health.totalCount, finalPhoto.totalCount)
        XCTAssertEqual(finalPhoto.currentIndex, finalPhoto.totalCount)
        XCTAssertEqual(finalPhoto.fractionComplete, 1)
    }

    func testBuildOnboardingProfileUpdatesIncludesGenderDobAndHeight() {
        let viewModel = OnboardingFlowViewModel()
        viewModel.updateSex(.female)
        viewModel.updateBirthYear(1_990)
        viewModel.bodyScoreInput.height = HeightValue(value: 180, unit: .centimeters)
        viewModel.setHeightUnit(.centimeters)

        let updates = viewModel.buildOnboardingProfileUpdates()

        XCTAssertEqual(updates["gender"] as? String, "Female")

        let dateOfBirth = updates["dateOfBirth"] as? Date
        XCTAssertNotNil(dateOfBirth)

        if let dateOfBirth {
            let components = ProfileBirthDatePolicy.calendar.dateComponents([.year, .month, .day], from: dateOfBirth)
            XCTAssertEqual(components.year, 1_990)
            XCTAssertEqual(components.month, 1)
            XCTAssertEqual(components.day, 1)
        }

        let height = updates["height"] as? Double
        XCTAssertNotNil(height)
        if let height {
            XCTAssertEqual(height, 180.0, accuracy: 0.01)
        }

        XCTAssertEqual(updates["heightUnit"] as? String, "cm")
        XCTAssertEqual(updates["onboardingCompleted"] as? Bool, true)
    }

    func testBuildOnboardingProfileUpdatesRespectsImperialHeightUnit() {
        let viewModel = OnboardingFlowViewModel()
        viewModel.bodyScoreInput.height = HeightValue(value: 72, unit: .inches)
        viewModel.setHeightUnit(.inches)

        let updates = viewModel.buildOnboardingProfileUpdates()

        let height = updates["height"] as? Double
        XCTAssertNotNil(height)
        if let height {
            XCTAssertEqual(height, 72 * 2.54, accuracy: 0.01)
        }

        XCTAssertEqual(updates["heightUnit"] as? String, "in")
    }

    func testProfileDetailsSkipsHeightAndSexAnsweredEarlierInOnboarding() throws {
        let userId = "onboarding-profile-plan-\(UUID().uuidString)"
        defer { OnboardingProgressStore.shared.clearProgress(for: userId) }

        let viewModel = OnboardingFlowViewModel()
        viewModel.updateSex(.male)
        viewModel.setHeightUnit(.centimeters)
        viewModel.bodyScoreInput.height = HeightValue(value: 178, unit: .centimeters)

        // Sign in with Apple supplied the name; nothing has supplied a birthday.
        let user = User(id: userId, email: "plan@example.com", name: "Avery Stone")
        viewModel.hydrateProfileDetailsDraftIfNeeded(from: user)

        XCTAssertEqual(viewModel.profileDetailsSubsteps, [.dateOfBirth])
        XCTAssertEqual(viewModel.profileDetailsActiveSubstep, .dateOfBirth)
        XCTAssertEqual(viewModel.profileHeightCentimetersText, "178")
        XCTAssertEqual(viewModel.profileBiologicalSex, .male)
    }

    func testProfileDetailsAsksBirthdayInsteadOfSavingTheDefault() {
        let viewModel = OnboardingFlowViewModel()
        viewModel.updateSex(.female)
        viewModel.bodyScoreInput.height = HeightValue(value: 165, unit: .centimeters)

        let user = User(id: "plan-\(UUID().uuidString)", email: "dob@example.com", name: "Sam Lee")
        viewModel.hydrateProfileDetailsDraftIfNeeded(from: user)

        XCTAssertTrue(viewModel.profileDetailsSubsteps.contains(.dateOfBirth))
        XCTAssertFalse(viewModel.profileDetailsSubsteps.contains(.height))
    }

    func testProfileDetailsUsesBirthYearFromEarlierAnswers() throws {
        let viewModel = OnboardingFlowViewModel()
        viewModel.updateSex(.male)
        viewModel.updateBirthYear(1_988)
        viewModel.bodyScoreInput.height = HeightValue(value: 180, unit: .centimeters)

        viewModel.hydrateProfileDetailsDraftIfNeeded(from: User(id: "plan-\(UUID().uuidString)", email: "y@example.com", name: "Kai"))

        // Everything is known, so the step is one confirmation screen with no last-name ask.
        XCTAssertEqual(viewModel.profileDetailsSubsteps, [.height])
        XCTAssertEqual(ProfileBirthDatePolicy.year(from: viewModel.profileDateOfBirth), 1_988)
    }

    func testProfileDetailsPlanNavigation() {
        let plan: [OnboardingFlowViewModel.ProfileDetailsSubstep] = [.firstName, .dateOfBirth]
        XCTAssertEqual(ProfileDetailsSubstepPlanPolicy.next(after: .firstName, in: plan), .dateOfBirth)
        XCTAssertNil(ProfileDetailsSubstepPlanPolicy.next(after: .dateOfBirth, in: plan))
        XCTAssertNil(ProfileDetailsSubstepPlanPolicy.previous(before: .firstName, in: plan))
        XCTAssertEqual(
            ProfileDetailsSubstepPlanPolicy.substeps(
                askFirstName: false, askDateOfBirth: false, askSex: false, askHeight: false
            ),
            [.height]
        )
        XCTAssertEqual(
            ProfileDetailsSubstepPlanPolicy.fullOrder(askSex: true),
            [.firstName, .sex, .height]
        )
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
        XCTAssertFalse(ProfileDetailsSubstepPlanPolicy.fullOrder(askSex: false).contains(.lastName))
    }

    func testBuildOnboardingProfileUpdatesPrefersPersistedProfileDetailsDraft() throws {
        let userId = "onboarding-profile-update-draft-\(UUID().uuidString)"
        let previousUser = AuthManager.shared.currentUser
        let previousSession = AuthManager.shared.authSession
        let profileDateOfBirth = try XCTUnwrap(
            Calendar.current.date(from: DateComponents(year: 1_991, month: 3, day: 22))
        )

        defer {
            AuthManager.shared.currentUser = previousUser
            AuthManager.shared.authSession = previousSession
            OnboardingProgressStore.shared.clearProgress(for: userId)
        }

        let user = User(
            id: userId,
            email: "profile-update-draft@example.com",
            name: "Profile Draft"
        )
        AuthManager.shared.currentUser = user
        AuthManager.shared.authSession = .localFixture(
            subject: userId,
            email: AuthManager.shared.currentUser?.email ?? "onboarding@example.com",
            name: AuthManager.shared.currentUser?.name
        )

        let viewModel = OnboardingFlowViewModel()
        viewModel.updateSex(.male)
        viewModel.updateBirthYear(1_979)
        viewModel.bodyScoreInput.height = HeightValue(value: 180, unit: .centimeters)
        viewModel.setHeightUnit(.centimeters)
        viewModel.hydrateProfileDetailsDraftIfNeeded(from: user)
        viewModel.updateProfileBiologicalSex(.female)
        viewModel.profileDateOfBirth = profileDateOfBirth
        viewModel.profileHeightUnit = .inches
        viewModel.profileHeightFeet = 5
        viewModel.profileHeightInches = 7

        let updates = viewModel.buildOnboardingProfileUpdates()

        XCTAssertEqual(updates["gender"] as? String, "Female")

        let dateOfBirth = updates["dateOfBirth"] as? Date
        XCTAssertEqual(dateOfBirth, profileDateOfBirth)

        let height = updates["height"] as? Double
        XCTAssertNotNil(height)
        if let height {
            XCTAssertEqual(height, 67 * 2.54, accuracy: 0.01)
        }

        XCTAssertEqual(updates["heightUnit"] as? String, "in")
        XCTAssertEqual(updates["onboardingCompleted"] as? Bool, true)
    }

    func testBuildOnboardingProfileUpdatesAlwaysMarksOnboardingCompleted() {
        let viewModel = OnboardingFlowViewModel()

        let updates = viewModel.buildOnboardingProfileUpdates()

        XCTAssertEqual(updates["onboardingCompleted"] as? Bool, true)
    }

    func testFirstPhotoAddActionOnlyShowsItsOwnLoader() {
        let state = OnboardingFirstPhotoActionState(isBusy: true, activeAction: .add)

        XCTAssertTrue(state.disablesActions)
        XCTAssertTrue(state.showsLoader(for: .add))
        XCTAssertFalse(state.showsLoader(for: .skip))
    }

    func testFirstPhotoSkipActionOnlyShowsItsOwnLoader() {
        let state = OnboardingFirstPhotoActionState(isBusy: true, activeAction: .skip)

        XCTAssertTrue(state.disablesActions)
        XCTAssertFalse(state.showsLoader(for: .add))
        XCTAssertTrue(state.showsLoader(for: .skip))
    }
}
