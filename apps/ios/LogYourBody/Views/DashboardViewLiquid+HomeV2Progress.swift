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
        .readerWidth()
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
        // The stored series is rounded for reading, which draws a small change as a staircase.
        let masses = MetricsInterpolationService.shared.makeWeightInterpolationContext(for: history)
        let fats = MetricsInterpolationService.shared.makeBodyFatInterpolationContext(for: history)
        let muscle = ffmi.map { point -> ProgressPoint in
            guard let height, let kg = masses?.trendWeight(for: point.date)?.value,
                  let percent = fats?.estimate(for: point.date)?.value,
                  let exact = UnitConversion.calculateFFMI(weightKg: kg, bodyFatPercentage: percent, heightCm: height)
            else { return point }
            return ProgressPoint(date: point.date, value: exact, presence: point.presence)
        }
        var periods = [HomeV2ProgressMetric: ProgressPeriod]()
        for (metric, data) in [(HomeV2ProgressMetric.weight, weights), (.bodyFat, fatReadings),
                               (.steps, Array(days.values)), (.ffmi, muscle)] {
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
                if let kg = masses?.trendWeight(for: date)?.value, let percent = fats?.estimate(for: date)?.value {
                    let lean = kg * (1 - percent / 100)
                    period.lean = String(format: "%.1f", system == .imperial ? lean * 2.20462 : lean)
                }
                let inches = Int((height / 2.54).rounded())
                period.height = system == .imperial ? "\(inches / 12)′ \(inches % 12)″" : "\(Int(height.rounded())) cm"
            }
            if metric == .ffmi {
                period.sourceRows = sourceRows(height: period.height, unit: unit, now: now)
            }
            period.wider = ProgressPeriod.wider(than: range, points: data, now: now)
            period.card = period.snapshot()
            periods[metric] = period
        }
        return periods
    }

    /// The readings FFMI is worked out from: the newest of each, and where it came from.
    private func sourceRows(height: String?, unit: String, now: Date) -> [ProgressSourceRow] {
        let past = history.filter { !$0.isExcluded && $0.date <= now }
        var rows = [ProgressSourceRow]()
        if let row = past.filter({ $0.weight != nil }).max(by: { $0.date < $1.date }), let kilograms = row.weight {
            let value = system == .imperial ? kilograms.kgToLbs : kilograms
            rows.append(.init(
                title: HomeV2ProgressMetric.weight.title, note: HomeV2Provenance.label(for: row, field: .weight),
                value: String(format: "%.1f", value), unit: unit, date: row.date
            ))
        }
        if let row = past.filter({ $0.bodyFatPercentage != nil }).max(by: { $0.date < $1.date }),
           let percent = row.bodyFatPercentage {
            rows.append(.init(
                title: HomeV2ProgressMetric.bodyFat.title, note: HomeV2Provenance.label(for: row, field: .bodyFat),
                value: String(format: "%.1f", percent), unit: "%", date: row.date
            ))
        }
        if let height { rows.append(.init(title: "Height", value: height)) }
        return rows
    }
}

struct ProgressComposition {
    let lean, fat: Int // Signed tenths. Assign the rounding residual once.
    let leanPath, fatPath: Path

    func signed(_ tenths: Int) -> String {
        String(format: "%+.1f", Double(tenths) / 10).replacingOccurrences(of: "-", with: "−")
    }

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
    var sourceRows = [ProgressSourceRow]()
    /// The next range up that has readings, when this one has none.
    var wider: ProgressWider?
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

    static func wider(than range: TimeRange, points: [ProgressPoint], now: Date) -> ProgressWider? {
        let ranges = HomeV2TrendPolicy.visibleRanges
        guard let index = ranges.firstIndex(of: range) else { return nil }
        return ranges.dropFirst(index + 1).lazy.compactMap { wider in
            let readings = MetricObservationSummary.window(points, range: wider, now: now)
            return readings.isEmpty ? nil : ProgressWider(range: wider, count: readings.count)
        }.first
    }

    /// Where the number comes from, in the drawer behind its source.
    func provenance(_ point: ProgressPoint) -> HomeV2ProvenanceDetail? {
        guard let detail = HomeV2MetricEditorial.progressProvenance(metric: metric, bodyFatSource: source(point)) else {
            return nil
        }
        let number = metric == .bodyFat ? "\(value(point))%" : value(point)
        return HomeV2ProvenanceDetail(
            chip: detail.chip, title: "Where \(number) comes from", body: HomeV2ProgressCopy.sourceBody(metric),
            rows: sourceRows(for: point)
        )
    }

    /// FFMI lists what it is made of; a measured number has the one reading.
    private func sourceRows(for point: ProgressPoint) -> [ProgressSourceRow] {
        guard metric == .bodyFat else { return sourceRows }
        return [.init(title: metric.title, note: source(point), value: value(point), unit: unit, date: point.date)]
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
        // FFMI is shown to a tenth on both ends, so its change is the difference between those two.
        let delta = metric == .ffmi
            ? ((10 * point.value).rounded() - (10 * first.value).rounded()) / 10
            : (10 * (point.value - first.value)).rounded() / 10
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
    /// The low and the newest reading: always within reach, and felt a little more. Steps have no low to look for.
    let landmarks: [Int]
    var positions: [CGPoint] = []
    /// Where a smoothed line passes each reading. Empty when the line goes through the readings themselves.
    var averages: [ProgressPoint] = []
    var averagePositions: [CGPoint] = []
    var runs: [Run] = []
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
        let lowest = metric == .steps ? nil : data.indices.min { data[$0].value < data[$1].value }
        landmarks = [lowest, data.indices.last].compactMap { $0 }
        ticks = Self.ticks(from: domain.lowerBound, to: domain.upperBound, calendar: calendar)
        guard let low, let best else { return }
        let duration = domain.upperBound.timeIntervalSince(domain.lowerBound)
        func x(_ date: Date) -> CGFloat {
            min(369, max(0, date.timeIntervalSince(domain.lowerBound) / duration * 369))
        }
        func y(_ value: Double) -> CGFloat {
            // FFMI moves by hundredths from day to day. Less than a point never fills the plot.
            let span = max(best.value - low.value, metric == .ffmi ? 1 : 0)
            let top = (best.value + low.value + span) / 2
            return span > 0 ? 14 + 139 * min(1, max(0, (top - value) / span)) : 85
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
            guard !sparse else { continue }
            var point = positions[i]
            if metric == .weight {
                let day = calendar.startOfDay(for: reading.date)
                let cutoff = calendar.date(byAdding: .day, value: -6, to: day) ?? day
                sum += reading.value
                while left < i && data[left].date < cutoff {
                    sum -= data[left].value
                    left += 1
                }
                let mean = sum / Double(i - left + 1)
                point.y = y(mean)
                averages.append(ProgressPoint(date: reading.date, value: mean, presence: reading.presence))
                averagePositions.append(point)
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

    /// What the line says on a reading's day. A moving finger follows the line, so the scatter of
    /// single weigh-ins doesn't throw the number about; resting on a day shows its own reading.
    func average(on reading: ProgressPoint) -> ProgressPoint? {
        averages.first { $0.date == reading.date }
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
}
