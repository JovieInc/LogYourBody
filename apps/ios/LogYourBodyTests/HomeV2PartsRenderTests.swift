//
// HomeV2PartsRenderTests.swift
// LogYourBodyTests
//
import SwiftUI
import XCTest
@testable import LogYourBody

/// Renders each shared Today and Check-in part at normal and largest
/// accessibility text, on the page width from the drawings. Images are attached
/// to the xcresult for review; there is no pixel-golden dependency.
@MainActor
final class HomeV2PartsRenderTests: XCTestCase {
    private let width: CGFloat = 393
    private let now = Date(timeIntervalSince1970: 1_798_070_400)

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private var trend: HomeV2TrendLineModel {
        let values: [Double] = [17.0, 17.1, 16.8, 16.6, 16.7, 16.4, 16.2, 16.25, 16.0, 15.9, 15.8]
        let readings = values.enumerated().map { index, value in
            HomeV2TrendReading(date: calendar.date(byAdding: .day, value: (index - values.count + 1) * 3, to: now)!, value: value)
        }
        return HomeV2TrendLineModel.prepare(
            readings: readings, now: now, calendar: calendar, locale: Locale(identifier: "en_US")
        )
    }

    func testSharedPartsRenderAtNormalAndLargestText() throws {
        let parts: [(String, AnyView)] = [
            ("header-today", AnyView(todayHeader)),
            ("header-checkin", AnyView(checkInHeader)),
            ("big-number", AnyView(bigNumbers)),
            ("trend", AnyView(trendLine)),
            ("rows", AnyView(rows)),
            ("tabs", AnyView(tabs)),
            ("buttons", AnyView(buttons)),
            ("composer", AnyView(ComposerHarness()))
        ]
        for (name, part) in parts {
            for size in [DynamicTypeSize.large, .accessibility5] {
                let image = try render(part, size: size)
                XCTAssertEqual(image.size.width, width, accuracy: 1, name)
                XCTAssertGreaterThan(image.size.height, 0, name)
                let attachment = XCTAttachment(image: image)
                attachment.name = "home-v2-part-\(name)-\(size)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }

    func testRowsKeepTheApprovedHeightAtNormalText() throws {
        let image = try render(AnyView(HomeV2MetricRow(title: "Weight", identifier: "row") {
            HomeV2RowValue(value: "181.0", unit: "lb", sparkline: self.trend)
        }), size: .large)
        XCTAssertEqual(image.size.height, HomeV2Tokens.rowHeight, accuracy: 1)
    }

    func testTheHeaderKeepsTheApprovedHeightAtNormalText() throws {
        let image = try render(AnyView(todayHeader), size: .large)
        XCTAssertEqual(image.size.height, HomeV2Tokens.Header.height, accuracy: 1)
    }

    /// With no drawer to dismiss (LYB-433), each page's Close is a full 44 point target.
    func testTheCloseControlKeepsAFullTouchTarget() throws {
        let image = try render(AnyView(
            HomeV2HeaderIconButton(systemImage: "xmark", label: "Close", identifier: "close") {}
        ), size: .large)
        XCTAssertEqual(image.size.height, JovieTokens.minimumHitTarget, accuracy: 1)
    }

    private var todayHeader: some View {
        HomeV2ScreenHeader {
            HomeV2ProfileButton(image: nil, initials: "AM", identifier: "profile") {}
        } trailing: {
            HomeV2HeaderStatusIcon(systemImage: "icloud.slash", label: "Offline", identifier: "offline")
            HomeV2HeaderIconButton(systemImage: "photo.on.rectangle", label: "Photos", identifier: "photos") {}
            HomeV2HeaderIconButton(systemImage: "calendar", label: "Entries", identifier: "calendar") {}
        }
    }

    private var checkInHeader: some View {
        HomeV2ScreenHeader(title: "Today") {
            HomeV2HeaderIconButton(systemImage: "xmark", label: "Close", identifier: "close") {}
        } trailing: {
            HomeV2DateTile(date: self.now, style: .highlighted, calendar: self.calendar)
        }
    }

    private var bigNumbers: some View {
        VStack(alignment: .leading) {
            HomeV2PageTitle(text: "Today")
            HomeV2BigNumber(value: "15.8", unit: "%", spokenValue: "15.8 percent")
            HomeV2BigNumber(value: "181.0", unit: "lb", size: HomeV2Tokens.TypeSize.bigNumberWeight)
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
    }

    private var trendLine: some View {
        VStack(spacing: HomeV2Tokens.Space.margin) {
            HomeV2TrendLine(model: trend, accent: HomeV2Tokens.Metric.bodyFat, accessibilityLabel: "Body fat trend")
            HomeV2TrendLine(model: trend, accent: HomeV2Tokens.Metric.weight, isDimmed: true, accessibilityLabel: "Weight trend")
        }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            HomeV2MetricRow(title: "Weight", identifier: "weight", action: {}, trailing: {
                HomeV2RowValue(value: "181.0", unit: "lb", sparkline: self.trend)
            })
            HomeV2MetricRow(title: "Goal", identifier: "goal") {
                HStack(spacing: HomeV2Tokens.Space.row) {
                    HomeV2RowValue(value: "175", unit: "lb")
                    HomeV2DateTile(date: self.now, calendar: self.calendar)
                }
            }
            HomeV2MetricRow(title: "Body fat", identifier: "add") {
                Text("Add").foregroundStyle(HomeV2Tokens.Colors.secondary)
            }
        }
    }

    private var tabs: some View {
        HomeV2Tabs(
            items: [
                .init(id: 0, title: "Weight", identifier: "weight"),
                .init(id: 1, title: "Body fat", identifier: "bf"),
                .init(id: 2, title: "Photos", identifier: "photos"),
                .init(id: 3, title: "GLP-1", identifier: "glp")
            ],
            selection: .constant(0)
        )
    }

    private var buttons: some View {
        HStack {
            HomeV2SmallButton(title: "Save", identifier: "save") {}
            HomeV2SmallButton(title: "Undo", style: .quiet, size: .inComposer, identifier: "undo") {}
            HomeV2SmallButton(title: "Save", isEnabled: false, identifier: "disabled") {}
        }
    }

    private func render(_ view: AnyView, size: DynamicTypeSize) throws -> UIImage {
        let content = view
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
            .background(HomeV2Tokens.Colors.canvas)
            .environment(\.dynamicTypeSize, size)
            .environment(\.colorScheme, .dark)
            .transaction { $0.disablesAnimations = true }
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        return try XCTUnwrap(renderer.uiImage)
    }
}

private struct ComposerHarness: View {
    @State private var empty = ""
    @State private var typed = "181.0"
    @FocusState private var focus: Bool
    private let placeholder = "Ask, or type a number"

    var body: some View {
        VStack(spacing: HomeV2Tokens.Space.compact) {
            HomeV2Composer(text: $empty, placeholder: placeholder, focus: $focus, onPlus: {}, onMic: {}, onSubmit: {})
            HomeV2Composer(text: $typed, placeholder: placeholder, focus: $focus, onPlus: {}, onMic: {}, onSubmit: {}, prompt: {
                HomeV2ComposerPrompt(text: "Logs 181.0 lb for today", isQuiet: true, identifier: "prompt") {
                    EmptyView()
                }
            })
            HomeV2Composer(text: $empty, placeholder: placeholder, focus: $focus, onPlus: {}, onMic: {}, onSubmit: {}, prompt: {
                HomeV2ComposerPrompt(text: "Nothing from today yet", identifier: "ask") {
                    HomeV2SmallButton(title: "Log weight", size: .inComposer, identifier: "log") {}
                }
            })
        }
    }
}
