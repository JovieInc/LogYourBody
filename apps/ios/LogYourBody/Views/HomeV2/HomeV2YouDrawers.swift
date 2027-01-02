//
// HomeV2YouDrawers.swift
// LogYourBody
//
import UIKit

enum HomeV2YouCopy {
    static let savingPhoto = "Saving your new photo"
    static let photoTitle = "Your photo didn’t change"
    static let keepOldPhoto = "Keep the old one"
    static let restored = "Your plan is back"
    static let logOutTitle = "Log out?"
    static let logOutSaved = "Everything you logged is saved to your account."
    static let logOutWaiting = "Some of it is only on this iPhone for now. Go online first to save it to your account."
    static let logOut = "Log out"
    static let stay = "Stay"
}

/// The small drawers over Your page, one at a time.
enum HomeV2YouDrawer: Identifiable, Equatable {
    case birthday
    case range
    case photoFailed
    case restore(PaywallProblem)
    case logOut

    var id: String { String(describing: self) }
}

@MainActor
enum HomeV2YouPhotoSaver {
    /// Whether the account has the new photo.
    static func save(_ image: UIImage) async -> Bool {
        (try? await AuthManager.shared.uploadProfilePicture(image)) != nil
    }
}
