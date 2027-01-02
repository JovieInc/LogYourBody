//
// DashboardViewLiquid+HomeV2.swift
// LogYourBody
//
import SwiftUI

extension DashboardViewLiquid {
    /// Home v2 owns the Today page: its own header and composer replace the chat composer.
    var isHomeV2CheckIn: Bool {
        HomeV2Policy.isEnabled() && selectedPhotoTimelineRootPage == .timeline && !isHomeChatExpanded
    }

    /// The plain v2 chrome (headers without a menu, LYB-433) on every v2 root page, Ask included.
    var isHomeV2Chrome: Bool {
        HomeV2Policy.isEnabled()
    }

    var homeV2DisplayUnit: String {
        HomeV2Copy.displayUnit(currentMeasurementSystem)
    }

    var homeV2RecentReadingsSheet: some View {
        HomeV2RecentReadings(
            store: healthSyncPresentation,
            unit: homeV2DisplayUnit,
            correctionsEnabled: AppServicePorts.analyticsTracker.isFeatureEnabled(
                flagKey: MetricCorrectionService.featureGate
            ),
            ownsSession: authManager.ownsAccountSession,
            onChanged: {
                if let userId = authManager.currentUser?.id {
                    BodyScoreCache.shared.invalidate(for: userId)
                    BodyScoreRecalculationService.shared.scheduleRecalculation()
                }
                Task { await refreshHomeV2AfterWrite(selecting: nil) }
            }
        )
    }

    var homeV2InsightMetrics: [BodyMetrics] {
        bodyMetrics.filter {
            !$0.isExcluded && ($0.weight == nil || HomeV2WeightQuality.isWithinSupportedLoggingRange($0.weight))
        }
    }

    /// A retained selection is used only when it is still one of today's stored
    /// samples. An older selection never becomes Today.
    func homeV2DisplayedTodayMetric() -> BodyMetrics? {
        let owner = authManager.currentUser?.id
        let today = HomeV2TimelinePolicy.metrics(
            onSameDayAs: Date(), in: bodyMetrics.filter { !$0.isExcluded }, owner: owner
        )
        if let selection = homeV2TimelineSelection,
           let retained = today.first(where: { $0.userId == selection.id.owner && $0.id == selection.id.record }) {
            return retained
        }
        return today.max { $0.date < $1.date }
    }

    /// The ID remains authoritative when a background refresh inserts, reorders or deletes rows.
    func reconcileHomeV2Timeline(with metrics: [BodyMetrics]) {
        guard layoutMode == .photoTimelineHUD, HomeV2Policy.isEnabled() else { return }
        let owner = authManager.currentUser?.id
        let snapshot = HomeV2TimelinePolicy.Snapshot(metrics: metrics, owner: owner)
        let selected = snapshot.reconcile(homeV2TimelineSelection)
        homeV2Timeline = snapshot
        homeV2TimelineSelection = selected
        selectedIndex = selected.flatMap { snapshot.sourceIndex(for: $0.id) } ?? 0
        timelinePlayhead.updateContent(
            metrics: metrics,
            owner: owner,
            heightCm: authManager.currentUser?.profile?.height
        )
        if case .metric = timelinePlayhead.axis,
           let playheadID = timelinePlayhead.playhead?.entryID,
           let index = snapshot.sourceIndex(for: playheadID),
           let clamped = snapshot.selection(atSourceIndex: index) {
            homeV2TimelineSelection = clamped
            selectedIndex = index
        } else if let selected {
            timelinePlayhead.select(selected.id)
        }
    }

    func recordHomeV2TimelineSelection(at index: Int) {
        guard layoutMode == .photoTimelineHUD, HomeV2Policy.isEnabled(),
              let selection = homeV2Timeline.selection(atSourceIndex: index),
              selection.id.owner == authManager.currentUser?.id else { return }
        homeV2TimelineSelection = selection
        timelinePlayhead.select(selection.id)
    }

    func selectHomeV2TimelineEntry(_ id: HomeV2TimelinePolicy.EntryID) {
        guard id.owner == authManager.currentUser?.id,
              let index = homeV2Timeline.sourceIndex(for: id),
              let selection = homeV2Timeline.selection(atSourceIndex: index) else { return }
        homeV2TimelineSelection = selection
        selectedIndex = index
        timelinePlayhead.select(id)
    }

    /// Loading, offline or Apple Health off, in that order; nil when all is well.
    var homeV2SystemState: HomeV2SystemState? {
        let isAuthorized = HealthKitManager.shared.isAuthorized
        HomeV2SystemStatePolicy.recordAuthorization(isAuthorized)
        return HomeV2SystemStatePolicy.state(
            hasLoadedInitialData: viewModel.hasLoadedInitialData,
            isOnline: realtimeSyncManager.isOnline,
            healthSyncEnabled: UserDefaults.standard.object(forKey: Constants.healthKitSyncEnabledKey) as? Bool ?? true,
            healthAuthorized: isAuthorized,
            healthEverAuthorized: UserDefaults.standard.bool(forKey: HomeV2SystemStatePolicy.everAuthorizedKey),
            hasHealthData: bodyMetrics.contains { $0.metricSource == .healthKit }
        )
    }

    struct HomeV2StepsRequest: Hashable {
        let key: HomeV2DailyStepsReader.Key?
        let revisions: [String]
    }

    /// Refresh after a real daily-row publication, including a corrected same-day total.
    func homeV2StepsRequest(on date: Date) -> HomeV2StepsRequest {
        let ownership = authManager.captureAccountSession()
        let rows = recentDailyMetrics + (dailyMetrics.map { [$0] } ?? [])
        return HomeV2StepsRequest(
            key: homeV2StepsReader.key(for: date, ownership: ownership),
            revisions: rows.filter {
                $0.userId == ownership?.subject && Calendar.current.isDate($0.date, inSameDayAs: date)
            }.map { "\($0.id)|\($0.steps.map(String.init) ?? "nil")|\($0.updatedAt.timeIntervalSince1970)" }.sorted()
        )
    }

    func presentHomeV2LogSheet(for date: Date = Date(), initialTab: Int = 0) {
        HapticManager.shared.selection()
        let newestFirst = bodyMetrics
        let localDate = BodyMetricLocalDate.key(for: date)
        let existing = newestFirst.first { $0.localDate == localDate }
        let latestKilograms = existing?.weight.flatMap {
            HomeV2WeightQuality.isWithinSupportedLoggingRange($0) ? $0 : nil
        } ?? newestFirst.first {
            $0.date <= date && HomeV2WeightQuality.isWithinSupportedLoggingRange($0.weight)
        }?.weight
        let initial = latestKilograms.map { convertWeight($0, to: currentMeasurementSystem) ?? $0 }
            ?? HomeV2WeightStepPolicy.defaultValue(unit: homeV2DisplayUnit)
        presentAddEntrySheet(
            initialTab: initialTab,
            date: date,
            weight: HomeV2WeightStepPolicy.text(initial),
            bodyFat: existing?.bodyFatPercentage,
            bodyFatMethod: existing?.bodyFatMethod,
            isHomeV2LoggingWeight: true
        )
    }

    @MainActor
    func handleHomeV2BodyFatEntrySaved(_ saved: BodyMetrics) {
        guard isHomeV2LoggingWeight, saved.userId == authManager.currentUser?.id else { return }
        // Body fat has its own save; a prior weight receipt must not describe it.
        homeV2Logged = nil
        Task { @MainActor in
            await refreshHomeV2AfterWrite(selecting: saved.id)
        }
    }

    @MainActor
    func handleHomeV2WeightEntrySaved(_ result: PhotoMetricsUpdateResult) {
        let saved = result.metrics
        guard isHomeV2LoggingWeight, saved.userId == authManager.currentUser?.id else { return }
        if Calendar.current.isDateInToday(saved.date), let userId = authManager.currentUser?.id {
            let value = saved.weight.map { convertWeight($0, to: currentMeasurementSystem) ?? $0 } ?? 0
            homeV2Logged = HomeV2LoggedEntry(
                metricId: saved.id,
                userId: userId,
                date: saved.date,
                previousMetric: result.previousMetric,
                valueText: HomeV2WeightStepPolicy.text(value),
                unit: homeV2DisplayUnit,
                savedMetric: saved
            )
            BodyScoreCache.shared.invalidate(for: userId)
        }

        Task { @MainActor in
            await refreshHomeV2AfterWrite(selecting: saved.id)
        }
    }

    /// Generic Edit targets the captured record, even if another row arrives that day.
    @MainActor
    func saveHomeV2Entry(
        weightKilograms: Double?,
        bodyFat: Double?,
        clearBodyFat: Bool = false,
        bodyFatMethod: String? = nil,
        markManualCorrection: Bool = false,
        session: HomeV2EditSession,
        displayValue: Double?,
        displayUnit: String
    ) async -> Bool {
        let admission: CoreDataManager.WriteAdmission = {
            guard authManager.ownsAccountSession(session.owner),
                  session.metric.userId == session.owner.subject,
                  homeV2EditingSession?.owner == session.owner,
                  homeV2EditingSession?.id == session.id, isHomeV2ContextPresented else {
                throw CancellationError()
            }
        }
        do {
            try admission()
            let result = try await PhotoMetadataService.shared.updateExistingMeasurementsWithResult(
                id: session.id, userId: session.owner.subject, weight: weightKilograms,
                bodyFatPercentage: bodyFat, bodyFatMethod: bodyFatMethod,
                clearBodyFat: clearBodyFat, markManualCorrection: markManualCorrection,
                writeAdmission: admission
            )
            try admission()
            let saved = result.metrics
            guard saved.id == session.id, saved.userId == session.owner.subject else { return false }
            RealtimeSyncManager.shared.syncIfNeeded()
            BodyScoreCache.shared.invalidate(for: session.owner.subject)
            BodyScoreRecalculationService.shared.scheduleRecalculation()
            HapticManager.shared.successAction()
            if Calendar.current.isDateInToday(saved.date) {
                homeV2Logged = HomeV2LoggedEntry(
                    metricId: saved.id, userId: session.owner.subject, date: saved.date,
                    previousMetric: result.previousMetric,
                    valueText: displayValue.map { HomeV2WeightStepPolicy.text($0) } ?? "", unit: displayUnit,
                    savedMetric: saved
                )
            }
            await refreshHomeV2AfterWrite(selecting: saved.id, ownership: session.owner)
            try admission()
            return true
        } catch {
            return false
        }
    }

    /// C2 Undo: put the day back the way it was. A day that existed keeps its
    /// entry with the previous numbers; a day created by this log is deleted.
    @MainActor
    func undoHomeV2Logged() async {
        guard !isHomeV2Undoing, let logged = homeV2Logged,
              let userId = authManager.currentUser?.id, logged.userId == userId else { return }
        isHomeV2Undoing = true
        defer { isHomeV2Undoing = false }

        do {
            if let previous = logged.previousMetric {
                try await PhotoMetadataService.shared.restoreMeasurements(
                    id: logged.metricId,
                    userId: userId,
                    previous: previous,
                    replacing: logged.savedMetric
                )
            } else {
                guard await RealtimeSyncManager.shared.deleteBodyMetric(id: logged.metricId) else {
                    if homeV2Logged == logged { homeV2Logged?.undoFailed = true }
                    return
                }
            }
        } catch {
            if homeV2Logged == logged { homeV2Logged?.undoFailed = true }
            return
        }

        if homeV2Logged == logged { homeV2Logged = nil }
        RealtimeSyncManager.shared.syncIfNeeded()
        BodyScoreCache.shared.invalidate(for: userId)
        BodyScoreRecalculationService.shared.scheduleRecalculation()
        HapticManager.shared.selection()
        await refreshHomeV2AfterWrite(selecting: nil)
    }

    @MainActor
    func refreshHomeV2AfterWrite(
        selecting id: String?, ownership: AuthManager.ProfileSessionOwnership? = nil
    ) async {
        await viewModel.refreshData(
            authManager: authManager,
            realtimeSyncManager: realtimeSyncManager
        )
        if let ownership, !authManager.ownsAccountSession(ownership) { return }
        refreshGlobalTimelineStore()

        if let id, let index = bodyMetrics.firstIndex(where: { $0.id == id }) {
            selectedIndex = index
            updateAnimatedValues(for: index)
        } else if !bodyMetrics.isEmpty {
            selectedIndex = min(selectedIndex, bodyMetrics.count - 1)
            updateAnimatedValues(for: selectedIndex)
        }
    }
}
