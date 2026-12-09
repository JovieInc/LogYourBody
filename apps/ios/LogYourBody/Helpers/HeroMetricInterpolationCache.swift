import Foundation
import Observation

@MainActor
@Observable
final class HeroMetricInterpolationCache {
    struct Values: Equatable, Sendable {
        let weight: Double?
        let bodyFat: Double?
        let ffmi: Double?
        let trendWeight: Double?
        let headlineTrendWeight: Double?
    }

    typealias Snapshot = [String: Values]
    typealias Builder = @Sendable ([BodyMetrics], Double?) -> Snapshot

    private var snapshot: Snapshot = [:]
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    func values(for metric: BodyMetrics) -> Values {
        snapshot[metric.id] ?? Values(
            weight: metric.isExcluded ? nil : metric.weight,
            bodyFat: metric.isExcluded ? nil : metric.bodyFatPercentage,
            ffmi: nil,
            trendWeight: nil,
            headlineTrendWeight: nil
        )
    }

    @discardableResult
    func refresh(
        metrics: [BodyMetrics],
        heightInches: Double?,
        build: @escaping Builder = { buildSnapshot(metrics: $0, heightInches: $1) },
        didPublish: @escaping @MainActor () -> Void = {}
    ) -> Task<Void, Never> {
        refreshTask?.cancel()
        let task = Task {
            guard !Task.isCancelled else { return }
            let worker = Task.detached(priority: .userInitiated) {
                build(metrics, heightInches)
            }
            let result = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled else { return }
            snapshot = result
            didPublish()
        }
        refreshTask = task
        return task
    }

    func reset() {
        refreshTask?.cancel()
        refreshTask = nil
        snapshot = [:]
    }

    nonisolated static func buildSnapshot(metrics: [BodyMetrics], heightInches: Double?) -> Snapshot {
        let service = MetricsInterpolationService.shared
        let weight = service.makeWeightInterpolationContext(for: metrics)
        let bodyFat = service.makeBodyFatInterpolationContext(for: metrics)
        let ffmi = heightInches.flatMap { height in
            height.isFinite && height > 0
                ? service.makeFFMIInterpolationContext(for: metrics, heightInches: height) : nil
        }
        let headline = HomeV2WeightQuality.trendContext(for: metrics)
        var result = Snapshot(minimumCapacity: metrics.count)
        for metric in metrics.sorted(by: { $0.date < $1.date }) {
            guard !Task.isCancelled else { return [:] }
            let canShowTrend = !metric.isExcluded &&
                (metric.weight == nil || HomeV2WeightQuality.isWithinSupportedLoggingRange(metric.weight))
            result[metric.id] = Values(
                weight: (metric.isExcluded ? nil : metric.weight) ?? weight?.estimate(for: metric.date)?.value,
                bodyFat: (metric.isExcluded ? nil : metric.bodyFatPercentage) ?? bodyFat?.estimate(for: metric.date)?.value,
                ffmi: ffmi?.estimate(for: metric.date)?.value,
                trendWeight: weight?.trendWeight(for: metric.date)?.value,
                headlineTrendWeight: canShowTrend ? headline?.trendWeight(for: metric.date)?.value : nil
            )
        }
        return result
    }
}
