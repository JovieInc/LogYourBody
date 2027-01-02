//
// CheckInScreen.swift
// LogYourBody
//
import SwiftUI

struct CheckInTrendModel: Equatable {
    var model: HomeV2TrendLineModel
    var accent: Color
    var isDimmed: Bool
    var label: String
}

/// The chart under the number: the trend line, or the weekly dose bars.
enum CheckInChart: Equatable {
    case trend(CheckInTrendModel)
    case doses(bars: [CheckInDoseBar], axis: [String], summary: String)
}

/// What fills the lower half of the sheet.
enum CheckInLower: Equatable {
    case none
    case keypad(allowsDecimal: Bool)
    case sources(choices: [CheckInSourceChoice], selected: String?, dated: [String: Date])
    case calendar(month: CheckInCalendarMonth, selectedKey: String, loggedDays: Set<String>)
    case doseChips([CheckInDoseChip])
    case medicines(choices: [CheckInMedicineChoice], selected: String?)
}

/// Everything the Check-in sheet draws, as plain values. `AddEntrySheet`
/// builds it from its state; render tests build it for each drawn state.
struct CheckInScreenModel: Equatable {
    var tabs: [CheckInTab]
    var tab: CheckInTab
    var tabsEnabled = true
    var header: CheckInHeaderModel
    var heading: String?
    var number: CheckInNumberModel?
    var caption: CheckInCaptionModel?
    var chart: CheckInChart?
    var lower = CheckInLower.none
    var action: CheckInActionModel
    var contentIdentifier: String
}

/// The sheet's callbacks. Defaults do nothing, for previews and render tests.
struct CheckInActions {
    var close: () -> Void = {}
    var selectTab: (CheckInTab) -> Void = { _ in }
    var toggleCalendar: () -> Void = {}
    var press: (CheckInKey) -> Void = { _ in }
    var adjust: (Int) -> Void = { _ in }
    var toggleUnit: () -> Void = {}
    var tapCaption: () -> Void = {}
    var selectSource: (String?) -> Void = { _ in }
    var shiftMonth: (Int) -> Void = { _ in }
    var selectDay: (Date) -> Void = { _ in }
    var selectDose: (Double) -> Void = { _ in }
    var selectMedicine: (String) -> Void = { _ in }
    var primary: () -> Void = {}
    var quiet: () -> Void = {}
}

/// The approved Check-in sheet (LYB-433): header, tabs, the number with its
/// line and chart, then the keypad or a list, and the main button bottom right.
/// The body scrolls, so the largest text never cuts anything off.
struct CheckInScreen<Extra: View>: View {
    let model: CheckInScreenModel
    let actions: CheckInActions
    /// Render tests draw the whole page without the scroll view.
    var scrolls = true
    @ViewBuilder let extra: () -> Extra

    var body: some View {
        VStack(spacing: 0) {
            CheckInHeader(model: model.header, onClose: actions.close, onDate: actions.toggleCalendar)
            HomeV2Tabs(items: tabItems, selection: tabSelection)
                .disabled(!model.tabsEnabled)
            if scrolls {
                ScrollView {
                    content
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .accessibilityIdentifier(model.contentIdentifier)
            } else {
                content
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            CheckInActionBar(model: model.action, action: actions.primary, onQuiet: actions.quiet)
        }
        .background(HomeV2Tokens.Colors.canvas.ignoresSafeArea())
    }

    private var tabItems: [HomeV2Tabs<CheckInTab>.Item] {
        model.tabs.map { HomeV2Tabs<CheckInTab>.Item(id: $0, title: $0.title, identifier: $0.identifier) }
    }

    private var tabSelection: Binding<CheckInTab> {
        Binding(get: { model.tab }, set: { actions.selectTab($0) })
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let heading = model.heading {
                Text(heading)
                    .font(HomeV2Tokens.Editor.display(size: CheckInLayout.headingSize, weight: .semibold, relativeTo: .title))
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, HomeV2Tokens.Space.inset)
                    .padding(.top, HomeV2Tokens.Space.margin)
                    .padding(.bottom, HomeV2Tokens.Space.compact)
                    .accessibilityAddTraits(.isHeader)
            }
            if let number = model.number {
                CheckInBigNumber(
                    model: number,
                    onUnit: number.unitIdentifier == nil ? nil : actions.toggleUnit,
                    onAdjust: actions.adjust
                )
                .padding(.horizontal, HomeV2Tokens.Space.inset)
                .padding(.top, CheckInLayout.numberTop)
            }
            if let caption = model.caption {
                CheckInCaption(model: caption, onTap: actions.tapCaption)
                    .padding(.horizontal, HomeV2Tokens.Space.inset)
            }
            if let chart = model.chart {
                chartView(chart)
                    .padding(.top, HomeV2Tokens.Space.compact)
            }
            lower
                .padding(.top, HomeV2Tokens.Space.compact)
            extra()
        }
        .padding(.bottom, HomeV2Tokens.Space.compact)
    }

    @ViewBuilder private func chartView(_ chart: CheckInChart) -> some View {
        switch chart {
        case .trend(let trend):
            HomeV2TrendLine(
                model: trend.model,
                accent: trend.accent,
                height: CheckInLayout.chartHeight,
                showsAxis: false,
                isDimmed: trend.isDimmed,
                accessibilityLabel: trend.label
            )
        case let .doses(bars, axis, summary):
            CheckInDoseBars(bars: bars, axis: axis, summary: summary)
        }
    }

    @ViewBuilder private var lower: some View {
        switch model.lower {
        case .none:
            EmptyView()
        case .keypad(let allowsDecimal):
            CheckInKeypad(allowsDecimal: allowsDecimal, onPress: actions.press)
        case let .sources(choices, selected, dated):
            CheckInSourceList(choices: choices, selected: selected, datedRows: dated, onSelect: actions.selectSource)
        case let .calendar(month, selectedKey, loggedDays):
            CheckInCalendarView(
                month: month, selectedKey: selectedKey, loggedDays: loggedDays,
                onShift: actions.shiftMonth, onSelect: actions.selectDay
            )
        case .doseChips(let chips):
            CheckInDoseChips(chips: chips, onSelect: actions.selectDose)
        case let .medicines(choices, selected):
            CheckInMedicineList(choices: choices, selected: selected, onSelect: actions.selectMedicine)
        }
    }
}

extension CheckInScreen where Extra == EmptyView {
    init(model: CheckInScreenModel, actions: CheckInActions, scrolls: Bool = true) {
        self.init(model: model, actions: actions, scrolls: scrolls, extra: { EmptyView() })
    }
}
