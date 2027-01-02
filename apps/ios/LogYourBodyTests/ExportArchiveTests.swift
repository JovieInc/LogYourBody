//
// ExportArchiveTests.swift
// LogYourBodyTests
//
import XCTest
@testable import LogYourBody

@MainActor
final class ExportArchiveTests: XCTestCase {
    private struct Refused: Error {}

    private let user = User(id: "u1", email: "alex@example.com", name: "Alex Moreno", avatarUrl: nil, profile: nil)

    func testCountsNameOnlyWhatThereIs() {
        XCTAssertEqual(LoggedCounts(days: 214, photos: 38).text, "214 days and 38 photos")
        XCTAssertEqual(LoggedCounts(days: 1, photos: 0).text, "1 day")
        XCTAssertNil(LoggedCounts(days: 0, photos: 0).text)
        let counts = LoggedCounts(metrics: [
            metric("a", "2026-12-01", photo: "x"), metric("b", "2026-12-01"), metric("c", "2026-12-02")
        ])
        XCTAssertEqual(counts, LoggedCounts(days: 2, photos: 1))
    }

    func testPhotosAreNamedByDayAndNeverOverwriteEachOther() {
        XCTAssertEqual(
            ExportArchive.photoNames(["2026-12-01", "2026-12-02", "2026-12-01"]),
            ["2026-12-01.jpg", "2026-12-02.jpg", "2026-12-01 (2).jpg"]
        )
    }

    func testTheFileHoldsTheNumbersAloneWithoutPhotos() async throws {
        let file = try await ExportArchive.make(
            user: user, snapshots: snapshots, includesPhotos: false, readPhoto: { _ in nil }
        )
        defer { remove(file) }
        XCTAssertEqual(file.url.pathExtension, "json")
        XCTAssertEqual(file.counts, LoggedCounts(days: 2, photos: 0))
        XCTAssertGreaterThan(file.bytes, 0)
    }

    func testPhotosGoInAZipAndAMissingOneIsSaid() async throws {
        let file = try await ExportArchive.make(
            user: user, snapshots: snapshots, includesPhotos: true, readPhoto: { $0 == "one" ? Data([1, 2, 3]) : nil }
        )
        defer { remove(file) }
        XCTAssertEqual(file.url.lastPathComponent, "LogYourBody.zip")
        XCTAssertEqual(file.counts.photos, 1)
        XCTAssertEqual(file.missingPhotos, 1)
        XCTAssertTrue(file.summary.hasSuffix("1 photo didn’t come through."), file.summary)
        let head = try Data(contentsOf: file.url).prefix(2)
        XCTAssertEqual(Array(head), Array("PK".utf8), "A real zip")
    }

    func testNoPhotoComingThroughIsAFailureNotAQuietlySmallerFile() async {
        do {
            _ = try await ExportArchive.make(user: user, snapshots: snapshots, includesPhotos: true, readPhoto: { _ in nil })
            XCTFail("The person asked for photos")
        } catch {}
    }

    func testAFailureLeavesThePageReadyToTryAgain() async {
        let store = ExportStore(counts: LoggedCounts(days: 2, photos: 2), work: { _, _ in throw Refused() })
        await store.make(user: user)
        XCTAssertTrue(store.hasFailed)
        XCTAssertFalse(store.isMaking)
        XCTAssertNil(store.file)
    }

    private var snapshots: ExportValueSnapshots {
        ExportValueSnapshots(
            bodyMetrics: [metric("a", "2026-12-01", photo: "one"), metric("b", "2026-12-02", photo: "two")], dailyLogs: []
        )
    }

    private func metric(_ id: String, _ day: String, photo: String? = nil) -> BodyMetrics {
        BodyMetrics(
            id: id, userId: "u1", date: Date(timeIntervalSince1970: 1_796_083_200), localDate: day, weight: 80, weightUnit: "kg",
            bodyFatPercentage: nil, bodyFatMethod: nil, muscleMass: nil, boneMass: nil, notes: nil, photoUrl: photo,
            dataSource: nil, createdAt: Date(), updatedAt: Date()
        )
    }

    private func remove(_ file: ExportFile) {
        try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
    }
}
