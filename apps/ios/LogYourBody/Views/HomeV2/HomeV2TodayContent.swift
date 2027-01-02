//
// HomeV2TodayContent.swift
// LogYourBody
//
import Foundation

/// One stored reading copied out of `BodyMetrics`, so Today builds off the
/// main actor from plain values.
struct HomeV2TodaySample: Equatable, Sendable {
    let id: String
    let date: Date
    let kilograms: Double?
    let bodyFat: Double?
    let bodyFatCaption: String?
    let ffmi: Double?
    let source: String
    let isManual: Bool
    let photoURL: String?

    /// Imported kilograms outside the manual range stay visible for correction.
    var needsReview: Bool {
        guard let kilograms else { return false }
        return !HomeV2WeightQuality.isWithinSupportedLoggingRange(kilograms)
    }

    /// Owner rows only. Out-of-range imported weights stay; another account's
    /// row never reaches Today. Sources are read for today only.
    static func samples(
        from metrics: [BodyMetrics],
        owner: String?,
        heightCm: Double?,
        now: Date,
        calendar: Calendar = .current
    ) -> [HomeV2TodaySample] {
        metrics.compactMap { metric in
            guard !metric.isExcluded, metric.userId == owner else { return nil }
            let weight = HomeV2EditorialPolicy.weight(in: metric)
            let bodyFat = HomeV2EditorialPolicy.bodyFat(in: metric)
            let photo = PhotoTimelineHUDPolicy.hasUsablePhoto(metric) ? metric.photoUrl : nil
            guard weight != nil || bodyFat != nil || photo != nil else { return nil }
            let isManual = metric.metricSource == .manual
            let isToday = calendar.isDate(metric.date, inSameDayAs: now)
            return HomeV2TodaySample(
                id: metric.id,
                date: metric.date,
                kilograms: weight,
                bodyFat: bodyFat?.percentage,
                bodyFatCaption: bodyFat?.caption,
                ffmi: HomeV2EditorialPolicy.ffmi(in: metric, owner: owner, heightCm: heightCm),
                source: isManual ? HomeV2TodayCopy.typedByYou : (isToday ? metric.provenance.sourceName : ""),
                isManual: isManual,
                photoURL: photo
            )
        }
    }
}

/// Everything Today needs, as values.
struct HomeV2TodayInput: Sendable {
    var samples: [HomeV2TodaySample]
    var stepPoints: [HomeV2TrendReading] = []
    var stepsToday: Int?
    var system: MeasurementSystem = .imperial
    var weightGoalKilograms: Double?
    var now = Date()
    var calendar: Calendar = .current
}

/// What Today draws. Built once per data change by `HomeV2TodayBuilder`.
struct HomeV2TodayContent: Equatable, Sendable {
    enum Lead: Equatable, Sendable {
        case bodyFat
        case weight

        var progressMetric: HomeV2ProgressMetric { self == .bodyFat ? .bodyFat : .weight }
    }

    struct Headline: Equatable, Sendable {
        let lead: Lead
        let caption: String
        let value: String
        let unit: String
        let sentence: String
        let spoken: String
        let date: Date
    }

    struct Row: Equatable, Sendable, Identifiable {
        enum Kind: String, Equatable, Sendable {
            case weight
            case bodyFat = "body_fat"
            case ffmi
            case steps
            case goal
        }

        let kind: Kind
        let title: String
        /// Nil offers "Add".
        let value: String?
        var unit: String?
        var sparkline: HomeV2TrendLineModel?
        var date: Date?
        var spoken: String?

        var id: Kind { kind }
        var identifier: String { "home_v2_\(kind.rawValue)_summary" }

        var progressMetric: HomeV2ProgressMetric? {
            switch kind {
            case .weight, .goal: return .weight
            case .bodyFat: return .bodyFat
            case .ffmi: return .ffmi
            case .steps: return .steps
            }
        }
    }

    struct Photo: Equatable, Sendable {
        let metricID: String
        let url: String
        let date: Date
    }

    struct ClashOption: Equatable, Sendable, Identifiable {
        let id: String
        let value: String
        let unit: String
        let source: String
    }

    struct Clash: Equatable, Sendable {
        let title: String
        let options: [ClashOption]
    }

    var headline: Headline?
    var chart: HomeV2TrendLineModel = .empty
    var chartReadings: [HomeV2TrendReading] = []
    var rows: [Row] = []
    var photo: Photo?
    var asksForCheckIn = false
    var clash: Clash?
    var occupancy: HomeV2TodayPolicy.Occupancy = .dayZero

    static let empty = HomeV2TodayContent()

    /// Nothing logged on this account: the page offers one number.
    var isBrandNew: Bool { occupancy == .dayZero }

    var accent: Lead { headline?.lead ?? .bodyFat }
}

enum HomeV2TodayBuilder {
    static let windowDays = 30
    static let photoWindowDays = 7

    /// Pure and `Sendable` in, value out: call it from a detached task.
    static func build(_ input: HomeV2TodayInput) -> HomeV2TodayContent {
        let calendar = input.calendar
        let now = input.now
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let windowStart = calendar.date(byAdding: .day, value: -windowDays, to: now) ?? now
        let recent = input.samples
            .filter { $0.date >= windowStart && $0.date < dayEnd }
            .sorted { $0.date < $1.date }
        let visible = recent.isEmpty ? input.samples.max { $0.date < $1.date }.map { [$0] } ?? [] : recent
        let unit = HomeV2Copy.displayUnit(input.system)
        let bodyFat = visible.compactMap { sample in sample.bodyFat.map { HomeV2TrendReading(date: sample.date, value: $0) } }
        let weight = visible.compactMap { sample in
            sample.kilograms.map { HomeV2TrendReading(date: sample.date, value: display($0, input.system)) }
        }
        let chartWeight = visible.compactMap { sample -> HomeV2TrendReading? in
            guard let kilograms = sample.kilograms, !sample.needsReview else { return nil }
            return HomeV2TrendReading(date: sample.date, value: display(kilograms, input.system))
        }
        let goal = input.weightGoalKilograms.map { display($0, input.system) }
        let lead = HomeV2TodayPolicy.headline(
            hasBodyFat: !bodyFat.isEmpty, hasWeight: !weight.isEmpty, hasWeightGoal: goal != nil
        )
        let chartLead = HomeV2TodayPolicy.headline(
            hasBodyFat: !bodyFat.isEmpty, hasWeight: !chartWeight.isEmpty, hasWeightGoal: goal != nil
        )
        let goalDate = goal.flatMap { projectedDate(to: $0, readings: chartWeight, now: now, calendar: calendar) }

        var content = HomeV2TodayContent()
        switch lead {
        case .bodyFat:
            let source = visible.last(where: { $0.bodyFat != nil })?.bodyFatCaption
            content.headline = bodyFatHeadline(bodyFat, caption: source, now: now, calendar: calendar)
            content.chartReadings = bodyFat
        case .weight:
            let review = visible.last(where: { $0.kilograms != nil })?.needsReview == true
            content.headline = weightHeadline(
                weight, unit: unit, goal: review ? nil : goal, now: now, calendar: calendar,
                sentence: review ? HomeV2WeightQuality.reviewMessage : nil
            )
            content.chartReadings = chartWeight
        case .none:
            break
        }
        if !content.chartReadings.isEmpty, !recent.isEmpty {
            var projection: HomeV2TrendReading?
            if chartLead == .weight, let goal, let goalDate {
                projection = HomeV2TrendReading(date: goalDate, value: goal)
            }
            content.chart = HomeV2TrendLineModel.prepare(
                readings: content.chartReadings,
                goal: projection,
                axisLabelCount: projection == nil ? 4 : 3,
                todayLabel: HomeV2TodayCopy.title,
                now: now,
                calendar: calendar
            )
        }
        let series = Series(
            weight: weight, bodyFat: bodyFat, steps: stepReadings(input, windowStart: windowStart, dayEnd: dayEnd)
        )
        content.rows = rows(
            lead: lead, recent: visible, series: series, stepsToday: input.stepsToday, unit: unit,
            goal: goal.map { (value: $0, date: goalDate) }
        )
        let photoStart = calendar.date(byAdding: .day, value: -photoWindowDays, to: now) ?? now
        if let sample = recent.last(where: { $0.photoURL != nil && $0.date >= photoStart }), let url = sample.photoURL {
            content.photo = .init(metricID: sample.id, url: url, date: sample.date)
        }
        let today = recent.filter { calendar.isDate($0.date, inSameDayAs: now) }
        content.asksForCheckIn = HomeV2TodayPolicy.asksForCheckIn(readingsToday: today.count, stepsToday: input.stepsToday)
        content.clash = clash(in: today, system: input.system, unit: unit, calendar: calendar)
        content.occupancy = HomeV2TodayPolicy.occupancy(
            historyCount: input.samples.count, recentCount: recent.count, todayCount: today.count
        )
        return content
    }

    static func display(_ kilograms: Double, _ system: MeasurementSystem) -> Double {
        system == .imperial ? kilograms.kgToLbs : kilograms
    }

    /// "Body fat", "Body fat, yesterday" or "Body fat, Dec 19".
    static func caption(_ title: String, date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return title }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "\(title), \(HomeV2TodayCopy.yesterday)"
        }
        return "\(title), \(shortDate(date, calendar: calendar))"
    }

    static func shortDate(_ date: Date, calendar: Calendar) -> String {
        date.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated).day())
    }

    private static func bodyFatHeadline(
        _ readings: [HomeV2TrendReading], caption source: String?, now: Date, calendar: Calendar
    ) -> HomeV2TodayContent.Headline? {
        guard let latest = readings.last else { return nil }
        let value = String(format: "%.1f", latest.value)
        let title = caption(HomeV2TodayCopy.bodyFat, date: latest.date, now: now, calendar: calendar)
        let delta = readings.count > 1 ? latest.value - readings[0].value : nil
        let sentence = HomeV2Copy.changeSentence(delta: delta, unit: HomeV2TodayCopy.points)
        let spoken = ["\(title) \(value) percent.", source.map { "\($0)." }, "\(sentence)."].compactMap { $0 }
        return .init(lead: .bodyFat, caption: title, value: value, unit: "%", sentence: sentence,
                     spoken: spoken.joined(separator: " "), date: latest.date)
    }

    private static func weightHeadline(
        _ readings: [HomeV2TrendReading], unit: String, goal: Double?, now: Date, calendar: Calendar,
        sentence override: String? = nil
    ) -> HomeV2TodayContent.Headline? {
        guard let latest = readings.last else { return nil }
        let value = String(format: "%.1f", latest.value)
        let title = caption(HomeV2TodayCopy.weight, date: latest.date, now: now, calendar: calendar)
        let sentence: String
        if let override {
            sentence = override
        } else if let goal {
            sentence = HomeV2TodayCopy.toGo(amount: abs(goal - latest.value), unit: unit)
        } else {
            sentence = HomeV2Copy.changeSentence(delta: readings.count > 1 ? latest.value - readings[0].value : nil, unit: unit)
        }
        return .init(lead: .weight, caption: title, value: value, unit: unit, sentence: sentence,
                     spoken: "\(title) \(value) \(unit). \(sentence).", date: latest.date)
    }

    private struct Series {
        let weight: [HomeV2TrendReading]
        let bodyFat: [HomeV2TrendReading]
        let steps: [HomeV2TrendReading]
    }

    private static func rows(
        lead: HomeV2TodayPolicy.Headline,
        recent: [HomeV2TodaySample],
        series: Series,
        stepsToday: Int?,
        unit: String,
        goal: (value: Double, date: Date?)?
    ) -> [HomeV2TodayContent.Row] {
        guard lead != .none else { return [] }
        let weight = series.weight
        let bodyFat = series.bodyFat
        let steps = series.steps
        var rows: [HomeV2TodayContent.Row] = []
        let ffmi = recent.compactMap { sample in sample.ffmi.map { HomeV2TrendReading(date: sample.date, value: $0) } }
        if lead == .bodyFat {
            if let latest = weight.last {
                rows.append(.init(kind: .weight, title: HomeV2TodayCopy.weight, value: String(format: "%.1f", latest.value),
                                  unit: unit, sparkline: sparkline(weight)))
            }
            if let latest = ffmi.last {
                rows.append(.init(kind: .ffmi, title: HomeV2TodayCopy.ffmi, value: String(format: "%.1f", latest.value),
                                  sparkline: sparkline(ffmi)))
            }
        } else {
            if let goal {
                let spokenDate = goal.date.map { ", \(HomeV2TodayCopy.onPaceFor) \($0.formatted(.dateTime.month(.wide).day()))" }
                rows.append(.init(kind: .goal, title: HomeV2TodayCopy.goal, value: goalText(goal.value), unit: unit,
                                  date: goal.date,
                                  spoken: "\(HomeV2TodayCopy.goal) \(goalText(goal.value)) \(unit)\(spokenDate ?? "")"))
            }
            let latestBodyFat = bodyFat.last.map { String(format: "%.1f", $0.value) }
            rows.append(.init(kind: .bodyFat, title: HomeV2TodayCopy.bodyFat, value: latestBodyFat,
                              unit: latestBodyFat == nil ? nil : "%", sparkline: sparkline(bodyFat)))
        }
        if let stepsToday, stepsToday > 0 {
            rows.append(.init(kind: .steps, title: HomeV2TodayCopy.steps, value: stepsToday.formatted(),
                              sparkline: sparkline(steps)))
        }
        return rows
    }

    private static func sparkline(_ readings: [HomeV2TrendReading]) -> HomeV2TrendLineModel? {
        guard readings.count > 1 else { return nil }
        return HomeV2TrendLineModel.prepare(readings: readings, axisLabelCount: 0)
    }

    private static func goalText(_ value: Double) -> String {
        abs(value.rounded() - value) < 0.05 ? String(format: "%.0f", value) : String(format: "%.1f", value)
    }

    private static func stepReadings(_ input: HomeV2TodayInput, windowStart: Date, dayEnd: Date) -> [HomeV2TrendReading] {
        input.stepPoints.filter { $0.date >= windowStart && $0.date < dayEnd }.sorted { $0.date < $1.date }
    }

    /// The day the 30-day pace reaches the goal, within a year; nil when the
    /// readings move away from it or cover less than a week.
    static func projectedDate(
        to goal: Double, readings: [HomeV2TrendReading], now: Date, calendar: Calendar
    ) -> Date? {
        guard let first = readings.first, let last = readings.last else { return nil }
        let days = last.date.timeIntervalSince(first.date) / 86_400
        guard days >= 7 else { return nil }
        let rate = (last.value - first.value) / days
        let remaining = goal - last.value
        guard abs(remaining) >= 0.05, rate != 0, rate.sign == remaining.sign else { return nil }
        let needed = remaining / rate
        guard needed.isFinite, needed <= 365 else { return nil }
        return calendar.date(byAdding: .day, value: Int(needed.rounded(.up)), to: calendar.startOfDay(for: now))
    }

    private static func clash(
        in today: [HomeV2TodaySample], system: MeasurementSystem, unit: String, calendar: Calendar
    ) -> HomeV2TodayContent.Clash? {
        let readings = today.compactMap { sample in
            sample.kilograms.map {
                HomeV2TodayPolicy.Reading(id: sample.id, date: sample.date, kilograms: $0, source: sample.source)
            }
        }
        guard let clashing = HomeV2TodayPolicy.clash(in: readings, calendar: calendar), let first = clashing.first else {
            return nil
        }
        let time = first.date.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).hour().minute())
        return .init(
            title: HomeV2TodayCopy.clashTitle(time: time),
            options: clashing.map { reading in
                .init(id: reading.id, value: String(format: "%.1f", display(reading.kilograms, system)), unit: unit,
                      source: reading.source)
            }
        )
    }
}
