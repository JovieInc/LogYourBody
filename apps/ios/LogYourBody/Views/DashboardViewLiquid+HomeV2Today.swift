//
// DashboardViewLiquid+HomeV2Today.swift
// LogYourBody
//
import SwiftUI

extension DashboardViewLiquid {
    /// The approved Today screen (LYB-433). Data, loading, brand new and every
    /// system state go through one view; the composer replaces the dock.
    var homeV2Today: some View {
        let today = Date()
        let fingerprint = HomeV2TodayFingerprint(metrics: bodyMetrics)
        let steps = fullChartCache[.steps] ?? []
        return HomeV2TodayView(
            metrics: bodyMetrics,
            inputs: HomeV2TodayView.Inputs(
                fingerprint: fingerprint,
                owner: authManager.currentUser?.id,
                heightCm: authManager.currentUser?.profile?.height,
                system: currentMeasurementSystem,
                weightGoalKilograms: weightGoal,
                stepsToday: homeV2StepsToday(on: today),
                stepCount: steps.count,
                lastStep: steps.last?.value,
                day: Calendar.current.startOfDay(for: today)
            ),
            stepPoints: steps,
            systemState: homeV2SystemState,
            loggedConfirmation: homeV2Logged.flatMap {
                $0.photo == nil && Calendar.current.isDateInToday($0.date) ? $0.confirmationText : nil
            },
            savedPhoto: homeV2Logged?.photo,
            undoFailed: homeV2Logged?.undoFailed == true,
            shareTitle: screenshotShare?.title,
            actions: homeV2TodayActions,
            isBehindAsk: isHomeChatExpanded
        )
        .task(id: screenshotShare?.takenAt) {
            guard screenshotShare != nil else { return }
            try? await Task.sleep(for: .seconds(DashboardScreenshotShare.seconds))
            if !Task.isCancelled { screenshotShare = nil }
        }
        .task(id: homeV2StepsRequest(on: today)) {
            guard let ownership = authManager.captureAccountSession() else { return }
            await homeV2StepsReader.load(date: today, ownership: ownership, ownsSession: authManager.ownsAccountSession)
        }
        // Progress reads the phase sentence; it follows edits to any day.
        .task(id: fingerprint) {
            let insight = PhaseInsightPolicy.insight(for: homeV2InsightMetrics)
            homeV2PhaseSentence = HomeV2Copy.phaseSentence(
                kind: insight.kind,
                weeks: HomeV2PhasePolicy.weeks(kind: insight.kind, metrics: homeV2InsightMetrics)
            )
        }
    }

    /// Every place the side menu held now has a way in from Today (LYB-433):
    /// the photo opens your page, then Photos and Entries.
    func homeV2TodayHeader(onSwipe: @escaping (DragGesture.Value) -> Void) -> some View {
        let name = HomeV2YouPolicy.displayName(
            fullName: authManager.currentUser?.profile?.fullName,
            name: authManager.currentUser?.name,
            email: authManager.currentUser?.email
        )
        return HomeV2TodayHeader(
            avatarURL: avatarURL,
            initials: HomeV2YouPolicy.initials(for: name),
            isOffline: homeV2SystemState == .offline,
            onProfile: {
                HapticManager.shared.selection()
                isHomeV2SettingsPresented = true
            },
            onPhotos: {
                HapticManager.shared.selection()
                isHomeV2AllPhotosPresented = true
            },
            onEntries: {
                HapticManager.shared.selection()
                isHomeV2EntriesPresented = true
            },
            onSwipe: onSwipe
        )
    }

    /// Progress and Ask: Progress goes back to Today; Ask closes to Today as it
    /// was and searches its earlier questions.
    func homeV2PageHeader(onSwipe: @escaping (DragGesture.Value) -> Void) -> some View {
        let isAsk = isHomeChatExpanded
        return HomeV2ScreenHeader(title: isAsk ? HomeV2AskCopy.title : HomeV2ProgressCopy.title) {
            if isAsk {
                HomeV2HeaderIconButton(
                    systemImage: "xmark", label: HomeV2AskCopy.close, identifier: "home_chat_collapse"
                ) { closeHomeV2Ask() }
            } else {
                HomeV2HeaderIconButton(
                    systemImage: "arrow.left", label: HomeV2AskCopy.back, identifier: "home_v2_progress_back"
                ) {
                    HapticManager.shared.selection()
                    selectedPhotoTimelineRootPage = .timeline
                }
            }
        } trailing: {
            if isAsk {
                HomeV2HeaderIconButton(
                    systemImage: "magnifyingglass", label: HomeV2AskCopy.search, identifier: "home_v2_ask_search"
                ) { isHomeV2AskSearching.toggle() }
            }
        }
        .background {
            Color.clear
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 30).onEnded(onSwipe))
                .accessibilityHidden(true)
        }
    }

    private var homeV2TodayActions: HomeV2TodayActions {
        HomeV2TodayActions(
            onOpenPhoto: { id in
                if let index = bodyMetrics.firstIndex(where: { $0.id == id }) { selectedIndex = index }
                isHomeV2ViewerPresented = true
            },
            onViewMetric: { openHomeV2Progress(metric: $0) },
            onOpenDay: { openHomeV2Context(on: $0) },
            onLogCheckIn: { presentHomeV2LogSheet(initialTab: CheckInTab.todayLogCheckIn.rawValue) },
            onLogWeight: { presentHomeV2LogSheet(initialTab: 0) },
            onAddBodyFat: { presentHomeV2LogSheet(initialTab: 1) },
            onConnectHealth: { Task { _ = await HealthKitManager.shared.requestAuthorization() } },
            onOpenAsk: { openHomeV2Ask(focusingComposer: true) },
            onMic: { openHomeV2Ask(focusingComposer: false) },
            onUndo: { Task { await undoHomeV2Logged() } },
            onShareCard: openScreenshotShare,
            onKeep: { await keepHomeV2Reading($0, discarding: $1) }
        )
    }

    func homeV2StepsToday(on date: Date) -> Int? {
        let state = homeV2StepsReader.state(
            for: date, ownership: authManager.captureAccountSession(), ownsSession: authManager.ownsAccountSession
        )
        if case .value(let steps) = state { return steps }
        return nil
    }

    /// Pressing Today's composer opens Ask with the keyboard up.
    func openHomeV2Ask(focusingComposer: Bool) {
        homeV2AskFocusesComposer = focusingComposer
        isHomeV2AskSearching = false
        isHomeChatExpanded = true
    }

    /// Today stays mounted under Ask, so closing returns to it as it was.
    func closeHomeV2Ask() {
        isHomeV2AskSearching = false
        isHomeChatExpanded = false
    }

    /// A number typed in Ask logs as it did on Today; once saved, Ask closes
    /// and Today shows Saved for today with Undo.
    var homeV2AskLogging: HomeV2AskLogging? {
        guard HomeV2Policy.isEnabled() else { return nil }
        return HomeV2AskLogging(system: currentMeasurementSystem) { offer in
            let saved = await saveHomeV2ComposerWeight(offer)
            if saved { closeHomeV2Ask() }
            return saved
        }
    }

    /// The composer's send: the same write as the log sheet, then Undo.
    @MainActor
    func saveHomeV2ComposerWeight(_ offer: HomeV2TodayPolicy.LogOffer) async -> Bool {
        guard let ownership = authManager.captureAccountSession() else { return false }
        let userId = ownership.subject
        do {
            #if DEBUG
            if HomeV2TodaySaveFixture.consumeFailure() { throw CocoaError(.fileWriteUnknown) }
            #endif
            let result = try await PhotoMetadataService.shared.createOrUpdateMetricsWithResult(
                for: Date(), weight: offer.kilograms, userId: userId
            )
            let saved = result.metrics
            guard authManager.ownsAccountSession(ownership), saved.userId == userId else { return false }
            RealtimeSyncManager.shared.syncIfNeeded()
            BodyScoreCache.shared.invalidate(for: userId)
            BodyScoreRecalculationService.shared.scheduleRecalculation()
            HapticManager.shared.successAction()
            NotificationManager.shared.recordWeighInLogged()
            homeV2Logged = HomeV2LoggedEntry(
                metricId: saved.id, userId: userId, date: saved.date, previousMetric: result.previousMetric,
                valueText: offer.displayValue, unit: offer.unit, savedMetric: saved
            )
            await refreshHomeV2AfterWrite(selecting: saved.id, ownership: ownership)
            return true
        } catch {
            return false
        }
    }

    /// Two weights for one time: keep the one the person picked. A typed-only
    /// reading is deleted; a typed reading that also holds body fat or a photo
    /// takes the kept weight; an imported reading is excluded, as Corrections does.
    @MainActor
    func keepHomeV2Reading(_ keptID: String, discarding others: [String]) async -> Bool {
        guard let ownership = authManager.captureAccountSession(),
              let kept = bodyMetrics.first(where: { $0.id == keptID && $0.userId == ownership.subject }) else { return false }
        let discarded = bodyMetrics.filter { others.contains($0.id) && $0.userId == ownership.subject }
        let admission: CoreDataManager.WriteAdmission = {
            guard authManager.ownsAccountSession(ownership) else { throw CancellationError() }
        }
        do {
            for metric in discarded {
                try await discardHomeV2Reading(metric, keeping: kept, admission: admission)
            }
        } catch {
            return false
        }
        guard authManager.ownsAccountSession(ownership) else { return false }
        RealtimeSyncManager.shared.syncIfNeeded()
        BodyScoreCache.shared.invalidate(for: ownership.subject)
        BodyScoreRecalculationService.shared.scheduleRecalculation()
        HapticManager.shared.selection()
        await refreshHomeV2AfterWrite(selecting: keptID, ownership: ownership)
        return true
    }

    @MainActor
    private func discardHomeV2Reading(
        _ metric: BodyMetrics, keeping kept: BodyMetrics, admission: @escaping CoreDataManager.WriteAdmission
    ) async throws {
        let isTyped = metric.metricSource == .manual || metric.metricSource == .photo
        guard isTyped else {
            _ = try await MetricCorrectionService(isEnabled: { true }).exclude(metric)
            return
        }
        let holdsMore = HomeV2EditorialPolicy.bodyFat(in: metric) != nil || PhotoTimelineHUDPolicy.hasUsablePhoto(metric)
        if holdsMore, let weight = kept.weight {
            _ = try await PhotoMetadataService.shared.updateExistingMeasurementsWithResult(
                id: metric.id, userId: metric.userId, weight: weight, bodyFatPercentage: nil,
                bodyFatMethod: nil, writeAdmission: admission
            )
        } else {
            let deleted = await RealtimeSyncManager.shared.deleteBodyMetric(id: metric.id)
            if !deleted { throw CancellationError() }
        }
    }
}

#if DEBUG
/// UI tests fail the first composer save to prove Try again keeps the number.
@MainActor
enum HomeV2TodaySaveFixture {
    private static var failurePending = ProcessInfo.processInfo.arguments.contains("-lybUITestFailFirstWeightSave")

    static func consumeFailure() -> Bool {
        defer { failurePending = false }
        return failurePending
    }
}
#endif
