import SwiftUI

enum HeightEntryPolicy {
    /// Only empty drafts can reuse an existing value. The legacy editor keeps
    /// its 100 cm floor; representability prevents integer-conversion traps.
    static func validatedCentimeters(for text: String, storedValue: Double? = nil) -> Double? {
        let value = text.isEmpty ? storedValue : Double(text)
        guard let value, value >= 100, isRepresentableCentimeters(value) else { return nil }
        return value
    }

    static func isRepresentableCentimeters(_ value: Double) -> Bool {
        value.isFinite && Int(exactly: value.rounded()) != nil &&
            Int(exactly: (value / 2.54).rounded()) != nil
    }

    static func centimetersError(for text: String) -> String? {
        guard !text.isEmpty else { return nil }
        // Preserve the existing message for unparseable and below-floor drafts.
        guard let numeric = Double(text) else { return "Enter at least 100 cm." }
        guard isRepresentableCentimeters(numeric) else { return "Enter a valid number." }
        return numeric < 100 ? "Enter at least 100 cm." : nil
    }
}

enum ProfileDetailsValidationPolicy {
    /// The raw height fields as entered on the profile-details substep.
    struct ProfileHeightInput {
        let unit: HeightUnit
        let centimetersText: String
        let feet: Int
        let inches: Int
    }

    /// Names count once they contain any non-whitespace character.
    static func isNameValid(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Onboarding restricts profile ages to the 16–80 band.
    static func isDateOfBirthWithinValidRange(
        _ dateOfBirth: Date,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        guard let age = ProfileBirthDatePolicy.age(
            from: dateOfBirth, now: now, localCalendar: calendar
        ) else { return false }
        return age >= 16 && age <= 80
    }

    /// The birthdays that band covers, for the date wheels.
    static func birthdays(now: Date = Date()) -> ClosedRange<Date> {
        let calendar = ProfileBirthDatePolicy.calendar
        let today = ProfileBirthDatePolicy.today(now: now)
        let youngest = calendar.date(byAdding: .year, value: -16, to: today) ?? today
        let tooOld = calendar.date(byAdding: .year, value: -81, to: today) ?? today
        let oldest = calendar.date(byAdding: .day, value: 1, to: tooOld) ?? tooOld
        return min(oldest, youngest)...youngest
    }

    /// Converts a height accepted by this form into centimeters.
    static func heightInCentimeters(_ input: ProfileHeightInput) -> Double? {
        guard isHeightValid(input) else { return nil }
        switch input.unit {
        case .centimeters:
            return Double(input.centimetersText)
        case .inches:
            let totalInches = Double((input.feet * 12) + input.inches)
            return totalInches > 0 ? totalInches * 2.54 : nil
        }
    }

    /// Accepts 100–250 cm or 4'0"–8'0".
    static func isHeightValid(_ input: ProfileHeightInput) -> Bool {
        switch input.unit {
        case .centimeters:
            let value = Double(input.centimetersText) ?? 0
            return value >= 100 && value <= 250
        case .inches:
            let totalInches = (input.feet * 12) + input.inches
            return totalInches >= 48 && totalInches <= 96
        }
    }

    /// Per-substep continue gate for the profile-details flow.
    static func canContinue(
        substep: OnboardingFlowViewModel.ProfileDetailsSubstep,
        firstName: String,
        lastName: String,
        dateOfBirth: Date,
        biologicalSex: BiologicalSex?,
        height: ProfileHeightInput
    ) -> Bool {
        switch substep {
        case .firstName:
            // The name and the birthday share one screen.
            return isNameValid(firstName) && isDateOfBirthWithinValidRange(dateOfBirth)
        case .lastName:
            return isNameValid(lastName)
        case .dateOfBirth:
            return isNameValid(firstName) && isDateOfBirthWithinValidRange(dateOfBirth)
        case .sex:
            return biologicalSex != nil
        case .height:
            return isHeightValid(height)
        }
    }
}

/// Which profile-details substeps to show. Answers already given earlier in
/// onboarding (or by Apple Health) are not asked again. The name screen also
/// holds the birthday, and its last name can stay empty.
enum ProfileDetailsSubstepPlanPolicy {
    typealias Substep = OnboardingFlowViewModel.ProfileDetailsSubstep

    static func substeps(
        askFirstName: Bool,
        askDateOfBirth: Bool,
        askSex: Bool,
        askHeight: Bool
    ) -> [Substep] {
        var plan: [Substep] = []
        if askFirstName {
            plan.append(.firstName)
        } else if askDateOfBirth {
            plan.append(.dateOfBirth)
        }
        if askSex { plan.append(.sex) }
        if askHeight { plan.append(.height) }
        // The step still needs one screen that saves the profile.
        return plan.isEmpty ? [.height] : plan
    }

    /// The order used before a plan exists (for example a restored draft).
    static func fullOrder(askSex: Bool) -> [Substep] {
        askSex ? [.firstName, .sex, .height] : [.firstName, .height]
    }

    static func next(after substep: Substep, in plan: [Substep]) -> Substep? {
        guard let index = index(of: substep, in: plan), index + 1 < plan.count else { return nil }
        return plan[index + 1]
    }

    static func previous(before substep: Substep, in plan: [Substep]) -> Substep? {
        guard let index = index(of: substep, in: plan), index > 0 else { return nil }
        return plan[index - 1]
    }

    /// A restored draft can sit on the birthday, which the name screen covers.
    private static func index(of substep: Substep, in plan: [Substep]) -> Int? {
        plan.firstIndex(of: substep)
            ?? (substep == .dateOfBirth || substep == .lastName ? plan.firstIndex(of: .firstName) : nil)
    }
}

struct BodyScoreProfileDetailsView: View {
    @EnvironmentObject var authManager: AuthManager
    @ObservedObject var viewModel: OnboardingFlowViewModel

    @State private var isSaving = false
    @State private var didFailToSave = false
    @State private var note: String?
    @State private var height = SetupHeightEntry(unit: .localeDefault)
    @State private var didPickBirthday = false
    @State private var showsBirthday = false
    @AccessibilityFocusState private var noteFocused: Bool

    private var step: OnboardingFlowViewModel.ProfileDetailsSubstep { viewModel.profileDetailsActiveSubstep }

    var body: some View {
        SetupScreen(progress: viewModel.progress(for: .profileDetails), onBack: goBack, screen: .completeProfile) {
            if step == .sex {
                SetupBackdrop(picture: .formSide)
            }
        } content: {
            VStack(spacing: 0) {
                question
                if let note {
                    SetupNote(text: note)
                        .accessibilityFocused($noteFocused)
                        .padding(.top, HomeV2Tokens.Space.margin)
                }
            }
        } footer: {
            VStack(spacing: 0) {
                if step == .height {
                    CheckInKeypad(allowsDecimal: false, onPress: press)
                }
                SetupActionBar(main: mainAction)
            }
        }
        .onAppear {
            viewModel.hydrateProfileDetailsDraftIfNeeded(from: authManager.currentUser)
            height = SetupHeightEntry(unit: startingHeightUnit, centimeters: knownHeight)
            if CaptureState.name == "name" {
                viewModel.profileFirstName = ""
                viewModel.profileLastName = ""
                show(.firstName)
            }
            if CaptureState.name == "chart" { show(.sex) }
            if CaptureState.name == "not-saved" {
                show(.height)
                height = SetupHeightEntry(unit: .inches, centimeters: 178)
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    note = OnboardingTerminalStepPolicy.durableSaveErrorMessage
                    didFailToSave = true
                }
            }
        }
        .task(id: height) { await showHeightProblem() }
        .onChange(of: note) { _, text in noteFocused = text != nil }
        .sheet(isPresented: $showsBirthday) {
            SetupBirthdayDrawer(date: viewModel.profileDateOfBirth) { date in
                viewModel.profileDateOfBirth = date
                didPickBirthday = true
                showsBirthday = false
            }
        }
    }

    @ViewBuilder private var question: some View {
        switch step {
        case .firstName, .lastName, .dateOfBirth:
            SetupNameStep(
                firstName: $viewModel.profileFirstName,
                lastName: $viewModel.profileLastName,
                asksName: step != .dateOfBirth,
                birthday: hasBirthday ? ProfileBirthDatePolicy.formatted(viewModel.profileDateOfBirth) : nil,
                onBirthday: { showsBirthday = true }
            )
        case .sex:
            SetupChartStep(onChoose: chooseChart)
                .disabled(isSaving)
        case .height:
            SetupHeightStep(
                entry: height,
                onUnit: { unit in editHeight { $0.change(to: unit) } },
                onAdjust: { direction in editHeight { $0.nudge(direction) } }
            )
        }
    }

    /// The chart is chosen by its rows, so that screen has a main button only
    /// to save again.
    private var mainAction: SetupAction? {
        if step == .sex, !didFailToSave { return nil }
        return SetupAction(
            title: didFailToSave ? SetupCopy.tryAgain : SetupCopy.next,
            isEnabled: canContinue && !isSaving,
            identifier: "setup_profile_next_button",
            action: advance
        )
    }

    private var canContinue: Bool {
        switch step {
        case .sex: return true
        case .height: return height.centimeters != nil
        case .firstName, .lastName, .dateOfBirth:
            return hasBirthday && ProfileDetailsValidationPolicy.canContinue(
                substep: step == .lastName ? .firstName : step,
                firstName: viewModel.profileFirstName,
                lastName: viewModel.profileLastName,
                dateOfBirth: viewModel.profileDateOfBirth,
                biologicalSex: viewModel.profileBiologicalSex,
                height: height.input
            )
        }
    }

    /// The draft starts on a made-up date. It counts once something real
    /// replaced it.
    private var hasBirthday: Bool {
        didPickBirthday || viewModel.profileDateOfBirth != defaultProfileDateOfBirth()
    }

    private func submit() {
        guard !isSaving else { return }
        isSaving = true
        note = nil

        let fullName = [viewModel.profileFirstName, viewModel.profileLastName]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let completesOnboardingNow = !viewModel.includesFirstPhotoStep ||
            OnboardingStateManager.shared.hasCompletedCurrentVersion(for: authManager.currentUser?.id)

        Task {
            do {
                if !fullName.isEmpty {
                    try await authManager.consolidateNameUpdate(fullName)
                }

                var updates: [String: Any] = [
                    "dateOfBirth": viewModel.profileDateOfBirth,
                    "onboardingCompleted": completesOnboardingNow
                ]

                if let biologicalSex = viewModel.profileBiologicalSex {
                    updates["gender"] = biologicalSex.description
                }

                if let heightInCentimeters {
                    updates["height"] = heightInCentimeters
                    updates["heightUnit"] = heightUnitStorageValue
                }

                try await authManager.updateProfileDurably(updates)

                await MainActor.run {
                    isSaving = false
                    if completesOnboardingNow {
                        viewModel.hasMarkedOnboardingComplete = true
                    }
                    HapticManager.shared.successAction()

                    if var currentUser = authManager.currentUser {
                        let existingProfile = currentUser.profile

                        let updatedProfile = UserProfile(
                            id: existingProfile?.id ?? currentUser.id,
                            email: existingProfile?.email ?? currentUser.email,
                            username: existingProfile?.username,
                            fullName: fullName.isEmpty ? existingProfile?.fullName ?? currentUser.name : fullName,
                            dateOfBirth: viewModel.profileDateOfBirth,
                            height: heightInCentimeters ?? existingProfile?.height,
                            heightUnit: heightInCentimeters == nil ? existingProfile?.heightUnit : heightUnitStorageValue,
                            gender: viewModel.profileBiologicalSex?.description ?? existingProfile?.gender,
                            activityLevel: existingProfile?.activityLevel,
                            goalWeight: existingProfile?.goalWeight,
                            goalWeightUnit: existingProfile?.goalWeightUnit,
                            onboardingCompleted: completesOnboardingNow
                        )

                        currentUser.name = fullName.isEmpty ? currentUser.name : fullName
                        currentUser.profile = updatedProfile
                        currentUser.onboardingCompleted = completesOnboardingNow
                        authManager.currentUser = currentUser
                    }

                    viewModel.goToNextStep()
                }
            } catch {
                await MainActor.run {
                    isSaving = false
                    note = OnboardingTerminalStepPolicy.durableSaveErrorMessage
                    didFailToSave = true
                }
            }
        }
    }
}

// MARK: - Moving through the questions

private extension BodyScoreProfileDetailsView {
    func advance() {
        HapticManager.shared.selection()
        if let next = ProfileDetailsSubstepPlanPolicy.next(after: step, in: viewModel.profileDetailsSubsteps) {
            show(next)
        } else {
            submit()
        }
    }

    func goBack() {
        if let previous = ProfileDetailsSubstepPlanPolicy.previous(before: step, in: viewModel.profileDetailsSubsteps) {
            show(previous)
        } else {
            viewModel.goBack()
        }
    }

    func show(_ next: OnboardingFlowViewModel.ProfileDetailsSubstep) {
        note = nil
        didFailToSave = false
        viewModel.profileDetailsActiveSubstep = next
    }

    func chooseChart(_ sex: BiologicalSex?) {
        if let sex {
            viewModel.updateProfileBiologicalSex(sex)
        } else {
            viewModel.profileBiologicalSex = nil
        }
        advance()
    }
}

// MARK: - Height

private extension BodyScoreProfileDetailsView {
    var knownHeight: Double? { ProfileDetailsValidationPolicy.heightInCentimeters(profileHeightInput) }

    /// The unit they already use, until the profile holds a height of its own.
    var startingHeightUnit: HeightUnit { knownHeight == nil ? viewModel.heightUnit : viewModel.profileHeightUnit }

    var profileHeightInput: ProfileDetailsValidationPolicy.ProfileHeightInput {
        ProfileDetailsValidationPolicy.ProfileHeightInput(
            unit: viewModel.profileHeightUnit,
            centimetersText: viewModel.profileHeightCentimetersText,
            feet: viewModel.profileHeightFeet,
            inches: viewModel.profileHeightInches
        )
    }

    var heightInCentimeters: Double? { knownHeight }

    var heightUnitStorageValue: String { viewModel.profileHeightUnit == .centimeters ? "cm" : "in" }

    func press(_ key: CheckInKey) {
        editHeight { $0.press(key) }
    }

    func editHeight(_ change: (inout SetupHeightEntry) -> Void) {
        change(&height)
        didFailToSave = false
        note = nil
        viewModel.profileHeightUnit = height.unit
        viewModel.profileHeightCentimetersText = height.unit == .centimeters ? height.digits : ""
        viewModel.profileHeightFeet = height.feet
        viewModel.profileHeightInches = height.inches
    }

    /// Waits for a pause, so "5′ 1″" on the way to "5′ 10″" never flickers.
    func showHeightProblem() async {
        guard step == .height, let problem = height.problem else { return }
        try? await Task.sleep(for: SetupNoteTiming.pause)
        guard !Task.isCancelled else { return }
        note = problem
    }
}
