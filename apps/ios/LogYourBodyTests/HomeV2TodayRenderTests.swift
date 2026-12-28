//
// HomeV2TodayRenderTests.swift
// LogYourBodyTests
//
import SwiftUI
import XCTest
@testable import LogYourBody

/// Renders every drawn Today state at normal and largest accessibility text on
/// the 393 x 852 page from the drawings. Images are attached for review.
@MainActor
final class HomeV2TodayRenderTests: XCTestCase {
    private let size = CGSize(width: 393, height: 852)
    private let now = Date(timeIntervalSince1970: 1_798_070_400)

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ days: Int, minute: Int = 0) -> Date {
        calendar.date(byAdding: .minute, value: minute, to: calendar.date(byAdding: .day, value: days, to: now)!)!
    }

    private func sample(
        _ id: String, _ days: Int, kilograms: Double? = nil, bodyFat: Double? = nil,
        source: String = "Smart scale", photo: String? = nil
    ) -> HomeV2TodaySample {
        HomeV2TodaySample(
            id: id, date: date(days), kilograms: kilograms, bodyFat: bodyFat,
            bodyFatCaption: bodyFat == nil ? nil : "Entered by you", ffmi: bodyFat == nil ? nil : 21.9,
            source: source, isManual: source == "Typed by you", photoURL: photo
        )
    }

    private var history: [HomeV2TodaySample] {
        let weights = [84.6, 84.3, 84.4, 83.9, 83.5, 83.6, 83.0, 82.7, 82.5, 82.1]
        let bodyFat = [17.0, 16.9, 16.9, 16.6, 16.4, 16.5, 16.2, 16.0, 15.9, 15.8]
        return weights.indices.map { index in
            sample("h\(index)", (index - weights.count + 1) * 3, kilograms: weights[index], bodyFat: bodyFat[index])
        }
    }

    private var steps: [HomeV2TrendReading] {
        [6_200, 9_100, 7_400, 8_800, 8_412].enumerated().map { index, value in
            HomeV2TrendReading(date: date(index - 4), value: value)
        }
    }

    private func content(
        _ samples: [HomeV2TodaySample], stepsToday: Int? = 8_412, goal: Double? = nil
    ) -> HomeV2TodayContent {
        HomeV2TodayBuilder.build(HomeV2TodayInput(
            samples: samples, stepPoints: steps, stepsToday: stepsToday, system: .imperial,
            weightGoalKilograms: goal, now: now, calendar: calendar
        ))
    }

    private var states: [(String, HomeV2TodayContent, HomeV2SystemState?, String?)] {
        let today = content(history)
        let yesterday = content(history.map { sample in
            HomeV2TodaySample(id: sample.id, date: sample.date.addingTimeInterval(-86_400), kilograms: sample.kilograms,
                              bodyFat: sample.bodyFat, bodyFatCaption: sample.bodyFatCaption, ffmi: sample.ffmi,
                              source: sample.source, isManual: sample.isManual, photoURL: nil)
        }, stepsToday: nil)
        let weightOnly = content(history.map { sample in
            HomeV2TodaySample(id: sample.id, date: sample.date, kilograms: sample.kilograms, bodyFat: nil,
                              bodyFatCaption: nil, ffmi: nil, source: sample.source, isManual: false, photoURL: nil)
        })
        return [
            ("today-a", today, nil, nil),
            ("today-ask", yesterday, nil, nil),
            ("today-logged", today, nil, "Logged 181.0 lb for today"),
            ("today-photo", content(history + [sample("photo", -2, photo: "file:///missing.jpg")]), nil, nil),
            ("today-weight", weightOnly, nil, nil),
            ("today-goal", content(history, goal: 175 / HomeV2TodayPolicy.poundsPerKilogram), nil, nil),
            ("today-clash", content(history + [sample("typed", 0, kilograms: 83.28, source: "Typed by you")]), nil, nil),
            ("today-new", .empty, nil, nil),
            ("today-load", today, .loading, nil),
            ("today-off", today, .offline, nil),
            ("today-health", yesterday, .healthOff, nil)
        ]
    }

    func testEveryDrawnStateRendersAtNormalAndLargestText() throws {
        for (name, content, state, logged) in states {
            for textSize in [DynamicTypeSize.large, .accessibility5] {
                let view = HomeV2TodayView(
                    metrics: [], inputs: .init(fingerprint: HomeV2TodayFingerprint(metrics: [])),
                    systemState: state, loggedConfirmation: logged, preparedContent: content
                )
                let image = try render(AnyView(view.frame(width: size.width, height: size.height)), textSize: textSize)
                XCTAssertEqual(image.size.width, size.width, accuracy: 1, name)
                XCTAssertEqual(image.size.height, size.height, accuracy: 1, name)
                attach(image, "home-v2-\(name)-\(textSize)")
            }
        }
    }

    func testTheLoadedPageRendersAtItsNaturalHeight() throws {
        for (name, content, _, _) in states where !content.isBrandNew {
            for textSize in [DynamicTypeSize.large, .accessibility5] {
                let page = HomeV2TodayLoadedPage(
                    content: content, scrubIndex: .constant(name == "today-a" ? 2 : nil),
                    isAccessibilitySize: textSize.isAccessibilitySize
                )
                let image = try render(AnyView(page.fixedSize(horizontal: false, vertical: true)), textSize: textSize)
                XCTAssertGreaterThan(image.size.height, HomeV2Tokens.chartHeight, name)
                attach(image, "home-v2-page-\(name)-\(textSize)")
            }
        }
    }

    func testEveryComposerPromptRenders() throws {
        let typed = try XCTUnwrap(HomeV2TodayPolicy.logOffer(for: "181", system: .imperial))
        let clash = try XCTUnwrap(content(history + [sample("typed", 0, kilograms: 83.28, source: "Typed by you")]).clash)
        let prompts: [(String, HomeV2TodayPrompt)] = [
            ("ask", .nothingToday), ("typed", .offer(typed)), ("saved", .saved("Logged 181.0 lb for today")),
            ("failed", .failed(typed)), ("undo-failed", .undoFailed), ("share", .shareCard("Body fat")),
            ("clash", .clash), ("health", .healthOff), ("none", .none)
        ]
        for (name, prompt) in prompts {
            for textSize in [DynamicTypeSize.large, .accessibility5] {
                let image = try render(AnyView(PromptHarness(prompt: prompt, clash: clash)), textSize: textSize)
                XCTAssertGreaterThanOrEqual(image.size.height, HomeV2Tokens.Composer.height, name)
                attach(image, "home-v2-prompt-\(name)-\(textSize)")
            }
        }
    }

    func testTheHeaderKeepsItsHeightAndShowsTheOfflineCloud() throws {
        for offline in [false, true] {
            let header = HomeV2TodayHeader(
                avatarURL: nil, initials: "T", isOffline: offline, onProfile: {}, onPhotos: {}, onEntries: {}
            )
            let image = try render(AnyView(header), textSize: .large)
            XCTAssertEqual(image.size.height, HomeV2Tokens.Header.height, accuracy: 1)
            attach(image, "home-v2-header-offline-\(offline)")
        }
    }

    func testTheChartRendersWithAndWithoutADraggedDay() throws {
        let today = content(history)
        for index in [nil, 0, 4] as [Int?] {
            let chart = HomeV2TodayChart(
                model: today.chart, readings: today.chartReadings, accent: HomeV2Tokens.Metric.bodyFat,
                title: "Body fat", unit: "%", scrubIndex: .constant(index), onOpenDay: { _ in }
            )
            let image = try render(AnyView(chart), textSize: .large)
            XCTAssertGreaterThan(image.size.height, HomeV2Tokens.chartHeight)
            attach(image, "home-v2-chart-\(index.map(String.init) ?? "rest")")
        }
    }

    /// A small button never gives up its words: squeezed, it keeps its full width.
    func testSmallButtonsKeepTheirWholeLabelAtLargestText() {
        for title in [HomeV2TodayCopy.logWeight, HomeV2TodayCopy.turnOn, HomeV2TodayCopy.tryAgain,
                      HomeV2TodayCopy.undo, HomeV2TodayCopy.keep] {
            let button = HomeV2SmallButton(title: title, size: .inComposer, identifier: "b", action: {})
            let free = fit(AnyView(button), width: 2_000, textSize: .accessibility5)
            XCTAssertEqual(fit(AnyView(button), width: 60, textSize: .accessibility5).width, free.width, accuracy: 0.5, title)
            XCTAssertLessThan(free.width, size.width - HomeV2Tokens.Space.inset * 2, "\(title) fits on its own line")
        }
    }

    /// At the largest size the prompt stacks: its height holds the wrapped words and the button.
    func testComposerPromptsStackTheirButtonWhenTheRowDoesNotFit() throws {
        let cases: [(HomeV2TodayPrompt, String, String)] = [
            (.nothingToday, HomeV2TodayCopy.nothingToday, HomeV2TodayCopy.logWeight),
            (.healthOff, HomeV2TodayCopy.healthOff, HomeV2TodayCopy.turnOn),
            (.undoFailed, HomeV2TodayCopy.undoFailed, HomeV2TodayCopy.tryAgain),
            (.shareCard("Body fat"), HomeV2TodayCopy.makeCard(of: "Body fat"), HomeV2TodayCopy.share)
        ]
        let clash = try XCTUnwrap(content(history + [sample("typed", 0, kilograms: 83.28, source: "Typed by you")]).clash)
        let wordsWidth = size.width - HomeV2Tokens.Composer.sideInset * 2 - HomeV2Tokens.Space.inset - HomeV2Tokens.Space.tight
        for (prompt, words, title) in cases {
            let row = fit(AnyView(HomeV2TodayComposerPrompt(prompt: prompt, clash: clash)), width: size.width -
                HomeV2Tokens.Composer.sideInset * 2, textSize: .accessibility5)
            let text = fit(AnyView(Text(words).scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)),
                           width: wordsWidth, textSize: .accessibility5)
            let button = fit(AnyView(HomeV2SmallButton(title: title, size: .inComposer, identifier: "b", action: {})),
                             width: 2_000, textSize: .accessibility5)
            XCTAssertGreaterThanOrEqual(row.height + 1, text.height + button.height, words)
        }
    }

    /// Each clash reading stacks its value, source and Keep at the largest size.
    func testClashReadingsStackWithoutOverlapAtLargestText() throws {
        let clash = try XCTUnwrap(content(history + [sample("typed", 0, kilograms: 83.28, source: "Typed by you")]).clash)
        let card = fit(AnyView(HomeV2TodayClashCard(clash: clash, onKeep: { _ in })),
                       width: size.width, textSize: .accessibility5)
        let value = fit(AnyView(Text("183.6 lb").scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)),
                        width: 2_000, textSize: .accessibility5)
        let button = fit(AnyView(HomeV2SmallButton(title: HomeV2TodayCopy.keep, size: .inComposer, identifier: "b", action: {})),
                         width: 2_000, textSize: .accessibility5)
        let title = fit(AnyView(Text(clash.title).scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)),
                        width: size.width - HomeV2Tokens.Space.inset - HomeV2Tokens.Space.tight, textSize: .accessibility5)
        XCTAssertEqual(clash.options.count, 2)
        XCTAssertGreaterThanOrEqual(card.height + 1, title.height + CGFloat(clash.options.count) * (value.height + button.height))
        XCTAssertLessThanOrEqual(card.width, size.width + 0.5)
    }

    private func fit(_ view: AnyView, width: CGFloat, textSize: DynamicTypeSize) -> CGSize {
        let host = UIHostingController(rootView: AnyView(view.environment(\.dynamicTypeSize, textSize)))
        return host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
    }

    private func attach(_ image: UIImage, _ name: String) {
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func render(_ view: AnyView, textSize: DynamicTypeSize) throws -> UIImage {
        let content = view
            .frame(width: size.width)
            .fixedSize(horizontal: false, vertical: true)
            .background(HomeV2Tokens.Colors.canvas)
            .environment(\.dynamicTypeSize, textSize)
            .environment(\.colorScheme, .dark)
            .transaction { $0.disablesAnimations = true }
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        return try XCTUnwrap(renderer.uiImage)
    }
}

private struct PromptHarness: View {
    let prompt: HomeV2TodayPrompt
    let clash: HomeV2TodayContent.Clash
    @State private var text = ""
    @FocusState private var focus: Bool

    var body: some View {
        HomeV2Composer(
            text: $text, placeholder: HomeV2TodayCopy.composerPlaceholder, focus: $focus,
            onPlus: {}, onMic: {}, plusIdentifier: "home_v2_log_weight", plusLabel: HomeV2TodayCopy.logCheckIn,
            onSubmit: {}, prompt: { HomeV2TodayComposerPrompt(prompt: prompt, clash: clash) }
        )
    }
}
