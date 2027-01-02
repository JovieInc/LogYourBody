//
// CheckInHistory.swift
// LogYourBody
//
import CoreData
import Foundation
import Observation

/// One stored reading, reduced to what the check-in needs. Weight is in kilograms.
struct CheckInReading: Equatable, Sendable {
    let date: Date
    let localDate: String
    let weightKilograms: Double?
    let bodyFat: Double?
    let bodyFatMethod: String?
}

extension CheckInReading {
    init?(metric: BodyMetrics) {
        guard !metric.isExcluded else { return nil }
        let weight = HomeV2WeightQuality.isWithinSupportedLoggingRange(metric.weight) ? metric.weight : nil
        let fat = metric.bodyFatPercentage.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        guard weight != nil || fat != nil else { return nil }
        self.init(
            date: metric.date,
            localDate: metric.localDate,
            weightKilograms: weight,
            bodyFat: fat,
            bodyFatMethod: fat == nil ? nil : metric.bodyFatMethod
        )
    }
}

/// Everything the check-in derives from history, built once off the main actor.
struct CheckInHistory: Equatable, Sendable {
    /// Oldest first.
    let readings: [CheckInReading]
    let weightTrend: HomeV2TrendLineModel
    let bodyFatTrend: HomeV2TrendLineModel
    let loggedDays: Set<String>
    let lastBodyFatMethod: String?
    /// The last date each dated source (DEXA, body scan) was used, by raw value.
    let lastDateByMethod: [String: Date]

    static let empty = CheckInHistory(
        readings: [], weightTrend: .empty, bodyFatTrend: .empty,
        loggedDays: [], lastBodyFatMethod: nil, lastDateByMethod: [:]
    )

    static let windowDays = 30
    static let fallbackCount = 8

    /// Pure and `Sendable`: call it from a background task, never from `body`.
    static func prepare(readings: [CheckInReading], now: Date = Date(), calendar: Calendar = .current) -> CheckInHistory {
        let ordered = readings.sorted { $0.date < $1.date }
        let start = calendar.date(byAdding: .day, value: -windowDays, to: now) ?? now
        func trend(_ value: KeyPath<CheckInReading, Double?>) -> HomeV2TrendLineModel {
            let all = ordered.compactMap { reading in
                reading[keyPath: value].map { HomeV2TrendReading(date: reading.date, value: $0) }
            }
            let recent = all.filter { $0.date >= start && $0.date <= now }
            let shown = recent.count > 1 ? recent : Array(all.suffix(fallbackCount))
            return HomeV2TrendLineModel.prepare(readings: shown, now: now, calendar: calendar)
        }
        var lastDates: [String: Date] = [:]
        var lastMethod: String?
        for reading in ordered where reading.bodyFat != nil {
            if let method = reading.bodyFatMethod { lastMethod = method }
            if let known = CheckInSource.knownMethod(reading.bodyFatMethod),
               CheckInSource.datedMethods.contains(known) {
                lastDates[known.rawValue] = reading.date
            }
        }
        return CheckInHistory(
            readings: ordered,
            weightTrend: trend(\.weightKilograms),
            bodyFatTrend: trend(\.bodyFat),
            loggedDays: Set(ordered.map(\.localDate)),
            lastBodyFatMethod: lastMethod,
            lastDateByMethod: lastDates
        )
    }

    /// The latest reading with a value strictly before the given day.
    func latest(
        before date: Date, with value: KeyPath<CheckInReading, Double?>, calendar: Calendar = .current
    ) -> CheckInReading? {
        var index = firstIndex(onOrAfter: calendar.startOfDay(for: date)) - 1
        while index >= 0 {
            if readings[index][keyPath: value] != nil { return readings[index] }
            index -= 1
        }
        return nil
    }

    /// The latest reading with a value on the given day.
    func latest(
        on date: Date, with value: KeyPath<CheckInReading, Double?>, calendar: Calendar = .current
    ) -> CheckInReading? {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        var index = firstIndex(onOrAfter: end) - 1
        while index >= 0, readings[index].date >= start {
            if readings[index][keyPath: value] != nil { return readings[index] }
            index -= 1
        }
        return nil
    }

    private func firstIndex(onOrAfter date: Date) -> Int {
        var low = 0
        var high = readings.count
        while low < high {
            let middle = (low + high) / 2
            if readings[middle].date < date {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }
}

/// Reads the person's body readings on a background context.
enum CheckInHistoryReader {
    static func readings(userId: String) async -> [CheckInReading] {
        let context = CoreDataManager.shared.persistentContainer.newBackgroundContext()
        return await context.perform {
            let request: NSFetchRequest<CachedBodyMetrics> = CachedBodyMetrics.fetchRequest()
            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                NSPredicate(format: "userId == %@", userId),
                NSPredicate(format: "isMarkedDeleted == %@", NSNumber(value: false))
            ])
            request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: true)]
            guard let rows = try? context.fetch(request) else { return [] }
            return rows.compactMap { $0.toBodyMetrics() }.compactMap(CheckInReading.init(metric:))
        }
    }

    /// The newest saved photo. A few rows are read so one without a usable address doesn't hide the next.
    static func lastPhoto(userId: String) async -> CheckInLastPhoto? {
        let context = CoreDataManager.shared.persistentContainer.newBackgroundContext()
        return await context.perform {
            let request: NSFetchRequest<CachedBodyMetrics> = CachedBodyMetrics.fetchRequest()
            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                NSPredicate(format: "userId == %@", userId),
                NSPredicate(format: "isMarkedDeleted == %@", NSNumber(value: false)),
                NSPredicate(format: "photoUrl != nil AND photoUrl != ''")
            ])
            request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)]
            request.fetchLimit = 5
            guard let rows = try? context.fetch(request) else { return nil }
            return rows.compactMap { $0.toBodyMetrics() }.compactMap { metric in
                guard !metric.isExcluded, let url = metric.photoUrl, !url.isEmpty else { return nil }
                return CheckInLastPhoto(url: url, date: metric.date)
            }.first
        }
    }
}

/// History for one open check-in. The main actor only assigns the finished value.
@MainActor @Observable
final class CheckInHistoryStore {
    private(set) var history = CheckInHistory.empty
    private(set) var lastPhoto: CheckInLastPhoto?
    private(set) var isLoaded = false
    private var loadedUserID: String?

    func load(userId: String?) async {
        guard let userId else {
            history = .empty
            lastPhoto = nil
            isLoaded = true
            return
        }
        guard loadedUserID != userId || !isLoaded else { return }
        let built = await Task.detached(priority: .userInitiated) { () -> CheckInHistory in
            let readings = await CheckInHistoryReader.readings(userId: userId)
            return CheckInHistory.prepare(readings: readings)
        }.value
        let photo = await CheckInHistoryReader.lastPhoto(userId: userId)
        guard !Task.isCancelled else { return }
        history = built
        lastPhoto = photo
        loadedUserID = userId
        isLoaded = true
    }

    /// Reload after a save so the chart and dots include the new reading.
    func invalidate() {
        isLoaded = false
    }
}
