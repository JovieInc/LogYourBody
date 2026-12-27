import Foundation

/// The parts of setup that came with the redrawn screens: body fat is one
/// screen, and "Fix something" walks through every number instead of one.
extension OnboardingFlowViewModel {
    /// Someone who already connected Apple Health goes straight to what came in.
    func chooseHealthPath() {
        let previousStep = currentStep
        scanImport = nil
        isFixingNumbers = false
        currentStep = .healthConnect
        trackStepTransition(from: previousStep, to: currentStep)
        if healthKitManager.isAuthorized { startHealthKitImport() }
    }

    func chooseManualPath() {
        let previousStep = currentStep
        scanImport = nil
        isFixingNumbers = false
        currentStep = .manualWeight
        trackStepTransition(from: previousStep, to: currentStep)
    }

    /// Saves the typed weight. A number that came from Apple Health or a scan
    /// and was left as it is keeps its source.
    func commitWeightEntry() {
        let stored = weightUnit == .kilograms ? bodyScoreInput.weight.inKilograms : bodyScoreInput.weight.inPounds
        let isImported = bodyScoreInput.weightSource == .healthKit || bodyScoreInput.weightSource == .scan
        if isImported, stored.map(Self.formatNumber) == manualWeightText { return }
        persistManualWeightEntry()
    }

    /// Saves the typed body fat under the same rule as `commitWeightEntry`.
    func commitBodyFatEntry() {
        let isTyped = [.manualValue, .unspecified].contains(bodyScoreInput.bodyFat.source)
        if !isTyped, bodyScoreInput.bodyFat.percentage.map(Self.formatNumber) == bodyFatPercentageText { return }
        persistBodyFatPercentageEntry()
    }

    /// "I don't know it": nothing from an earlier answer may stand in for it.
    func skipBodyFat() {
        bodyScoreInput.bodyFat = BodyFatValue()
        bodyFatPercentageText = ""
        selectedVisualBodyFat = nil
        goToNextStep()
    }

    /// Shows a number that came in before the person types over it.
    func seedBodyFatText() {
        guard bodyFatPercentageText.isEmpty, let percentage = bodyScoreInput.bodyFat.percentage else { return }
        bodyFatPercentageText = Self.formatNumber(percentage)
    }

    /// Weight, then body fat, then height with the profile. A scan's numbers
    /// belong to its own date, so changing those means bringing in another one.
    func changeNumbers() {
        guard scanImport == nil else {
            goBack()
            return
        }
        let previousStep = currentStep
        isFixingNumbers = true
        currentStep = .manualWeight
        trackStepTransition(from: previousStep, to: currentStep)
    }

    /// Moves on from Apple Health unless the person already went back.
    func finishHealthImport(at step: Step) {
        guard currentStep == .healthConnect else { return }
        currentStep = step
    }
}
