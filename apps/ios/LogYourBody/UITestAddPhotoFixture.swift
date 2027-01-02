//
// UITestAddPhotoFixture.swift
// LogYourBody
//
import UIKit

/// Which part of adding a photo a test opens, with no camera, library or
/// upload behind it: `-lybUITestAddPhoto camera`. Nothing outside a debug build.
enum AddPhotoFixture: String {
    case camera
    case off
    case saving
    case fails

    static var current: AddPhotoFixture? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "lybUITestAddPhoto").flatMap { AddPhotoFixture(rawValue: $0) }
        #else
        return nil
        #endif
    }

    var cameraPhase: PhotoCamera.Phase { self == .off ? .off : .live }
    var livePicture: String { "SetupFirstPhoto" }

    #if DEBUG
    /// The same made-up person, standing the other way.
    static var lastPhoto: UIImage? {
        current == .camera ? UIImage(named: "SetupFirstPhoto")?.withHorizontallyFlippedOrientation() : nil
    }

    static func asset() -> AppPhotoAsset {
        let image = UIImage(named: "SetupFirstPhoto") ?? UIImage()
        return AppPhotoAsset(
            id: UUID().uuidString, data: image.jpegData(compressionQuality: 0.9) ?? Data(), image: image, localIdentifier: nil
        )
    }

    /// The first save in a run fails when a test asks for it, then the next one works.
    @MainActor private static var hasFailed = false

    @MainActor static func standIn() async throws {
        switch current {
        case .saving:
            try await Task.sleep(for: .seconds(120))
        case .fails where !hasFailed:
            hasFailed = true
            throw PhotoUploadManager.PhotoError.imageConversionFailed
        default:
            break
        }
    }

    static func write(_ image: UIImage) throws -> String {
        guard let data = image.jpegData(compressionQuality: 0.86) else {
            throw PhotoUploadManager.PhotoError.imageConversionFailed
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lyb-progress-photo-fixture.jpg")
        try data.write(to: url, options: [.atomic])
        return url.absoluteString
    }
    #endif
}
