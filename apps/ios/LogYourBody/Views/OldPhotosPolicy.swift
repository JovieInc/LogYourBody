//
// OldPhotosPolicy.swift
// LogYourBody
//
import Foundation

enum OldPhotosCopy {
    static let start = "Your past, on the timeline"
    static var startDetail: String { "We look on this \(ProductDevice.name). Nothing leaves until you pick it." }
    static let look = "Look for photos"
    static let pickMyself = "Pick them myself"
    static let pickMore = "Pick more"
    static let opening = "Opening"
    static var askTitle: String { "Next, \(ProductDevice.name) asks about Photos" }
    static var askDetail: String {
        "Choose full access and we can look for old progress photos. We look on this \(ProductDevice.name)."
    }
    static let proceed = "Continue"
    static let none = "None that look like progress photos"
    static let off = "Photos are switched off"
    static let offDetail = "Turn them on for LogYourBody in Settings."
    static let openSettings = "Open Settings"
    static let stop = "Stop"
    static let all = "All"
    static let clear = "None"
    static let addDetail = "Each one goes on the day it was taken."
    static let keepPicking = "Keep picking"
    static let adding = "You can leave. It keeps going."
    static let done = "Done"
    static let seeThem = "See them"
    static let skip = "Skip them"

    static func percent(_ progress: Double) -> Int {
        Int((min(max(progress, 0), 1) * 100).rounded(.down))
    }

    static func foundSoFar(_ count: Int) -> String { "\(count) found so far" }

    /// What the page of photos is called: found by the app, or all picked by hand.
    static func title(found: Int, all: Int) -> String {
        found > 0 ? "\(all) found" : "\(all) picked"
    }

    static func photos(_ count: Int) -> String { "\(count) \(count == 1 ? "photo" : "photos")" }

    static func add(_ count: Int) -> String { count > 0 ? "Add \(photos(count))" : "Add photos" }

    static func addTitle(_ count: Int) -> String { "\(add(count))?" }
}

/// How an import ended, across a first try and any after it.
struct OldPhotosResult: Equatable {
    var added = 0
    /// Photos couldn't hand these over, usually because they are still in iCloud.
    var unopened = 0
    /// These opened, and didn't reach the account.
    var unsent = 0
    var oldest: Date?

    var failed: Int { unopened + unsent }
    var total: Int { added + failed }

    var title: String {
        if failed == 0 { return "\(OldPhotosCopy.photos(added)) \(added == 1 ? "is" : "are") in" }
        return added == 0 ? "None came in yet" : "\(added) of \(total) are in"
    }

    func detail(calendar: Calendar = .current, locale: Locale = .current) -> String? {
        guard failed > 0 else {
            guard let oldest else { return nil }
            let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            let month = oldest.formatted(style.month(.wide).year())
            return added == 1 ? "It’s from \(month)." : "The oldest is from \(month)."
        }
        let count = Self.spoken(failed)
        guard unsent == 0 else { return "\(count) didn’t upload. Check your connection, then try again." }
        return unopened == 1
            ? "One didn’t open. If it’s in iCloud, open it in Photos first, then try again."
            : "\(count) didn’t open. If they’re in iCloud, open them in Photos first, then try again."
    }

    var retry: String { failed == 1 ? "Try that one" : "Try those \(failed)" }

    /// Small numbers as words at the start of a sentence, the rest as digits.
    static func spoken(_ count: Int) -> String {
        let words = ["None", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"]
        return words.indices.contains(count) ? words[count] : "\(count)"
    }

    /// Adds what the latest try brought to what was already in.
    static func after(_ tasks: [ImportTask], addedBefore: OldPhotosResult? = nil) -> OldPhotosResult {
        let done = tasks.filter { $0.status == .completed }
        let failures = tasks.filter { $0.status != .completed }
        let unopened = failures.filter { task in
            if case .failedToLoadImage = task.error as? ImportError { return true }
            return false
        }
        let dates = done.map(\.photo.date) + [addedBefore?.oldest].compactMap { $0 }
        return OldPhotosResult(
            added: done.count + (addedBefore?.added ?? 0),
            unopened: unopened.count,
            unsent: failures.count - unopened.count,
            oldest: dates.min()
        )
    }
}

extension Notification.Name {
    /// Asks Today to close Your page and open every photo.
    static let showAllPhotos = Notification.Name("showAllPhotos")
}
