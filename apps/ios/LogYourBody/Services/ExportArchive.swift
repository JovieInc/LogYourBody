//
// ExportArchive.swift
// LogYourBody
//
import Foundation

enum ExportArchiveError: Error {
    case notMade
}

/// The one file a person takes with them: their numbers, and their photos when
/// they want them. With photos it is a zip, and without them a single JSON file.
enum ExportArchive {
    typealias PhotoReader = @Sendable (String) async -> Data?

    static func make(user: User, includesPhotos: Bool) async throws -> ExportFile {
        let read = await CoreDataManager.shared.fetchExportValueSnapshots(for: user.id)
        // A new phone, or no plan: nothing is stored here yet, but the account has it.
        if read.snapshots.bodyMetrics.isEmpty, read.snapshots.dailyLogs.isEmpty,
           case let data = try await AuthManager.shared.accountExport(), !data.isEmpty {
            return try write(data)
        }
        return try await make(user: user, snapshots: read.snapshots, includesPhotos: includesPhotos, readPhoto: photo)
    }

    static func make(
        user: User, snapshots: ExportValueSnapshots, includesPhotos: Bool, readPhoto: @escaping PhotoReader
    ) async throws -> ExportFile {
        let result = try await LocalExportWork.write(LocalExportRequest(
            user: user, snapshots: snapshots, formats: [.json], includePhotos: false, heightCm: user.profile?.height
        ))
        guard case .file(let json) = result else { throw ExportArchiveError.notMade }
        var counts = LoggedCounts(metrics: snapshots.bodyMetrics)
        guard includesPhotos, counts.photos > 0 else {
            counts.photos = 0
            return ExportFile(url: json.url, counts: counts, bytes: size(of: json.url))
        }
        let folder = json.url.deletingLastPathComponent().appendingPathComponent("LogYourBody")
        let photos = folder.appendingPathComponent("Photos")
        try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: json.url, to: folder.appendingPathComponent(json.url.lastPathComponent))
        let saved = try await savePhotos(snapshots.bodyMetrics, to: photos, readPhoto: readPhoto)
        guard saved > 0 else { throw ExportArchiveError.notMade }
        let missing = counts.photos - saved
        counts.photos = saved
        let url = try archive(folder)
        return ExportFile(url: url, counts: counts, missingPhotos: missing, bytes: size(of: url))
    }

    /// Named by their day, with a number when a day has more than one.
    static func photoNames(_ days: [String]) -> [String] {
        var seen: [String: Int] = [:]
        return days.map { day in
            let count = (seen[day] ?? 0) + 1
            seen[day] = count
            return count == 1 ? "\(day).jpg" : "\(day) (\(count)).jpg"
        }
    }

    private static func savePhotos(
        _ metrics: [BodyMetrics], to folder: URL, readPhoto: @escaping PhotoReader
    ) async throws -> Int {
        let taken = metrics.filter { PhotoTimelineHUDPolicy.hasUsablePhoto($0) }
        let names = photoNames(taken.map(\.localDate))
        var saved = 0
        // One at a time keeps memory flat however many photos there are.
        for (metric, name) in zip(taken, names) {
            try Task.checkCancellation()
            guard let address = metric.photoUrl, let data = await readPhoto(address) else { continue }
            try data.write(to: folder.appendingPathComponent(name), options: .atomic)
            saved += 1
        }
        return saved
    }

    @Sendable private static func photo(_ address: String) async -> Data? {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        guard !url.isFileURL else { return try? Data(contentsOf: url) }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    /// iOS zips a folder when it is read for uploading; the copy outlives the read.
    private static func archive(_ folder: URL) throws -> URL {
        let target = folder.deletingLastPathComponent().appendingPathComponent("LogYourBody.zip")
        var readError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &readError) { zipped in
            do {
                try FileManager.default.copyItem(at: zipped, to: target)
            } catch {
                copyError = error
            }
        }
        if let error = readError ?? copyError { throw error }
        try FileManager.default.removeItem(at: folder)
        return target
    }

    private static func write(_ data: Data) throws -> ExportFile {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("LogYourBody_Export_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("LogYourBody.json")
        try data.write(to: url, options: .atomic)
        return ExportFile(url: url, counts: LoggedCounts(days: 0, photos: 0), bytes: Int64(data.count))
    }

    private static func size(of url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
}

extension AuthManager {
    /// Everything the account holds, as the server wrote it.
    func accountExport() async throws -> Data {
        guard let token = await getAccessToken(), let base = URL(string: Configuration.apiBaseURL),
              let url = URL(string: "/api/auth/mobile/export", relativeTo: base)?.absoluteURL else {
            throw ExportArchiveError.notMade
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ExportArchiveError.notMade }
        return data
    }
}
