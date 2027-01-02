//
// OldPhotosAndScansTests.swift
// LogYourBodyTests
//
import AuthenticationServices
import Photos
import XCTest
@testable import LogYourBody

final class OldPhotosAndScansTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
        return calendar
    }
    private let locale = Locale(identifier: "en_US")

    private func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)))
    }

    private func task(_ status: ImportTask.ImportStatus, on date: Date = Date(), error: Error? = nil) -> ImportTask {
        let photo = ScannedPhoto(
            asset: PickedPhotoAsset(identifier: UUID().uuidString), date: date, confidence: 1,
            metadata: .init(location: nil, cameraType: .unknown, isScreenshot: false, hasBeenEdited: false)
        )
        var task = ImportTask(photo: photo)
        task.status = status
        task.error = error
        return task
    }

    // MARK: - Old photos

    func testEverythingInSaysHowFarBackItGoes() throws {
        let result = OldPhotosResult.after([
            task(.completed, on: try date(2024, 5, 2)), task(.completed, on: try date(2023, 3, 9))
        ])
        XCTAssertEqual(result.title, "2 photos are in")
        XCTAssertEqual(result.detail(calendar: calendar, locale: locale), "The oldest is from March 2023.")
        let one = OldPhotosResult(added: 1, oldest: try date(2023, 3, 9))
        XCTAssertEqual(one.title, "1 photo is in")
        XCTAssertEqual(one.detail(calendar: calendar, locale: locale), "It’s from March 2023.")
    }

    func testPhotosThatDidNotOpenSayWhatToDo() {
        let tasks = Array(repeating: task(.completed), count: 8)
            + Array(repeating: task(.failed, error: ImportError.failedToLoadImage), count: 2)
        let result = OldPhotosResult.after(tasks)
        XCTAssertEqual(result.title, "8 of 10 are in")
        XCTAssertEqual(
            result.detail(), "Two didn’t open. If they’re in iCloud, open them in Photos first, then try again."
        )
        XCTAssertEqual(result.retry, "Try those 2")
    }

    func testAnUploadFailurePointsAtTheConnection() {
        let result = OldPhotosResult.after([task(.failed, error: URLError(.notConnectedToInternet))])
        XCTAssertEqual(result.title, "None came in yet")
        XCTAssertEqual(result.detail(), "One didn’t upload. Check your connection, then try again.")
        XCTAssertEqual(result.retry, "Try that one")
    }

    func testASecondTryAddsToTheFirst() throws {
        let first = OldPhotosResult(added: 8, unopened: 2, oldest: try date(2023, 3, 9))
        let result = OldPhotosResult.after([task(.completed), task(.completed)], addedBefore: first)
        XCTAssertEqual(result.title, "10 photos are in")
        XCTAssertEqual(result.oldest, try date(2023, 3, 9))
    }

    func testPhotosPickedByHandAreNotCalledFound() {
        XCTAssertEqual(OldPhotosCopy.title(found: 0, all: 3), "3 picked")
        XCTAssertEqual(OldPhotosCopy.title(found: 9, all: 12), "12 found")
        XCTAssertEqual(OldPhotosCopy.add(0), "Add photos")
        XCTAssertEqual(OldPhotosCopy.addTitle(1), "Add 1 photo?")
        XCTAssertEqual(OldPhotosCopy.percent(0.999), 99, "100 is only for the end")
    }

    func testAPickWithoutLibraryAccessKeepsThePhoto() async throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 30, height: 40)).image { context in
            UIColor.gray.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 30, height: 40))
        }
        let data = try XCTUnwrap(image.jpegData(compressionQuality: 0.9))
        let picked = AppPhotoAsset(id: "pick", data: data, image: image, localIdentifier: "library-1")
        let made = await PickedOriginal.photo(from: picked)
        let photo = try XCTUnwrap(made)
        XCTAssertEqual(photo.asset.localIdentifier, "library-1")
        XCTAssertTrue(photo.isManuallyPicked)
        let full = await photo.original?.fullImage()
        XCTAssertNotNil(full)
        PickedOriginal.clear()
        let gone = await photo.original?.fullImage()
        XCTAssertNil(gone)
    }

    // MARK: - Scans

    private func scan(_ date: Date, _ bodyFat: Double?) -> ScanNumbers {
        ScanNumbers(id: "\(date)", date: date, weight: 82.78, bodyFat: bodyFat)
    }

    func testLeanAndFatAddUpToTheWeight() throws {
        let numbers = ScanNumbers(
            DexaPDFScan(
                date: "2026-12-15", weight: 182.5, weightUnit: "lbs", bodyFatPercentage: 16.2, muscleMass: nil,
                boneMass: nil, source: "BodySpec DEXA"
            ),
            index: 0
        )
        XCTAssertEqual(ScanText.mass(try XCTUnwrap(numbers.lean), system: .imperial), "152.9")
        XCTAssertEqual(ScanText.mass(try XCTUnwrap(numbers.fat), system: .imperial), "29.6")
        XCTAssertNil(numbers.bone, "A report without bone mass gets no row for it")
    }

    func testAReportDayStaysThatDayInAmerica() throws {
        let midnightInGreenwich = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-15T00:00:00Z"))
        let day = ScanNumbers.day(midnightInGreenwich, source: "dexa_pdf", calendar: calendar)
        XCTAssertEqual(ScanText.day(day, calendar: calendar, locale: locale), "December 15")
        XCTAssertEqual(
            ScanNumbers.day(midnightInGreenwich, source: "bodyspec", calendar: calendar), midnightInGreenwich,
            "BodySpec gives the time of the scan"
        )
        XCTAssertNil(ScanNumbers.day("15 December"))
    }

    func testTheChangeMatchesTheNumbersShown() throws {
        let scans = [
            scan(try date(2026, 12, 15), 16.2), scan(try date(2026, 9, 20), 18.9), scan(try date(2026, 3, 8), 21.8)
        ]
        XCTAssertEqual(ScansCopy.change(scans), "Down 5.6 points in three scans")
        XCTAssertEqual(
            ScansCopy.change([scans[0]], calendar: calendar, locale: locale), "From your scan on December 15"
        )
        XCTAssertNil(ScansCopy.change([scan(try date(2026, 12, 15), nil)]))
        XCTAssertEqual(
            ScansCopy.change([scan(try date(2026, 12, 15), 17.2), scan(try date(2026, 9, 20), 16.2)]),
            "Up 1.0 point in two scans"
        )
    }

    func testWhatACheckBroughtIsSaidInWords() throws {
        let now = try date(2026, 12, 23)
        XCTAssertEqual(ScansCopy.checked(now, now: now, calendar: calendar, locale: locale), "Connected, checked today")
        XCTAssertEqual(
            ScansCopy.checked(try date(2026, 12, 15), now: now, calendar: calendar, locale: locale),
            "Connected, checked December 15"
        )
        XCTAssertEqual(ScansCopy.checked(nil), "Connected")
        XCTAssertEqual(ScansCopy.cameIn(1), "One new scan came in")
        XCTAssertEqual(ScansCopy.cameIn(0), "No new scans")
        XCTAssertEqual(ScansCopy.missing(2), "Two scans are missing")
    }

    @MainActor
    func testClosingBodySpecsPageIsNotAProblem() {
        XCTAssertTrue(ScansStore.wasClosed(ASWebAuthenticationSessionError(.canceledLogin)))
        XCTAssertTrue(ScansStore.wasClosed(BodySpecAuthManager.AuthError.userCancelled))
        XCTAssertFalse(ScansStore.wasClosed(URLError(.notConnectedToInternet)))
    }

    func testTheScanLineHasNoFaintStretches() throws {
        let readings = [
            HomeV2TrendReading(date: try date(2026, 3, 8), value: 21.8),
            HomeV2TrendReading(date: try date(2026, 12, 15), value: 16.2)
        ]
        XCTAssertTrue(HomeV2TrendLineModel.prepare(readings: readings).segments.allSatisfy(\.isFaint))
        XCTAssertFalse(
            HomeV2TrendLineModel.prepare(readings: readings, faintGap: .infinity).segments.contains(where: \.isFaint)
        )
    }

    // MARK: - Siri

    func testTheCardSaysWhenTheWeightWas() throws {
        let now = try date(2026, 12, 23)
        let morning = try XCTUnwrap(calendar.date(bySettingHour: 7, minute: 4, second: 0, of: now))
        XCTAssertTrue(LatestMetricsText.time(morning, now: now, calendar: calendar, locale: locale).hasPrefix("Today, "))
        let midnight = calendar.startOfDay(for: try date(2026, 12, 15))
        XCTAssertEqual(LatestMetricsText.time(midnight, now: now, calendar: calendar, locale: locale), "Dec 15")
    }
}
