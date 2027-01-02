//
// HomeV2YouRows.swift
// LogYourBody
//
import SwiftUI

enum HomeV2YouLayout {
    /// Rows are 48 high in the drawing and grow with the text.
    static let rowHeight: CGFloat = max(48, JovieTokens.minimumHitTarget)
    static let photo: CGFloat = 64
    static let nameSize: CGFloat = 28
    static let sectionTop: CGFloat = 28
    static let detailRowHeight: CGFloat = 62
    static let scanRowHeight: CGFloat = 56
    static let headlineWidth: CGFloat = 320
    static let savingRing: CGFloat = 2
}

/// A section name: 14 point, third gray.
struct HomeV2YouSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
            .foregroundStyle(HomeV2Tokens.Colors.tertiary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .padding(.top, HomeV2YouLayout.sectionTop)
            .padding(.bottom, HomeV2Tokens.Space.tight / 2)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A row's value: strong for the person's own facts, quiet for app state.
struct HomeV2YouValue: View {
    let text: String
    var isStrong = false

    var body: some View {
        Text(text)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: isStrong ? .semibold : .regular, relativeTo: .body)
            .monospacedDigit()
            .foregroundStyle(isStrong ? HomeV2Tokens.Colors.ink : HomeV2Tokens.Colors.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The line under a row while its change is only on this iPhone, or not saved.
struct HomeV2YouNoteLine: View {
    let note: HomeV2YouRowNote

    var body: some View {
        Text(note.text)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
            .foregroundStyle(HomeV2Tokens.Colors.tertiary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One row: title on the left, value and chevron on the right. When the row
/// does not fit, the value moves under the title instead of being cut off.
struct HomeV2YouRowContent<Trailing: View>: View {
    let title: String
    var note: HomeV2YouRowNote?
    var showsChevron = false
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: HomeV2Tokens.Space.row) {
                    titleText
                    Spacer(minLength: HomeV2Tokens.Space.tight)
                    trailing()
                    chevron
                }
                HStack(spacing: HomeV2Tokens.Space.row) {
                    VStack(alignment: .leading, spacing: 2) {
                        titleText
                        trailing()
                    }
                    Spacer(minLength: 0)
                    chevron
                }
            }
            if let note {
                HomeV2YouNoteLine(note: note)
            }
        }
        .padding(.vertical, HomeV2Tokens.Space.tight / 2)
        .frame(maxWidth: .infinity, minHeight: HomeV2YouLayout.rowHeight, alignment: .leading)
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .contentShape(Rectangle())
    }

    private var titleText: some View {
        Text(title)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
            .foregroundStyle(HomeV2Tokens.Colors.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var chevron: some View {
        if showsChevron {
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(HomeV2Tokens.Colors.quiet)
                .accessibilityHidden(true)
        }
    }
}

/// A row that does something on tap: one VoiceOver element, title and value.
struct HomeV2YouButtonRow<Trailing: View>: View {
    let row: HomeV2YouRow
    var spokenValue: String?
    var note: HomeV2YouRowNote?
    let action: () -> Void
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        Button(action: action) {
            HomeV2YouRowContent(title: row.title, note: note, showsChevron: row.showsChevron, trailing: trailing)
        }
        .buttonStyle(.plain)
        .homeV2YouRowAccessibility(title: row.title, value: spokenValue, note: note)
        .accessibilityIdentifier(row.identifier)
    }
}

/// A row that opens a page in the You page's navigation stack.
struct HomeV2YouLinkRow<Trailing: View>: View {
    let row: HomeV2YouRow
    let route: HomeV2YouRoute
    var spokenValue: String?
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        NavigationLink(value: route) {
            HomeV2YouRowContent(title: row.title, showsChevron: row.showsChevron, trailing: trailing)
        }
        .buttonStyle(.plain)
        .homeV2YouRowAccessibility(title: row.title, value: spokenValue, note: nil)
        .accessibilityIdentifier(row.identifier)
    }
}

/// A real switch with the row's title as its label.
struct HomeV2YouToggleRow: View {
    let row: HomeV2YouRow
    @Binding var isOn: Bool
    var note: HomeV2YouRowNote?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: HomeV2Tokens.Space.row) {
                Button {
                    isOn.toggle()
                } label: {
                    Text(row.title)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                        .foregroundStyle(HomeV2Tokens.Colors.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
                HomeV2Switch(isOn: $isOn, label: row.title, identifier: row.identifier)
            }
            if let note {
                HomeV2YouNoteLine(note: note)
            }
        }
        .padding(.vertical, HomeV2Tokens.Space.tight / 2)
        .frame(maxWidth: .infinity, minHeight: HomeV2YouLayout.rowHeight, alignment: .leading)
        .padding(.horizontal, HomeV2Tokens.Space.inset)
    }
}

/// Units as two pills, "lb, ft" and "kg, cm". VoiceOver hears one control,
/// "Units, lb, ft", and switches it with a double tap or a swipe.
struct HomeV2YouUnitsRow: View {
    @Binding var system: MeasurementSystem

    var body: some View {
        HomeV2YouRowContent(title: HomeV2YouRow.units.title) {
            HStack(spacing: 2) {
                pill(.imperial)
                pill(.metric)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HomeV2YouRow.units.title)
        .accessibilityValue(HomeV2YouPolicy.unitsText(system))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Switches to \(HomeV2YouPolicy.unitsText(other))")
        .accessibilityAction { choose(other) }
        .accessibilityAdjustableAction { _ in choose(other) }
        .accessibilityIdentifier(HomeV2YouRow.units.identifier)
    }

    private var other: MeasurementSystem {
        system == .metric ? .imperial : .metric
    }

    private func choose(_ next: MeasurementSystem) {
        guard next != system else { return }
        HapticManager.shared.selection()
        system = next
    }

    private func pill(_ option: MeasurementSystem) -> some View {
        let isSelected = option == system
        return Button {
            choose(option)
        } label: {
            Text(HomeV2YouPolicy.unitsText(option))
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, weight: isSelected ? .medium : .regular,
                                  relativeTo: .subheadline)
                .foregroundStyle(isSelected ? HomeV2Tokens.Colors.ink : HomeV2Tokens.Colors.secondary)
                .fixedSize()
                .padding(.horizontal, HomeV2Tokens.Space.row)
                .frame(minHeight: JovieTokens.actionControlHeight)
                .background {
                    if isSelected {
                        Capsule().fill(HomeV2Tokens.Colors.composer)
                    }
                }
                .frame(minHeight: JovieTokens.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Weigh-in reminder: the time picker appears beside the switch when it is on.
/// The switch is labelled "Weigh-in reminder"; the time picker "Reminder time".
struct HomeV2YouReminderRow: View {
    @Binding var isOn: Bool
    @Binding var time: Date
    var detail: String?
    var note: HomeV2YouRowNote?
    /// Called only for a time the person picked: (previous, new).
    let onTimeChange: (Date, Date) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: HomeV2Tokens.Space.row) {
                    title
                    Spacer(minLength: HomeV2Tokens.Space.tight)
                    controls
                }
                VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight / 2) {
                    title
                    HStack(spacing: HomeV2Tokens.Space.row) {
                        controls
                    }
                }
            }
            if let detail {
                Text(detail)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                    .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let note {
                HomeV2YouNoteLine(note: note)
            }
        }
        .padding(.vertical, HomeV2Tokens.Space.tight / 2)
        .frame(maxWidth: .infinity, minHeight: HomeV2YouLayout.rowHeight, alignment: .leading)
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_v2_settings_reminders")
    }

    private var title: some View {
        Text(HomeV2YouRow.dailyWeighIn.title)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
            .foregroundStyle(HomeV2Tokens.Colors.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var controls: some View {
        if isOn {
            DatePicker("Reminder time", selection: pickedTime, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.compact)
                .tint(HomeV2Tokens.Colors.ink)
                .accessibilityIdentifier("settings_daily_weigh_in_reminder_time_picker")
        }
        HomeV2Switch(
            isOn: $isOn,
            label: HomeV2YouRow.dailyWeighIn.title,
            identifier: HomeV2YouRow.dailyWeighIn.identifier,
            accessibilityValue: isOn ? "On, \(time.formatted(date: .omitted, time: .shortened))" : "Off"
        )
    }

    private var pickedTime: Binding<Date> {
        Binding(
            get: { time },
            set: { newValue in
                let previous = time
                time = newValue
                onTimeChange(previous, newValue)
            }
        )
    }
}

/// The person's photo, 64 round. While a new one saves it dims inside a ring.
struct HomeV2YouAvatar: View {
    let url: URL?
    let initials: String
    var isUploading = false

    var body: some View {
        ZStack {
            Group {
                if let url {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        placeholder
                    }
                } else {
                    placeholder
                }
            }
            .clipShape(Circle())
            .opacity(isUploading ? 0.4 : 1)
            if isUploading {
                HomeV2YouSavingRing()
            }
        }
        .frame(width: HomeV2YouLayout.photo, height: HomeV2YouLayout.photo)
        .contentShape(Circle())
    }

    private var placeholder: some View {
        Text(initials)
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(HomeV2Tokens.Colors.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(HomeV2Tokens.Colors.composer)
    }
}

/// Most of a circle, going round while something saves. It stands still under
/// Reduce Motion.
struct HomeV2YouSavingRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isTurning = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.6)
            .stroke(HomeV2Tokens.Colors.ink, style: StrokeStyle(lineWidth: HomeV2YouLayout.savingRing, lineCap: .round))
            .padding(HomeV2YouLayout.savingRing / 2)
            .rotationEffect(.degrees(isTurning ? 270 : -90))
            .animation(reduceMotion ? nil : .linear(duration: 1.1).repeatForever(autoreverses: false), value: isTurning)
            .onAppear { isTurning = !reduceMotion }
            .accessibilityHidden(true)
    }
}

extension View {
    /// A button row is already one element; this names it: the title is the
    /// label, the value and any note the value.
    func homeV2YouRowAccessibility(title: String, value: String?, note: HomeV2YouRowNote?) -> some View {
        let parts = [value, note?.text].compactMap { $0 }.filter { !$0.isEmpty }
        return accessibilityLabel(title)
            .accessibilityValue(parts.joined(separator: ". "))
    }
}
