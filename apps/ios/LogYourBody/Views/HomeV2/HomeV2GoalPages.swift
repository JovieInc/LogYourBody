//
// HomeV2GoalPages.swift
// LogYourBody
//
import SwiftUI

/// Goals: the one that matters most in large, the others under it. With none
/// set, one question and one button.
struct HomeV2YouGoalsPage: View {
    let onGoalsChanged: () -> Void
    @AppStorage(Constants.preferredMeasurementSystemKey) private var measurementSystem = PreferencesView.defaultMeasurementSystem
    @AppStorage("stepGoal") private var stepGoal = 10_000
    @AppStorage(Constants.goalWeightKilogramsKey) private var weightKilograms: Double?
    @AppStorage(Constants.goalWeightKey) private var legacyWeight: Double?
    @AppStorage(Constants.goalBodyFatPercentageKey) private var bodyFat: Double?
    @AppStorage(Constants.goalFFMIKey) private var ffmi: Double?
    @State private var editing: HomeV2GoalKind?
    @State private var today: HomeV2GoalToday

    init(today: HomeV2GoalToday = HomeV2GoalToday(), onGoalsChanged: @escaping () -> Void = {}) {
        _today = State(initialValue: today)
        self.onGoalsChanged = onGoalsChanged
    }

    private var system: MeasurementSystem { MeasurementSystem.fromStored(rawValue: measurementSystem) }

    private var values: PreferenceGoalValues {
        get {
            PreferenceGoalValues(weightKilograms: weightKilograms, legacyWeight: legacyWeight, bodyFat: bodyFat, ffmi: ffmi)
        }
        nonmutating set {
            weightKilograms = newValue.weightKilograms
            legacyWeight = newValue.legacyWeight
            bodyFat = newValue.bodyFat
            ffmi = newValue.ffmi
        }
    }

    /// The first goal that is set: weight, then body fat, then FFMI.
    private var main: HomeV2GoalKind? { HomeV2GoalKind.body.first { goal($0) != nil } }

    var body: some View {
        HomeV2YouPage(title: HomeV2GoalCopy.goals, placement: main == nil ? .center : .top) {
            if let main, let value = goal(main) {
                let others = HomeV2GoalKind.body.filter { $0 != main }
                mainGoal(main, value)
                ForEach(others) { row($0) }
                row(.steps)
            } else {
                SetupQuestion(title: HomeV2GoalCopy.emptyTitle, detail: HomeV2GoalCopy.emptyDetail, top: 0)
                    .frame(maxWidth: HomeV2StepsLayout.width + HomeV2Tokens.Space.inset * 2)
                    .frame(maxWidth: .infinity)
            }
        } footer: {
            if main == nil { row(.steps) }
            footer
        }
        .worldClassScreen(.trackingAndGoals)
        .fullScreenCover(item: $editing) { kind in editor(kind) }
        .task { await load() }
    }

    private var footer: some View {
        SetupActionBar(
            quiet: main == nil ? nil : SetupAction(
                title: HomeV2GoalCopy.removeGoals, identifier: "home_v2_target_remove"
            ) {
                values.resetAll()
                onGoalsChanged()
            },
            main: main == nil
                ? SetupAction(title: HomeV2GoalCopy.setGoal, identifier: "goals_set") { editing = .weight }
                : nil
        )
    }

    private func mainGoal(_ kind: HomeV2GoalKind, _ value: Double) -> some View {
        let remaining = HomeV2GoalPolicy.remaining(value, today: today.value(kind, system: system), kind: kind, system: system)
        return Button {
            editing = kind
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(kind.title) goal")
                SetupBigNumber(model: SetupNumberModel(
                    text: HomeV2GoalPolicy.text(value, for: kind), unit: kind.unit(system)
                ))
                if let remaining { Text(remaining) }
            }
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
            .foregroundStyle(HomeV2Tokens.Colors.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .padding(.vertical, HomeV2Tokens.Space.margin)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(kind.title) goal")
        .accessibilityValue([HomeV2GoalPolicy.withUnit(value, for: kind, system: system), remaining]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier(Self.identifier(kind))
    }

    private func row(_ kind: HomeV2GoalKind) -> some View {
        let value = goal(kind)
        return Button {
            editing = kind
        } label: {
            HomeV2YouRowContent(title: kind.title) {
                if let value {
                    HomeV2RowValue(value: HomeV2GoalPolicy.text(value, for: kind), unit: kind.unit(system))
                } else {
                    HomeV2YouValue(text: HomeV2GoalCopy.add)
                }
            }
        }
        .buttonStyle(.plain)
        .homeV2YouRowAccessibility(
            title: kind.title,
            value: value.map { HomeV2GoalPolicy.withUnit($0, for: kind, system: system) } ?? HomeV2SettingsCopy.notSet,
            note: nil
        )
        .accessibilityIdentifier(Self.identifier(kind))
    }

    /// The identifiers Settings used for the same rows.
    static func identifier(_ kind: HomeV2GoalKind) -> String {
        kind == .steps ? "settings_step_goal_row" : "settings_\(kind.rawValue)_goal_edit_button"
    }

    private func goal(_ kind: HomeV2GoalKind) -> Double? {
        switch kind {
        case .weight: values.weightGoal?.displayValue(in: system)
        case .bodyFat: bodyFat
        case .ffmi: ffmi
        case .steps: Double(stepGoal)
        }
    }

    @ViewBuilder
    private func editor(_ kind: HomeV2GoalKind) -> some View {
        if kind != .steps, DatedOutcomeEntry.isEnabled(), let owner = AuthManager.shared.captureAccountSession() {
            DatedOutcomeEditorHost(
                store: RealtimeSyncManager.shared.datedOutcomeStore, auth: AuthManager.shared, owner: owner
            ) {
                editing = nil
                onGoalsChanged()
            }
        } else {
            HomeV2GoalPage(kind: kind, system: system, today: today, current: goal, onSave: save, onRemove: remove)
        }
    }

    private func save(_ value: Double, for kind: HomeV2GoalKind) {
        if let goal = PreferenceGoalKind(rawValue: kind.rawValue) {
            values.save(value, for: goal, system: system)
        } else {
            stepGoal = Int(value)
        }
        onGoalsChanged()
    }

    private func remove(_ kind: HomeV2GoalKind) {
        guard let goal = PreferenceGoalKind(rawValue: kind.rawValue) else { return }
        values.reset(goal)
        onGoalsChanged()
    }

    private func load() async {
        var migrated = values
        if migrated.migrateLegacyWeight(system: system) { values = migrated }
        guard let user = AuthManager.shared.currentUser else { return }
        let metrics = await CoreDataManager.shared.fetchVisibleBodyMetrics(for: user.id)
        today = .latest(in: metrics, owner: user.id, heightCentimeters: user.profile?.height)
    }
}

/// One goal being typed, with what it means from today.
struct HomeV2GoalPage: View {
    let system: MeasurementSystem
    let today: HomeV2GoalToday
    let current: (HomeV2GoalKind) -> Double?
    let onSave: (Double, HomeV2GoalKind) -> Void
    let onRemove: (HomeV2GoalKind) -> Void
    @State private var kind: HomeV2GoalKind
    @State private var entry: CheckInNumberEntry
    @Environment(\.dismiss) private var dismiss

    init(
        kind: HomeV2GoalKind, system: MeasurementSystem, today: HomeV2GoalToday,
        current: @escaping (HomeV2GoalKind) -> Double?,
        onSave: @escaping (Double, HomeV2GoalKind) -> Void, onRemove: @escaping (HomeV2GoalKind) -> Void
    ) {
        self.system = system
        self.today = today
        self.current = current
        self.onSave = onSave
        self.onRemove = onRemove
        _kind = State(initialValue: kind)
        _entry = State(initialValue: Self.entry(for: kind, value: current(kind)))
    }

    private var value: Double? { HomeV2GoalPolicy.value(entry.text, for: kind, system: system) }

    /// The comparison, or what to change once something is typed.
    private var line: String {
        guard !entry.text.isEmpty else { return " " }
        guard let value else { return HomeV2GoalPolicy.rangeText(kind, system: system) }
        return HomeV2GoalPolicy.comparison(value, today: today.value(kind, system: system), kind: kind, system: system) ?? " "
    }

    var body: some View {
        HomeV2YouPage(
            title: kind == .steps ? HomeV2GoalCopy.steps : HomeV2GoalCopy.goal, leave: .close, leaveIdentifier: "goal_close"
        ) {
            if kind != .steps {
                HomeV2Tabs(
                    items: HomeV2GoalKind.body.map { .init(id: $0, title: $0.title, identifier: "goal_tab_\($0.rawValue)") },
                    selection: $kind
                )
            }
            CheckInBigNumber(model: number, onAdjust: nudge)
                .padding(.horizontal, HomeV2Tokens.Space.inset)
                .padding(.top, HomeV2Tokens.Space.margin)
            Text(line)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, HomeV2Tokens.Space.inset)
                .accessibilityHidden(line == " ")
                .accessibilityIdentifier("settings_goal_editor_error")
        } footer: {
            CheckInKeypad(allowsDecimal: kind.fractionDigits > 0) { entry.press($0) }
            SetupActionBar(
                quiet: kind == .steps || current(kind) == nil ? nil : SetupAction(
                    title: HomeV2GoalCopy.remove, identifier: "settings_\(kind.rawValue)_goal_reset_button"
                ) {
                    onRemove(kind)
                    dismiss()
                },
                main: SetupAction(
                    title: HomeV2YouPageCopy.save, isEnabled: value != nil, identifier: "settings_goal_editor_save", action: save
                )
            )
        }
        .onChange(of: kind) { _, next in
            entry = Self.entry(for: next, value: current(next))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings_goal_editor_sheet")
    }

    private var number: CheckInNumberModel {
        CheckInNumberModel(
            text: entry.text, placeholder: "0", unit: kind.unit(system) ?? "", size: HomeV2Tokens.TypeSize.bigNumberBodyFat,
            accent: accent, showsCaret: true, label: kind.title, identifier: "settings_goal_editor_text_field",
            spokenValue: entry.text.isEmpty ? CheckInCopy.empty : "\(entry.text) \(kind.unit(system) ?? "")"
        )
    }

    private var accent: Color {
        switch kind {
        case .weight: HomeV2Tokens.Metric.weight
        case .bodyFat: HomeV2Tokens.Metric.bodyFat
        case .ffmi: HomeV2Tokens.Metric.ffmi
        case .steps: HomeV2Tokens.Metric.steps
        }
    }

    private static func entry(for kind: HomeV2GoalKind, value: Double?) -> CheckInNumberEntry {
        CheckInNumberEntry(
            text: value.map { HomeV2YouPolicy.number($0) } ?? "", isPristine: true,
            fractionDigits: kind.fractionDigits, integerDigits: kind.integerDigits
        )
    }

    private func nudge(_ direction: Int) {
        let range = kind.range(system)
        let start = value ?? today.value(kind, system: system) ?? range.lowerBound
        let next = start + Double(direction) * (kind == .steps ? 500 : 1)
        entry = Self.entry(for: kind, value: min(max(next, range.lowerBound), range.upperBound))
    }

    private func save() {
        guard let value else { return }
        onSave(value, kind)
        dismiss()
    }
}
