//
// HomeV2ProgressView.swift
// LogYourBody
//
import SwiftUI

/// The four metrics of the one Progress workspace (Pencil R1/R2).
enum HomeV2ProgressMetric: String, CaseIterable, Identifiable {
    case bodyFat
    case ffmi
    case weight
    case steps

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weight: return "Weight"
        case .bodyFat: return "Body fat"
        case .ffmi: return "FFMI"
        case .steps: return "Steps"
        }
    }

    var identifier: String {
        switch self {
        case .weight: return "weight"
        case .bodyFat: return "body_fat"
        case .ffmi: return "ffmi"
        case .steps: return "steps"
        }
    }

    var accent: Color {
        switch self {
        case .weight: return HomeV2Tokens.Metric.weight
        case .bodyFat: return HomeV2Tokens.Metric.bodyFat
        case .ffmi: return HomeV2Tokens.Metric.ffmi
        case .steps: return HomeV2Tokens.Metric.steps
        }
    }

    /// The summary shows a range extreme, not a recommendation or goal.
    var prefersHigh: Bool { self == .steps }

    /// Steps count from zero. Body metrics stay padded so a small change stays visible.
    var anchorsChartToZero: Bool { self == .steps }
}

enum HomeV2ProgressCopy {
    static let title = "Progress"
    static let start = "Start"
    static let low = "Low"
    static let high = "High"
    static let target = "Target"
    static let notSet = "Not set"
    static let sparseRequirement =
        "A trend needs data on \(HomeV2TrendPolicy.minimumDistinctDays) days in this range."
    static let earlierDataHint = "Choose a wider range to check earlier entries."
    static let bodyFatInsightTitle = "Body fat is an estimate"
    static let bodyFatInsightBody =
        "Scale and photo estimates drift day to day. The trend line matters more than any single reading."
    static let ffmiInsightTitle = "FFMI is derived"
    static let ffmiInsightBody = "Computed from weight, body fat and height, so it moves with the body-fat estimate."
    static let ffmiSource = "Estimated from weight, body fat and height"
    static let noTrendYet = "Your trend appears after 7 days"

    static func estimatedBy(_ source: String) -> String {
        source == HomeV2ContextCopy.typed ? "Estimated, typed by you" : "Estimated by your \(source)"
    }

    static func rangeLabel(_ range: TimeRange) -> String {
        switch range {
        case .week1: return "in 7 days"
        case .month1: return "in 30 days"
        case .month3: return "in 3 months"
        case .month6: return "in 6 months"
        case .year1: return "in a year"
        case .all: return "overall"
        }
    }

    /// "Down 4.1 lb in 3 months", "Down 0.9 points in 3 months", "No change in 30 days".
    static func deltaSentence(delta: Double?, unit: String, range: TimeRange) -> String {
        guard let delta else { return noTrendYet }
        let magnitude = abs(delta)
        guard magnitude >= 0.05 else { return "No change \(rangeLabel(range))" }
        let direction = delta < 0 ? "Down" : "Up"
        let value = String(format: "%.1f", magnitude)
        let unitText = unit.isEmpty ? "" : " \(unit)"
        return "\(direction) \(value)\(unitText) \(rangeLabel(range))"
    }

    /// Latest day against the range average, so the hero number has a comparison.
    static func stepsComparison(latest: Double?, average: Double?, range: TimeRange) -> String {
        guard let latest, latest.isFinite, let average, average.isFinite,
              let averageText = FormatterCache.formattedSteps(average),
              let deltaText = FormatterCache.formattedSteps(abs(latest - average)) else {
            return noTrendYet
        }
        let delta = (latest - average).rounded()
        if abs(delta) < 1 {
            return "At the \(averageText) daily average \(rangeLabel(range))"
        }
        let direction = delta > 0 ? "above" : "below"
        return "\(deltaText) \(direction) the \(averageText) daily average \(rangeLabel(range))"
    }

    static func dataDaysSentence(days: Int) -> String {
        guard days > 0 else { return "No data in this range" }
        return "\(days) day\(days == 1 ? "" : "s") of data in this range"
    }
}

enum HomeV2ProgressPolicy {
    struct Stats: Equatable {
        let latest: Double?
        let start: Double?
        let startDate: Date?
        let extreme: Double?
        let extremeDate: Date?
        let delta: Double?
        let average: Double?
        let distinctDays: Int
    }

    static func stats(points: [MetricChartDataPoint], prefersHigh: Bool, calendar: Calendar = .current) -> Stats {
        let sorted = points.sorted { $0.date < $1.date }
        let values = sorted.map(\.value)
        let extreme = prefersHigh ? values.max() : values.min()
        let extremePoint = extreme.flatMap { target in
            sorted.filter { $0.value == target }.min { $0.date < $1.date }
        }
        let average = values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        let delta: Double? = (values.count > 1) ? (values.last ?? 0) - (values.first ?? 0) : nil
        return Stats(
            latest: values.last,
            start: values.first,
            startDate: sorted.first?.date,
            extreme: extreme,
            extremeDate: extremePoint?.date,
            delta: delta,
            average: average,
            distinctDays: Set(sorted.map { calendar.startOfDay(for: $0.date) }).count
        )
    }

    static func supportedWeightPoints(
        _ points: [MetricChartDataPoint],
        system: MeasurementSystem
    ) -> [MetricChartDataPoint] {
        points.filter { point in
            let kilograms = system == .imperial ? point.value.lbsToKg : point.value
            return HomeV2WeightQuality.isWithinSupportedLoggingRange(kilograms)
        }
    }
}


struct HomeV2ProgressView: View {
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.openURL) private var openURL
    @Binding var metric: HomeV2ProgressMetric
    @Binding var range: TimeRange
    let input: ProgressInput
    let onSwipe: (DragGesture.Value) -> Void
    let back: () -> Void
    let log: (HomeV2ProgressMetric) -> Void
    let retry: () -> Void
    let isShareContextVisible: Bool

    @State private var periods = [HomeV2ProgressMetric: ProgressPeriod]()
    @State private var selection: Int?
    @State private var showsMetricShare = false
    @State private var showsProvenance = false
    @State private var showsReadings = false
    @State private var failed = false
    @State private var attempt = 0
    @State private var loadedSystem: MeasurementSystem?
    @State private var focusedSnapshot: ContextualMetricSnapshot?
    @State private var storeState = CoreDataManager.shared.persistentStoreLoadState

    private var request: String {
        "\(input.revision)-\(input.ready)-\(input.system)-\(input.truth)-\(range)-\(attempt)-\(storeState == .ready)"
    }
    /// The last prepared readings stay up while the next ones load. The account is this view's identity,
    /// so only a unit change has to go back to the loading shapes.
    private var period: ProgressPeriod? { loadedSystem == input.system ? periods[metric] : nil }
    private var focus: ProgressPoint? {
        guard let selection, let period, period.points.indices.contains(selection) else { return nil }
        return period.points[selection]
    }
    private var provenance: HomeV2ProvenanceDetail? {
        guard let period, let point = focus ?? period.current else { return nil }
        return HomeV2MetricEditorial.progressProvenance(metric: metric, bodyFatSource: period.source(point))
    }
    private var payload: BodyScoreSharePayload? {
        guard period != nil, let kind = ContextualMetricKind(rawValue: metric.rawValue),
              focus == nil || focusedSnapshot != nil else { return nil }
        let cards = HomeV2ProgressMetric.allCases.compactMap { item in
            item == metric && focus != nil ? focusedSnapshot : periods[item]?.card
        }
        return .contextual(cards, selected: kind)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    controls
                    if failed {
                        message("Readings couldn’t load", "Check that your device is unlocked, then try again.")
                        action("Try again", id: "retry") {
                            CoreDataManager.shared.retryPersistentStoreLoad()
                            retry()
                            attempt += 1
                        }
                    } else if let period {
                        if let point = focus ?? period.current {
                            content(period, point: point)
                        } else {
                            empty
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 16) {
                            Capsule().frame(width: 180, height: 72)
                            Capsule().frame(width: 135, height: 14)
                            RoundedRectangle(cornerRadius: 12).frame(height: 206)
                            Capsule().frame(height: 16)
                        }
                        .padding(20).foregroundStyle(.gray.opacity(0.15))
                        .accessibilityElement(children: .ignore).accessibilityLabel("Loading readings")
                    }
                }
            }
            .accessibilityIdentifier("home_v2_progress_scroll")
            if let period, period.plot.sparse, period.current != nil, metric == .weight {
                action("Log weight", id: "log_weight") { log(.weight) }
            }
        }
        .foregroundStyle(HomeV2Tokens.Colors.ink)
        .onReceive(CoreDataManager.shared.$persistentStoreLoadState) { state in
            storeState = state
            if case .failed = state { failed = true }
        }
        .task(id: request) { await load() }
        .task(id: focus?.id) {
            guard let focus, let period else { return }
            let snapshot = await Task.detached { period.snapshot(focus) }.value
            if !Task.isCancelled { focusedSnapshot = snapshot }
        }
        .sheet(isPresented: $showsProvenance) {
            if let provenance { HomeV2ProvenanceSheet(detail: provenance, isPresented: $showsProvenance) }
        }
        .sheet(isPresented: $showsReadings) {
            NavigationStack {
                if let period {
                    List(period.points.reversed(), id: \.id) { point in
                        row(period.source(point), period.value(point), unit: period.unit, note: point.date.formatted())
                    }
                    .navigationTitle("Readings")
                    .toolbar { Button("Done") { showsReadings = false } }
                }
            }
        }
        .modifier(ContextualMetricShareModifier(
            payload: payload, isVisible: isShareContextVisible && !showsProvenance && !showsReadings,
            directRequest: $showsMetricShare
        ))
    }

    private func load() async {
        failed = false
        if case .failed = storeState { failed = true; return }
        guard input.ready, storeState == .ready else { return }
        let key = request
        do {
            let result = try await Task.detached(priority: .userInitiated) { [input, range] in
                try await input.prepare(range: range, now: Date())
            }.value
            guard !Task.isCancelled, key == request else { return }
            selection = nil
            focusedSnapshot = nil
            periods = result
            loadedSystem = input.system
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    private var header: some View {
        HomeV2ScreenHeader(title: HomeV2ProgressCopy.title) {
            HomeV2HeaderIconButton(systemImage: "arrow.left", label: HomeV2AskCopy.back,
                                   identifier: "home_v2_progress_back", action: back)
        } trailing: {
            if payload != nil && !showsProvenance {
                HomeV2HeaderIconButton(systemImage: "square.and.arrow.up", label: "Share \(metric.title)",
                                       identifier: "home_v2_progress_share") { showsMetricShare = true }
            }
        }
        .background(Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 30).onEnded(onSwipe)))
        .overlay(alignment: .topLeading) {
            Color.clear.frame(width: 1, height: 1).accessibilityElement()
                .accessibilityLabel("Timeline navigation").accessibilityIdentifier("photo_timeline_root_nav")
                .allowsHitTesting(false)
        }
    }

    private var controls: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            ForEach(HomeV2ProgressMetric.allCases) { item in
                Button {
                    selection = nil
                    focusedSnapshot = nil
                    metric = item
                    HapticManager.shared.selection()
                } label: {
                    Text(item.title)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(metric == item ? HomeV2Tokens.Colors.ink : HomeV2Tokens.Colors.secondary)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(metric == item ? HomeV2Tokens.Colors.elevated : Color.clear, in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(item.title) progress")
                .accessibilityAddTraits(metric == item ? .isSelected : [])
                .accessibilityIdentifier("home_v2_progress_tab_\(item.identifier)")
            }
        }.padding(.horizontal, 20)
    }

    private func content(_ period: ProgressPeriod, point: ProgressPoint) -> some View {
        let comparison = period.comparison(focus)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(period.value(point))
                    .font(.custom(HomeV2Tokens.Editor.familyName, fixedSize: 84).weight(.semibold))
                    .kerning(-2.5).lineLimit(1).minimumScaleFactor(0.2)
                    .accessibilityHint("\(metric.title), \(period.summary.range.accessibilityLabel)")
                    .accessibilityIdentifier("home_v2_progress_value")
                if !period.unit.isEmpty {
                    Text(period.unit)
                        .font(HomeV2Tokens.Editor.display(
                            size: metric == .bodyFat ? 38 : 23, weight: .regular, relativeTo: .title2))
                        .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                        .lineLimit(1).minimumScaleFactor(0.5)
                }
            }
            .padding(.top, 12)
            Text(comparison).font(.subheadline)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .accessibilityIdentifier("home_v2_progress_delta")
            if period.points.isEmpty {
                Text(HomeV2ProgressCopy.earlierDataHint).font(.footnote)
            } else {
                ProgressGraph(period: period, selection: Binding(get: { selection }, set: {
                    if selection != $0 { focusedSnapshot = nil; selection = $0 }
                }))
                .id(metric).padding(.horizontal, -20).padding(.top, 20)
            }
            if let card = focus == nil ? period.card : focusedSnapshot, input.truth {
                Text(observationNote(card, averaged: metric == .weight && !period.plot.sparse))
                    .font(.footnote).foregroundStyle(HomeV2Tokens.Colors.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("home_v2_progress_observation_context")
            }
            ProgressRanges(range: $range).padding(.vertical, 4)
            if let focus {
                heading(focus.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                row(period.source(focus), focus.date.formatted(date: .omitted, time: .shortened))
            } else if period.plot.sparse {
                sparse(period)
                if let provenance {
                    sourceButton(provenance.chip).frame(minHeight: 44).foregroundStyle(.gray)
                }
            } else {
                details(period, point: point)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }

    /// The one quiet line under the plot. A weight line is an average of the dots, so it says so here.
    private func observationNote(_ card: ContextualMetricSnapshot, averaged: Bool) -> String {
        var parts: [String?] = [card.observation, card.evidence, card.provenanceLabel]
        parts.append("\(card.range) · Daily observations, gaps unfilled")
        if averaged { parts.append("Line is the \(HomeV2TrendPolicy.sevenDayAverageLabel)") }
        parts.append(card.trend)
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    private func sparse(_ period: ProgressPeriod) -> some View {
        let left = 7 - period.plot.days
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { index in
                    Capsule().fill(Color.white.opacity(index < period.plot.days ? 1 : 0.14)).frame(height: 3)
                }
            }
            Text("\(left) more \(left == 1 ? "day" : "days") to your trend").font(.headline)
            Text(guidance).font(.footnote).foregroundStyle(HomeV2Tokens.Colors.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(metric.title). \(left) more days to your trend. \(guidance)")
        .accessibilityIdentifier("home_v2_trend_chart")
        .padding(.top, 16)
    }

    @ViewBuilder private func details(_ period: ProgressPeriod, point: ProgressPoint) -> some View {
        switch metric {
        case .weight:
            if let composition = period.composition {
                heading("What changed", hint: "Estimated")
                row("Lean", composition.signed(composition.lean), unit: period.unit, path: composition.leanPath)
                row("Fat", composition.signed(composition.fat), unit: period.unit, path: composition.fatPath)
            }
            readings(period)
        case .bodyFat:
            heading("Latest reading")
            row(period.source(point), period.value(point), unit: period.unit, note: point.date.formatted(.dateTime.month().day()))
            readings(period)
        case .ffmi:
            heading("Muscle for your height", hint: "Estimated")
            row("Lean weight", period.lean ?? "—", unit: period.lean == nil ? "" : period.weightUnit)
            row("Height", period.height ?? "—")
            Text("Lean weight is everything but fat. When it goes up, FFMI goes up.")
                .font(.subheadline).foregroundStyle(HomeV2Tokens.Colors.secondary).padding(.top, 12)
        case .steps:
            heading(period.summary.periodLabel, hint: period.plot.grouping)
            row("Average", FormatterCache.formattedSteps(period.plot.average) ?? "—")
            if let best = period.plot.best {
                row("Best", period.value(best), note: best.date.formatted(.dateTime.month().day()))
            }
        }
    }

    private func readings(_ period: ProgressPeriod) -> some View {
        Button { showsReadings = true } label: {
            HStack {
                row("Readings", "\(period.points.count)")
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.gray)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func row(
        _ label: String, _ value: String, unit: String = "", note: String? = nil, path: Path? = nil
    ) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return layout {
            VStack(alignment: .leading) {
                Text(label)
                if let note { Text(note).font(.footnote).foregroundStyle(.gray) }
            }
            if !size.isAccessibilitySize { Spacer() }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).fontWeight(.semibold)
                if !unit.isEmpty { Text(unit).foregroundStyle(HomeV2Tokens.Colors.secondary) }
            }
            if let path { path.stroke(.gray, lineWidth: 1.5).frame(width: 56, height: 26) }
        }
        .font(.callout).frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func heading(_ title: String, hint: String = "") -> some View {
        HStack {
            if provenance != nil && hint.isEmpty { sourceButton(title) } else { Text(title) }
            Spacer()
            if !hint.isEmpty {
                if provenance != nil { sourceButton(hint) } else { Text(hint) }
            }
        }.font(.footnote).foregroundStyle(.gray).frame(minHeight: 34)
    }

    private func sourceButton(_ title: String) -> some View {
        Button(title) { showsProvenance = true }.buttonStyle(.plain).font(.footnote)
            .accessibilityIdentifier("home_v2_provenance_chip")
    }

    private var guidance: String {
        switch metric {
        case .ffmi: return "Log weight and body fat to fill it in."
        case .steps: return "Connect Apple Health to bring in your steps."
        default: return "Log your \(metric.title.lowercased()), or connect Apple Health to bring in the past."
        }
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Text("—").accessibilityIdentifier("home_v2_progress_value")
            ProgressRanges(range: $range)
            HStack {
                ForEach(0..<7, id: \.self) { _ in Capsule().fill(.gray.opacity(0.3)).frame(height: 3) }
            }.padding(.horizontal, 72)
            message("Seven days make a trend", guidance)
            action(metric == .steps ? "Open Apple Health" : metric == .weight ? "Log weight" : "Log body fat",
                   id: "log_\(metric.identifier)") {
                if metric == .steps, let url = URL(string: "x-apple-health://") { openURL(url) } else { log(metric) }
            }
        }.padding(20)
    }

    private func message(_ title: String, _ text: String) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.title3.weight(.semibold))
            Text(text).font(.subheadline).foregroundStyle(.gray)
        }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(20)
    }

    private func action(_ title: String, id: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.black)
                .padding(.horizontal, 16).frame(minHeight: 32).background(.white, in: Capsule())
                .frame(minHeight: 44).contentShape(Rectangle())
        }.frame(maxWidth: .infinity).accessibilityIdentifier("home_v2_progress_\(id)")
    }
}
