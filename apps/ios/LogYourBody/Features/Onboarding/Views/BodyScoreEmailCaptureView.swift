import SwiftUI

enum RecoveryEmailPolicy {
    /// What is missing from an address that doesn't work yet.
    static func problem(for text: String) -> String? {
        let address = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty, !isValid(address) else { return nil }
        guard !address.contains(where: \.isWhitespace) else { return "Take out the space" }
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count > 1 else { return "Add the rest, like @icloud.com" }
        guard parts.count == 2, !parts[0].isEmpty else { return "Check the part before the @" }
        let ending = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        return ending.count < 2 || (ending.last?.count ?? 0) < 2
            ? "Add the ending, like .com" : "Check the part after the @"
    }

    static func isValid(_ address: String) -> Bool {
        let pattern = "^[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$"
        return address.range(of: pattern, options: .regularExpression) != nil
    }
}

struct BodyScoreEmailCaptureView: View {
    @ObservedObject var viewModel: OnboardingFlowViewModel
    @FocusState private var isEditing: Bool
    @AccessibilityFocusState private var noteFocused: Bool
    @State private var note: String?

    var body: some View {
        SetupScreen(progress: viewModel.progress(for: .emailCapture), onBack: viewModel.goBack, screen: .email) {
            EmptyView()
        } content: {
            VStack(spacing: 0) {
                SetupQuestion(title: SetupCopy.emailTitle, detail: SetupCopy.emailDetail)
                SetupTextField(
                    placeholder: SetupCopy.emailField, text: $viewModel.emailAddress, identifier: "setup_email_field"
                )
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused($isEditing)
                .onSubmit(advance)
                .padding(.horizontal, HomeV2Tokens.Space.inset)
                .padding(.top, SetupLayout.fieldTop)
                if let note {
                    SetupNote(text: note)
                        .accessibilityFocused($noteFocused)
                        .padding(.top, HomeV2Tokens.Space.row)
                }
            }
        } footer: {
            SetupActionBar(
                main: SetupAction(
                    title: SetupCopy.next, isEnabled: viewModel.canContinueEmailCapture,
                    identifier: "setup_email_next_button", action: advance
                )
            )
        }
        .onAppear { isEditing = true }
        .task(id: viewModel.emailAddress) { await showNote() }
    }

    private func advance() {
        guard viewModel.canContinueEmailCapture else { return }
        viewModel.persistEmailCapture()
        viewModel.goToNextStep()
    }

    /// Waits for a pause, so an address still being typed never reads as a mistake.
    private func showNote() async {
        guard let problem = RecoveryEmailPolicy.problem(for: viewModel.emailAddress) else {
            note = nil
            return
        }
        try? await Task.sleep(for: SetupNoteTiming.pause)
        guard !Task.isCancelled else { return }
        note = problem
        noteFocused = true
    }
}

#Preview {
    BodyScoreEmailCaptureView(viewModel: OnboardingFlowViewModel())
        .preferredColorScheme(.dark)
}
