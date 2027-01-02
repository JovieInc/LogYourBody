//
// HomeV2TodayComposerModel.swift
// LogYourBody
//
import Foundation
import Observation

/// What sits inside Today's composer, above the text line.
enum HomeV2TodayPrompt: Equatable {
    case none
    case nothingToday
    case offer(HomeV2TodayPolicy.LogOffer)
    case saved(String)
    case savedPhoto(HomeV2SavedPhoto)
    case failed(HomeV2TodayPolicy.LogOffer)
    case undoFailed
    case clash
    /// A screenshot was just taken; the metric Today leads with.
    case shareCard(String)
    case healthOff
    /// Something to set up, or the answer to it.
    case setUp(HomeV2OfferLine)
}

enum HomeV2TodayComposerPolicy {
    /// A typed number and its outcome come first, then an offer that follows it,
    /// then a clash the person must settle, then Apple Health, then the check-in ask.
    static func prompt(
        offer: HomeV2TodayPolicy.LogOffer?,
        saveFailed: Bool,
        logged: String?,
        savedPhoto: HomeV2SavedPhoto? = nil,
        hasClash: Bool,
        isHealthOff: Bool,
        asksForCheckIn: Bool,
        undoFailed: Bool = false,
        shareTitle: String? = nil,
        offerLine: HomeV2OfferLine? = nil,
        healthQuietSince: Date? = nil
    ) -> HomeV2TodayPrompt {
        if let offer { return saveFailed ? .failed(offer) : .offer(offer) }
        if undoFailed { return .undoFailed }
        if let shareTitle { return .shareCard(shareTitle) }
        if let offerLine, !hasClash { return .setUp(offerLine) }
        if let savedPhoto { return .savedPhoto(savedPhoto) }
        if let logged { return .saved(logged) }
        if hasClash { return .clash }
        if let healthQuietSince { return .setUp(.healthQuiet(healthQuietSince)) }
        if isHealthOff { return .healthOff }
        if asksForCheckIn { return .nothingToday }
        return .none
    }

    static func placeholder(isOffline: Bool, isBrandNew: Bool, isAccessibilitySize: Bool) -> String {
        if isBrandNew { return HomeV2TodayCopy.brandNewPlaceholder }
        if isOffline { return HomeV2TodayCopy.offlinePlaceholder }
        return isAccessibilitySize ? HomeV2TodayCopy.shortPlaceholder : HomeV2TodayCopy.composerPlaceholder
    }
}

/// Today's composer text and save state. A number saves only on send; a
/// failed save keeps the number so Try again sends the same value.
@MainActor
@Observable
final class HomeV2TodayComposerModel {
    enum Route: Equatable {
        case save(HomeV2TodayPolicy.LogOffer)
        case ask(String)
        case ignore
    }

    var text = ""
    private(set) var isSaving = false
    private(set) var failedText: String?

    init(text: String = "") {
        self.text = text
    }

    var saveFailed: Bool { failedText != nil && failedText == text }

    func offer(system: MeasurementSystem) -> HomeV2TodayPolicy.LogOffer? {
        HomeV2TodayPolicy.logOffer(for: text, system: system)
    }

    func route(system: MeasurementSystem) -> Route {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSaving else { return .ignore }
        if let offer = offer(system: system) { return .save(offer) }
        return .ask(trimmed)
    }

    @discardableResult
    func save(
        _ offer: HomeV2TodayPolicy.LogOffer,
        using write: (HomeV2TodayPolicy.LogOffer) async -> Bool
    ) async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        let attempted = text
        let saved = await write(offer)
        isSaving = false
        if saved {
            failedText = nil
            if text == attempted { text = "" }
        } else {
            failedText = attempted
        }
        return saved
    }

    /// Hands a question to Ask and clears the field.
    func takeQuestion() -> String {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        failedText = nil
        return question
    }
}
