import SwiftUI
import Combine

extension OnboardingFlowViewModel {
func startHealthKitImport() {
        guard !isRequestingHealthImport else { return }
        isRequestingHealthImport = true
        Task {
            await attemptHealthImport()
            await MainActor.run {
                self.isRequestingHealthImport = false
            }
        }
    }

func skipHealthKit() {
        clearImportedMetricsForManualEntry()
        currentStep = .manualWeight
    }

func clearImportedMetricsForManualEntry() {
        bodyScoreInput.healthSnapshot = HealthImportSnapshot()
    }

var hasWeightEntry: Bool {
        bodyScoreInput.weight.value != nil
    }

var hasBodyFatEntry: Bool {
        bodyScoreInput.bodyFat.percentage != nil
    }

var hasAuthenticatedAccountEmail: Bool {
        guard entryContext == .authenticated else { return false }
        #if DEBUG
        // The body-score UI fixture always signs in with an email, which skips
        // this screen. The argument keeps the real no-email branch reachable.
        if ProcessInfo.processInfo.arguments.contains("-lybUITestRecoveryEmailPath") {
            return false
        }
        #endif
        guard let email = AuthManager.shared.currentUser?.email else { return false }
        return !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

func goToNextStep() {
        let previousStep = currentStep

        switch currentStep {
        case .hook:
            currentStep = .manualWeight
        case .basics:
            currentStep = .height
        case .height:
            currentStep = .healthConnect
        case .healthConnect:
            currentStep = healthKitManager.isAuthorized ? .healthConfirmation : .manualWeight
        case .healthConfirmation:
            advanceAfterHealthConfirmation()
        case .manualWeight:
            currentStep = nextStepAfterWeightEntry()
        case .bodyFatChoice:
            advanceFromBodyFatChoice()
        case .bodyFatNumeric, .bodyFatVisual:
            currentStep = .loading
        case .loading:
            currentStep = .bodyScore
        case .bodyScore, .defaultHomeMode:
            advanceFromReveal()
        case .emailCapture:
            advanceFromEmailCapture()
        case .account:
            if entryContext == .preAuth {
                AppServicePorts.analyticsTracker.track(
                    event: "onboarding_pre_auth_completed"
                )

                NotificationCenter.default.post(
                    name: .preAuthOnboardingCompleted,
                    object: nil
                )
            } else {
                currentStep = .profileDetails
            }
        case .profileDetails:
            if includesFirstPhotoStep {
                currentStep = .firstPhoto
            } else {
                if hasMarkedOnboardingComplete {
                    currentStep = .paywall
                }
                Task {
                    await finishOnboardingAndShowPaywall(from: previousStep)
                }
                return
            }
        case .firstPhoto:
            Task {
                await finishOnboardingAndShowPaywall(from: previousStep)
            }
            return
        case .paywall:
            break
        }

        let newStep = currentStep
        trackStepTransition(from: previousStep, to: newStep)
    }

func goBack() {
        switch currentStep {
        case .hook: break
        case .basics: currentStep = .hook
        case .height: currentStep = .basics
        case .healthConnect: currentStep = .hook
        case .healthConfirmation: currentStep = .healthConnect
        case .manualWeight: currentStep = .hook
        case .bodyFatChoice: decideManualWeightBack()
        case .bodyFatNumeric, .bodyFatVisual: currentStep = .bodyFatChoice
        case .loading:
            bodyScoreResult = nil
            isLoading = false
            errorMessage = nil
            currentStep = .bodyFatChoice
        case .bodyScore:
            bodyScoreResult = nil
            isLoading = false
            errorMessage = nil
            currentStep = scanImport == nil ? .bodyFatChoice : .hook
        case .defaultHomeMode:
            currentStep = .bodyScore
        case .emailCapture:
            currentStep = stepBeforeProfile
        case .account:
            currentStep = hasAuthenticatedAccountEmail ? stepBeforeProfile : .emailCapture
        case .profileDetails:
            currentStep = hasAuthenticatedAccountEmail ? stepBeforeProfile : .account
        case .firstPhoto: currentStep = .profileDetails
        case .paywall: currentStep = includesFirstPhotoStep ? .firstPhoto : .profileDetails
        }
    }

/// The reveal, or the question they skipped, which left nothing to reveal.
var stepBeforeProfile: Step { hasWeightEntry && !hasBodyFatEntry ? .bodyFatChoice : .bodyScore }

func advanceFromBodyFatChoice() {
        switch bodyScoreInput.bodyFat.source {
        case .manualValue: currentStep = .bodyFatNumeric
        case .visualEstimate: currentStep = .bodyFatVisual
        default:
            if hasBodyFatEntry { currentStep = .loading } else { advanceFromReveal() }
        }
    }

/// Leaves the fat-vs-muscle reveal. Home opens on its default view; people
/// change it in Settings instead of answering a question before they've seen Home.
func advanceFromReveal() {
        UserDefaults.standard.set(defaultHomeMode.rawValue, forKey: Constants.defaultHomeModeKey)

        if entryContext == .preAuth {
            PreAuthOnboardingStore.shared.save(
                input: bodyScoreInput,
                result: bodyScoreResult,
                defaultHomeMode: defaultHomeMode
            )
            currentStep = .emailCapture
        } else {
            if hasAuthenticatedAccountEmail {
                if emailAddress.isEmpty {
                    emailAddress = AuthManager.shared.currentUser?.email ?? ""
                }
                currentStep = .profileDetails
            } else {
                currentStep = .emailCapture
            }
        }
    }

func advanceFromEmailCapture() {
        if entryContext == .preAuth {
            currentStep = .account
        } else if hasAuthenticatedAccountEmail {
            if emailAddress.isEmpty {
                emailAddress = AuthManager.shared.currentUser?.email ?? ""
            }
            currentStep = .profileDetails
        } else {
            currentStep = .account
        }
    }

func advanceAfterHealthConfirmation() {
        guard hasWeightEntry else {
            currentStep = .manualWeight
            return
        }
        noteImportSatisfiedManualAsk()

        if hasBodyFatEntry {
            currentStep = .loading
        } else {
            currentStep = .bodyFatChoice
        }
    }

/// An import that already filled the manual weight or body-composition ask.
func noteImportSatisfiedManualAsk() {
        let weightImported = bodyScoreInput.weightSource == .healthKit || bodyScoreInput.weightSource == .scan
        let compositionImported = hasBodyFatEntry &&
            (bodyScoreInput.bodyFat.source == .healthKit || bodyScoreInput.bodyFat.source == .scan)
        let avoidedCount = (weightImported ? 1 : 0) + (compositionImported ? 1 : 0)
        guard avoidedCount > 0 else { return }
        let askKind: String
        if weightImported && compositionImported {
            askKind = "mixed_log"
        } else if compositionImported {
            askKind = "composition_log"
        } else {
            askKind = "scale_log"
        }
        BenefitEvents.manualLogAvoided(
            askId: "onboarding_import", askKind: askKind, avoidedCount: avoidedCount
        )
    }

/// The reveal needs only weight and body fat; sex, birthday and height are
/// asked after it, and only when nothing supplied them.
func firstMissingInputStep() -> Step {
        if bodyScoreInput.weight.inKilograms == nil {
            return healthKitManager.isAuthorized ? .healthConfirmation : .manualWeight
        }

        return .bodyFatChoice
    }

func decideManualWeightBack() {
        if scanImport != nil {
            currentStep = .hook
        } else if bodyScoreInput.weight.value == nil {
            currentStep = .manualWeight
        } else if healthKitManager.isAuthorized {
            currentStep = .healthConfirmation
        } else {
            currentStep = .manualWeight
        }
    }

func nextStepAfterWeightEntry() -> Step {
        hasBodyFatEntry ? .loading : .bodyFatChoice
    }

func trackStepTransition(from: Step, to: Step) {
        guard from != to else { return }

        AppServicePorts.analyticsTracker.track(
            event: "onboarding_step_advanced",
            properties: [
                "from_step": from.rawValue,
                "to_step": to.rawValue,
                "entry_context": entryContext.analyticsContext
            ]
        )
    }

func progress(for step: Step) -> ProgressContext? {
        guard let milestone = progressMilestone(for: step) else { return nil }
        let plan = progressMilestonePlan
        guard let index = plan.firstIndex(of: milestone) else { return nil }
        return ProgressContext(
            currentIndex: index + 1,
            totalCount: plan.count,
            label: milestone.label
        )
    }

var progressMilestonePlan: [ProgressMilestone] {
        includesFirstPhotoStep
            ? ProgressMilestone.allCases
            : ProgressMilestone.allCases.filter { $0 != .photo }
    }

func progressMilestone(for step: Step) -> ProgressMilestone? {
        switch step {
        case .hook:
            return .welcome
        case .basics, .height:
            return .basics
        case .healthConnect, .healthConfirmation, .manualWeight, .bodyFatChoice, .bodyFatNumeric, .bodyFatVisual:
            return .measurements
        case .bodyScore, .defaultHomeMode:
            return .score
        case .emailCapture, .account, .profileDetails:
            return .profile
        case .firstPhoto:
            return includesFirstPhotoStep ? .photo : nil
        case .loading, .paywall:
            return nil
        }
    }

// MARK: - HealthKit

    func attemptHealthImport() async {
        AppServicePorts.analyticsTracker.track(
            event: "onboarding_health_import_attempt"
        )

        guard healthKitManager.isHealthKitAvailable else {
            AppServicePorts.analyticsTracker.track(
                event: "onboarding_health_import_unavailable"
            )
            currentStep = .manualWeight
            return
        }

        _ = await healthKitManager.requestAuthorization()
        let followUp = HealthKitAuthorizationPolicy.onboardingFollowUp(
            healthKitManager.lastAuthorizationResolution
        )
        switch followUp {
        case .importHealth:
            didRequestHealthSync = true
            AppServicePorts.analyticsTracker.track(
                event: HealthKitAuthorizationPolicy.onboardingAnalyticsEvent(followUp)
            )
            currentStep = .healthConfirmation
            await fetchHealthMetrics()
        case .manualAfterEmptyRead, .manualAfterRequestFailure:
            AppServicePorts.analyticsTracker.track(
                event: HealthKitAuthorizationPolicy.onboardingAnalyticsEvent(followUp)
            )
            currentStep = .manualWeight
        }
    }

func fetchHealthMetrics() async {
        async let weightResult = healthKitManager.fetchLatestWeight()
        async let bodyFatResult = healthKitManager.fetchLatestBodyFatPercentage()
        async let heightResult = healthKitManager.fetchLatestHeight()

        do {
            let (weight, bodyFat, height) = try await (weightResult, bodyFatResult, heightResult)

            if let pounds = weight.weight {
                // HealthKitManager returns pounds; convert once so manual entry stays accurate
                let weightInKilograms = pounds * 0.45359237
                let preferredUnit = weightUnit
                let value = preferredUnit == .kilograms ? weightInKilograms : pounds
                bodyScoreInput.weight = WeightValue(value: value, unit: preferredUnit)
                bodyScoreInput.weightSource = .healthKit
                bodyScoreInput.healthSnapshot.weightKg = weightInKilograms
                bodyScoreInput.healthSnapshot.weightDate = weight.date
                manualWeightText = Self.formatNumber(value)
            }

            if let bf = bodyFat.percentage {
                bodyScoreInput.bodyFat = BodyFatValue(percentage: bf, source: .healthKit)
                bodyScoreInput.healthSnapshot.bodyFatPercentage = bf
                bodyScoreInput.healthSnapshot.bodyFatDate = bodyFat.date
            }

            if let heightCm = height.value {
                bodyScoreInput.height = HeightValue(value: heightCm, unit: .centimeters)
                bodyScoreInput.healthSnapshot.heightCm = heightCm
                bodyScoreInput.healthSnapshot.heightDate = height.date
                heightCentimetersText = Self.formatHeight(heightCm)
                if heightUnit == .inches {
                    updateImperialFields(fromCentimeters: heightCm)
                }
            }
        } catch {
            // Fail gracefully; user can continue manually
        }

        applyHealthCharacteristics()
    }

/// Sex and birth year from Apple Health spare the profile step those questions.
func applyHealthCharacteristics() {
        if bodyScoreInput.sex == nil,
           let sex = healthKitManager.fetchBiologicalSex().flatMap(Self.biologicalSex(from:)) {
            bodyScoreInput.sex = sex
        }
        if bodyScoreInput.birthYear == nil, let dateOfBirth = healthKitManager.fetchDateOfBirth() {
            bodyScoreInput.birthYear = Calendar.current.component(.year, from: dateOfBirth)
        }
    }

// MARK: - First screen paths

func chooseHealthPath() {
        let previousStep = currentStep
        scanImport = nil
        currentStep = .healthConnect
        trackStepTransition(from: previousStep, to: currentStep)
    }

func chooseManualPath() {
        let previousStep = currentStep
        scanImport = nil
        currentStep = .manualWeight
        trackStepTransition(from: previousStep, to: currentStep)
    }

/// Fills weight and body fat from the newest imported scan. A scan without
/// body fat still saves its weight and asks for body fat next.
func applyImportedScans(_ scans: [DexaPDFScan]) {
        guard let imported = OnboardingScanImport(scans: scans) else { return }
        let previousStep = currentStep
        scanImport = imported

        let weightValue = weightUnit == .kilograms ? imported.latest.weightKg : imported.latest.weightKg / 0.45359237
        bodyScoreInput.weight = WeightValue(value: weightValue, unit: weightUnit)
        bodyScoreInput.weightSource = .scan
        manualWeightText = Self.formatNumber(weightValue)

        AppServicePorts.analyticsTracker.track(
            event: "onboarding_scan_imported",
            properties: [
                "scan_count": "\(scans.count)",
                "has_body_fat": imported.latest.bodyFatPercentage == nil ? "false" : "true",
                "has_previous": imported.previous == nil ? "false" : "true"
            ]
        )

        if let bodyFat = imported.latest.bodyFatPercentage {
            bodyScoreInput.bodyFat = BodyFatValue(percentage: bodyFat, source: .scan)
            bodyFatPercentageText = Self.formatNumber(bodyFat)
            selectedVisualBodyFat = nil
        } else {
            bodyScoreInput.bodyFat = BodyFatValue()
            bodyFatPercentageText = ""
            selectedVisualBodyFat = nil
        }
        advanceAfterHealthConfirmation()
        trackStepTransition(from: previousStep, to: currentStep)
    }

// MARK: - Calculation

    func calculateScore() async {
        guard FatVsMuscleSummary(input: bodyScoreInput) != nil else {
            errorMessage = "Missing inputs for score calculation."
            isLoading = false
            currentStep = firstMissingInputStep()
            return
        }

        AppServicePorts.analyticsTracker.track(
            event: "onboarding_body_score_calculation_attempt",
            properties: [
                "entry_context": entryContext.analyticsContext
            ]
        )

        isLoading = true
        currentStep = .loading

        // The fat-vs-muscle reveal needs only weight and body fat. The score
        // also needs sex and height, which may come later in the profile step.
        guard bodyScoreInput.isReadyForCalculation else {
            bodyScoreResult = nil
            currentStep = .bodyScore
            isLoading = false
            errorMessage = nil
            return
        }

        do {
            let context = BodyScoreCalculationContext(input: bodyScoreInput)
            let result = try calculator.calculateScore(context: context)
            BodyScoreCache.shared.store(result, for: AuthManager.shared.currentUser?.id)

            AppServicePorts.analyticsTracker.track(
                event: "onboarding_body_score_calculation_succeeded",
                properties: [
                    "entry_context": entryContext.analyticsContext
                ]
            )

            await MainActor.run {
                self.bodyScoreResult = result
                self.currentStep = .bodyScore
                self.isLoading = false
                self.errorMessage = nil
            }
        } catch {
            AppServicePorts.analyticsTracker.track(
                event: "onboarding_body_score_calculation_failed",
                properties: [
                    "entry_context": entryContext.analyticsContext
                ]
            )

            // A failed score never blocks the reveal; it only drops the cache.
            await MainActor.run {
                self.bodyScoreResult = nil
                self.isLoading = false
                self.errorMessage = nil
                self.currentStep = .bodyScore
            }
        }
    }

func calculateScoreIfNeeded() async {
        guard !isLoading else { return }
        await calculateScore()
    }

// MARK: - Input Helpers

    var canContinueBasics: Bool {
        bodyScoreInput.sex != nil
    }

var canContinueHeight: Bool {
        switch heightUnit {
        case .centimeters:
            return HeightEntryPolicy.validatedCentimeters(
                for: heightCentimetersText, storedValue: bodyScoreInput.height.inCentimeters
            ) != nil
        case .inches:
            let totalInches = Double(heightFeet) * 12 + Double(heightInches)
            return totalInches >= 48 && HeightEntryPolicy.isRepresentableCentimeters(totalInches * 2.54)
        }
    }

var canContinueWeight: Bool {
        let stored = weightUnit == .kilograms ? bodyScoreInput.weight.inKilograms : bodyScoreInput.weight.inPounds
        return ManualWeightEntryPolicy.validatedValue(
            for: manualWeightText, unit: weightUnit, storedValue: stored
        ) != nil
    }

var canContinueBodyFatChoice: Bool {
        bodyScoreInput.bodyFat.source != .unspecified
    }

var canContinueBodyFatNumeric: Bool {
        let value = Double(bodyFatPercentageText) ?? 0
        return value >= 4 && value <= 60
    }

var canContinueBodyFatVisual: Bool {
        selectedVisualBodyFat != nil
    }

var canContinueDefaultHomeMode: Bool {
        true
    }

var trimmedEmailAddress: String {
        emailAddress.trimmingCharacters(in: .whitespacesAndNewlines)
    }

var canContinueEmailCapture: Bool {
        let trimmed = trimmedEmailAddress
        guard !trimmed.isEmpty else { return false }
        let pattern = "^[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$"
        return trimmed.range(of: pattern, options: .regularExpression) != nil
    }

var canContinueAccountCreation: Bool {
        canContinueEmailCapture
    }

func updateSex(_ sex: BiologicalSex) {
        bodyScoreInput.sex = sex
    }

func updateDefaultHomeMode(_ mode: DefaultHomeMode) {
        defaultHomeMode = mode
    }

func updateBirthYear(_ year: Int) {
        bodyScoreInput.birthYear = year
    }

func setHeightUnit(_ unit: HeightUnit) {
        guard heightUnit != unit else { return }

        applyMeasurementSystem(unit.measurementSystem)
    }

func updateHeightCentimetersText(_ text: String) {
        heightCentimetersText = text
    }

func persistHeightEntry() {
        switch heightUnit {
        case .centimeters:
            guard let value = HeightEntryPolicy.validatedCentimeters(for: heightCentimetersText) else { return }
            bodyScoreInput.height = HeightValue(value: value, unit: .centimeters)
        case .inches:
            let total = Double(heightFeet) * 12 + Double(heightInches)
            guard total >= 48, HeightEntryPolicy.isRepresentableCentimeters(total * 2.54) else { return }
            bodyScoreInput.height = HeightValue(value: total, unit: .inches)
            heightCentimetersText = Self.formatHeight(total * 2.54)
        }
    }

func updateManualWeightText(_ text: String) {
        manualWeightText = text
    }

func persistManualWeightEntry() {
        guard let value = ManualWeightEntryPolicy.validatedValue(for: manualWeightText, unit: weightUnit) else { return }
        bodyScoreInput.weight = WeightValue(value: value, unit: weightUnit)
        bodyScoreInput.weightSource = .manual
    }

func setWeightUnit(_ unit: WeightUnit) {
        guard weightUnit != unit else { return }

        applyMeasurementSystem(unit.measurementSystem)
    }

func updateBodyFatSource(_ source: BodyFatInputSource) {
        bodyScoreInput.bodyFat = BodyFatValue(percentage: bodyScoreInput.bodyFat.percentage, source: source)

        switch source {
        case .manualValue:
            if let existing = bodyScoreInput.bodyFat.percentage {
                bodyFatPercentageText = Self.formatNumber(existing)
            }
        case .visualEstimate:
            selectedVisualBodyFat = bodyScoreInput.bodyFat.percentage
        default:
            break
        }
    }

func persistBodyFatPercentageEntry() {
        guard let value = Double(bodyFatPercentageText) else { return }
        bodyScoreInput.bodyFat = BodyFatValue(percentage: value, source: .manualValue)
    }

func selectVisualBodyFat(_ value: Double) {
        selectedVisualBodyFat = value
        bodyScoreInput.bodyFat = BodyFatValue(percentage: value, source: .visualEstimate)
    }

func persistEmailCapture() {
        emailAddress = trimmedEmailAddress
        AppServicePorts.analyticsTracker.track(
            event: "onboarding_email_captured",
            properties: [
                "entry_context": entryContext.analyticsContext
            ]
        )
    }

func beginAccountCreation() {
        guard canContinueAccountCreation else { return }
        isCreatingAccount = true
        accountCreationError = nil
        accountCreationStage = .preparing
        accountCreationStage = .creatingAccount
}

func completeAccountCreation(didSignIn: Bool) {
        if didSignIn {
            AppServicePorts.analyticsTracker.track(
                event: "onboarding_account_created",
                properties: [
                    "entry_context": entryContext.analyticsContext,
                    "method": "apple"
                ]
            )
        }

        accountCreationStage = .finalizing
        accountCreationStage = .idle
        isCreatingAccount = false
        goToNextStep()
}

func cancelAccountCreation() {
        accountCreationStage = .idle
        isCreatingAccount = false
}

func failAccountCreation(_ error: Error) {
        AppServicePorts.analyticsTracker.track(
            event: "onboarding_account_creation_failed",
            properties: [
                "entry_context": entryContext.analyticsContext
            ]
        )
        isCreatingAccount = false
        accountCreationStage = .idle
        accountCreationError = error.localizedDescription
}

var accountCreationStatusMessage: String? {
        accountCreationStage.statusMessage
    }
}
