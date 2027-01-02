//
// CheckInPhotosTests.swift
// LogYourBodyTests
//
import SwiftUI
import XCTest
@testable import LogYourBody

@MainActor
final class CheckInPhotosTests: XCTestCase {
    private func photo(_ id: String, takenAt: Date? = nil) -> CheckInPhoto {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 50)).image { context in
            UIColor.darkGray.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 50))
        }
        let asset = AppPhotoAsset(id: id, data: Data(), image: image, localIdentifier: id)
        return CheckInPhoto(asset: asset, thumbnail: image, takenAt: takenAt)
    }

    private func batch(_ ids: [String]) -> CheckInPhotoBatch {
        var batch = CheckInPhotoBatch()
        batch.add(ids.map { photo($0) })
        return batch
    }

    func testAddingSkipsRepeatsAndStopsAtTheLimit() {
        var photos = batch(["a", "b"])
        photos.add([photo("b"), photo("c")])
        XCTAssertEqual(photos.photos.map(\.id), ["a", "b", "c"])
        photos.add((0..<20).map { photo("extra-\($0)") })
        XCTAssertEqual(photos.photos.count, CheckInPhotoBatch.limit)
        XCTAssertEqual(photos.room, 0)
    }

    func testSaveButtonCountsThePhotos() {
        XCTAssertEqual(batch(["a"]).saveTitle, "Save photo")
        XCTAssertEqual(batch(["a", "b", "c"]).saveTitle, "Save 3 photos")
    }

    func testSavingCountsUpAndOnePhotoNeedsNoCount() {
        var photos = batch(["a", "b", "c"])
        XCTAssertEqual(photos.start().map(\.id), ["a", "b", "c"])
        photos.mark("a", .saving)
        XCTAssertEqual(photos.savingTitle, "Saving 1 of 3")
        photos.mark("a", .saved)
        photos.mark("b", .saving)
        XCTAssertEqual(photos.savingTitle, "Saving 2 of 3")
        XCTAssertEqual(batch(["a"]).savingTitle, "Saving")
    }

    func testOneFailedPhotoSaysWhatIsInAndRetriesOnlyThatOne() {
        var photos = batch(["a", "b", "c"])
        _ = photos.start()
        photos.mark("a", .saved)
        photos.mark("b", .saved)
        photos.mark("c", .failed)
        XCTAssertEqual(photos.failureMessage, "Two are in. Check your connection, then try the last one again.")
        XCTAssertEqual(photos.saveTitle, "Try again")
        XCTAssertEqual(photos.start().map(\.id), ["c"])
        XCTAssertEqual(photos.savingTitle, "Saving 3 of 3")
        XCTAssertNil(photos.failureMessage)
    }

    func testEveryPhotoFailingSaysNoneAreSaved() {
        var one = batch(["a"])
        one.mark("a", .failed)
        XCTAssertEqual(one.failureMessage, "It isn’t saved yet. Check your connection, then try again.")
        var two = batch(["a", "b"])
        two.mark("a", .failed)
        two.mark("b", .failed)
        XCTAssertEqual(two.failureMessage, "None are saved yet. Check your connection, then try again.")
    }

    func testSeveralFailuresAreCounted() {
        var photos = batch(["a", "b", "c", "d"])
        photos.mark("a", .saved)
        ["b", "c", "d"].forEach { photos.mark($0, .failed) }
        XCTAssertEqual(photos.failureMessage, "One is in. Check your connection, then try the other three again.")
    }

    func testLeavingOutKeepsTheSavedOnes() {
        var photos = batch(["a", "b"])
        photos.mark("a", .saved)
        photos.mark("b", .failed)
        photos.leaveOutFailed()
        XCTAssertEqual(photos.photos.map(\.id), ["a"])
        XCTAssertEqual(photos.savedTitle, "Your photo is in")
        photos.remove("a")
        XCTAssertEqual(photos.photos.map(\.id), ["a"], "A saved photo is not removed from the batch")
    }

    func testEveryPhotoStateRendersAtNormalAndLargestText() throws {
        var picked = CheckInPhotoBatch()
        picked.add([photo("a"), photo("b", takenAt: Date(timeIntervalSince1970: 1_700_000_000)), photo("c")])
        var saving = picked
        _ = saving.start()
        saving.mark("a", .saved)
        saving.mark("b", .saving)
        var failed = saving
        failed.mark("b", .saved)
        failed.mark("c", .failed)
        let states: [(String, AnyView)] = [
            ("first", AnyView(CheckInLastPhotoStage(last: nil))),
            ("picked", AnyView(CheckInPhotoGrid(photos: picked.photos, day: Date()))),
            ("saving", AnyView(CheckInPhotoGrid(photos: saving.photos, day: Date(), canEdit: false, progress: 0.6))),
            ("failed", AnyView(CheckInPhotoGrid(
                photos: failed.photos, day: Date(), canEdit: false, message: failed.failureMessage
            )))
        ]
        for (name, view) in states {
            for dynamicType in [DynamicTypeSize.large, .accessibility5] {
                let renderer = ImageRenderer(content: view
                    .frame(width: 353)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(HomeV2Tokens.Colors.canvas)
                    .environment(\.dynamicTypeSize, dynamicType)
                    .environment(\.colorScheme, .dark))
                renderer.scale = 1
                let image = try XCTUnwrap(renderer.uiImage)
                XCTAssertEqual(image.size.width, 353, accuracy: 1, name)
                let attachment = XCTAttachment(image: image)
                attachment.name = "checkin-photos-\(name)-\(dynamicType)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }
}
