//
// ExportStore.swift
// LogYourBody
//
import Foundation
import Observation

/// How much a person has logged: the days with a reading, and their photos.
struct LoggedCounts: Equatable, Sendable {
    var days: Int
    var photos: Int

    init(days: Int, photos: Int) {
        self.days = days
        self.photos = photos
    }

    init(metrics: [BodyMetrics]) {
        days = Set(metrics.map(\.localDate)).count
        photos = metrics.filter { PhotoTimelineHUDPolicy.hasUsablePhoto($0) }.count
    }

    var daysText: String { Self.count(days, "day") }
    var photosText: String { Self.count(photos, "photo") }

    /// "214 days and 38 photos", leaving out what there is none of.
    var text: String? {
        let parts = [days > 0 ? daysText : nil, photos > 0 ? photosText : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " and ")
    }

    static func count(_ number: Int, _ name: String) -> String {
        "\(number.formatted()) \(name)\(number == 1 ? "" : "s")"
    }

    static func load(userId: String) async -> LoggedCounts {
        LoggedCounts(metrics: await CoreDataManager.shared.fetchVisibleBodyMetrics(for: userId))
    }
}

struct ExportFile: Equatable, Sendable {
    let url: URL
    let counts: LoggedCounts
    var missingPhotos = 0
    var bytes: Int64 = 0

    /// "214 days and 38 photos, 86 MB", and how many photos couldn't be fetched.
    var summary: String {
        let size = bytes > 0 ? bytes.formatted(.byteCount(style: .file)) : nil
        var facts = [counts.text, size].compactMap { $0 }.joined(separator: ", ")
        if missingPhotos > 0 {
            facts += ". \(LoggedCounts.count(missingPhotos, "photo")) didn’t come through."
        }
        return facts
    }
}

/// Makes the file in the background and says how it went.
@MainActor
@Observable
final class ExportStore {
    typealias Work = @Sendable (User, Bool) async throws -> ExportFile

    private(set) var counts: LoggedCounts?
    private(set) var isMaking = false
    private(set) var file: ExportFile?
    var includesPhotos = true
    var hasFailed = false
    private let work: Work

    init(
        counts: LoggedCounts? = nil, file: ExportFile? = nil, isMaking: Bool = false,
        work: @escaping Work = { try await ExportArchive.make(user: $0, includesPhotos: $1) }
    ) {
        self.counts = counts
        self.file = file
        self.isMaking = isMaking
        self.work = work
    }

    func load(user: User?) async {
        guard counts == nil, let user else { return }
        counts = await LoggedCounts.load(userId: user.id)
    }

    /// One file at a time: a second press while it works starts nothing.
    func make(user: User?) async {
        guard !isMaking else { return }
        guard let user else {
            hasFailed = true
            return
        }
        isMaking = true
        defer { isMaking = false }
        do {
            file = try await work(user, includesPhotos && (counts?.photos ?? 0) > 0)
        } catch {
            hasFailed = true
        }
    }
}
