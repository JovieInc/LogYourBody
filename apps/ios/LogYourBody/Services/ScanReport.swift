//
// ScanReport.swift
// LogYourBody
//
import Foundation
import Observation

/// How adding a report ended.
enum ScanReportEnd: Equatable {
    /// How many scans went in, with the newest of them.
    case added(Int, ScanNumbers)
    /// Every scan in it was already on the timeline.
    case alreadyHere(ScanNumbers)

    var title: String {
        switch self {
        case .added(let count, _): count == 1 ? "Your scan is on the timeline" : "\(count) scans are on the timeline"
        case .alreadyHere: "You already have this scan"
        }
    }

    func detail(calendar: Calendar = .current, locale: Locale = .current) -> String? {
        switch self {
        case .added(let count, let newest):
            guard let date = newest.date else { return nil }
            let day = ScanText.day(date, calendar: calendar, locale: locale)
            guard let bodyFat = newest.bodyFat else { return count == 1 ? "It’s on \(day)." : "The newest is from \(day)." }
            return count == 1
                ? "\(ScanText.percent(bodyFat))% body fat on \(day)."
                : "The newest says \(ScanText.percent(bodyFat))% body fat on \(day)."
        case .alreadyHere(let scan):
            return scan.date.map { "It’s on \(ScanText.day($0, calendar: calendar, locale: locale))." }
        }
    }

    /// Nil when nothing went in and nothing was there before.
    static func after(_ plan: DexaPDFImportPlan, scans: [ScanNumbers]) -> ScanReportEnd? {
        guard let newest = scans.max(by: { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }) else { return nil }
        if !plan.results.isEmpty { return .added(plan.results.count, newest) }
        return plan.skippedDuplicateCount > 0 ? .alreadyHere(newest) : nil
    }
}

/// Reads one DEXA or InBody PDF, shows its numbers, and adds them when asked.
@MainActor
@Observable
final class ScanReport {
    enum Phase: Equatable {
        case reading
        case found
        case adding
        case ended(ScanReportEnd)
        case failed(SetupScanFailure)
    }

    private(set) var phase: Phase
    private(set) var scans: [DexaPDFScan]
    private var file: URL?
    private let isFixed: Bool

    init(file: URL) {
        self.file = file
        phase = .reading
        scans = []
        isFixed = false
    }

    /// One state, for a test or a picture.
    init(fixed phase: Phase, scans: [DexaPDFScan]) {
        self.phase = phase
        self.scans = scans
        isFixed = true
    }

    /// The scans that say which day they are from and how much was weighed.
    var numbers: [ScanNumbers] {
        scans.enumerated().map { ScanNumbers($0.element, index: $0.offset) }
            .filter { $0.date != nil && $0.weight != nil }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    /// What the report calls itself, like BodySpec DEXA.
    var title: String {
        guard numbers.count == 1, let label = scans.first.flatMap({ PDFScanProvenance(source: $0.source).reportedLabel }) else {
            return numbers.count > 1 ? "\(numbers.count) scans" : "Scan"
        }
        return label
    }

    func read(_ url: URL? = nil) async {
        guard !isFixed else { return }
        if let url { file = url }
        guard let file else { return }
        phase = .reading
        let auth = AuthManager.shared
        guard auth.currentUser?.id != nil, let token = await auth.getAccessToken() else {
            phase = .failed(.connection)
            return
        }
        do {
            let data = try await SetupScanReader.contents(of: file)
            scans = try await DexaPDFImportCoordinator.shared.parse(
                fileData: data, fileName: file.lastPathComponent, accessToken: token
            )
            guard !Task.isCancelled else { return }
            phase = numbers.isEmpty ? .failed(.unreadable) : .found
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(SetupScanFailure(error))
        }
    }

    func add() async {
        guard phase == .found || phase == .failed(.notSaved) else { return }
        guard !isFixed, let userId = AuthManager.shared.currentUser?.id else { return }
        phase = .adding
        do {
            let plan = try await DexaPDFImportCoordinator.shared.save(scans: scans, userId: userId)
            phase = ScanReportEnd.after(plan, scans: numbers).map(Phase.ended) ?? .failed(.unreadable)
        } catch {
            phase = .failed(.notSaved)
        }
    }

    /// The same file again when the file wasn't the problem.
    func retry() async {
        if phase == .failed(.notSaved) {
            await add()
        } else {
            await read()
        }
    }

    func fail(_ failure: SetupScanFailure) {
        phase = .failed(failure)
    }
}
