//
// CheckInPanels.swift
// LogYourBody
//
import SwiftUI

/// "Where did it come from?": every body fat source as its own 52 point row.
struct CheckInSourceList: View {
    let choices: [CheckInSourceChoice]
    let selected: String?
    let datedRows: [String: Date]
    let onSelect: (String?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(choices) { choice in
                let isSelected = choice.value == selected
                Button {
                    onSelect(choice.value)
                } label: {
                    HStack(spacing: HomeV2Tokens.Space.row) {
                        Text(choice.title)
                            .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                            .foregroundStyle(HomeV2Tokens.Colors.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        trailing(choice, isSelected: isSelected)
                    }
                    .frame(minHeight: HomeV2Tokens.rowHeight)
                    .padding(.horizontal, HomeV2Tokens.Space.inset)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                .accessibilityIdentifier(choice.identifier)
            }
        }
    }

    @ViewBuilder private func trailing(_ choice: CheckInSourceChoice, isSelected: Bool) -> some View {
        if isSelected {
            Image(systemName: "checkmark")
                .font(.system(size: HomeV2Tokens.TypeSize.title, weight: .medium))
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .accessibilityHidden(true)
        } else if let value = choice.value, let date = datedRows[value] {
            HomeV2DateTile(date: date)
        }
    }
}

/// Another day: a month with a dot under each logged day. Future days are
/// shown but cannot be chosen.
struct CheckInCalendarView: View {
    let month: CheckInCalendarMonth
    let selectedKey: String
    let loggedDays: Set<String>
    let onShift: (Int) -> Void
    let onSelect: (Date) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight) {
            HStack(spacing: 0) {
                Text(month.title)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, weight: .medium, relativeTo: .headline)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: HomeV2Tokens.Space.tight)
                chevron("chevron.left", label: CheckInCopy.previousMonth, identifier: "checkin_calendar_previous") {
                    onShift(-1)
                }
                chevron("chevron.right", label: CheckInCopy.nextMonth, identifier: "checkin_calendar_next") {
                    onShift(1)
                }
                .disabled(!month.canGoForward)
                .opacity(month.canGoForward ? 1 : 0.35)
            }
            .padding(.leading, HomeV2Tokens.Space.inset)
            .padding(.trailing, HomeV2Tokens.Space.inset - HomeV2Tokens.Header.iconInset)
            if CheckInLayout.usesStackedCalendar(dynamicTypeSize) {
                stackedDays
            } else {
                monthGrid
            }
        }
    }

    private var monthGrid: some View {
        LazyVGrid(columns: Self.columns, spacing: 0) {
            ForEach(month.weekdaySymbols.indices, id: \.self) { index in
                Text(month.weekdaySymbols[index])
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.small, relativeTo: .caption)
                    .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                    .frame(minHeight: JovieTokens.actionControlHeight)
                    .accessibilityHidden(true)
            }
            ForEach(0..<month.leadingBlanks, id: \.self) { _ in
                Color.clear.frame(height: CheckInLayout.calendarCell)
            }
            ForEach(month.days) { day in
                dayCell(day)
            }
        }
        .padding(.horizontal, HomeV2Tokens.Space.compact)
    }

    private var stackedDays: some View {
        VStack(spacing: 0) {
            ForEach(month.days) { day in
                stackedDay(day)
            }
        }
    }

    private func stackedDay(_ day: CheckInCalendarMonth.Day) -> some View {
        let isSelected = day.key == selectedKey
        let isLogged = loggedDays.contains(day.key)
        return Button {
            onSelect(day.date)
        } label: {
            HStack(spacing: HomeV2Tokens.Space.row) {
                Text(day.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                    .foregroundStyle(dayInk(day, isSelected: isSelected))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isLogged {
                    Circle()
                        .fill(isSelected ? HomeV2Tokens.Colors.ctaInk : HomeV2Tokens.Colors.secondary)
                        .frame(width: CheckInLayout.loggedDot, height: CheckInLayout.loggedDot)
                }
            }
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .frame(minHeight: JovieTokens.minimumHitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(day.isFuture)
        .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityValue(isLogged ? CheckInCopy.logged : "")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("checkin_day_\(day.number)")
    }

    private func chevron(_ symbol: String, label: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: HomeV2Tokens.TypeSize.title, weight: .regular))
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    private func dayCell(_ day: CheckInCalendarMonth.Day) -> some View {
        let isSelected = day.key == selectedKey
        let isLogged = loggedDays.contains(day.key)
        return Button {
            onSelect(day.date)
        } label: {
            VStack(spacing: 2) {
                Text(String(day.number))
                    .scaledSystemFont(
                        size: HomeV2Tokens.TypeSize.title, weight: isSelected ? .semibold : .regular, relativeTo: .body
                    )
                    .monospacedDigit()
                    .foregroundStyle(dayInk(day, isSelected: isSelected))
                    .frame(minWidth: JovieTokens.actionControlHeight + 4, minHeight: JovieTokens.actionControlHeight + 4)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: HomeV2Tokens.DateTile.radius, style: .continuous)
                                .fill(HomeV2Tokens.Colors.ctaFill)
                        }
                    }
                Circle()
                    .fill(isLogged && !isSelected ? HomeV2Tokens.Colors.secondary : Color.clear)
                    .frame(width: CheckInLayout.loggedDot, height: CheckInLayout.loggedDot)
            }
            .frame(maxWidth: .infinity, minHeight: CheckInLayout.calendarCell)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(day.isFuture)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityValue(isLogged ? CheckInCopy.logged : "")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("checkin_day_\(day.number)")
    }

    private func dayInk(_ day: CheckInCalendarMonth.Day, isSelected: Bool) -> Color {
        if isSelected { return HomeV2Tokens.Colors.ctaInk }
        return day.isFuture ? HomeV2Tokens.Colors.tertiary.opacity(0.6) : HomeV2Tokens.Colors.ink
    }
}

/// Weekly doses as bars in the dose color: the dose being logged is bright,
/// earlier doses dimmed.
struct CheckInDoseBars: View {
    let bars: [CheckInDoseBar]
    let axis: [String]
    let summary: String

    var body: some View {
        VStack(spacing: HomeV2Tokens.Space.tight) {
            HStack(alignment: .bottom, spacing: CheckInLayout.doseBarSpacing) {
                ForEach(bars) { bar in
                    RoundedRectangle(cornerRadius: CheckInLayout.doseBarRadius, style: .continuous)
                        .fill(HomeV2Tokens.Metric.dose.opacity(bar.isCurrent ? 1 : CheckInLayout.dimmedDose))
                        .frame(maxWidth: .infinity)
                        .frame(height: max(CheckInLayout.doseBarRadius, CheckInLayout.doseBarsHeight * bar.fraction))
                }
            }
            .frame(height: CheckInLayout.doseBarsHeight, alignment: .bottom)
            // Every date when each fits its equal share, else the first and last.
            ViewThatFits(in: .horizontal) {
                HomeV2EqualCells {
                    ForEach(axis.indices, id: \.self) { index in
                        axisLabel(axis[index], alignment: axisAlignment(index))
                    }
                }
                HStack(spacing: HomeV2Tokens.Space.tight) {
                    if let first = axis.first {
                        axisLabel(first, alignment: .leading)
                    }
                    if axis.count > 1, let last = axis.last {
                        axisLabel(last, alignment: .trailing)
                    }
                }
            }
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.small, relativeTo: .caption)
            .foregroundStyle(HomeV2Tokens.Colors.tertiary)
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CheckInCopy.doseHistory)
        .accessibilityValue(summary)
    }

    private func axisLabel(_ text: String, alignment: Alignment) -> some View {
        Text(text)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: alignment)
    }

    private func axisAlignment(_ index: Int) -> Alignment {
        if index == 0 { return .leading }
        if index == axis.count - 1 { return .trailing }
        return .center
    }
}

/// One dose chip.
struct CheckInDoseChip: Equatable, Identifiable {
    let dose: Double
    let title: String
    let isSelected: Bool

    var id: String { title }
    var identifier: String { "checkin_dose_\(title)" }
}

/// The person's doses as text chips in equal cells; the chosen one sits on a
/// pill. When a chip cannot fit its equal cell the chips scroll at full width.
struct CheckInDoseChips: View {
    let chips: [CheckInDoseChip]
    let onSelect: (Double) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HomeV2EqualCells {
                ForEach(chips) { chip in
                    chipButton(chip)
                }
            }
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(chips) { chip in
                        chipButton(chip).fixedSize()
                    }
                }
                .padding(.horizontal, HomeV2Tokens.Space.inset)
            }
        }
    }

    private func chipButton(_ chip: CheckInDoseChip) -> some View {
        Button {
            onSelect(chip.dose)
        } label: {
            Text(chip.title)
                .scaledSystemFont(
                    size: HomeV2Tokens.TypeSize.body,
                    weight: chip.isSelected ? .medium : .regular,
                    relativeTo: .subheadline
                )
                .monospacedDigit()
                .foregroundStyle(chip.isSelected ? HomeV2Tokens.Colors.ink : HomeV2Tokens.Colors.secondary)
                .lineLimit(1)
                .padding(.horizontal, HomeV2Tokens.Space.compact)
                .frame(maxWidth: .infinity, minHeight: JovieTokens.actionControlHeight)
                .background {
                    if chip.isSelected {
                        Capsule().fill(HomeV2Tokens.Colors.composer)
                    }
                }
                .frame(minHeight: JovieTokens.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chip.isSelected ? [.isSelected] : [])
        .accessibilityIdentifier(chip.identifier)
    }
}

/// "Which one do you take?": the common medicines by generic name.
struct CheckInMedicineList: View {
    let choices: [CheckInMedicineChoice]
    let selected: String?
    let onSelect: (String) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 0) {
            ForEach(choices) { choice in
                row(title: choice.title, detail: choice.schedule, id: choice.id, identifier: choice.identifier)
            }
            row(
                title: CheckInCopy.somethingElse, detail: nil, id: CheckInMedicineChoice.somethingElseIdentifier,
                identifier: CheckInMedicineChoice.somethingElseIdentifier
            )
        }
    }

    private func row(title: String, detail: String?, id: String, identifier: String) -> some View {
        let isSelected = selected == id
        return Button {
            onSelect(id)
        } label: {
            HStack(spacing: HomeV2Tokens.Space.row) {
                // At accessibility sizes the schedule moves under the name.
                let text = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(spacing: HomeV2Tokens.Space.row))
                text {
                    Text(title)
                        .foregroundStyle(HomeV2Tokens.Colors.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let detail {
                        Text(detail)
                            .foregroundStyle(HomeV2Tokens.Colors.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Image(systemName: "checkmark")
                    .font(.system(size: HomeV2Tokens.TypeSize.title, weight: .medium))
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
            .frame(minHeight: HomeV2Tokens.rowHeight)
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier(identifier)
    }
}
