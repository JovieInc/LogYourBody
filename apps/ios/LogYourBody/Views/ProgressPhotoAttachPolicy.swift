import Foundation
import UIKit

enum ProgressPhotoAttachStatus: Equatable {
    /// No photo yet: the camera is open.
    case empty
    case ready
    case processing
    case success
    /// Why it isn't saved, in words that say what to do about it.
    case failed(String)
}

/// A photo that is on the timeline now.
struct SavedProgressPhoto {
    let metricId: String
    let accountId: String
    let date: Date
    let image: UIImage
    let pose: PersonalBodyViewKind
    /// It made its own entry, so taking it back removes only the photo.
    let isNewEntry: Bool
}

enum ProgressPhotoAttachPolicy {
    /// What VoiceOver says when something changes; nothing while choosing.
    static func announcement(for status: ProgressPhotoAttachStatus) -> String? {
        switch status {
        case .empty, .ready: nil
        case .processing: AddPhotoCopy.saving
        case .success: AddPhotoCopy.saved
        case .failed(let detail): "\(AddPhotoCopy.notSaved). \(detail)"
        }
    }

    static func isBusy(status: ProgressPhotoAttachStatus) -> Bool {
        status == .processing
    }

    static func canDismiss(status: ProgressPhotoAttachStatus) -> Bool {
        NativeSheetPresentationPolicy.canDismissProgressPhotoAttach(status: status)
    }

    /// A day they picked keeps the time of the photo, so it stays in order.
    static func date(onDayOf day: Date, keepingTimeOf time: Date, calendar: Calendar = .current) -> Date {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: time)
        return calendar.date(
            bySettingHour: parts.hour ?? 12, minute: parts.minute ?? 0, second: parts.second ?? 0, of: day
        ) ?? day
    }
}
