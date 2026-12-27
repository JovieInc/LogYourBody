//
// ProductProfilePayload.swift
// LogYourBody
//
import Foundation

struct ProductProfileEnvelope: Decodable {
    let profile: ProductProfilePayload
}

struct ProductProfilePayload: Decodable {
    let id: String
    let email: String?
    let username: String?
    let fullName: String?
    let dateOfBirth: Date?
    let height: Double?
    let heightUnit: String?
    let gender: String?
    let activityLevel: String?
    let goalWeight: Double?
    let goalWeightUnit: String?
    let avatarUrl: String?
    let onboardingCompleted: Bool?
    let legalAcceptedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, email, username, height, gender
        case fullName = "full_name"
        case dateOfBirth = "date_of_birth"
        case heightUnit = "height_unit"
        case activityLevel = "activity_level"
        case goalWeight = "goal_weight"
        case goalWeightUnit = "goal_weight_unit"
        case avatarUrl = "avatar_url"
        case onboardingCompleted = "onboarding_completed"
        case legalAcceptedAt = "legal_accepted_at"
    }

    var userProfile: UserProfile {
        UserProfile(
            id: id,
            email: email,
            username: username,
            fullName: fullName,
            dateOfBirth: dateOfBirth,
            height: height,
            heightUnit: heightUnit,
            gender: gender,
            activityLevel: activityLevel,
            goalWeight: goalWeight,
            goalWeightUnit: goalWeightUnit,
            onboardingCompleted: onboardingCompleted
        )
    }
}
