//
// SetupParts.swift
// LogYourBody
//
import SwiftUI

/// The words on the setup screens, as approved.
enum SetupCopy {
    static let back = "Back"
    static let next = "Next"
    static let tryAgain = "Try again"
    static let gotIt = "Got it"
    static let pleaseWait = "Please wait"
    static let haveAccount = "I have an account"
    static let bodyFat = "Body fat"
    static let startTitle = "See your body change, week by week"
    static let bringScan = "Bring in a scan"
    static let useHealth = "Use Apple Health"
    static let typeNumbers = "Type my numbers"
    static let connectTitle = "Use what your iPhone knows"
    static let connectDetail = "Height, weight and body fat. What you log here is saved to Health too."
    static let connect = "Connect"
    static let typeInstead = "Type it instead"
    static let readingHealth = "Reading Apple Health"
    static let readingScan = "Reading your scan"
    static let workingItOut = "Working it out"
    static let importedTitle = "Is this you?"
    static let importedEmpty = "Apple Health had nothing to share"
    static let thatsMe = "That’s me"
    static let fixSomething = "Fix something"
    static let weightTitle = "What do you weigh?"
    static let bodyFatTitle = "And your body fat?"
    static let bodyFatUnknown = "I don’t know it"
    static let whyWeAsk = "Why we ask"
    static let changeNumbers = "Change my numbers"
    static let fat = "Fat"
    static let everythingElse = "Everything else"
    static let emailTitle = "Where can we reach you?"
    static let emailDetail = "For getting back in, and messages about your account."
    static let emailField = "Email"
    static let nameTitle = "What’s your name?"
    static let birthdayTitle = "When’s your birthday?"
    static let keptPrivate = "Private to your account."
    static let firstName = "First name"
    static let lastName = "Last name"
    static let birthday = "Birthday"
    static let birthdayDetail = "You need to be 16 or older."
    static let choose = "Choose"
    static let done = "Done"
    static let chartTitle = "Male or female chart?"
    static let chartDetail = "It sets your healthy range."
    static let skip = "Skip"
    static let heightTitle = "How tall are you?"
    static let photoTitle = "Start with a photo"
    static let takePhoto = "Take a photo"
    static let notNow = "Not now"
    static let photoNotSaved = "Your photo didn’t save"
    static let notSaved = "That didn’t save"
    static let checkConnection = "Check your connection, then try again."
    static let skipForNow = "Skip for now"
    static let whyReasons = [
        SetupReason(
            title: "Weight and body fat",
            detail: "Together they split you into fat and everything else."
        ),
        SetupReason(
            title: "FFMI",
            detail: "Your lean mass for your height, so muscle counts and height doesn’t."
        )
    ]

    static func step(_ index: Int, of count: Int) -> String { "Step \(index) of \(count)" }
}

enum SetupNoteTiming {
    static let pause = Duration.milliseconds(700)
}

struct SetupReason: Equatable, Identifiable {
    let title: String
    let detail: String

    var id: String { title }
}

/// One question, centered, with an optional gray line that says why it's asked.
struct SetupQuestion: View {
    let title: String
    var detail: String?
    var top = SetupLayout.questionTop

    var body: some View {
        VStack(spacing: HomeV2Tokens.Space.tight) {
            Text(title)
                .font(HomeV2Tokens.Editor.display(size: SetupLayout.questionSize, weight: .medium, relativeTo: .title))
                .kerning(-SetupLayout.questionSize * 0.02)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .padding(.top, top)
    }
}

/// What to change, right under the thing it is about.
struct SetupNote: View {
    let text: String

    var body: some View {
        Text(text)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
            .foregroundStyle(HomeV2Tokens.Colors.ink.opacity(SetupLayout.noteInk))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: SetupLayout.noteWidth)
            .accessibilityIdentifier("setup_note")
    }
}

struct SetupNumberModel: Equatable {
    var text: String
    var unit: String?
    var size = HomeV2Tokens.TypeSize.bigNumberBodyFat
    var unitRatio = HomeV2Tokens.TypeSize.bigNumberUnitRatio
    var ink: Color = HomeV2Tokens.Colors.ink
}

/// The big number. An empty entry shows a gray zero.
struct SetupBigNumber: View {
    let model: SetupNumberModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: HomeV2Tokens.Space.tight / 2) {
            Text(model.text.isEmpty ? "0" : model.text)
                .font(.custom(HomeV2Tokens.Editor.familyName, fixedSize: model.size).weight(.semibold))
                .kerning(-model.size * 0.03)
                .foregroundStyle(model.text.isEmpty ? HomeV2Tokens.Colors.tertiary : model.ink)
            if let unit = model.unit {
                Text(unit)
                    .font(.custom(HomeV2Tokens.Editor.familyName, fixedSize: model.size * model.unitRatio))
                    .foregroundStyle(HomeV2Tokens.Colors.tertiary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}

/// A number being typed: the big number, read out as one value that can be
/// nudged up and down with VoiceOver.
struct SetupNumberField: View {
    let model: SetupNumberModel
    let label: String
    let spokenValue: String
    let identifier: String
    let onAdjust: (Int) -> Void

    var body: some View {
        SetupBigNumber(model: model)
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .padding(.top, SetupLayout.numberTop)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(spokenValue)
            .accessibilityIdentifier(identifier)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: onAdjust(1)
                case .decrement: onAdjust(-1)
                @unknown default: break
                }
            }
    }
}

/// Two units side by side; the chosen one sits on a quiet pill.
struct SetupUnitPicker<Unit: Hashable>: View {
    struct Choice: Identifiable {
        let unit: Unit
        let title: String
        let spoken: String
        let identifier: String

        var id: String { identifier }
    }

    let choices: [Choice]
    let selection: Unit
    let onSelect: (Unit) -> Void

    var body: some View {
        HStack(spacing: HomeV2Tokens.Space.tight / 2) {
            ForEach(choices) { choice in
                Button {
                    onSelect(choice.unit)
                } label: {
                    label(choice, isSelected: choice.unit == selection)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(choice.spoken)
                .accessibilityAddTraits(choice.unit == selection ? [.isSelected] : [])
                .accessibilityIdentifier(choice.identifier)
            }
        }
        .frame(minWidth: SetupLayout.unitWidth)
        .fixedSize(horizontal: true, vertical: false)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func label(_ choice: Choice, isSelected: Bool) -> some View {
        Text(choice.title)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, weight: .medium, relativeTo: .footnote)
            .foregroundStyle(isSelected ? HomeV2Tokens.Colors.ink : HomeV2Tokens.Colors.secondary)
            .padding(.horizontal, HomeV2Tokens.Space.row)
            .frame(maxWidth: .infinity, minHeight: SetupLayout.unitHeight)
            .background {
                if isSelected {
                    Capsule().fill(HomeV2Tokens.Colors.floating)
                }
            }
            .frame(minHeight: JovieTokens.minimumHitTarget)
            .contentShape(Rectangle())
    }
}

/// One line to type into, on a quiet filled shape with no drawn border.
struct SetupTextField: View {
    let placeholder: String
    @Binding var text: String
    let identifier: String

    var body: some View {
        TextField(
            placeholder, text: $text,
            prompt: Text(placeholder).foregroundStyle(HomeV2Tokens.Colors.tertiary)
        )
        .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
        .foregroundStyle(HomeV2Tokens.Colors.ink)
        .tint(HomeV2Tokens.Colors.ink)
        .padding(.horizontal, HomeV2Tokens.Space.row)
        .frame(minHeight: JovieTokens.minimumHitTarget)
        .background(HomeV2Tokens.Colors.composer, in: RoundedRectangle(cornerRadius: SetupLayout.fieldRadius))
        .accessibilityIdentifier(identifier)
    }
}

/// A choice that opens the next screen: a glyph, its words and a chevron.
/// Skipping isn't an answer, so it has no chevron.
struct SetupChoiceRow: View {
    let title: String
    var showsChevron = true
    var systemImage: String?
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: HomeV2Tokens.Space.row) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: HomeV2Tokens.TypeSize.lead, weight: .regular))
                        .foregroundStyle(HomeV2Tokens.Colors.secondary)
                        .frame(width: HomeV2Tokens.Space.margin)
                }
                Text(title)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: HomeV2Tokens.Space.tight)
                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: HomeV2Tokens.TypeSize.caption, weight: .regular))
                        .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                }
            }
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .frame(maxWidth: .infinity, minHeight: HomeV2Tokens.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
    }
}

/// One number that came in, with the day it was measured.
struct SetupValueRow: View {
    let title: String
    let value: String
    var unit: String?
    var date: Date?
    let identifier: String

    var body: some View {
        HStack(spacing: HomeV2Tokens.Space.row) {
            Text(title)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
            Spacer(minLength: HomeV2Tokens.Space.tight)
            HStack(alignment: .firstTextBaseline, spacing: HomeV2Tokens.Space.tight / 2) {
                Text(value)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: .semibold, relativeTo: .body)
                    .monospacedDigit()
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                if let unit {
                    Text(unit)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                        .foregroundStyle(HomeV2Tokens.Colors.secondary)
                }
            }
            if let date {
                HomeV2DateTile(date: date, style: Calendar.current.isDateInToday(date) ? .highlighted : .quiet)
            }
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .frame(minHeight: HomeV2Tokens.rowHeight)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}
