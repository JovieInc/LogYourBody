//
// HomeV2TodayView.swift
// LogYourBody
//
import SwiftUI

/// What Today hands back to the dashboard. Every destination already exists.
struct HomeV2TodayActions {
    var onOpenPhoto: (String) -> Void = { _ in }
    var onViewMetric: (HomeV2ProgressMetric) -> Void = { _ in }
    var onOpenDay: (Date) -> Void = { _ in }
    var onLogCheckIn: () -> Void = {}
    var onLogWeight: () -> Void = {}
    var onAddBodyFat: () -> Void = {}
    var onConnectHealth: () -> Void = {}
    var onAsk: (String) -> Void = { _ in }
    var onMic: () -> Void = {}
    var onSaveWeight: (HomeV2TodayPolicy.LogOffer) async -> Bool = { _ in false }
    var onUndo: () -> Void = {}
    var onKeep: (_ kept: String, _ others: [String]) async -> Bool = { _, _ in false }
}

/// A content fingerprint, so Today rebuilds when a reading, a photo or an
/// exclusion changes and not on every dashboard render.
struct HomeV2TodayFingerprint: Hashable {
    let count: Int
    let value: Int

    init(metrics: [BodyMetrics]) {
        var hasher = Hasher()
        for metric in metrics {
            hasher.combine(metric.id)
            hasher.combine(metric.updatedAt)
            hasher.combine(metric.isExcluded)
            hasher.combine(metric.weight)
            hasher.combine(metric.bodyFatPercentage)
            hasher.combine(metric.photoUrl)
        }
        count = metrics.count
        value = hasher.finalize()
    }
}

/// The approved Today screen (LYB-433): one number, its trend, a few rows and
/// the composer. The ask, a typed number and a clash all live in the composer.
struct HomeV2TodayView: View {
    struct Inputs: Equatable {
        var fingerprint: HomeV2TodayFingerprint
        var owner: String?
        var heightCm: Double?
        var system: MeasurementSystem = .imperial
        var weightGoalKilograms: Double?
        var stepsToday: Int?
        var stepCount = 0
        var lastStep: Double?
        var day = Calendar.current.startOfDay(for: Date())
    }

    let metrics: [BodyMetrics]
    let inputs: Inputs
    var stepPoints: [MetricChartDataPoint] = []
    var systemState: HomeV2SystemState?
    var loggedConfirmation: String?
    var actions = HomeV2TodayActions()
    /// Render tests pass finished content instead of building it.
    var preparedContent: HomeV2TodayContent?

    @State private var builtContent: HomeV2TodayContent?
    @State private var composer = HomeV2TodayComposerModel()
    @State private var scrubIndex: Int?
    @State private var isResolvingClash = false
    @FocusState private var isComposerFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var content: HomeV2TodayContent? { preparedContent ?? builtContent }
    private var isLoading: Bool { systemState == .loading || content == nil }
    private var isBrandNew: Bool { !isLoading && content?.isBrandNew == true }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if isBrandNew {
                    brandNewPage
                } else {
                    scrollingPage
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            composerArea
        }
        .background(HomeV2Tokens.Colors.canvas)
        .task(id: inputs) { await rebuild() }
        .onChange(of: composer.text) { _, text in
            if !text.isEmpty { scrubIndex = nil }
        }
    }

    // MARK: - Pages

    private var scrollingPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                title
                if isLoading {
                    HomeV2LoadingHome()
                } else if let content {
                    HomeV2TodayLoadedPage(
                        content: content,
                        scrubIndex: $scrubIndex,
                        isAccessibilitySize: dynamicTypeSize.isAccessibilitySize,
                        actions: actions
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, HomeV2Tokens.Space.margin)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("home_v2_content_scroll")
    }

    private var brandNewPage: some View {
        ViewThatFits(in: .vertical) {
            brandNewColumn
            ScrollView { brandNewColumn }
                .accessibilityIdentifier("home_v2_content_scroll")
        }
    }

    private var brandNewColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            title
            Spacer(minLength: HomeV2Tokens.Space.margin)
            HomeV2DayZero()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: some View {
        HomeV2PageTitle(text: HomeV2TodayCopy.title)
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .padding(.top, HomeV2Tokens.Space.tight / 2)
    }

    // MARK: - Composer

    private var composerArea: some View {
        HomeV2Composer(
            text: $composer.text,
            placeholder: HomeV2TodayComposerPolicy.placeholder(
                isOffline: systemState == .offline,
                isBrandNew: isBrandNew,
                isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
            ),
            focus: $isComposerFocused,
            onPlus: actions.onLogCheckIn,
            onMic: actions.onMic,
            plusIdentifier: "home_v2_log_weight",
            plusLabel: HomeV2TodayCopy.logCheckIn,
            onSubmit: submit
        ) {
            HomeV2TodayComposerPrompt(
                prompt: prompt,
                clash: content?.clash,
                isBusy: composer.isSaving || isResolvingClash,
                onLogWeight: actions.onLogWeight,
                onUndo: actions.onUndo,
                onRetry: submit,
                onConnectHealth: actions.onConnectHealth,
                onKeep: keep
            )
        }
        .padding(.top, HomeV2Tokens.Space.tight)
        .padding(.bottom, isComposerFocused ? HomeV2Tokens.Composer.keyboardGap : 0)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var prompt: HomeV2TodayPrompt {
        HomeV2TodayComposerPolicy.prompt(
            offer: composer.offer(system: inputs.system),
            saveFailed: composer.saveFailed,
            logged: composer.text.isEmpty ? loggedConfirmation : nil,
            hasClash: content?.clash != nil,
            isHealthOff: systemState == .healthOff,
            asksForCheckIn: !isLoading && !isBrandNew && content?.asksForCheckIn == true
        )
    }

    private func submit() {
        switch composer.route(system: inputs.system) {
        case .save(let offer):
            let write = actions.onSaveWeight
            Task { await composer.save(offer, using: write) }
        case .ask(let question):
            _ = composer.takeQuestion()
            isComposerFocused = false
            actions.onAsk(question)
        case .ignore:
            break
        }
    }

    private func keep(_ id: String) {
        guard !isResolvingClash, let clash = content?.clash else { return }
        let others = clash.options.map(\.id).filter { $0 != id }
        let resolve = actions.onKeep
        isResolvingClash = true
        Task {
            _ = await resolve(id, others)
            isResolvingClash = false
        }
    }

    // MARK: - Data

    private func rebuild() async {
        guard preparedContent == nil else { return }
        let metrics = metrics
        let inputs = inputs
        let steps = stepPoints
        let built = await Task.detached(priority: .userInitiated) {
            HomeV2TodayView.build(metrics: metrics, inputs: inputs, steps: steps, now: Date())
        }.value
        guard !Task.isCancelled else { return }
        builtContent = built
        if let index = scrubIndex, !built.chartReadings.indices.contains(index) { scrubIndex = nil }
    }

    nonisolated static func build(
        metrics: [BodyMetrics], inputs: Inputs, steps: [MetricChartDataPoint], now: Date
    ) -> HomeV2TodayContent {
        let samples = HomeV2TodaySample.samples(from: metrics, owner: inputs.owner, heightCm: inputs.heightCm, now: now)
        let stepReadings = steps
            .filter { $0.presence == .present && $0.value.isFinite }
            .map { HomeV2TrendReading(date: $0.date, value: $0.value) }
        return HomeV2TodayBuilder.build(HomeV2TodayInput(
            samples: samples,
            stepPoints: stepReadings,
            stepsToday: inputs.stepsToday,
            system: inputs.system,
            weightGoalKilograms: inputs.weightGoalKilograms,
            now: now
        ))
    }
}

/// Today with readings: an optional photo, the big number, the chart and rows.
struct HomeV2TodayLoadedPage: View {
    let content: HomeV2TodayContent
    @Binding var scrubIndex: Int?
    var isAccessibilitySize = false
    var actions = HomeV2TodayActions()

    private var accent: Color {
        content.accent == .bodyFat ? HomeV2Tokens.Metric.bodyFat : HomeV2Tokens.Metric.weight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let photo = content.photo {
                HomeV2TodayPhoto(
                    photo: photo,
                    dateText: HomeV2TodayBuilder.shortDate(photo.date, calendar: .current),
                    onOpen: { actions.onOpenPhoto(photo.metricID) }
                )
                .padding(.horizontal, HomeV2Tokens.Space.inset)
                .padding(.top, HomeV2Tokens.Space.compact)
            }
            if let headline = content.headline {
                headlineBlock(headline)
                if !content.chart.isEmpty {
                    HomeV2TodayChart(
                        model: content.chart,
                        readings: content.chartReadings,
                        accent: accent,
                        title: headline.lead == .bodyFat ? HomeV2TodayCopy.bodyFat : HomeV2TodayCopy.weight,
                        unit: headline.unit,
                        height: content.photo == nil ? HomeV2Tokens.chartHeight : HomeV2TodayLayout.photoChartHeight,
                        showsAxis: content.photo == nil && !isAccessibilitySize,
                        scrubIndex: $scrubIndex,
                        onOpenDay: actions.onOpenDay
                    )
                    .padding(.top, content.photo == nil ? HomeV2TodayLayout.chartTop : HomeV2Tokens.Space.compact)
                }
            }
            rows
                .padding(.top, HomeV2TodayLayout.rowsTop)
        }
    }

    private func headlineBlock(_ headline: HomeV2TodayContent.Headline) -> some View {
        let scrubbed = scrubIndex.flatMap { index in
            content.chartReadings.indices.contains(index) ? content.chartReadings[index] : nil
        }
        let title = headline.lead == .bodyFat ? HomeV2TodayCopy.bodyFat : HomeV2TodayCopy.weight
        let caption = scrubbed.map { HomeV2TodayBuilder.caption(title, date: $0.date, now: Date(), calendar: .current) }
        let value = scrubbed.map { String(format: "%.1f", $0.value) } ?? headline.value
        let size = content.photo != nil ? HomeV2Tokens.TypeSize.heroMetricFirst
            : (headline.lead == .bodyFat ? HomeV2Tokens.TypeSize.bigNumberBodyFat : HomeV2Tokens.TypeSize.bigNumberWeight)
        return VStack(alignment: .leading, spacing: 0) {
            Text(caption ?? headline.caption)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("home_v2_photo_caption")
            Button {
                actions.onViewMetric(headline.lead.progressMetric)
            } label: {
                HomeV2BigNumber(
                    value: value,
                    unit: headline.unit,
                    size: size,
                    spokenValue: scrubbed == nil ? headline.spoken : "\(caption ?? headline.caption) \(value) \(headline.unit)"
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(HomeV2TodayCopy.opensProgress)
            .accessibilityIdentifier(headline.lead == .bodyFat ? "home_v2_body_fat_graphic" : "home_v2_weight_graphic")
            Text(headline.sentence)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("home_v2_change_sentence")
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .padding(.top, content.photo == nil ? HomeV2TodayLayout.captionTop : HomeV2Tokens.Space.margin)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(content.rows) { row in
                HomeV2MetricRow(title: row.title, identifier: row.identifier, action: action(for: row)) {
                    trailing(for: row)
                }
            }
        }
    }

    private func action(for row: HomeV2TodayContent.Row) -> () -> Void {
        guard row.value != nil, let metric = row.progressMetric else { return actions.onAddBodyFat }
        return { actions.onViewMetric(metric) }
    }

    @ViewBuilder
    private func trailing(for row: HomeV2TodayContent.Row) -> some View {
        if let value = row.value {
            HStack(spacing: HomeV2Tokens.Space.row) {
                HomeV2RowValue(value: value, unit: row.unit, sparkline: isAccessibilitySize ? nil : row.sparkline)
                if let date = row.date {
                    HomeV2DateTile(date: date)
                }
            }
        } else {
            Text(HomeV2TodayCopy.add)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
        }
    }
}
