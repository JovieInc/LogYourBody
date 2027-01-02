//
// ScansStore.swift
// LogYourBody
//
import AuthenticationServices
import Foundation
import Observation

enum ScansCopy {
    static let title = "Scans"
    static let addScan = "Add a scan"
    static let addPDF = "Add a PDF"
    static let emptyTitle = "Your first scan goes here"
    static let emptyDetail = "Add a DEXA or InBody PDF, or connect BodySpec."
    static let emptyDetailPDFOnly = "Add a DEXA or InBody PDF."
    static let connectBodySpec = "Connect BodySpec"
    static let failedTitle = "Your scans didn’t load"
    static let failedDetail = "They’re all still saved. Check your connection, then try again."
    static let bodyFat = "Body fat"
    static let bodySpec = "BodySpec"
    static let offTitle = "Scans that add themselves"
    static let offDetail = "Connect BodySpec and each new scan goes on your timeline."
    static let connect = "Connect"
    static let connecting = "Connecting"
    static let disconnect = "Disconnect"
    static let checkNow = "Check now"
    static let looking = "Looking for new scans"
    static let notChecked = "Connected"
    static let noneNew = "No new scans"
    static let stopped = "The check didn’t finish"
    static let connectFailedTitle = "BodySpec didn’t connect"
    static let connectFailedDetail = "Check your connection and try again, or add the PDF they gave you."
    static let stillConnectedTitle = "BodySpec is still connected"
    static let stillConnectedDetail = "This \(ProductDevice.name) couldn’t let go of the sign-in. Try again."
    static let notNow = "Not now"

    /// What changed from the first scan to the newest one.
    static func change(_ scans: [ScanNumbers], calendar: Calendar = .current, locale: Locale = .current) -> String? {
        let read = scans.filter { $0.bodyFat != nil }
        guard let newest = read.first, let first = read.last, let new = newest.bodyFat, let old = first.bodyFat else { return nil }
        guard read.count > 1 else {
            return newest.date.map { "From your scan on \(ScanText.day($0, calendar: calendar, locale: locale))" }
        }
        let count = "\(spoken(read.count)) scans"
        // Compared as shown, so the line always adds up with the numbers under it.
        let points = ((new * 10).rounded() - (old * 10).rounded()) / 10
        guard points != 0 else { return "The same as your first scan" }
        let size = String(format: "%.1f", abs(points))
        return "\(points < 0 ? "Down" : "Up") \(size) \(size == "1.0" ? "point" : "points") in \(count)"
    }

    private static func spoken(_ count: Int) -> String {
        count < 10 ? OldPhotosResult.spoken(count).lowercased() : "\(count)"
    }

    static func checked(_ date: Date?, now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> String {
        guard let date else { return notChecked }
        if calendar.isDate(date, inSameDayAs: now) { return "Connected, checked today" }
        return "Connected, checked \(ScanText.day(date, calendar: calendar, locale: locale))"
    }

    static func missing(_ count: Int) -> String {
        count == 1 ? "One scan is missing" : "\(OldPhotosResult.spoken(count)) scans are missing"
    }

    static func cameIn(_ count: Int) -> String {
        guard count > 0 else { return noneNew }
        return count == 1 ? "One new scan came in" : "\(OldPhotosResult.spoken(count)) new scans came in"
    }
}

/// Everything behind the Scans page and the BodySpec page: what is saved, and
/// where BodySpec stands.
@MainActor
@Observable
final class ScansStore {
    /// What the last look at BodySpec brought.
    enum Check: Equatable {
        case none
        case looking
        case found(Int)
        case missing(Int)
        case stopped
    }

    enum Problem: String, Identifiable {
        case didNotConnect
        case stillConnected

        var id: String { rawValue }
    }

    private(set) var state = BodySpecIntegrationState()
    private(set) var isConfigured = false
    private(set) var check = Check.none
    private(set) var lastChecked: Date?
    private(set) var scans: [ScanNumbers] = []
    private(set) var bodySpecScans: [ScanNumbers] = []
    private(set) var trend = HomeV2TrendLineModel.empty
    private(set) var hasLoaded = false
    var problem: Problem?
    private let isFixed: Bool

    init() { isFixed = false }

    struct Fixed {
        var scans: [ScanNumbers] = []
        var isLoading = false
        var didFail = false
        var isConfigured = true
        var isConnected = false
        var check = Check.none
        var problem: Problem?
    }

    /// One state with made-up scans, for a test or a picture.
    init(fixed: Fixed, now: Date = Date()) {
        isFixed = true
        isConfigured = fixed.isConfigured
        state.isConnected = fixed.isConnected
        state.recentScansError = fixed.didFail ? ScansCopy.failedTitle : nil
        state.isSyncing = fixed.check == .looking
        check = fixed.check
        problem = fixed.problem
        lastChecked = fixed.isConnected ? now : nil
        hasLoaded = !fixed.isLoading
        scans = fixed.scans
        bodySpecScans = fixed.scans
        trend = Self.line(through: fixed.scans)
    }

    var didFail: Bool { scans.isEmpty && state.recentScansError != nil }

    /// The line under BodySpec's name.
    var status: String {
        switch check {
        case .none: ScansCopy.checked(lastChecked)
        case .looking: ScansCopy.looking
        case .found(let count): ScansCopy.cameIn(count)
        case .missing(let count): ScansCopy.missing(count)
        case .stopped: ScansCopy.stopped
        }
    }

    var needsAnotherTry: Bool {
        switch check {
        case .missing, .stopped: true
        case .none, .looking, .found: false
        }
    }

    // MARK: - Loading

    func start() async {
        guard !isFixed else { return }
        state.reset(for: AuthManager.shared.captureAccountSession())
        check = .none
        refreshConnection()
        lastChecked = await BodySpecDexaImporter.shared.lastSuccessfulSync
        await load()
    }

    func load() async {
        guard !isFixed else { return }
        guard let account = AuthManager.shared.captureAccountSession() else {
            await show([])
            return
        }
        let operation = state.operationID
        state.isLoadingScans = true
        state.recentScansError = nil
        let saved = await CoreDataManager.shared.fetchDexaResults(for: account.subject, limit: 100)
        guard owns(operation, account) else { return }
        if !saved.isEmpty { await show(saved) }
        do {
            let fetched = try await AppServicePorts.dexaResultRemoteDataProvider.fetchDexaResults(
                userId: account.subject, limit: 100
            )
            guard owns(operation, account) else { return }
            CoreDataManager.shared.saveDexaResults(fetched, userId: account.subject)
            // A report added a moment ago may not have reached the account yet.
            let known = Set(fetched.map(\.externalResultId))
            await show(fetched + saved.filter { !known.contains($0.externalResultId) })
        } catch {
            guard owns(operation, account) else { return }
            if saved.isEmpty { state.recentScansError = ScansCopy.failedTitle }
        }
        hasLoaded = true
        state.isLoadingScans = false
    }

    private func owns(_ operation: UUID, _ account: AuthManager.ProfileSessionOwnership) -> Bool {
        state.owns(operation, account: account) && AuthManager.shared.ownsAccountSession(account)
    }

    private func show(_ results: [DexaResult]) async {
        state.recentScans = results
        scans = Self.newestFirst(results)
        bodySpecScans = Self.newestFirst(results.filter { $0.externalSource.lowercased() == "bodyspec" })
        let numbers = scans
        trend = await Task.detached { Self.line(through: numbers) }.value
    }

    private static func newestFirst(_ results: [DexaResult]) -> [ScanNumbers] {
        results.map(ScanNumbers.init).sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    nonisolated private static func line(through scans: [ScanNumbers]) -> HomeV2TrendLineModel {
        let readings = scans.compactMap { scan -> HomeV2TrendReading? in
            guard let date = scan.date, let bodyFat = scan.bodyFat else { return nil }
            return HomeV2TrendReading(date: date, value: bodyFat)
        }
        // Scans are months apart by nature, so no stretch of the line counts as a gap.
        return .prepare(readings: readings, axisLabelCount: 3, faintGap: .infinity)
    }

    // MARK: - BodySpec

    private func refreshConnection() {
        let manager = BodySpecAuthManager.shared
        isConfigured = manager.isConfigured
        state.isConnected = manager.isConnected
        state.connectedEmail = manager.connectedEmail
    }

    func connect() async {
        guard !isFixed, let account = AuthManager.shared.captureAccountSession() else { return }
        let operation = state.replaceConnectionOperation()
        problem = nil
        state.isConnecting = true
        do {
            try await BodySpecAuthManager.shared.connect()
            guard owns(operation, account) else { return }
            refreshConnection()
            state.isConnecting = false
            await lookForScans()
        } catch {
            guard owns(operation, account) else { return }
            refreshConnection()
            state.isConnecting = false
            if !Self.wasClosed(error) { problem = .didNotConnect }
        }
    }

    /// Closing BodySpec's own page is a choice, not a problem.
    nonisolated static func wasClosed(_ error: Error) -> Bool {
        if case BodySpecAuthManager.AuthError.userCancelled = error { return true }
        return (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin || error is CancellationError
    }

    func disconnect() {
        guard !isFixed else { return }
        _ = state.replaceConnectionOperation()
        check = .none
        problem = nil
        do {
            try BodySpecAuthManager.shared.disconnect()
        } catch {
            problem = .stillConnected
        }
        refreshConnection()
    }

    func lookForScans() async {
        guard !isFixed, state.isConnected, check != .looking,
              let account = AuthManager.shared.captureAccountSession() else { return }
        let operation = state.operationID
        state.isSyncing = true
        check = .looking
        let result = await BodySpecDexaImporter.shared.importDexaResults()
        lastChecked = await BodySpecDexaImporter.shared.lastSuccessfulSync
        guard owns(operation, account) else { return }
        state.isSyncing = false
        refreshConnection()
        if result.wasCancelled {
            check = .stopped
        } else {
            check = result.failedCount > 0 ? .missing(result.failedCount) : .found(result.importedCount)
        }
        await load()
    }
}
