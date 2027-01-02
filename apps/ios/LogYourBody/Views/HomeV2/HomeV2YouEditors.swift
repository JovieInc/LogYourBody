//
// HomeV2YouEditors.swift
// LogYourBody
//
import SwiftUI

enum HomeV2YouEditorCopy {
    static let name = "Name"
    static let height = "Height"
    static let birthdayTitle = "When were you born?"
    static let birthdayDetail = "Your healthy range uses your age."
    static let rangeTitle = "Which healthy range?"
    static let rangeDetail = "It only changes the range you’re compared with."
    static let cancel = "Cancel"
}

/// First and last name, each on its own line.
struct HomeV2YouNamePage: View {
    let name: String
    let onSave: (String) -> Void
    @State private var first = ""
    @State private var last = ""
    @State private var hasLoaded = false
    @FocusState private var focus: Field?
    @Environment(\.dismiss) private var dismiss

    private enum Field {
        case first
        case last
    }

    private var typed: String { ProfileSettingsPolicy.joinedDisplayName(first: first, last: last) }

    var body: some View {
        HomeV2YouPage(title: HomeV2YouEditorCopy.name, leaveIdentifier: SettingsSurfacePolicy.profileEditorCancelIdentifier) {
            HomeV2SmallButton(
                title: HomeV2YouPageCopy.save, isEnabled: !typed.isEmpty, identifier: "profile_editor_save", action: save
            )
        } content: {
            VStack(spacing: HomeV2Tokens.Space.tight) {
                SetupTextField(placeholder: SetupCopy.firstName, text: $first, identifier: "profile_editor_first_name")
                    .textContentType(.givenName)
                    .focused($focus, equals: .first)
                    .submitLabel(.next)
                    .onSubmit { focus = .last }
                SetupTextField(placeholder: SetupCopy.lastName, text: $last, identifier: "profile_editor_last_name")
                    .textContentType(.familyName)
                    .focused($focus, equals: .last)
                    .submitLabel(.done)
                    .onSubmit(save)
            }
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .padding(.top, HomeV2Tokens.Space.margin)
        } footer: {
            EmptyView()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(SettingsSurfacePolicy.profileNameEditorIdentifier)
        .onAppear {
            guard !hasLoaded else { return }
            hasLoaded = true
            (first, last) = ProfileSettingsPolicy.splitDisplayName(name)
            focus = last.isEmpty ? .first : .last
        }
    }

    private func save() {
        guard !typed.isEmpty else { return }
        onSave(typed)
        dismiss()
    }
}

/// The height being typed, in feet or centimeters, over the keypad.
struct HomeV2YouHeightPage: View {
    let onSave: (SetupHeightEntry) -> Void
    @State private var entry: SetupHeightEntry
    @Environment(\.dismiss) private var dismiss

    init(centimeters: Double?, unit: HeightUnit, onSave: @escaping (SetupHeightEntry) -> Void) {
        self.onSave = onSave
        _entry = State(initialValue: SetupHeightEntry(unit: unit, centimeters: centimeters))
    }

    var body: some View {
        HomeV2YouPage(
            title: HomeV2YouEditorCopy.height, leaveIdentifier: SettingsSurfacePolicy.profileEditorCancelIdentifier,
            placement: .center
        ) {
            VStack(spacing: HomeV2Tokens.Space.tight) {
                SetupNumberField(
                    model: SetupNumberModel(text: entry.text), label: HomeV2YouEditorCopy.height, spokenValue: entry.spoken,
                    identifier: "profile_editor_height_value", onAdjust: { entry.nudge($0) }
                )
                SetupUnitPicker(
                    choices: [
                        .init(unit: HeightUnit.inches, title: "ft", spoken: "Feet and inches", identifier: "profile_editor_feet"),
                        .init(unit: HeightUnit.centimeters, title: "cm", spoken: "Centimeters", identifier: "profile_editor_cm")
                    ],
                    selection: entry.unit,
                    onSelect: { entry.change(to: $0) }
                )
                SetupNote(text: entry.problem ?? " ")
                    .opacity(entry.problem == nil ? 0 : 1)
                    .accessibilityHidden(entry.problem == nil)
            }
            .frame(maxWidth: .infinity)
        } footer: {
            CheckInKeypad(allowsDecimal: false) { entry.press($0) }
            HomeV2YouFooter(main: SetupAction(
                title: HomeV2YouPageCopy.save, isEnabled: entry.centimeters != nil, identifier: "profile_editor_save"
            ) {
                onSave(entry)
                dismiss()
            })
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(SettingsSurfacePolicy.profileHeightEditorIdentifier)
    }
}

/// The birthday wheel. Nothing changes until Save.
struct HomeV2YouBirthdayDrawer: View {
    let onSave: (Date) -> Void
    let onCancel: () -> Void
    @State private var date: Date

    init(date: Date, onSave: @escaping (Date) -> Void, onCancel: @escaping () -> Void) {
        self.onSave = onSave
        self.onCancel = onCancel
        _date = State(initialValue: date)
    }

    var body: some View {
        SetupDrawer(
            title: HomeV2YouEditorCopy.birthdayTitle,
            detail: HomeV2YouEditorCopy.birthdayDetail,
            main: SetupAction(title: HomeV2YouPageCopy.save, identifier: "profile_editor_save") { onSave(date) },
            quiet: SetupAction(
                title: HomeV2YouEditorCopy.cancel, identifier: SettingsSurfacePolicy.profileEditorCancelIdentifier,
                action: onCancel
            )
        ) {
            DatePicker(
                SetupCopy.birthday, selection: $date, in: ...ProfileBirthDatePolicy.today(), displayedComponents: .date
            )
            .datePickerStyle(.wheel)
            .labelsHidden()
            .environment(\.calendar, ProfileBirthDatePolicy.calendar)
            .environment(\.timeZone, ProfileBirthDatePolicy.calendar.timeZone)
            .accessibilityIdentifier(SettingsSurfacePolicy.profileDateOfBirthEditorIdentifier)
        }
    }
}

/// Which range the numbers are compared with, or none.
struct HomeV2YouRangeDrawer: View {
    let onSave: (HealthyRangeChoice) -> Void
    @State private var choice: HealthyRangeChoice

    init(choice: HealthyRangeChoice, onSave: @escaping (HealthyRangeChoice) -> Void) {
        self.onSave = onSave
        _choice = State(initialValue: choice)
    }

    var body: some View {
        SetupDrawer(
            title: HomeV2YouEditorCopy.rangeTitle,
            detail: HomeV2YouEditorCopy.rangeDetail,
            main: SetupAction(title: HomeV2YouPageCopy.save, identifier: "profile_editor_save") { onSave(choice) }
        ) {
            VStack(spacing: 0) {
                ForEach(HealthyRangeChoice.allCases, id: \.self) { option in
                    row(option)
                }
            }
            .padding(.top, HomeV2Tokens.Space.tight)
        }
    }

    private func row(_ option: HealthyRangeChoice) -> some View {
        Button {
            HapticManager.shared.selection()
            choice = option
        } label: {
            HStack(spacing: HomeV2Tokens.Space.row) {
                Text(option.title)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: .medium, relativeTo: .body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if option == choice {
                    Image(systemName: "checkmark")
                        .font(.system(size: HomeV2Tokens.TypeSize.title, weight: .medium))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(HomeV2Tokens.Colors.ink)
            .padding(.horizontal, HomeV2Tokens.Space.row)
            .frame(minHeight: HomeV2Tokens.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(option == choice ? [.isSelected] : [])
        .accessibilityIdentifier("profile_editor_range_\(option.rawValue)")
    }
}
