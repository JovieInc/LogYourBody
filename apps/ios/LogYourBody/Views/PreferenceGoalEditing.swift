//
// PreferenceGoalEditing.swift
// LogYourBody
//
import SwiftUI

enum PreferenceGoalKind: String, Identifiable, CaseIterable {
    case weight
    case bodyFat
    case ffmi

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weight:
            return "Weight goal"
        case .bodyFat:
            return "Body fat goal"
        case .ffmi:
            return "FFMI goal"
        }
    }

    var icon: String {
        switch self {
        case .weight:
            return "target"
        case .bodyFat:
            return "percent"
        case .ffmi:
            return "figure.arms.open"
        }
    }

    var placeholder: String {
        switch self {
        case .weight:
            return "180.0"
        case .bodyFat:
            return "15.0"
        case .ffmi:
            return "22.0"
        }
    }

    var helperText: String {
        switch self {
        case .weight:
            return "Enter a target greater than 0."
        case .bodyFat:
            return "Valid range: 3-60%."
        case .ffmi:
            return "Valid range: 10-30."
        }
    }

    var resetActionTitle: String {
        "Remove target"
    }
}

/// The stored body composition goals and their editing rules. Settings and
/// the You page's Goals page both read and write through it.
struct PreferenceGoalValues: Equatable {
    var weightKilograms: Double?
    var legacyWeight: Double?
    var bodyFat: Double?
    var ffmi: Double?

    var weightGoal: WeightGoal? {
        WeightGoal(kilograms: weightKilograms ?? -1)
    }

    var bodyFatGoal: Double? {
        AestheticGoalPolicy.resolvedGoal(explicitGoal: bodyFat)
    }

    var ffmiGoal: Double? {
        AestheticGoalPolicy.resolvedGoal(explicitGoal: ffmi)
    }

    var hasCustomGoal: Bool {
        weightKilograms != nil || bodyFat != nil || ffmi != nil
    }

    func valueText(for goal: PreferenceGoalKind, system: MeasurementSystem) -> String {
        switch goal {
        case .weight:
            return weightGoal?.displayText(in: system) ?? "Not set"
        case .bodyFat:
            guard let bodyFatGoal else { return "Not set" }
            return String(format: "%.1f%%", bodyFatGoal)
        case .ffmi:
            guard let ffmiGoal else { return "Not set" }
            return String(format: "%.1f", ffmiGoal)
        }
    }

    func isCustom(_ goal: PreferenceGoalKind) -> Bool {
        switch goal {
        case .weight:
            return weightGoal != nil
        case .bodyFat:
            return bodyFat != nil
        case .ffmi:
            return ffmi != nil
        }
    }

    func initialEditorText(for goal: PreferenceGoalKind, system: MeasurementSystem) -> String {
        switch goal {
        case .weight:
            return weightGoal.map { String(format: "%.1f", $0.displayValue(in: system)) } ?? ""
        case .bodyFat:
            return bodyFat.map { String(format: "%.1f", $0) } ?? ""
        case .ffmi:
            return ffmi.map { String(format: "%.1f", $0) } ?? ""
        }
    }

    static func unitLabel(for goal: PreferenceGoalKind, system: MeasurementSystem) -> String? {
        switch goal {
        case .weight:
            return system.weightUnit
        case .bodyFat:
            return "%"
        case .ffmi:
            return nil
        }
    }

    mutating func save(_ value: Double, for goal: PreferenceGoalKind, system: MeasurementSystem) {
        switch goal {
        case .weight:
            weightKilograms = WeightGoal(displayValue: value, measurementSystem: system)?.kilograms
            legacyWeight = nil
        case .bodyFat:
            bodyFat = value
        case .ffmi:
            ffmi = value
        }
    }

    mutating func reset(_ goal: PreferenceGoalKind) {
        switch goal {
        case .weight:
            weightKilograms = nil
            legacyWeight = nil
        case .bodyFat:
            bodyFat = nil
        case .ffmi:
            ffmi = nil
        }
    }

    mutating func resetAll() {
        weightKilograms = nil
        legacyWeight = nil
        bodyFat = nil
        ffmi = nil
    }

    /// Moves the original untyped weight goal to kilograms once. Returns
    /// whether anything changed.
    mutating func migrateLegacyWeight(system: MeasurementSystem) -> Bool {
        guard weightKilograms == nil,
              let migrated = WeightGoal.migrateLegacy(legacyWeight, measurementSystem: system) else {
            return false
        }
        weightKilograms = migrated.kilograms
        legacyWeight = nil
        return true
    }
}

struct PreferenceGoalValidationResult: Equatable {
    let value: Double?
    let errorMessage: String?

    var isValid: Bool {
        value != nil && errorMessage == nil
    }
}

enum PreferenceGoalValidator {
    static func validate(_ text: String, for goal: PreferenceGoalKind) -> PreferenceGoalValidationResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return PreferenceGoalValidationResult(value: nil, errorMessage: "Enter a value.")
        }

        guard let value = Double(trimmed), value.isFinite else {
            return PreferenceGoalValidationResult(value: nil, errorMessage: "Enter a valid number.")
        }

        switch goal {
        case .weight:
            guard value > 0 else {
                return PreferenceGoalValidationResult(value: nil, errorMessage: "Weight goal must be greater than 0.")
            }
        case .bodyFat:
            guard (3...60).contains(value) else {
                return PreferenceGoalValidationResult(value: nil, errorMessage: "Body fat goal must be between 3-60%.")
            }
        case .ffmi:
            guard (10...30).contains(value) else {
                return PreferenceGoalValidationResult(value: nil, errorMessage: "FFMI goal must be between 10-30.")
            }
        }

        return PreferenceGoalValidationResult(value: value, errorMessage: nil)
    }
}

struct PreferenceGoalEditorSheet: View {
    private enum Field: Hashable {
        case value
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let goal: PreferenceGoalKind
    let initialText: String
    let unitLabel: String?
    let resetTitle: String?
    let reset: (() -> Void)?
    let save: (Double) -> Void

    @State private var draftText: String
    @FocusState private var focusedField: Field?
    @AccessibilityFocusState private var errorFocused: Bool

    init(
        goal: PreferenceGoalKind,
        initialText: String,
        unitLabel: String? = nil,
        resetTitle: String? = nil,
        reset: (() -> Void)? = nil,
        save: @escaping (Double) -> Void
    ) {
        self.goal = goal
        self.initialText = initialText
        self.unitLabel = unitLabel
        self.resetTitle = resetTitle
        self.reset = reset
        self.save = save
        self._draftText = State(initialValue: initialText)
    }

    private var validation: PreferenceGoalValidationResult {
        PreferenceGoalValidator.validate(draftText, for: goal)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField(goal.placeholder, text: $draftText)
                            .keyboardType(.decimalPad)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .focused($focusedField, equals: .value)
                            .accessibilityLabel(goal.title)
                            .accessibilityValue(accessibilityValue)
                            .accessibilityHint(validation.errorMessage ?? goal.helperText)
                            .accessibilityIdentifier("settings_goal_editor_text_field")

                        if let unitLabel {
                            Text(unitLabel)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                    }
                } footer: {
                    if let message = validation.errorMessage {
                        Label(message, systemImage: "exclamationmark.circle.fill")
                            .foregroundStyle(Color.appError)
                            .accessibilityIdentifier("settings_goal_editor_error")
                            .accessibilityFocused($errorFocused)
                    } else {
                        Text(goal.helperText)
                    }
                }

                if let resetTitle, let reset {
                    Section {
                        Button(resetTitle, role: .destructive) {
                            reset()
                            dismiss()
                        }
                        .accessibilityHint("Removes the custom \(goal.title.lowercased())")
                        .accessibilityIdentifier("settings_\(goal.rawValue)_goal_reset_button")
                    }
                }
            }
            .navigationTitle(goal.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .keyboard) {
                    Button("Done") {
                        focusedField = nil
                    }
                    .font(.body.weight(.semibold))
                    .accessibilityIdentifier("settings_goal_editor_keyboard_done_button")
                }
            }
            // Navigation-bar Cancel and Save accessibility frames stay under 44 points tall.
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 12) {
                    Button(action: dismiss.callAsFunction) {
                        Text("Cancel")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityLabel("Cancel editing")
                    .accessibilityHint("Discards changes to this goal")

                    Button {
                        guard let value = validation.value else { return }
                        save(value)
                        dismiss()
                    } label: {
                        Text("Save")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(!validation.isValid)
                    .accessibilityLabel("Save")
                    .accessibilityIdentifier("settings_goal_editor_save")
                    .accessibilityHint(
                        validation.isValid ? "Saves this goal" : validation.errorMessage ?? "Enter a valid goal"
                    )
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 8)
            }
        }
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            errorFocused = validation.errorMessage != nil
        }
        .onChange(of: focusedField) { _, field in
            if field == nil, validation.errorMessage != nil {
                errorFocused = true
            }
        }
        .onChange(of: draftText) { _, _ in
            if validation.isValid {
                errorFocused = false
            }
        }
        .accessibilityIdentifier("settings_goal_editor_sheet")
    }

    private var accessibilityValue: String {
        let value = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return "No value" }

        if let unitLabel, !unitLabel.isEmpty {
            return "\(value) \(unitLabel)"
        }
        return value
    }
}
