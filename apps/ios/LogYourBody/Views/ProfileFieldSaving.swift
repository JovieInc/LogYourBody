//
// ProfileFieldSaving.swift
// LogYourBody
//
import Foundation

/// One profile field edit. Settings and the You page both save through it.
enum ProfileFieldEdit: Equatable {
    case fullName(String)
    case dateOfBirth(Date)
    case height(centimeters: Int, usesMetric: Bool)

    var updates: [String: Any] {
        switch self {
        case .fullName(let name):
            return ["fullName": name]
        case .dateOfBirth(let date):
            return ["dateOfBirth": date]
        case let .height(centimeters, usesMetric):
            return ["height": Double(centimeters), "heightUnit": usesMetric ? "cm" : "in"]
        }
    }

    func applied(to profile: UserProfile) -> UserProfile {
        var fullName = profile.fullName
        var dateOfBirth = profile.dateOfBirth
        var height = profile.height
        var heightUnit = profile.heightUnit
        switch self {
        case .fullName(let name):
            fullName = name
        case .dateOfBirth(let date):
            dateOfBirth = date
        case let .height(centimeters, usesMetric):
            height = Double(centimeters)
            heightUnit = usesMetric ? "cm" : "in"
        }
        return UserProfile(
            id: profile.id,
            email: profile.email,
            username: profile.username,
            fullName: fullName,
            dateOfBirth: dateOfBirth,
            height: height,
            heightUnit: heightUnit,
            gender: profile.gender,
            activityLevel: profile.activityLevel,
            goalWeight: profile.goalWeight,
            goalWeightUnit: profile.goalWeightUnit,
            onboardingCompleted: profile.onboardingCompleted
        )
    }
}

/// Saves a profile field on this device first, marked unsynced so the sync
/// manager retries it, then sends it to the account.
@MainActor
enum ProfileFieldSaver {
    enum Outcome: Equatable {
        /// The account has the change.
        case synced
        /// The change is saved on this device and syncs later.
        case queued
    }

    /// Returns nil when no one is signed in; nothing is saved then. With
    /// `showsQueuedChange`, a queued change also shows in the signed-in profile
    /// right away, matching what this device stored.
    static func save(
        _ edit: ProfileFieldEdit,
        authManager: AuthManager,
        showsQueuedChange: Bool = false
    ) -> Task<Outcome, Never>? {
        guard let currentUser = authManager.currentUser else { return nil }
        let currentProfile = currentUser.profile ?? UserProfile(
            id: currentUser.id,
            email: currentUser.email,
            username: nil,
            fullName: currentUser.name,
            dateOfBirth: nil,
            height: nil,
            heightUnit: nil,
            gender: nil,
            activityLevel: nil,
            goalWeight: nil,
            goalWeightUnit: nil,
            onboardingCompleted: currentUser.onboardingCompleted
        )
        let nextProfile = edit.applied(to: currentProfile)

        CoreDataManager.shared.saveProfile(
            nextProfile,
            userId: currentUser.id,
            email: currentUser.email,
            markSynced: false
        )

        return Task { @MainActor in
            do {
                try await authManager.updateProfileDurably(edit.updates)
                _ = authManager.applySavedProfileToCurrentUser(nextProfile)
                return .synced
            } catch {
                if showsQueuedChange {
                    _ = authManager.applySavedProfileToCurrentUser(nextProfile)
                }
                return .queued
            }
        }
    }
}
