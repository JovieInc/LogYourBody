import SwiftUI

enum BodyFatEntryPolicy {
    /// Inline validation for the body fat field: empty input clears the
    /// error, unparseable input asks for a percentage, and values outside the
    /// plausible 4–60% band show the range message.
    static func validationError(for text: String) -> String? {
        guard !text.isEmpty else { return nil }

        guard let numeric = Double(text) else {
            return "Enter a number from 4 to 60"
        }

        if numeric < 4 || numeric > 60 {
            return "Enter a number from 4 to 60"
        }
        return nil
    }
}

/// Body fat in one screen: type it, or say it isn't known and move on.
struct BodyScoreBodyFatNumericView: View {
    @ObservedObject var viewModel: OnboardingFlowViewModel
    @AccessibilityFocusState private var noteFocused: Bool
    @State private var entry = CheckInNumberEntry(text: "", isPristine: true, integerDigits: 2)
    @State private var note: String?

    var body: some View {
        SetupScreen(
            progress: viewModel.progress(for: .bodyFatNumeric), onBack: viewModel.goBack, screen: .bodyFatValue
        ) {
            EmptyView()
        } content: {
            VStack(spacing: 0) {
                SetupQuestion(title: SetupCopy.bodyFatTitle)
                SetupNumberField(
                    model: SetupNumberModel(text: entry.text, unit: "%"),
                    label: SetupCopy.bodyFat,
                    spokenValue: "\(entry.text.isEmpty ? "0" : entry.text) percent",
                    identifier: "body_score_onboarding_body_fat_value",
                    onAdjust: nudge
                )
                if let note = note ?? viewModel.errorMessage {
                    SetupNote(text: note)
                        .accessibilityFocused($noteFocused)
                        .padding(.top, HomeV2Tokens.Space.compact)
                }
            }
        } footer: {
            VStack(spacing: 0) {
                CheckInKeypad(onPress: press)
                SetupActionBar(
                    quiet: SetupAction(
                        title: SetupCopy.bodyFatUnknown, identifier: "body_score_onboarding_body_fat_unknown_button",
                        action: viewModel.skipBodyFat
                    ),
                    main: SetupAction(
                        title: SetupCopy.next, isEnabled: viewModel.canContinueBodyFatNumeric,
                        identifier: "body_score_onboarding_body_fat_numeric_continue_button"
                    ) {
                        viewModel.commitBodyFatEntry()
                        viewModel.goToNextStep()
                    }
                )
            }
        }
        .onAppear {
            viewModel.seedBodyFatText()
            entry.text = viewModel.bodyFatPercentageText
            entry.isPristine = true
        }
        .task(id: entry.text) {
            await showNote(BodyFatEntryPolicy.validationError(for: typed))
        }
    }

    private var typed: String { entry.text.hasSuffix(".") ? String(entry.text.dropLast()) : entry.text }

    private func press(_ key: CheckInKey) {
        entry.press(key)
        viewModel.bodyFatPercentageText = typed
    }

    private func nudge(_ direction: Int) {
        let text = ManualWeightEntryPolicy.nudgeText(currentText: typed, storedValue: nil, amount: Double(direction))
        entry.text = text
        entry.isPristine = true
        viewModel.bodyFatPercentageText = text
    }

    /// Waits for a pause, so "2" on the way to "22" never reads as a mistake.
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
    BodyScoreBodyFatNumericView(viewModel: OnboardingFlowViewModel())
        .preferredColorScheme(.dark)
}
