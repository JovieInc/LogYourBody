import Foundation
import Observation

/// Why a scan didn't come in, said in the drawer over the first screen.
enum SetupScanFailure: String, Identifiable {
    case unreadable
    case tooLarge
    case connection
    case notSaved

    var id: String { rawValue }

    init(_ error: Error) {
        switch error {
        case DexaPDFImportError.fileTooLarge: self = .tooLarge
        case is URLError: self = .connection
        default: self = .unreadable
        }
    }

    var title: String {
        switch self {
        case .unreadable: "That PDF didn’t read"
        case .tooLarge: "That PDF is too big"
        case .connection: "Your scan didn’t upload"
        case .notSaved: "Your scan didn’t save"
        }
    }

    var detail: String {
        switch self {
        case .unreadable:
            "Use the original file of your DEXA or InBody scan. A photo or screenshot of it won’t work."
        case .tooLarge: "Pick one under 10 MB."
        case .connection: "Check your connection, then try again."
        case .notSaved: "Try again. If it happens twice, type your numbers for now."
        }
    }

    /// The same file can work on a second try only when the file wasn't the problem.
    var retriesSameFile: Bool { self == .connection || self == .notSaved }

    var mainTitle: String { retriesSameFile ? SetupCopy.tryAgain : "Pick another PDF" }
}

/// Reads and saves one scan PDF for the first setup screen.
@MainActor
@Observable
final class SetupScanReader {
    enum Phase: Equatable {
        case idle
        case reading
        case failed(SetupScanFailure)
    }

    var phase: Phase = CaptureState.name == "reading-scan" ? .reading
        : CaptureState.name == "scan-failed" ? .failed(.unreadable) : .idle
    private var fileURL: URL?
    private var work: Task<Void, Never>?

    var failure: SetupScanFailure? {
        if case .failed(let failure) = phase { return failure }
        return nil
    }

    func read(_ url: URL, auth: AuthManager, onScans: @escaping @MainActor ([DexaPDFScan]) -> Void) {
        fileURL = url
        work?.cancel()
        phase = .reading
        work = Task {
            let outcome = await Self.outcome(for: url, auth: auth)
            guard !Task.isCancelled else { return }
            switch outcome {
            case .success(let scans):
                phase = .idle
                onScans(scans)
            case .failure(let failure):
                phase = .failed(failure)
            }
        }
    }

    func retry(auth: AuthManager, onScans: @escaping @MainActor ([DexaPDFScan]) -> Void) {
        guard let fileURL else {
            phase = .idle
            return
        }
        read(fileURL, auth: auth, onScans: onScans)
    }

    func fail(_ failure: SetupScanFailure) {
        phase = .failed(failure)
    }

    /// Going back stops the read; nothing is saved unless it already finished.
    func reset() {
        work?.cancel()
        work = nil
        phase = .idle
    }

    private enum Outcome {
        case success([DexaPDFScan])
        case failure(SetupScanFailure)
    }

    private static func outcome(for url: URL, auth: AuthManager) async -> Outcome {
        guard let userId = auth.currentUser?.id, let accessToken = await auth.getAccessToken() else {
            return .failure(.connection)
        }
        let scans: [DexaPDFScan]
        do {
            let data = try await contents(of: url)
            scans = try await DexaPDFImportCoordinator.shared.parse(
                fileData: data, fileName: url.lastPathComponent, accessToken: accessToken
            )
        } catch {
            return .failure(SetupScanFailure(error))
        }
        guard OnboardingScanImport(scans: scans) != nil else { return .failure(.unreadable) }
        guard !Task.isCancelled else { return .failure(.connection) }
        do {
            _ = try await DexaPDFImportCoordinator.shared.save(scans: scans, userId: userId)
            return .success(scans)
        } catch {
            return .failure(.notSaved)
        }
    }

    nonisolated private static func contents(of url: URL) async throws -> Data {
        let didStartAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess { url.stopAccessingSecurityScopedResource() }
        }
        return try Data(contentsOf: url, options: .mappedIfSafe)
    }
}
