//
// PreferencesView+TrackingGoalsSection.swift
// LogYourBody
//
import SwiftUI

extension PreferencesView {
    var trackingGoalsSection: some View {
        SettingsSection(
            header: "Tracking & goals",
            footer: "Set targets that reflect your goals."
        ) {
            measurementSystemSection
            if DatedOutcomeEntry.isEnabled() {
                Button("Outcome and date") { activeGoalEditor = .weight }
                    .accessibilityIdentifier("settings_dated_outcome")
            } else {
                goalRow(for: .weight)
                goalRow(for: .bodyFat)
                goalRow(for: .ffmi)
                if customWeightGoalKilograms != nil || customBodyFatGoal != nil || customFFMIGoal != nil {
                    SettingsButtonRow(title: HomeV2SettingsCopy.removeTarget, action: resetToDefaults)
                        .accessibilityIdentifier("home_v2_target_remove")
                }
            }
            stepGoalRow
        }
    }

    var measurementSystemSection: some View {
        PreferenceMeasurementSystemRow(
            measurementSystem: $measurementSystem,
            currentSystem: currentSystem
        )
    }

    private var stepGoalRow: some View {
        PreferenceStepGoalRow(
            stepGoal: $stepGoal,
            formattedValue: FormatterCache.stepsFormatter.string(from: NSNumber(value: stepGoal)) ?? "\(stepGoal) steps"
        )
    }

    private func goalRow(for goal: PreferenceGoalKind) -> some View {
        PreferenceGoalRow(
            goal: goal,
            valueText: goalValueText(for: goal),
            edit: {
                activeGoalEditor = goal
            }
        )
    }

    @ViewBuilder
    func goalEditorSheet(for goal: PreferenceGoalKind) -> some View {
        if DatedOutcomeEntry.isEnabled() {
            if let owner = authManager.captureAccountSession() {
                DatedOutcomeEditorHost(store: RealtimeSyncManager.shared.datedOutcomeStore, auth: authManager, owner: owner) {
                    activeGoalEditor = nil
                }
            } else {
                Button("Close") { activeGoalEditor = nil }
            }
        } else {
            legacyGoalEditorSheet(for: goal)
        }
    }

    private func legacyGoalEditorSheet(for goal: PreferenceGoalKind) -> some View {
        PreferenceGoalEditorSheet(
            goal: goal,
            initialText: initialGoalEditorText(for: goal),
            unitLabel: goalUnitLabel(for: goal),
            resetTitle: isGoalCustom(goal) ? goal.resetActionTitle : nil,
            reset: isGoalCustom(goal) ? {
                resetGoal(goal)
            } : nil
        ) { value in
            saveGoal(value, for: goal)
        }
    }

    var goalValues: PreferenceGoalValues {
        get {
            PreferenceGoalValues(
                weightKilograms: customWeightGoalKilograms,
                legacyWeight: legacyCustomWeightGoal,
                bodyFat: customBodyFatGoal,
                ffmi: customFFMIGoal
            )
        }
        nonmutating set {
            customWeightGoalKilograms = newValue.weightKilograms
            legacyCustomWeightGoal = newValue.legacyWeight
            customBodyFatGoal = newValue.bodyFat
            customFFMIGoal = newValue.ffmi
        }
    }

    var currentBodyFatGoal: Double? {
        goalValues.bodyFatGoal
    }

    var currentFFMIGoal: Double? {
        goalValues.ffmiGoal
    }

    private func resetToDefaults() {
        goalValues.resetAll()
    }

    func goalValueText(for goal: PreferenceGoalKind) -> String {
        goalValues.valueText(for: goal, system: currentSystem)
    }

    func isGoalCustom(_ goal: PreferenceGoalKind) -> Bool {
        goalValues.isCustom(goal)
    }

    func resetGoal(_ goal: PreferenceGoalKind) {
        goalValues.reset(goal)
    }

    func initialGoalEditorText(for goal: PreferenceGoalKind) -> String {
        goalValues.initialEditorText(for: goal, system: currentSystem)
    }

    func goalUnitLabel(for goal: PreferenceGoalKind) -> String? {
        PreferenceGoalValues.unitLabel(for: goal, system: currentSystem)
    }

    func saveGoal(_ value: Double, for goal: PreferenceGoalKind) {
        goalValues.save(value, for: goal, system: currentSystem)
    }

    var currentWeightGoal: WeightGoal? {
        goalValues.weightGoal
    }

    func migrateLegacyWeightGoalIfNeeded() {
        var values = goalValues
        if values.migrateLegacyWeight(system: currentSystem) {
            goalValues = values
        }
    }
}
