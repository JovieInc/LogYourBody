//
// HomeV2HealthConnection.swift
// LogYourBody
//
import Foundation

enum HomeV2HealthResult: Equatable, Sendable {
    case added(Int)
    /// Health answered with nothing new: it is empty, or the app may not read it. iOS doesn't say which.
    case nothing
    case failed
}

/// Asks for Apple Health, brings the history in and counts what came. The
/// three steps are closures so tests never touch real Health data.
@MainActor
struct HomeV2HealthConnection {
    var ask: () async -> HealthKitConnectFollowUp
    var bringIn: () async -> Bool
    var weighIns: () async -> Int

    func connect(onReading: () -> Void) async -> HomeV2HealthResult {
        switch await ask() {
        case .showRequestFailure: return .failed
        case .showInconclusiveRead: return .nothing
        case .startSync:
            onReading()
            return await read()
        }
    }

    func read() async -> HomeV2HealthResult {
        let before = await weighIns()
        let finished = await bringIn()
        let added = await weighIns() - before
        if added > 0 { return .added(added) }
        return finished ? .nothing : .failed
    }

    static let live = HomeV2HealthConnection(
        ask: {
            UserDefaults.standard.set(true, forKey: Constants.healthKitSyncEnabledKey)
            _ = await HealthKitManager.shared.requestAuthorization()
            guard let resolution = HealthKitManager.shared.lastAuthorizationResolution else { return .showRequestFailure }
            return HealthKitAuthorizationPolicy.connectFollowUp(resolution)
        },
        bringIn: {
            await HealthSyncCoordinator.shared.configureSyncPipelineAfterAuthorizationAndRunInitialWeightAndStepSync()
            return await HealthSyncCoordinator.shared.forceFullHealthKitSync()
        },
        weighIns: {
            guard let userId = AuthManager.shared.currentUser?.id else { return 0 }
            let metrics = await CoreDataManager.shared.fetchVisibleBodyMetrics(for: userId)
            return metrics.filter { $0.metricSource == .healthKit && $0.weight != nil }.count
        }
    )
}

/// Apple Health went quiet. iOS never says that reading was turned off, so the
/// app says what it knows: the last day something came.
struct HomeV2HealthQuiet: Equatable, Sendable {
    struct WeighIn: Equatable, Sendable {
        let date: Date
        let isFromHealth: Bool
    }

    static let quietDays = 10
    /// Fewer than this many in the month before isn't a habit that stopped.
    static let habit = 3

    private(set) var last: Date?
    /// Set when a steady run of weigh-ins stopped and nothing was typed since.
    private(set) var stopped: Date?

    init() {}

    init(weighIns: [WeighIn], now: Date, calendar: Calendar = .current) {
        let health = weighIns.filter(\.isFromHealth).map(\.date)
        guard let last = health.max() else { return }
        self.last = last
        let days = calendar.dateComponents([.day], from: last, to: now).day ?? 0
        guard days >= Self.quietDays, let monthBefore = calendar.date(byAdding: .day, value: -30, to: last) else { return }
        let hasTypedSince = weighIns.contains { !$0.isFromHealth && $0.date > last }
        if !hasTypedSince, health.filter({ $0 >= monthBefore }).count >= Self.habit { stopped = last }
    }

    init(metrics: [BodyMetrics], now: Date = Date()) {
        self.init(
            weighIns: metrics.filter { $0.weight != nil }.map {
                WeighIn(date: $0.date, isFromHealth: $0.metricSource == .healthKit)
            },
            now: now
        )
    }

    /// Someone who turned Apple Health off here isn't told that it is quiet.
    @MainActor
    func since(isHealthOff: Bool, calendar: Calendar = .current) -> Date? {
        if isHealthOff { return last.flatMap { calendar.isDateInToday($0) ? nil : $0 } }
        let isOn = UserDefaults.standard.object(forKey: Constants.healthKitSyncEnabledKey) as? Bool ?? true
        return isOn && HealthKitManager.shared.isAuthorized ? stopped : nil
    }
}
