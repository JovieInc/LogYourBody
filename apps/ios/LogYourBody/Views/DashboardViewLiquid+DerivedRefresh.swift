import SwiftUI
import Charts
import CoreData

extension DashboardViewLiquid {
    func scheduleDashboardDerivedStateRefresh(
        rebuildDailyMetricsLookup: Bool = false,
        animatedIndex: Int? = nil
    ) {
        // Scrub hot path: index-only updates must NOT rebuild weekly/monthly/yearly
        // global timeline buckets (that is multi-ms main-thread work and causes jank).
        if let animatedIndex, !rebuildDailyMetricsLookup {
            Task { @MainActor in
                guard !viewModel.bodyMetrics.isEmpty else { return }
                PerfSignpost.measure("dashboard_scrub_refresh") {
                    updateAnimatedValues(for: animatedIndex, animate: false)
                }
            }
            return
        }

        Task { @MainActor in
            await Task.yield()

            PerfSignpost.measure("dashboard_derived_refresh") {
                if rebuildDailyMetricsLookup {
                    rebuildDailyMetricsLookupCache()
                }

                refreshGlobalTimelineStore()

                if let animatedIndex, !viewModel.bodyMetrics.isEmpty {
                    updateAnimatedValues(for: animatedIndex, animate: true)
                }
            }
        }
    }

    func refreshGlobalTimelineStore() {
        guard let owner = authManager.captureAccountSession()?.subject else {
            globalTimelineStore.reset()
            return
        }
        let heightInches = convertHeightToInches(
            height: authManager.currentUser?.profile?.height,
            heightUnit: authManager.currentUser?.profile?.heightUnit
        )

        globalTimelineStore.updateMetrics(
            bodyMetrics.first?.userId == owner ? bodyMetrics : [],
            dailyMetrics: recentDailyMetrics.first?.userId == owner ? recentDailyMetrics : [],
            heightInches: heightInches
        )
    }

    func refreshHeroInterpolation(with metrics: [BodyMetrics]) {
        guard let owner = authManager.captureAccountSession()?.subject, metrics.first?.userId == owner else {
            heroInterpolationCache.reset()
            return
        }
        let heightInches = convertHeightToInches(
            height: authManager.currentUser?.profile?.height,
            heightUnit: authManager.currentUser?.profile?.heightUnit
        )
        heroInterpolationCache.refresh(metrics: metrics, heightInches: heightInches, didPublish: {
            updateAnimatedValues(for: selectedIndex, animate: false)
        })
    }

    func refreshDashboardHistoryDerivations() {
        refreshHeroInterpolation(with: bodyMetrics)
        refreshGlobalTimelineStore()
    }

    func resetDashboardHistoryForAccountChange() {
        clearDatedTimelineContext()
        heroInterpolationCache.reset()
        globalTimelineStore.reset()
        refreshDashboardHistoryDerivations()
    }
}
