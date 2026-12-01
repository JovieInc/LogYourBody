//
// DashboardViewLiquid+HomeV2.swift
// LogYourBody
//
import SwiftUI

extension DashboardViewLiquid {
    /// Home v2 owns the Today page: v2 chrome, no chat composer, the check-in dock.
    var isHomeV2CheckIn: Bool {
        HomeV2Policy.isEnabled() && selectedPhotoTimelineRootPage == .timeline && !isHomeChatExpanded
    }

    /// The plain v2 chrome (sidebar glyph, titles) on every v2 root page, Ask included.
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

    /// Photo-first Home behind `HomeV2Policy`; the legacy `LaunchTimelineSurface`
    /// keeps serving when the gate is off. The pager is this metric's calendar day
    /// unless Slice 1 metric-axis scrub is active.
    func homeV2Surface(for metric: BodyMetrics) -> some View {
        let unit = homeV2DisplayUnit
        let owner = authManager.currentUser?.id
        let heightCm = authManager.currentUser?.profile?.height
        let todayTimeline = HomeV2TimelinePolicy.Snapshot(
            metrics: HomeV2TimelinePolicy.metrics(onSameDayAs: metric.date, in: bodyMetrics, owner: owner),
            owner: owner
        )
        let metricAxisEnabled = UnifiedTimelinePolicy.isMetricAxisEnabled()
        let activeAxis = timelinePlayhead.axis
        let metricAxisActive = metricAxisEnabled && activeAxis.metricKind != nil
        let metricAxisMembers = timelinePlayhead.orderedEntryIDs
        let surfaceTimeline = metricAxisActive && !metricAxisMembers.isEmpty
            ? homeV2Timeline
            : todayTimeline
        let scrubOrder: [HomeV2TimelinePolicy.EntryID]? =
            metricAxisActive && !metricAxisMembers.isEmpty ? metricAxisMembers : nil
        // Gate off keeps recorded-only headlines. Gate on may show interpolated companions.
        let hero = metricAxisEnabled
            ? homeV2MetricAxisDisplay(for: metric, heightCm: heightCm)
            : nil
        let weightValue = hero?.weightValue
            ?? HomeV2EditorialPolicy.displayWeight(in: metric, system: currentMeasurementSystem)
                .map { String(format: "%.1f", $0) }
            ?? "—"
        let ffmiValue = hero?.ffmiValue ?? homeV2FFMIValue(metric).map { String(format: "%.1f", $0) }

        return HomeV2Surface(
            metric: metric,
            bodyMetrics: surfaceTimeline.metrics,
            timeline: surfaceTimeline,
            hasAnyPhotoInHistory: bodyMetrics.contains { PhotoTimelineHUDPolicy.hasUsablePhoto($0) },
            selectedID: Binding(get: { HomeV2TimelinePolicy.EntryID(metric) }, set: selectHomeV2TimelineEntry),
            weightValue: weightValue,
            weightUnit: unit,
            ffmiValue: ffmiValue,
            bodyFatValue: hero?.bodyFatValue ?? "—",
            stepsValue: homeV2StepsText(for: metric).value,
            stepsDetail: homeV2StepsText(for: metric).detail,
            changeSentence: homeV2Timeline.weightChangeSentence(
                for: HomeV2TimelinePolicy.EntryID(metric), system: currentMeasurementSystem
            ),
            dateText: { formatHUDDate($0.date) },
            loggedSentence: homeV2Logged.map { $0.confirmationText },
            systemState: homeV2SystemState,
            healthSyncStatus: HealthSyncPresentationPolicy.isEnabled() ? healthSyncPresentation.syncStatus : nil,
            healthWeightReceipt: healthSyncPresentation.receipt,
            onRecentReadings: {
                if let receipt = healthSyncPresentation.receipt {
                    healthSyncPresentation.dismissReceipt(id: receipt.id)
                }
                showsRecentHealthReadings = true
            },
            onOpenPhoto: { isHomeV2ViewerPresented = true },
            onAddPhoto: { presentProgressPhotoAttach(for: metric) },
            onViewProgress: { openHomeV2Progress() },
            onViewMetric: { openHomeV2Progress(metric: $0) },
            onTodayDetails: { openHomeV2Context() },
            onAllPhotos: { isHomeV2AllPhotosPresented = true },
            onLogWeight: { presentHomeV2LogSheet(for: metric.date, initialTab: 1) },
            onConnectHealth: {
                Task { _ = await HealthKitManager.shared.requestAuthorization() }
            },
            onDone: { homeV2Logged = nil },
            onUndo: { Task { await undoHomeV2Logged() } },
            onProvenancePresentationChange: { isHomeV2MetricProvenancePresented = $0 },
            weeklyPhotoPrompt: WeeklyPhotoCheckInPolicy.prompt(
                metrics: bodyMetrics,
                dismissedWeekKey: UserDefaults.standard.string(
                    forKey: WeeklyPhotoCheckInPolicy.dismissedWeekDefaultsKey
                ),
                enabled: WeeklyPhotoCheckInPolicy.promptsAreEnabled()
            ),
            onAddWeeklyPhoto: { presentWeeklyPhotoCheckIn() },
            isPhotoScrubNavigating: isHomeV2PhotoScrubNavigating,
            metricAxisEnabled: metricAxisEnabled,
            activeTimelineAxis: activeAxis,
            metricAxisScrubOrder: scrubOrder,
            metricAxisStatusCopy: metricAxisEnabled ? timelinePlayhead.axisStatusCopy : nil,
            ffmiEstimated: hero?.ffmiEstimated ?? false,
            weightEstimated: hero?.weightEstimated ?? false,
            bodyFatEstimated: hero?.bodyFatEstimated ?? false,
            onSelectMetricAxis: selectHomeV2MetricAxis
        )
        .task(id: homeV2StepsRequest(on: metric.date)) {
            guard let ownership = authManager.captureAccountSession() else { return }
            await homeV2StepsReader.load(
                metric: metric, ownership: ownership, ownsSession: authManager.ownsAccountSession
            )
        }
        // Chart caches refresh centrally when measurements change. Phase copy
        // must also follow edits to an existing day, not just added rows.
        // The fingerprint omits source metadata so a timeline render does not
        // compare every stored record on the main thread.
        .task(id: HomeV2PhaseRefreshID(metrics: bodyMetrics)) {
            let insight = PhaseInsightPolicy.insight(for: homeV2InsightMetrics)
            homeV2PhaseSentence = HomeV2Copy.phaseSentence(
                kind: insight.kind,
                weeks: HomeV2PhasePolicy.weeks(kind: insight.kind, metrics: homeV2InsightMetrics)
            )
        }
    }

    private var isHomeV2PhotoScrubNavigating: Bool {
        selectedPhotoTimelineRootPage != .timeline || isHomeChatExpanded ||
            isShowingPhotoTimelineMenu || isHomeV2ViewerPresented || isHomeV2ContextPresented ||
            isHomeV2EntriesPresented || isHomeV2AllPhotosPresented || isHomeV2SettingsPresented ||
            isHomeV2HelpPresented || showAddEntrySheet || isMetricDetailActive || isStatsDestinationActive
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

    /// Slice 1: tap FFMI / Weight / BF to scrub by recorded values (gated).
    func selectHomeV2MetricAxis(_ kind: TimelineMetricKind) {
        guard UnifiedTimelinePolicy.isMetricAxisEnabled() else { return }
        timelinePlayhead.toggleMetricAxis(kind)
        HapticManager.shared.selection()
        if let entryID = timelinePlayhead.playhead?.entryID {
            selectHomeV2TimelineEntry(entryID)
        }
    }

    /// HUD values for metric-axis scrub. Companions without a recorded value may
    /// show interpolated numbers with the estimated icon note.
    func homeV2MetricAxisDisplay(
        for metric: BodyMetrics,
        heightCm: Double?
    ) -> (
        weightValue: String,
        ffmiValue: String?,
        bodyFatValue: String,
        weightEstimated: Bool,
        ffmiEstimated: Bool,
        bodyFatEstimated: Bool
    ) {
        let heightInches = heightCm.flatMap { value -> Double? in
            guard value.isFinite, value > 0 else { return nil }
            return value / 2.54
        }
        let interpolated = heroInterpolationCache.values(
            for: metric, in: bodyMetrics, heightInches: heightInches
        )
        let recordedWeight = HomeV2EditorialPolicy.displayWeight(
            in: metric, system: currentMeasurementSystem
        )
        let recordedFFMI = homeV2FFMIValue(metric)
        let recordedBodyFat = HomeV2EditorialPolicy.bodyFat(in: metric)?.percentage

        let weightEstimated = recordedWeight == nil && interpolated.weight != nil
        let ffmiEstimated = recordedFFMI == nil && interpolated.ffmi != nil
        let bodyFatEstimated = recordedBodyFat == nil && interpolated.bodyFat != nil

        let weightKg = recordedWeight == nil ? interpolated.weight : nil
        let weightDisplay = recordedWeight ?? weightKg.map {
            currentMeasurementSystem == .imperial ? $0.kgToLbs : $0
        }
        let ffmiDisplay = recordedFFMI ?? interpolated.ffmi
        let bodyFatDisplay = recordedBodyFat ?? interpolated.bodyFat

        return (
            weightDisplay.map { String(format: "%.1f", $0) } ?? "—",
            ffmiDisplay.map { String(format: "%.1f", $0) },
            bodyFatDisplay.map { String(format: "%.1f%%", $0) } ?? "—",
            weightEstimated,
            ffmiEstimated,
            bodyFatEstimated
        )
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

    /// H0, shown instead of the legacy empty state while the gate is on.
    var homeV2DayZero: some View {
        let date = Date()
        let steps = homeV2StepsText(on: date)
        return HomeV2DayZero(
            stepsValue: steps.value,
            stepsDetail: steps.detail,
            onViewSteps: { openHomeV2Progress(metric: .steps) },
            onConnectHealth: {
                Task { _ = await HealthKitManager.shared.requestAuthorization() }
            },
            onLogWeight: { presentHomeV2LogSheet(initialTab: 1) },
            onAddPhoto: { presentProgressPhotoAttach(for: nil) }
        )
        .task(id: homeV2StepsRequest(on: date)) {
            guard let ownership = authManager.captureAccountSession() else { return }
            await homeV2StepsReader.load(
                date: date, ownership: ownership, ownsSession: authManager.ownsAccountSession
            )
        }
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

    func homeV2StepsText(for metric: BodyMetrics) -> (value: String, detail: String) {
        let state = homeV2StepsReader.state(
            for: metric, ownership: authManager.captureAccountSession(), ownsSession: authManager.ownsAccountSession
        )
        return homeV2StepsText(state)
    }

    func homeV2StepsText(on date: Date) -> (value: String, detail: String) {
        let state = homeV2StepsReader.state(
            for: date, ownership: authManager.captureAccountSession(), ownsSession: authManager.ownsAccountSession
        )
        return homeV2StepsText(state)
    }

    private func homeV2StepsText(_ state: HomeV2DailyStepsReader.State) -> (value: String, detail: String) {
        switch state {
        case .loading: return ("—", "Loading steps…")
        case .missing: return ("—", "No step data")
        case .value(let value): return (value.formatted(), "Daily total")
        }
    }

    func presentHomeV2LogSheet(for date: Date = Date(), initialTab: Int = 0) {
        let existing = homeV2Metric(on: date)
        let latestKilograms = existing?.weight.flatMap {
            HomeV2WeightQuality.isWithinSupportedLoggingRange($0) ? $0 : nil
        } ?? bodyMetrics.filter {
            $0.date <= date && HomeV2WeightQuality.isWithinSupportedLoggingRange($0.weight)
        }.max { $0.date < $1.date }?.weight
        let initial = latestKilograms.map { convertWeight($0, to: currentMeasurementSystem) ?? $0 }
            ?? HomeV2WeightStepPolicy.defaultValue(unit: homeV2DisplayUnit)
        HapticManager.shared.selection()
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
                    showsHomeV2UndoError = true
                    return
                }
            }
        } catch {
            showsHomeV2UndoError = true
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
