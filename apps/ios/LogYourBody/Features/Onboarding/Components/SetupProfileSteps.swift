//
// SetupProfileSteps.swift
// LogYourBody
//
import SwiftUI

/// Name and birthday on one screen. The last name can stay empty.
struct SetupNameStep: View {
    private enum Field: Hashable {
        case first
        case last
    }

    @Binding var firstName: String
    @Binding var lastName: String
    let asksName: Bool
    let birthday: String?
    let onBirthday: () -> Void
    @FocusState private var focus: Field?

    var body: some View {
        VStack(spacing: 0) {
            SetupQuestion(
                title: asksName ? SetupCopy.nameTitle : SetupCopy.birthdayTitle, detail: SetupCopy.keptPrivate
            )
            if asksName {
                fields
            }
            birthdayRow
                .padding(.top, HomeV2Tokens.Space.compact)
        }
        .onAppear {
            guard asksName, firstName.isEmpty else { return }
            focus = .first
        }
    }

    private var fields: some View {
        VStack(spacing: HomeV2Tokens.Space.tight) {
            SetupTextField(placeholder: SetupCopy.firstName, text: $firstName, identifier: "setup_first_name")
                .textContentType(.givenName)
                .submitLabel(.next)
                .focused($focus, equals: .first)
                .onSubmit { focus = .last }
            SetupTextField(placeholder: SetupCopy.lastName, text: $lastName, identifier: "setup_last_name")
                .textContentType(.familyName)
                .submitLabel(.done)
                .focused($focus, equals: .last)
        }
        .textInputAutocapitalization(.words)
        .autocorrectionDisabled()
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .padding(.top, SetupLayout.fieldTop)
    }

    private var birthdayRow: some View {
        Button {
            focus = nil
            onBirthday()
        } label: {
            HStack(spacing: HomeV2Tokens.Space.row) {
                Text(SetupCopy.birthday)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                Spacer(minLength: HomeV2Tokens.Space.tight)
                Text(birthday ?? SetupCopy.choose)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: .semibold, relativeTo: .body)
                    .foregroundStyle(birthday == nil ? HomeV2Tokens.Colors.secondary : HomeV2Tokens.Colors.ink)
            }
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .frame(maxWidth: .infinity, minHeight: HomeV2Tokens.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SetupCopy.birthday)
        .accessibilityValue(birthday ?? "")
        .accessibilityHint(SetupCopy.choose)
        .accessibilityIdentifier("setup_birthday")
    }
}

/// The birthday wheels. They stop at the ages the app is for.
struct SetupBirthdayDrawer: View {
    @State var date: Date
    let onDone: (Date) -> Void

    var body: some View {
        SetupDrawer(
            title: SetupCopy.birthday,
            detail: SetupCopy.birthdayDetail,
            main: SetupAction(title: SetupCopy.done, identifier: "setup_birthday_done") { onDone(date) }
        ) {
            DatePicker(
                SetupCopy.birthday, selection: $date,
                in: ProfileDetailsValidationPolicy.birthdays(), displayedComponents: .date
            )
            .datePickerStyle(.wheel)
            .labelsHidden()
            .environment(\.calendar, ProfileBirthDatePolicy.calendar)
            .environment(\.timeZone, ProfileBirthDatePolicy.calendar.timeZone)
            .accessibilityIdentifier("setup_birthday_picker")
        }
    }
}

/// Which chart the healthy range comes from. Skipping leaves the range out.
struct SetupChartStep: View {
    let onChoose: (BiologicalSex?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            SetupQuestion(title: SetupCopy.chartTitle, detail: SetupCopy.chartDetail)
                .padding(.bottom, HomeV2Tokens.Space.margin)
            ForEach(BiologicalSex.allCases) { sex in
                SetupChoiceRow(title: sex.description, identifier: "setup_chart_\(sex.rawValue)") { onChoose(sex) }
            }
            SetupChoiceRow(title: SetupCopy.skip, showsChevron: false, identifier: "setup_chart_skip") { onChoose(nil) }
        }
    }
}

struct SetupHeightStep: View {
    let entry: SetupHeightEntry
    let onUnit: (HeightUnit) -> Void
    let onAdjust: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            SetupQuestion(title: SetupCopy.heightTitle)
            SetupNumberField(
                model: SetupNumberModel(text: entry.text),
                label: "Height",
                spokenValue: entry.spoken,
                identifier: "setup_height_value",
                onAdjust: onAdjust
            )
            SetupUnitPicker(
                choices: [
                    .init(unit: HeightUnit.inches, title: "ft", spoken: "Feet and inches", identifier: "setup_unit_ft"),
                    .init(unit: HeightUnit.centimeters, title: "cm", spoken: "Centimeters", identifier: "setup_unit_cm")
                ],
                selection: entry.unit,
                onSelect: onUnit
            )
            .padding(.top, HomeV2Tokens.Space.tight)
        }
    }
}

/// The height being typed. In feet the first digit is the feet and the rest
/// are the inches, so 5, 1, 0 reads 5′ 10″.
struct SetupHeightEntry: Equatable {
    private(set) var unit: HeightUnit
    private(set) var digits: String
    private(set) var isPristine: Bool

    init(unit: HeightUnit, centimeters: Double? = nil) {
        self.unit = unit
        isPristine = true
        digits = ""
        digits = centimeters.flatMap { Self.digits(centimeters: $0, unit: unit) } ?? ""
    }

    var feet: Int { unit == .inches ? digits.first?.wholeNumberValue ?? 0 : 0 }
    var inches: Int { unit == .inches ? Int(digits.dropFirst()) ?? 0 : 0 }

    var input: ProfileDetailsValidationPolicy.ProfileHeightInput {
        .init(unit: unit, centimetersText: unit == .centimeters ? digits : "", feet: feet, inches: inches)
    }

    var centimeters: Double? { ProfileDetailsValidationPolicy.heightInCentimeters(input) }

    /// What to change, once there is something to judge.
    var problem: String? {
        guard !digits.isEmpty, centimeters == nil else { return nil }
        return unit == .centimeters ? "Enter 100 to 250 cm" : "Enter 4′ 0″ to 8′ 0″"
    }

    var text: String {
        guard !digits.isEmpty else { return "" }
        guard unit == .inches else { return digits }
        return digits.count > 1 ? "\(feet)′ \(inches)″" : "\(feet)′"
    }

    var spoken: String {
        guard !digits.isEmpty else { return "0" }
        return unit == .inches ? "\(feet) feet \(inches) inches" : "\(digits) centimeters"
    }

    mutating func press(_ key: CheckInKey) {
        switch key {
        case .digit(let value):
            if isPristine { digits = "" }
            isPristine = false
            append(value)
        case .delete:
            isPristine = false
            if !digits.isEmpty { digits.removeLast() }
        case .decimal:
            break
        }
    }

    /// A finished height carries over; an unfinished one starts again.
    mutating func change(to newUnit: HeightUnit) {
        guard newUnit != unit else { return }
        self = SetupHeightEntry(unit: newUnit, centimeters: centimeters)
    }

    /// One inch or one centimeter at a time, starting from an average height.
    mutating func nudge(_ direction: Int) {
        let step = unit == .inches ? 2.54 : 1
        let next = (centimeters ?? 170) + Double(direction) * step
        let moved = SetupHeightEntry(unit: unit, centimeters: next)
        if moved.centimeters != nil { self = moved }
    }

    private mutating func append(_ value: Int) {
        guard (0...9).contains(value) else { return }
        guard !digits.isEmpty else {
            if value > 0 { digits = String(value) }
            return
        }
        guard unit == .inches else {
            if digits.count < 3 { digits.append(String(value)) }
            return
        }
        let typed = inches == 0 ? value : inches * 10 + value
        if typed < 12 { digits = "\(feet)\(typed)" }
    }

    private static func digits(centimeters: Double, unit: HeightUnit) -> String? {
        guard centimeters > 0, HeightEntryPolicy.isRepresentableCentimeters(centimeters),
              let whole = Int(exactly: centimeters.rounded()),
              let total = Int(exactly: (centimeters / 2.54).rounded()) else { return nil }
        guard unit == .inches else { return String(whole) }
        return total / 12 < 10 ? "\(total / 12)\(total % 12)" : nil
    }
}
