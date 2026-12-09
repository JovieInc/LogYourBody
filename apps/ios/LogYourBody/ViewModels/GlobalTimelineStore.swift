import Foundation
import SwiftUI

@MainActor
final class GlobalTimelineStore: ObservableObject {
    @Published private(set) var cursor: GlobalTimelineCursor?
    @Published private(set) var weeklyBuckets: [GlobalTimelineBucket] = []
    @Published private(set) var monthlyBuckets: [GlobalTimelineBucket] = []
    @Published private(set) var yearlyBuckets: [GlobalTimelineBucket] = []

    typealias BucketBuilder = @Sendable (
        GlobalTimelineScale, [BodyMetrics], [DailyMetrics], Double?
    ) -> [GlobalTimelineBucket]

    private let calendar: Calendar?
    private let bucketBuilder: BucketBuilder?
    private var contentSignature: ContentSignature?
    private var refreshTask: Task<Void, Never>?

    private struct ContentSignature: Equatable {
        let metrics: [BodyMetrics]
        let dailyMetrics: [DailySignature]
        let heightInches: Double?
        let interpolationCalendar: Calendar
    }

    private struct DailySignature: Equatable {
        let id: String
        let userId: String
        let date: Date
        let steps: Int?

        init(_ metric: DailyMetrics) {
            id = metric.id
            userId = metric.userId
            date = metric.date
            steps = metric.steps
        }
    }

    init(calendar: Calendar? = nil, bucketBuilder: BucketBuilder? = nil) {
        self.calendar = calendar
        self.bucketBuilder = bucketBuilder
    }

    // MARK: - Public API

    @discardableResult
    func updateMetrics(
        _ metrics: [BodyMetrics],
        dailyMetrics: [DailyMetrics] = [],
        heightInches: Double? = nil
    ) -> Task<Void, Never>? {
        // Compare values, not just IDs or timestamps: imports can correct an
        // existing measurement without changing either. Selection is not content.
        let signature = ContentSignature(
            metrics: metrics,
            dailyMetrics: dailyMetrics.map(DailySignature.init),
            heightInches: heightInches,
            interpolationCalendar: .current
        )
        guard signature != contentSignature else {
            restoreCursor()
            return nil
        }
        contentSignature = signature
        refreshTask?.cancel()
        let calendar = self.calendar ?? signature.interpolationCalendar
        let bucketBuilder = self.bucketBuilder
        let task = Task {
            guard !Task.isCancelled else { return }
            let worker = Task.detached(priority: .utility) {
                let service = GlobalTimelineService(calendar: calendar)
                func build(_ scale: GlobalTimelineScale) -> [GlobalTimelineBucket] {
                    guard !Task.isCancelled else { return [] }
                    return bucketBuilder?(scale, metrics, dailyMetrics, heightInches)
                        ?? service.makeBuckets(
                            for: scale, metrics: metrics, dailyMetrics: dailyMetrics, heightInches: heightInches
                        )
                }
                return (weekly: build(.week), monthly: build(.month), yearly: build(.year))
            }
            let buckets = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled else { return }
            weeklyBuckets = buckets.weekly
            monthlyBuckets = buckets.monthly
            yearlyBuckets = buckets.yearly
            restoreCursor()
        }
        refreshTask = task
        return task
    }

    func reset() {
        refreshTask?.cancel()
        refreshTask = nil
        contentSignature = nil
        weeklyBuckets = []
        monthlyBuckets = []
        yearlyBuckets = []
        cursor = nil
    }

    private func restoreCursor() {
        if cursor.flatMap({ bucket(for: $0) }) == nil {
            // The weekly buckets already contain everything needed for the
            // initial cursor; avoid constructing the same scale a fourth time.
            cursor = weeklyBuckets.last.map {
                GlobalTimelineCursor(date: $0.endDate, scale: .week, bucketId: $0.id)
            }
        }
    }

    func bucket(for cursor: GlobalTimelineCursor) -> GlobalTimelineBucket? {
        switch cursor.scale {
        case .week:
            return weeklyBuckets.first { $0.id == cursor.bucketId }
        case .month:
            return monthlyBuckets.first { $0.id == cursor.bucketId }
        case .year:
            return yearlyBuckets.first { $0.id == cursor.bucketId }
        }
    }

    func updateCursor(_ newCursor: GlobalTimelineCursor) {
        guard newCursor != cursor else { return }
        cursor = newCursor
    }

    func selectToday() {
        guard let latestWeek = weeklyBuckets.last else { return }
        cursor = GlobalTimelineCursor(
            date: latestWeek.endDate,
            scale: .week,
            bucketId: latestWeek.id
        )
    }
}
