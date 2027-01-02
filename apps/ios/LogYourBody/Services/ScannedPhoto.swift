//
// ScannedPhoto.swift
// LogYourBody
//
import CoreLocation
import Photos
import UIKit

// MARK: - Photo Scan Result

struct ScannedPhoto: Identifiable {
    let id = UUID()
    let asset: PHAsset
    let date: Date
    let confidence: Float
    let metadata: PhotoMetadata
    /// The user picked this photo directly from the library instead of the
    /// on-device scan surfacing it as a suggestion.
    let isManuallyPicked: Bool
    /// The photo itself, when it was picked without giving access to the library.
    let original: PickedOriginal?

    struct PhotoMetadata {
        let location: CLLocation?
        let cameraType: CameraType?
        let isScreenshot: Bool
        let hasBeenEdited: Bool
    }

    enum CameraType {
        case front
        case back
        case unknown
    }

    init(
        asset: PHAsset,
        date: Date,
        confidence: Float,
        metadata: PhotoMetadata,
        isManuallyPicked: Bool = false,
        original: PickedOriginal? = nil
    ) {
        self.asset = asset
        self.date = date
        self.confidence = confidence
        self.metadata = metadata
        self.isManuallyPicked = isManuallyPicked
        self.original = original
    }
}

// MARK: - Picked without library access

/// A photo iPhone's own picker handed over. The app can't ask Photos for it
/// again without access, so a copy waits on disk until it is imported.
struct PickedOriginal: Sendable {
    let file: URL
    let thumbnail: UIImage?

    private static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("old-photos", isDirectory: true)
    }

    func fullImage() async -> UIImage? {
        let path = file.path
        return await Task.detached { UIImage(contentsOfFile: path) }.value
    }

    static func photo(from picked: AppPhotoAsset) async -> ScannedPhoto? {
        let thumbnail = await AppPhotosReader.thumbnail(of: picked.image, shortSide: 400)
        let data = picked.data
        guard let file = await Task.detached(operation: { write(data) }).value else { return nil }
        return ScannedPhoto(
            asset: PickedPhotoAsset(identifier: picked.localIdentifier ?? picked.id),
            date: PhotoMetadataService.shared.extractDate(from: data) ?? Date(),
            confidence: 1,
            metadata: ScannedPhoto.PhotoMetadata(
                location: nil, cameraType: .unknown, isScreenshot: false, hasBeenEdited: false
            ),
            isManuallyPicked: true,
            original: PickedOriginal(file: file, thumbnail: thumbnail)
        )
    }

    /// Copies nobody will import any more.
    static func clear() {
        try? FileManager.default.removeItem(at: folder)
    }

    private static func write(_ data: Data) -> URL? {
        let file = folder.appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return file
        } catch {
            return nil
        }
    }
}

/// Stands in for the library's own record, which needs access to read.
final class PickedPhotoAsset: PHAsset, @unchecked Sendable {
    private let identifier: String

    init(identifier: String) {
        self.identifier = identifier
        super.init()
    }

    override var localIdentifier: String { identifier }
}
