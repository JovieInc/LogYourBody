import CoreData
import SwiftUI

extension DashboardViewLiquid {
    func homeV2ProgressView(onSwipe: @escaping (DragGesture.Value) -> Void) -> some View {
        let owner = authManager.captureAccountSession()
        let ready = viewModel.hasLoadedInitialData
            && (statsSeriesStore.isReady || (bodyMetrics.isEmpty && recentDailyMetrics.isEmpty))
        let input = ProgressInput(
            revision: metricCacheBuildID, ready: ready, user: owner?.subject,
            system: currentMeasurementSystem, height: authManager.currentUser?.profile?.height,
            history: bodyMetrics, weight: fullChartCache[.weight] ?? [],
            fat: fullChartCache[.bodyFat] ?? [], ffmi: fullChartCache[.ffmi] ?? [],
            steps: fullChartCache[.steps] ?? [], truth: MetricStatsTruthPolicy.isEnabled()
        )
        return HomeV2ProgressView(
            metric: $homeV2ProgressMetric, range: $selectedRange, input: input,
            onSwipe: onSwipe, back: { selectedPhotoTimelineRootPage = .timeline },
            log: { presentHomeV2LogSheet(initialTab: $0 == .weight ? 0 : 1) },
            retry: {
                Task {
                    await viewModel.loadData(authManager: authManager, selectedIndex: selectedIndex)
                    scheduleMetricCacheRefresh()
                }
            },
            isShareContextVisible: isMetricShareContextVisible && !isMetricDetailActive && !isStatsDestinationActive
        )
        .id(owner)
        .background(HomeV2Tokens.Colors.canvas.ignoresSafeArea())
    }

    func openHomeV2Progress(metric: HomeV2ProgressMetric = .bodyFat) {
        homeV2ProgressMetric = metric
        if !HomeV2TrendPolicy.visibleRanges.contains(selectedRange) { selectedRange = .month3 }
        selectedPhotoTimelineRootPage = .analytics
        isHomeChatExpanded = false
        HapticManager.shared.selection()
    }
}

typealias ProgressPoint = MetricChartDataPoint

struct ProgressInput {
    let revision: UUID
    let ready: Bool
    let user: String?
    let system: MeasurementSystem
    let height: Double?
    let history: [BodyMetrics]
    let weight, fat, ffmi, steps: [ProgressPoint]
    let truth: Bool

    // The dashboard only prewarms thirty days of steps. Never pass managed objects to the plot worker.
    func prepare(range: TimeRange, now: Date) async throws -> [HomeV2ProgressMetric: ProgressPeriod] {
        guard let user, history.allSatisfy({ $0.userId == user }) else { throw CancellationError() }
        let context = await MainActor.run { CoreDataManager.shared.persistentContainer.newBackgroundContext() }
        let totals = try await context.perform {
            let request: NSFetchRequest<CachedDailyMetrics> = CachedDailyMetrics.fetchRequest()
            request.predicate = NSPredicate(format: "userId == %@ AND isMarkedDeleted == NO", user)
            return try context.fetch(request).map { $0.toDailyMetrics() }
        }
        let calendar = Calendar.current
        var days = [Date: ProgressPoint]()
        for point in buildFullScreenStepsChartData(from: totals) + steps {
            days[calendar.startOfDay(for: point.date)] = point
        }
        let weights = HomeV2ProgressPolicy.supportedWeightPoints(weight, system: system)
        let fatReadings = HomeV2MetricEditorial.observedPoints(fat).filter { $0.date <= now && $0.value <= 100 }
        var periods = [HomeV2ProgressMetric: ProgressPeriod]()
        for (metric, data) in [(HomeV2ProgressMetric.weight, weights), (.bodyFat, fatReadings),
                               (.steps, Array(days.values)), (.ffmi, ffmi)] {
            let unit = system == .imperial ? "lb" : "kg"
            var sources = [Date: String]()
            if metric == .weight || metric == .bodyFat {
                for row in history where !row.isExcluded {
                    guard metric == .weight ? row.weight != nil : row.bodyFatPercentage != nil else { continue }
                    let name = HomeV2Provenance.label(for: row, field: metric == .weight ? .weight : .bodyFat)
                    sources[row.date] = sources[row.date].map { $0 == name ? name : "Mixed sources" } ?? name
                }
            }
            let summary = MetricObservationSummary(points: data, range: range, now: now)
            var period = ProgressPeriod(metric: metric, summary: summary, sources: sources,
                                        weightUnit: unit, truth: truth)
            if metric == .weight {
                period.composition = ProgressComposition.make(weights: summary.points, fat: fatReadings)
            }
            if metric == .ffmi, let height, height > 0, let date = summary.point?.date {
                let service = MetricsInterpolationService.shared
                if let kg = service.makeWeightInterpolationContext(for: history)?.trendWeight(for: date)?.value,
                   let percent = service.makeBodyFatInterpolationContext(for: history)?.estimate(for: date)?.value {
                    let lean = kg * (1 - percent / 100)
                    period.lean = String(format: "%.1f", system == .imperial ? lean * 2.20462 : lean)
                }
                let inches = Int((height / 2.54).rounded())
                period.height = system == .imperial ? "\(inches / 12)′ \(inches % 12)″" : "\(Int(height.rounded())) cm"
            }
            period.card = period.snapshot()
            periods[metric] = period
        }
        return periods
    }
}

struct ProgressComposition {
    let lean, fat: Int // Signed tenths. Assign the rounding residual once.
    let leanPath, fatPath: Path

    static func make(weights: [ProgressPoint], fat: [ProgressPoint], calendar: Calendar = .current) -> Self? {
        guard weights.count > 1, let first = weights.first, let last = weights.last else { return nil }
        let sorted = fat.sorted { $0.date < $1.date }
        var index = 0
        var samples = [(Date, Double, Double)]()
        for weight in weights {
            while index + 1 < sorted.count,
                  abs(sorted[index + 1].date.timeIntervalSince(weight.date))
                    < abs(sorted[index].date.timeIntervalSince(weight.date)) {
                index += 1
            }
            guard !sorted.isEmpty else { return nil }
            let reading = sorted[index]
            let distance = calendar.dateComponents([.day], from: calendar.startOfDay(for: weight.date),
                                                   to: calendar.startOfDay(for: reading.date)).day ?? 15
            guard abs(distance) <= 14 else { continue }
            let lean = weight.value * (100 - reading.value) / 100
            samples.append((weight.date, lean, weight.value - lean))
        }
        guard let start = samples.first, let end = samples.last, start.0 == first.date,
              end.0 == last.date, end.0 > start.0 else { return nil }
        let change = Int(((last.value - first.value) * 10).rounded())
        let lean = Int(((end.1 - start.1) * 10).rounded())
        let scale = max(0.1, samples.reduce(0.0) { max($0, abs($1.1 - start.1), abs($1.2 - start.2)) })
        func path(_ component: ((Date, Double, Double)) -> Double) -> Path {
            var path = Path()
            for (offset, sample) in samples.enumerated() {
                let x = 56 * sample.0.timeIntervalSince(start.0) / end.0.timeIntervalSince(start.0)
                let y = 13 - 12 * (component(sample) - component(start)) / scale
                let point = CGPoint(x: x, y: y)
                if offset == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            return path
        }
        return Self(lean: lean, fat: change - lean, leanPath: path { $0.1 }, fatPath: path { $0.2 })
    }
}

struct ProgressPeriod {
    let metric: HomeV2ProgressMetric
    let summary: MetricObservationSummary
    let sources: [Date: String]
    let weightUnit: String
    let truth: Bool
    let plot: ProgressPlot
    var composition: ProgressComposition?
    var card: ContextualMetricSnapshot?
    var lean: String?
    var height: String?
    var unit: String { metric == .weight ? weightUnit : metric == .bodyFat ? "%" : metric == .steps ? "steps" : "" }
    var points: [ProgressPoint] { summary.points }
    var current: ProgressPoint? { truth ? summary.point : points.last }

    init(metric: HomeV2ProgressMetric, summary: MetricObservationSummary, sources: [Date: String],
         weightUnit: String, truth: Bool) {
        self.metric = metric
        self.summary = summary
        self.sources = sources
        self.weightUnit = weightUnit
        self.truth = truth
        plot = ProgressPlot(summary: summary, metric: metric)
    }

    func source(_ point: ProgressPoint) -> String {
        switch metric {
        case .ffmi: return "Derived from smoothed weight, body fat and height"
        case .steps: return "Apple Health"
        default: return sources[point.date] ?? "Source unavailable or mixed"
        }
    }

    func value(_ point: ProgressPoint) -> String {
        metric == .steps ? FormatterCache.formattedSteps(point.value) ?? "—" : String(format: "%.1f", point.value)
    }

    func comparison(_ focus: ProgressPoint?) -> String {
        guard let point = focus ?? current, let first = points.first else { return summary.comparisonLabel }
        if metric == .steps {
            let delta = point.value - plot.average
            let direction = delta < 0 ? "below" : "above"
            return abs(delta) < 0.5 ? "At your daily average"
                : "\(FormatterCache.formattedSteps(abs(delta)) ?? "—") \(direction) your daily average"
        }
        guard point.date > first.date else { return "First reading · \(point.date.formatted(.dateTime.month().day()))" }
        let range = summary.range
        let delta = (10 * (point.value - first.value)).rounded() / 10
        let change = HomeV2ProgressCopy.deltaSentence(delta: delta, unit: unit == "%" ? "points" : unit, range: range)
        if focus != nil || plot.sparse {
            return change.replacingOccurrences(of: HomeV2ProgressCopy.rangeLabel(range),
                                               with: "since \(first.date.formatted(.dateTime.month().day()))")
        }
        return change
    }

    func snapshot(_ focus: ProgressPoint? = nil) -> ContextualMetricSnapshot? {
        guard let point = focus ?? current, let kind = ContextualMetricKind(rawValue: metric.rawValue) else { return nil }
        if truth {
            let observed = focus == nil ? summary : MetricObservationSummary(
                points: points, range: summary.range, selectedDate: point.date, now: summary.now)
            return .observationSummary(observed, kind: kind, unit: unit, provenance: source(point))
        }
        return ContextualMetricSnapshot(
            kind: kind, value: value(point), unit: unit,
            observation: point.date.formatted(date: .abbreviated, time: metric == .steps ? .omitted : .shortened),
            range: summary.range.accessibilityLabel, trend: plot.sparse ? nil : comparison(focus),
            provenance: source(point), evidence: ContextualMetricEvidencePolicy.label(for: kind, isEstimated: point.isEstimated))
    }
}

struct ProgressPlot {
    struct Run {
        let line: Path
        let fill: Path
        let left, right: CGFloat
    }
    struct Tick {
        let x: CGFloat
        let text: String
    }
    let days: Int
    let average: Double
    let best: ProgressPoint?
    let ticks: [Tick]
    let low: ProgressPoint?
    let points: [ProgressPoint]
    var positions: [CGPoint] = []
    var runs: [Run] = []
    var dots = Path()
    var links = Path()
    var gaps: [ClosedRange<CGFloat>] = []
    var gapLabel: CGFloat?
    var lowX: CGFloat = 0
    var gapSpeech = ""
    var bars = Path()
    var lastBar = Path()
    var grouping = ""
    var sparse: Bool { days < 7 }

    static func ticks(from: Date, to: Date, calendar: Calendar = .current) -> [Tick] {
        let span = to.timeIntervalSince(from)
        let days = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        let divisions = days < 2 ? 0 : days < 7 ? 1 : days < 100 ? 3 : 4
        guard divisions > 0 else { return [Tick(x: 369, text: "Today")] }
        let month = Date.FormatStyle(locale: .current, calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated)
        let style = days > 365 ? month.year(.twoDigits) : days > 100 ? month : month.day()
        return (0...divisions).map { index in
            let ratio = Double(index) / Double(divisions)
            return Tick(x: 369 * ratio, text: index == divisions ? "Today"
                        : from.addingTimeInterval(ratio * span).formatted(style))
        }
    }

    init(summary: MetricObservationSummary, metric: HomeV2ProgressMetric) {
        let data = summary.points
        points = data
        let calendar = summary.calendar
        let domain = summary.displayInterval
        days = Set(data.map { calendar.startOfDay(for: $0.date) }).count
        average = data.reduce(0) { $0 + $1.value } / Double(max(1, data.count))
        low = data.min { $0.value < $1.value }
        best = data.max { $0.value < $1.value }
        ticks = Self.ticks(from: domain.lowerBound, to: domain.upperBound, calendar: calendar)
        guard let low, let best else { return }
        let duration = domain.upperBound.timeIntervalSince(domain.lowerBound)
        func x(_ date: Date) -> CGFloat {
            min(369, max(0, date.timeIntervalSince(domain.lowerBound) / duration * 369))
        }
        func y(_ value: Double) -> CGFloat {
            let span = best.value - low.value
            return span > 0 ? 14 + 139 * min(1, max(0, (best.value - value) / span)) : 85
        }
        lowX = x(low.date)
        positions = data.map { CGPoint(x: x($0.date), y: y($0.value)) }
        if metric == .steps && !sparse {
            let bucket: Calendar.Component = summary.range == .month1 ? .day : duration < 200 * 86_400 ? .weekOfYear : .month
            grouping = bucket == .day ? "" : bucket == .month ? "Monthly averages" : "Weekly averages"
            let groups = Dictionary(grouping: data) { calendar.dateInterval(of: bucket, for: $0.date)?.start ?? $0.date }
            let spacing = (bucket == .month ? 28.0 : bucket == .weekOfYear ? 7.0 : 1.0) * 86_400 / duration
            let width = min(12, 235 * spacing)
            for key in groups.keys.sorted() {
                guard let values = groups[key], let a = values.first, let b = values.last else { continue }
                let mean = values.reduce(0) { $0 + $1.value } / Double(values.count)
                let h = 166 * mean / max(1, best.value)
                let mid = (x(a.date) + x(b.date)) / 2
                let rect = CGRect(x: max(0, min(369 - width, mid - width / 2)), y: 182 - h, width: width, height: h)
                let bar = Path(roundedRect: rect, cornerRadius: min(3, width / 2))
                if b.date == data.last?.date { lastBar = bar } else { bars.addPath(bar) }
            }
            return
        }
        var run = [CGPoint]()
        var left = 0
        var sum = 0.0
        var widest: CGFloat = 0
        for (i, reading) in data.enumerated() {
            let center = positions[i]
            let radius: CGFloat = sparse ? 4 : 1.6
            dots.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            guard !sparse else { continue }
            var point = center
            if metric == .weight {
                let day = calendar.startOfDay(for: reading.date)
                let cutoff = calendar.date(byAdding: .day, value: -6, to: day) ?? day
                sum += reading.value
                while left < i && data[left].date < cutoff {
                    sum -= data[left].value
                    left += 1
                }
                point.y = y(sum / Double(i - left + 1))
            }
            if i > 0, let previous = run.last {
                let a = data[i - 1].date
                let b = reading.date
                let distance = calendar.dateComponents([.day], from: calendar.startOfDay(for: a),
                                                       to: calendar.startOfDay(for: b)).day ?? 0
                if distance > 14 {
                    finish(run)
                    run = []
                    links.move(to: previous)
                    links.addLine(to: point)
                    gaps.append(previous.x...point.x)
                    gapSpeech += " No readings from \(a.formatted(date: .abbreviated, time: .omitted)) to \(b.formatted(date: .abbreviated, time: .omitted))."
                    if point.x - previous.x > widest {
                        widest = point.x - previous.x
                        gapLabel = (point.x + previous.x) / 2
                    }
                }
            }
            run.append(point)
        }
        finish(run)
    }

    private mutating func finish(_ points: [CGPoint]) {
        guard let a = points.first, let b = points.last, b.x > a.x else { return }
        var line = Path()
        line.move(to: a)
        for segment in HomeV2TrendLineModel.monotoneSegments(points) {
            line.addCurve(to: segment.end, control1: segment.control1, control2: segment.control2)
        }
        var area = line
        area.addLine(to: CGPoint(x: b.x, y: 206))
        area.addLine(to: CGPoint(x: a.x, y: 206))
        area.closeSubpath()
        runs.append(Run(line: line, fill: area, left: a.x, right: b.x))
    }

    func selection(at x: CGFloat) -> Int? {
        guard let first = positions.first, let last = positions.last,
              x >= first.x - 8, x <= last.x + 8,
              !gaps.contains(where: { x > $0.lowerBound && x < $0.upperBound }) else { return nil }
        var lo = 0
        var hi = positions.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if positions[mid].x < x { lo = mid + 1 } else { hi = mid }
        }
        return lo > 0 && x - positions[lo - 1].x < positions[lo].x - x ? lo - 1 : lo
    }
}

struct ProgressGraph: View {
    let period: ProgressPeriod
    @Binding var selection: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false

    private var plot: ProgressPlot { period.plot }
    private var accent: Color { period.metric.accent }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { proxy in
                let width = max(1, proxy.size.width - 24)
                Canvas { context, _ in
                    context.scaleBy(x: width / 369, y: 1)
                    context.clip(to: Path(CGRect(x: 0, y: 0, width: 379, height: 206)))
                    context.fill(plot.bars, with: .color(accent.opacity(0.4)))
                    context.fill(plot.lastBar, with: .color(accent))
                    context.stroke(plot.links, with: .color(.gray),
                                   style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [0.5, 5]))
                    for run in plot.runs {
                        context.drawLayer { layer in
                            layer.fill(run.fill, with: .linearGradient(Gradient(colors: [accent.opacity(0.2), .clear]),
                                                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: 206)))
                            layer.blendMode = .destinationIn
                            let fade = Gradient(colors: [.clear, .white, .white, .white, .clear])
                            layer.fill(run.fill, with: .linearGradient(fade, startPoint: CGPoint(x: run.left, y: 0),
                                                                       endPoint: CGPoint(x: run.right, y: 0)))
                        }
                        context.stroke(run.line, with: .color(accent), lineWidth: 2)
                    }
                    context.fill(plot.dots, with: .color(accent.opacity(plot.sparse ? 1 : 0.42)))
                    if let last = plot.positions.last, period.metric != .steps || plot.sparse {
                        marker(last, in: &context, active: selection == nil)
                    }
                    if let selection, plot.positions.indices.contains(selection) {
                        marker(plot.positions[selection], in: &context, active: true)
                    }
                }
                .mask(alignment: .leading) {
                    Rectangle().frame(width: drawn || reduceMotion ? proxy.size.width : 0)
                }
                .onAppear {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { drawn = true }
                }
                .overlay {
                    if !plot.sparse && period.metric != .steps {
                        if let low = plot.low {
                            annotation("Low \(period.value(low))", x: plot.lowX, width: width, y: 195)
                        }
                        if let gap = plot.gapLabel {
                            annotation("No readings", x: gap, width: width, y: 174)
                        }
                    }
                }
                .contentShape(Rectangle())
                .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { event in
                    selection = plot.selection(at: event.location.x * 369 / width)
                }.onEnded { _ in selection = nil })
            }
            .frame(height: 206)
            GeometryReader { proxy in
                let width = max(1, proxy.size.width - 24)
                ForEach(plot.ticks, id: \.x) { tick in
                    tickLabel(tick.text, x: tick.x, width: width)
                }
            }
            .frame(height: 22)
        }
        .font(.system(size: 12))
        .foregroundStyle(HomeV2Tokens.Colors.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier(plot.sparse ? "home_v2_progress_dots" : "home_v2_trend_chart")
        .accessibilityLabel("\(period.metric.title) \(period.summary.range.accessibilityLabel). \(legend)\(plot.gapSpeech)")
        .accessibilityValue(selection.map { describe($0) } ?? "")
        .accessibilityAdjustableAction { direction in
            let index = selection ?? (plot.points.count - 1)
            let next = index + (direction == .increment ? 1 : -1)
            selection = plot.points.indices.contains(next) ? next : nil
        }
    }

    private var legend: String {
        period.metric == .weight && !plot.sparse ? HomeV2TrendPolicy.sevenDayAverageLabel : plot.grouping
    }

    private func describe(_ index: Int) -> String {
        let point = plot.points[index]
        return "\(point.date.formatted()) \(period.value(point)) \(period.unit)"
    }

    /// Typed steps, because release builds time out inferring this as one expression.
    private func tickLabel(_ text: String, x: CGFloat, width: CGFloat) -> some View {
        let labelWidth: CGFloat = min(64, width / CGFloat(plot.ticks.count))
        let scaled: CGFloat = width * x / 369
        let center: CGFloat = min(width - 10, max(32, scaled))
        return Text(text)
            .lineLimit(1).minimumScaleFactor(0.5)
            .frame(width: labelWidth)
            .position(x: center, y: 11)
    }

    private func annotation(_ text: String, x: CGFloat, width: CGFloat, y: CGFloat) -> some View {
        Text(text).lineLimit(1).minimumScaleFactor(0.6).frame(width: 104)
            .position(x: min(width - 32, max(54, width * x / 369)), y: y)
    }

    private func marker(_ point: CGPoint, in context: inout GraphicsContext, active: Bool) {
        let circle = Path(ellipseIn: CGRect(x: max(0, point.x - 5), y: point.y - 5, width: 10, height: 10))
        context.stroke(circle, with: .color(HomeV2Tokens.Colors.canvas), lineWidth: 4)
        context.fill(circle, with: .color(active ? .white : .gray))
    }
}
