import SwiftUI

enum ManualWeightEntryPolicy {
    /// Inline validation for the weight field: empty input clears the error,
    /// unparseable input asks for a number, and anything under the 70 lb
    /// floor (converted for metric entry) shows a unit-specific message.
    static func validationError(for text: String, unit: WeightUnit) -> String? {
        guard !text.isEmpty else { return nil }

        guard let numeric = Double(text), let poundsEquivalent = poundsEquivalent(numeric, unit: unit) else {
            return "Enter a number"
        }

        guard poundsEquivalent < 70 else { return nil }

        switch unit {
        case .kilograms:
            return "Enter 32 kg or more"
        case .pounds:
            return "Enter 70 lb or more"
        }
    }

    /// Only an empty draft may use a stored measurement; invalid typed text
    /// must not silently accept the previous measurement.
    static func validatedValue(for text: String, unit: WeightUnit, storedValue: Double? = nil) -> Double? {
        let candidate = text.isEmpty ? storedValue : Double(text)
        guard let candidate,
              let pounds = poundsEquivalent(candidate, unit: unit), pounds >= 70 else { return nil }
        return candidate
    }

    private static func poundsEquivalent(_ value: Double, unit: WeightUnit) -> Double? {
        guard value.isFinite else { return nil }
        let pounds = unit == .kilograms ? value * 2.2046226218 : value
        return pounds.isFinite ? pounds : nil
    }

    /// Plus/minus buttons nudge by half a kilogram or a whole pound.
    static func stepAmount(for unit: WeightUnit) -> Double {
        unit == .kilograms ? 0.5 : 1
    }

    /// A nudge starts from the typed text, falls back to the stored value,
    /// never goes below zero, and keeps whole numbers integer-formatted.
    static func nudgeText(currentText: String, storedValue: Double?, amount: Double) -> String {
        let typed = Double(currentText).flatMap { $0.isFinite ? $0 : nil }
        let stored = storedValue.flatMap { $0.isFinite ? $0 : nil }
        let baseline = typed ?? stored ?? 0
        let proposed = baseline + amount
        let newValue = max(0, proposed.isFinite ? proposed : baseline)

        if newValue == floor(newValue) {
            return String(format: "%.0f", newValue)
        }
        return String(format: "%.1f", newValue)
    }
}

struct BodyScoreManualWeightView: View {
    @ObservedObject var viewModel: OnboardingFlowViewModel
    @AccessibilityFocusState private var noteFocused: Bool
    @State private var entry = CheckInNumberEntry(text: "", isPristine: true)
    @State private var note: String?
    @State private var showsReasons = false

    var body: some View {
        SetupScreen(
            progress: viewModel.progress(for: .manualWeight), onBack: viewModel.goBack, screen: .weight
        ) {
            EmptyView()
        } content: {
            VStack(spacing: 0) {
                SetupQuestion(title: SetupCopy.weightTitle)
                SetupNumberField(
                    model: SetupNumberModel(text: entry.text),
                    label: "Weight",
                    spokenValue: "\(entry.text.isEmpty ? "0" : entry.text) \(isMetric ? "kilograms" : "pounds")",
                    identifier: "body_score_onboarding_weight_value",
                    onAdjust: nudge
                )
                SetupUnitPicker(
                    choices: [
                        .init(unit: WeightUnit.pounds, title: "lb", spoken: "Pounds", identifier: "setup_unit_lb"),
                        .init(unit: WeightUnit.kilograms, title: "kg", spoken: "Kilograms", identifier: "setup_unit_kg")
                    ],
                    selection: viewModel.weightUnit,
                    onSelect: changeUnit
                )
                .padding(.top, HomeV2Tokens.Space.tight)
                if let note {
                    SetupNote(text: note)
                        .accessibilityFocused($noteFocused)
                        .padding(.top, HomeV2Tokens.Space.tight)
                }
            }
        } footer: {
            VStack(spacing: 0) {
                CheckInKeypad(onPress: press)
                SetupActionBar(
                    quiet: SetupAction(title: SetupCopy.whyWeAsk, identifier: "body_score_onboarding_why_button") {
                        showsReasons = true
                    },
                    main: SetupAction(
                        title: SetupCopy.next, isEnabled: viewModel.canContinueWeight,
                        identifier: "body_score_onboarding_manual_weight_continue_button"
                    ) {
                        viewModel.commitWeightEntry()
                        viewModel.goToNextStep()
                    },
                    isCovered: showsReasons
                )
            }
        }
        .onAppear { entry = CheckInNumberEntry(text: viewModel.manualWeightText, isPristine: true) }
        .task(id: entry.text) {
            await showNote(ManualWeightEntryPolicy.validationError(for: typed, unit: viewModel.weightUnit))
        }
        .sheet(isPresented: $showsReasons) {
            SetupDrawer(
                title: SetupCopy.whyWeAsk,
                reasons: SetupCopy.whyReasons,
                main: SetupAction(title: SetupCopy.gotIt, identifier: "body_score_onboarding_why_done_button") {
                    showsReasons = false
                }
            )
        }
    }

    private var isMetric: Bool { viewModel.weightUnit == .kilograms }

    /// "181." while the decimals are still coming is 181.
    private var typed: String { entry.text.hasSuffix(".") ? String(entry.text.dropLast()) : entry.text }

    private func press(_ key: CheckInKey) {
        entry.press(key)
        viewModel.updateManualWeightText(typed)
    }

    private func changeUnit(_ unit: WeightUnit) {
        viewModel.setWeightUnit(unit)
        entry = CheckInNumberEntry(text: viewModel.manualWeightText, isPristine: true)
    }

    private func nudge(_ direction: Int) {
        let step = ManualWeightEntryPolicy.stepAmount(for: viewModel.weightUnit)
        let text = ManualWeightEntryPolicy.nudgeText(
            currentText: typed,
            storedValue: isMetric ? viewModel.bodyScoreInput.weight.inKilograms : viewModel.bodyScoreInput.weight.inPounds,
            amount: Double(direction) * step
        )
        entry = CheckInNumberEntry(text: text, isPristine: true)
        viewModel.updateManualWeightText(text)
    }

    /// Waits for a pause, so "18" on the way to "182" never reads as a mistake.
    private func showNote(_ message: String?) async {
        guard message != nil else {
            note = nil
            return
        }
        try? await Task.sleep(for: SetupNoteTiming.pause)
        guard !Task.isCancelled else { return }
        note = message
        noteFocused = true
    }
}

#Preview {
    BodyScoreManualWeightView(viewModel: OnboardingFlowViewModel())
        .preferredColorScheme(.dark)
}
