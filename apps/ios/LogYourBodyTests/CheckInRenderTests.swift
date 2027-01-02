//
// CheckInRenderTests.swift
// LogYourBodyTests
//
import SwiftUI
import XCTest
@testable import LogYourBody

/// Renders every drawn Check-in state (LYB-433) on the 393 x 852 page at
/// normal and largest accessibility text. Images are attached to the xcresult
/// for review; there is no pixel-golden dependency.
@MainActor
final class CheckInRenderTests: XCTestCase {
    private let size = CGSize(width: 393, height: 852)

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private var now: Date {
        calendar.date(from: DateComponents(year: 2_026, month: 12, day: 23, hour: 9, minute: 41))!
    }

    private var dec16: Date {
        calendar.date(from: DateComponents(year: 2_026, month: 12, day: 16, hour: 9, minute: 41))!
    }

    private func trend(_ values: [Double]) -> HomeV2TrendLineModel {
        let readings = values.enumerated().map { index, value in
            HomeV2TrendReading(date: calendar.date(byAdding: .day, value: (index - values.count + 1) * 3, to: now)!, value: value)
        }
        return HomeV2TrendLineModel.prepare(readings: readings, now: now, calendar: calendar, locale: Locale(identifier: "en_US"))
    }

    private var weightTrend: HomeV2TrendLineModel {
        trend([185.2, 185.0, 185.1, 184.2, 183.9, 184.0, 183.1, 182.6, 182.7, 181.8, 181.3, 181.0])
    }

    private var bodyFatTrend: HomeV2TrendLineModel {
        trend([17.0, 17.1, 16.8, 16.6, 16.7, 16.4, 16.2, 16.25, 16.0, 15.9, 15.8])
    }

    private func header(_ date: Date) -> CheckInHeaderModel {
        CheckInHeaderModel(
            title: CheckInCopy.headerTitle(for: date, now: now, calendar: calendar),
            titleIdentifier: "home_v2_log_sheet",
            date: date,
            isToday: calendar.isDate(date, inSameDayAs: now),
            dateIdentifier: "home_v2_log_sheet_date",
            canClose: true
        )
    }

    private func number(_ text: String, unit: String, size: CGFloat, accent: Color, caret: Bool = true) -> CheckInNumberModel {
        CheckInNumberModel(
            text: text, placeholder: "0", unit: unit, size: size, accent: accent, showsCaret: caret,
            label: CheckInCopy.weightValue, identifier: "home_v2_log_sheet_value", spokenValue: text,
            unitIdentifier: unit == "lb" ? "home_v2_log_sheet_unit" : nil
        )
    }

    private func weightNumber(_ text: String, caret: Bool = true) -> CheckInNumberModel {
        number(text, unit: "lb", size: HomeV2Tokens.TypeSize.bigNumberWeight, accent: HomeV2Tokens.Metric.weight, caret: caret)
    }

    private func action(_ title: String, enabled: Bool = true) -> CheckInActionModel {
        CheckInActionModel(title: title, isEnabled: enabled, isBusy: false, identifier: "home_v2_log_sheet_save")
    }

    private func screen(
        tab: CheckInTab,
        date: Date? = nil,
        action: CheckInActionModel,
        build: (inout CheckInScreenModel) -> Void
    ) -> CheckInScreenModel {
        var model = CheckInScreenModel(
            tabs: CheckInTab.visible(includesGlp1: true),
            tab: tab,
            header: header(date ?? now),
            action: action,
            contentIdentifier: "home_v2_log_sheet_content"
        )
        build(&model)
        return model
    }

    private var weightState: CheckInScreenModel {
        screen(tab: .weight, action: action(CheckInCopy.save)) { model in
            model.number = weightNumber("181.0")
            model.caption = CheckInCaptionModel(text: "0.3 lb less than yesterday", identifier: "home_v2_log_sheet_caption")
            model.chart = .trend(CheckInTrendModel(
                model: weightTrend, accent: HomeV2Tokens.Metric.weight, isDimmed: false, label: CheckInCopy.weightTrend
            ))
            model.lower = .keypad(allowsDecimal: true)
        }
    }

    private func bodyFatState(sources: Bool) -> CheckInScreenModel {
        screen(tab: .bodyFat, action: action(CheckInCopy.save)) { model in
            model.number = number(
                "15.8", unit: "%", size: HomeV2Tokens.TypeSize.bigNumberBodyFat,
                accent: HomeV2Tokens.Metric.bodyFat, caret: !sources
            )
            let text = sources ? CheckInCopy.whereFrom : CheckInCopy.bodyFatSource(method: "bia_scale", isFromLastTime: true)
            model.caption = CheckInCaptionModel(
                text: text, identifier: "home_v2_body_fat_method", isButton: true,
                label: CheckInCopy.methodLabel, value: "Smart scale"
            )
            model.chart = .trend(CheckInTrendModel(
                model: bodyFatTrend, accent: HomeV2Tokens.Metric.bodyFat, isDimmed: false, label: CheckInCopy.bodyFatTrend
            ))
            let dexaDate = calendar.date(from: DateComponents(year: 2_026, month: 12, day: 15))!
            model.lower = sources
                ? .sources(
                    choices: CheckInSource.choices(selected: "bia_scale"), selected: "bia_scale", dated: ["dexa": dexaDate]
                )
                : .keypad(allowsDecimal: true)
        }
    }

    private var anotherDayState: CheckInScreenModel {
        let title = CheckInCopy.saveTitle(for: dec16, isRetry: false, now: now, calendar: calendar)
        return screen(tab: .weight, date: dec16, action: action(title)) { model in
            model.number = weightNumber("182.5")
            let logged: Set<String> = ["2026-12-01", "2026-12-02", "2026-12-04", "2026-12-07", "2026-12-15", "2026-12-23"]
            model.lower = .calendar(
                month: CheckInCalendarMonth.make(containing: dec16, now: now, calendar: calendar),
                selectedKey: "2026-12-16",
                loggedDays: logged
            )
        }
    }

    private var outOfRangeState: CheckInScreenModel {
        screen(tab: .weight, action: action(CheckInCopy.save, enabled: false)) { model in
            model.number = weightNumber("18.1")
            model.caption = CheckInCaptionModel(
                text: CheckInLimits.rangeMessage(tab: .weight, text: "18.1", unit: "lbs") ?? "",
                identifier: "home_v2_log_sheet_caption"
            )
            model.chart = .trend(CheckInTrendModel(
                model: weightTrend, accent: HomeV2Tokens.Metric.weight, isDimmed: true, label: CheckInCopy.weightTrend
            ))
            model.lower = .keypad(allowsDecimal: true)
        }
    }

    private var failedState: CheckInScreenModel {
        let title = CheckInCopy.saveTitle(for: now, isRetry: true, now: now, calendar: calendar)
        return screen(tab: .weight, action: action(title)) { model in
            model.number = weightNumber("181.0", caret: false)
            model.caption = CheckInCaptionModel(text: CheckInCopy.notSaved, identifier: "home_v2_log_sheet_caption")
            model.chart = .trend(CheckInTrendModel(
                model: weightTrend, accent: HomeV2Tokens.Metric.weight, isDimmed: false, label: CheckInCopy.weightTrend
            ))
            model.lower = .keypad(allowsDecimal: true)
        }
    }

    private var doseState: CheckInScreenModel {
        screen(tab: .glp1, action: action(CheckInCopy.save)) { model in
            model.number = number(
                "2.4", unit: "mg", size: HomeV2Tokens.TypeSize.bigNumberWeight, accent: HomeV2Tokens.Metric.dose, caret: false
            )
            model.caption = CheckInCaptionModel(
                text: "Semaglutide, same as last week", identifier: "glp1_dose_caption", isButton: true
            )
            let amounts: [Double] = [1, 1, 1, 1.7, 1.7, 1.7, 1.7, 2.4]
            let points = amounts.enumerated().map { index, amount in
                let date = calendar.date(byAdding: .day, value: (index - amounts.count) * 7, to: now)!
                return CheckInDosePoint(date: date, amount: amount)
            }
            let bars = CheckInDosePolicy.bars(points: points, current: 2.4, now: now)
            model.chart = .doses(bars: bars, axis: CheckInDosePolicy.axisLabels(bars, now: now, calendar: calendar), summary: "")
            model.lower = .doseChips([0.25, 0.5, 1, 1.7, 2.4].map { dose in
                CheckInDoseChip(dose: dose, title: Glp1DoseHistoryFormatter.numberText(dose), isSelected: dose == 2.4)
            })
        }
    }

    private var medicineState: CheckInScreenModel {
        screen(tab: .glp1, action: action(CheckInCopy.next)) { model in
            model.heading = CheckInCopy.whichMedicine
            model.lower = .medicines(choices: CheckInMedicineChoice.all, selected: CheckInMedicineChoice.all[0].id)
        }
    }

    private var photosState: CheckInScreenModel {
        var choose = action(CheckInCopy.takePhoto)
        choose.quiet = .init(title: CheckInCopy.pickPhotos, identifier: "check_in_pick_photos")
        return screen(tab: .photos, action: choose) { _ in }
    }

    func testEveryDrawnStateRendersAtNormalAndLargestText() throws {
        let states: [(String, CheckInScreenModel)] = [
            ("log-weight", weightState),
            ("log-bf", bodyFatState(sources: false)),
            ("log-src", bodyFatState(sources: true)),
            ("log-day", anotherDayState),
            ("log-error", outOfRangeState),
            ("log-fail", failedState),
            ("glp", doseState),
            ("glp-med", medicineState),
            ("photos", photosState)
        ]
        for (name, model) in states {
            for dynamicType in [DynamicTypeSize.large, .accessibility5] {
                let image = try renderFitting(
                    CheckInScreen(model: model, actions: CheckInActions(), scrolls: false), dynamicType: dynamicType
                )
                XCTAssertEqual(image.size.width, size.width, accuracy: 1, name)
                if dynamicType == .large {
                    XCTAssertLessThanOrEqual(image.size.height, size.height, "\(name) fits the page at normal text")
                } else {
                    XCTAssertGreaterThan(image.size.height, 0, name)
                }
                let attachment = XCTAttachment(image: image)
                attachment.name = "checkin-\(name)-\(dynamicType)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }

    func testCheckInPartsKeepTheApprovedSizesAtNormalText() throws {
        let headerImage = try renderFitting(CheckInHeader(model: header(now), onClose: {}, onDate: {}))
        XCTAssertEqual(headerImage.size.height, HomeV2Tokens.Header.height, accuracy: 1)
        let keypad = try renderFitting(CheckInKeypad(onPress: { _ in }))
        XCTAssertEqual(keypad.size.height, CheckInLayout.keyHeight * 4, accuracy: 1)
        let sources = try renderFitting(CheckInSourceList(
            choices: CheckInSource.choices(selected: "dexa"), selected: "dexa", datedRows: [:], onSelect: { _ in }
        ))
        XCTAssertEqual(sources.size.height, HomeV2Tokens.rowHeight * 5, accuracy: 1)
        XCTAssertEqual(CheckInLayout.actionBottom, 4, accuracy: 0.5)
    }

    func testCheckInPartsRenderAtLargestText() throws {
        let parts: [(String, AnyView)] = [
            ("calendar", AnyView(CheckInCalendarView(
                month: CheckInCalendarMonth.make(containing: dec16, now: now, calendar: calendar),
                selectedKey: "2026-12-16", loggedDays: ["2026-12-15"], onShift: { _ in }, onSelect: { _ in }
            ))),
            ("medicines", AnyView(CheckInMedicineList(choices: CheckInMedicineChoice.all, selected: nil, onSelect: { _ in }))),
            ("bars", AnyView(CheckInDoseBars(bars: [], axis: [], summary: ""))),
            ("action", AnyView(CheckInActionBar(model: action(CheckInCopy.tryAgain), action: {})))
        ]
        for (name, part) in parts {
            let image = try renderFitting(part, dynamicType: .accessibility5)
            XCTAssertGreaterThan(image.size.height, 0, name)
            let attachment = XCTAttachment(image: image)
            attachment.name = "checkin-part-\(name)-ax5"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    func testEqualCellsAskForTheWidestCellTimesTheCount() throws {
        let row = HomeV2EqualCells {
            Color.clear.frame(width: 10, height: 20)
            Color.clear.frame(width: 30, height: 20)
            Color.clear.frame(width: 20, height: 20)
        }
        XCTAssertEqual(try idealWidth(row, dynamicType: .large), 90, accuracy: 0.5,
                       "A label wider than its share makes ViewThatFits use the scrolling row")
    }

    func testCheckInTabLabelsNeverTruncate() throws {
        let titles = CheckInTab.visible(includesGlp1: true).map(\.title)
        let inner = size.width - HomeV2Tokens.Space.inset * 2
        for dynamicType in [DynamicTypeSize.large, .accessibility5] {
            let widths = try titles.map { title in
                try self.idealWidth(HomeV2TabLabel(title: title, isSelected: true), dynamicType: dynamicType)
            }
            let widest = try XCTUnwrap(widths.max())
            let tabs = HomeV2Tabs(
                items: CheckInTab.visible(includesGlp1: true).map { .init(id: $0, title: $0.title, identifier: $0.identifier) },
                selection: .constant(CheckInTab.weight)
            )
            if dynamicType == .large {
                XCTAssertLessThanOrEqual(widest * CGFloat(titles.count), inner, "Every label fits its equal cell")
            } else {
                XCTAssertGreaterThan(widest * CGFloat(titles.count), inner, "Equal cells would cut labels, so the tabs scroll")
                XCTAssertGreaterThanOrEqual(
                    try idealWidth(tabs, dynamicType: dynamicType), widths.reduce(0, +),
                    "The tabs ask for every full label"
                )
            }
            let image = try renderFitting(tabs, dynamicType: dynamicType)
            XCTAssertEqual(image.size.width, size.width, accuracy: 1)
            let attachment = XCTAttachment(image: image)
            attachment.name = "checkin-tabs-\(dynamicType)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    private func idealWidth<V: View>(_ view: V, dynamicType: DynamicTypeSize) throws -> CGFloat {
        let renderer = ImageRenderer(content: view
            .fixedSize()
            .environment(\.dynamicTypeSize, dynamicType)
            .transaction { $0.disablesAnimations = true })
        renderer.scale = 1
        return try XCTUnwrap(renderer.uiImage).size.width
    }

    private func renderFitting<V: View>(_ view: V, dynamicType: DynamicTypeSize = .large) throws -> UIImage {
        let content = view
            .frame(width: size.width)
            .fixedSize(horizontal: false, vertical: true)
            .background(HomeV2Tokens.Colors.canvas)
            .environment(\.dynamicTypeSize, dynamicType)
            .environment(\.colorScheme, .dark)
            .transaction { $0.disablesAnimations = true }
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        return try XCTUnwrap(renderer.uiImage)
    }
}
