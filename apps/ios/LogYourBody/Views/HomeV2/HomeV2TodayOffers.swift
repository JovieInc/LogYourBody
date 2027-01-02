//
// HomeV2TodayOffers.swift
// LogYourBody
//
import SwiftUI
import UIKit

/// What Today can offer to set up, one at a time, after a typed weigh-in.
enum HomeV2Offer: String, CaseIterable, Identifiable, Sendable {
    case reminder
    case actionButton

    var id: String { rawValue }
}

/// What the composer says about an offer.
enum HomeV2OfferLine: Equatable, Sendable {
    case ask(HomeV2Offer)
    /// After "Not now": where to find it later.
    case later(HomeV2Offer)
    case reminderOn(String)

    var title: String {
        switch self {
        case .ask(.reminder): "Want a reminder?"
        case .ask(.actionButton): "Log without the app"
        case .later(.reminder): "No reminder set"
        case .later(.actionButton): "It’s on your page"
        case .reminderOn: "Reminder on"
        }
    }

    var detail: String {
        switch self {
        case .ask(.reminder): "Only on days you forget"
        case .ask(.actionButton): "Hold your Action button"
        case .later(.reminder): "Turn it on any time from your page"
        case .later(.actionButton): "Under Action button, when you want it"
        case .reminderOn(let time): "\(time), on days you forget"
        }
    }

    /// A question waits for an answer; everything else says its piece and goes.
    var offer: HomeV2Offer? {
        if case .ask(let offer) = self { return offer }
        return nil
    }
}

enum HomeV2OfferCopy {
    static let notNow = "Not now"
    static let pickTime = "Pick a time"
    static let showMe = "Show me"

    static func accept(_ offer: HomeV2Offer) -> String {
        switch offer {
        case .reminder: pickTime
        case .actionButton: showMe
        }
    }
}

enum HomeV2OfferPolicy {
    /// Left unanswered on this many days, an offer stops coming back.
    static let showings = 2

    /// The next thing to offer, or nil. Never two on one day.
    static func next(
        wanted: [HomeV2Offer], shownDays: [HomeV2Offer: Int], lastShownDay: String?, today: String
    ) -> HomeV2Offer? {
        guard lastShownDay != today else { return nil }
        return wanted.first { shownDays[$0, default: 0] < showings }
    }

    /// Half an hour after the usual weigh-in, on a quarter hour, so the
    /// reminder comes only once the usual time has passed.
    static func reminderTime(weighIns: [Date], fallback: Date, calendar: Calendar = .current) -> Date {
        let minutes = weighIns.suffix(14).map { date in
            calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        }.sorted()
        guard !minutes.isEmpty else { return fallback }
        let usual = minutes[minutes.count / 2]
        let quarter = (usual + 30 + 14) / 15 * 15
        let latest = 23 * 60 + 45
        let picked = min(quarter, latest)
        return calendar.date(bySettingHour: picked / 60, minute: picked % 60, second: 0, of: fallback) ?? fallback
    }
}

/// Which offers were shown and answered, kept on this phone.
struct HomeV2OfferRecord {
    private static let prefix = "homeV2Offer."
    private static let lastShownKey = prefix + "lastShownDay"
    var defaults: UserDefaults = .standard

    var lastShownDay: String? { defaults.string(forKey: Self.lastShownKey) }

    var shownDays: [HomeV2Offer: Int] {
        Dictionary(uniqueKeysWithValues: HomeV2Offer.allCases.map { ($0, defaults.integer(forKey: key($0))) })
    }

    func shown(_ offer: HomeV2Offer, on day: String) {
        defaults.set(defaults.integer(forKey: key(offer)) + 1, forKey: key(offer))
        defaults.set(day, forKey: Self.lastShownKey)
    }

    /// Yes or no, it has been answered and isn't asked again.
    func answered(_ offer: HomeV2Offer) {
        defaults.set(HomeV2OfferPolicy.showings, forKey: key(offer))
    }

    private func key(_ offer: HomeV2Offer) -> String { Self.prefix + offer.rawValue }
}

@MainActor
@Observable
final class HomeV2OfferModel {
    private(set) var line: HomeV2OfferLine?
    /// The page an offer opened, over Today.
    var page: HomeV2Offer?
    @ObservationIgnored private let record: HomeV2OfferRecord
    @ObservationIgnored private let wanted: () -> [HomeV2Offer]
    @ObservationIgnored private var settling: Task<Void, Never>?

    /// Long enough to read "Saved for today" and press Undo first.
    static let pauseAfterSaving = Duration.seconds(4)
    static let noticeTime = Duration.seconds(6)

    init(record: HomeV2OfferRecord = HomeV2OfferRecord(), wanted: (() -> [HomeV2Offer])? = nil) {
        self.record = record
        self.wanted = wanted ?? Self.stillWanted
        #if DEBUG
        HomeV2OfferFixture.apply(to: self)
        #endif
    }

    private static func stillWanted() -> [HomeV2Offer] {
        let notifications = NotificationManager.shared
        let wantsReminder = !notifications.isDailyWeighInReminderEnabled && notifications.shouldShowPostPaywallPrompt(
            isSubscribed: SubscriptionManager.shared.isSubscribed
        )
        return (wantsReminder ? [.reminder] : []) + (ActionButtonSupport.isAvailable ? [.actionButton] : [])
    }

    /// Call when a typed weigh-in was saved.
    func weighInSaved(pause: Duration = HomeV2OfferModel.pauseAfterSaving) async {
        try? await Task.sleep(for: pause)
        guard !Task.isCancelled, line == nil, page == nil else { return }
        let today = BodyMetricLocalDate.key(for: Date())
        guard let offer = HomeV2OfferPolicy.next(
            wanted: wanted(), shownDays: record.shownDays, lastShownDay: record.lastShownDay, today: today
        ) else { return }
        record.shown(offer, on: today)
        line = .ask(offer)
    }

    func open(_ offer: HomeV2Offer) {
        record.answered(offer)
        line = nil
        page = offer
    }

    func decline(_ offer: HomeV2Offer) {
        record.answered(offer)
        if offer == .reminder { NotificationManager.shared.skipDailyWeighInPrompt() }
        page = nil
        notice(.later(offer))
    }

    func finishReminder(isOn: Bool) {
        guard isOn else { return decline(.reminder) }
        page = nil
        notice(.reminderOn(NotificationManager.shared.dailyWeighInDisplayTime))
    }

    #if DEBUG
    func show(_ line: HomeV2OfferLine) { self.line = line }
    #endif

    private func notice(_ line: HomeV2OfferLine) {
        self.line = line
        UIAccessibility.post(notification: .announcement, argument: "\(line.title). \(line.detail)")
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: Self.noticeTime)
            guard !Task.isCancelled, self?.line == line else { return }
            self?.line = nil
        }
    }
}

/// Two lines in the composer, with a quiet answer and a main one when it asks.
struct HomeV2OfferPrompt: View {
    let line: HomeV2OfferLine
    var onAccept: (HomeV2Offer) -> Void = { _ in }
    var onDecline: (HomeV2Offer) -> Void = { _ in }

    /// Words and buttons share a row when they fit; otherwise the buttons move under the words.
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: HomeV2Tokens.Space.row) {
                words.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                answers
            }
            VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight / 2) {
                words
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: HomeV2Tokens.Space.row) { answers }
                    VStack(alignment: .leading, spacing: 0) { answers }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, HomeV2Tokens.Space.row)
        .padding(.leading, HomeV2Tokens.Space.inset)
        .padding(.trailing, HomeV2Tokens.Space.tight)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_v2_offer")
    }

    private var words: some View {
        HStack(spacing: HomeV2Tokens.Space.row) {
            if case .reminderOn = line {
                Image(systemName: "checkmark")
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: .medium, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(line.title)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                Text(line.detail)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home_v2_offer_words")
    }

    @ViewBuilder private var answers: some View {
        if let offer = line.offer {
            SetupQuietButton(action: SetupAction(title: HomeV2OfferCopy.notNow, identifier: "home_v2_offer_not_now") {
                onDecline(offer)
            })
            HomeV2SmallButton(
                title: HomeV2OfferCopy.accept(offer), size: .inComposer, identifier: "home_v2_offer_accept"
            ) { onAccept(offer) }
        }
    }
}

/// The pages behind the offers, over Today.
struct HomeV2OfferPages: ViewModifier {
    @Bindable var model: HomeV2OfferModel
    /// When the person usually weighs in, to start the time wheel near it.
    let weighIns: [Date]

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $model.page) { offer in
            switch offer {
            case .reminder:
                HomeV2ReminderPage(
                    suggestedTime: HomeV2OfferPolicy.reminderTime(
                        weighIns: weighIns, fallback: NotificationManager.shared.dailyWeighInReminderDate
                    ),
                    onFinish: model.finishReminder
                )
            case .actionButton:
                HomeV2ActionButtonPage()
            }
        }
    }
}

#if DEBUG
/// UI tests and pictures open one state without waiting for a weigh-in.
@MainActor
enum HomeV2OfferFixture {
    static let argument = "-lybUITestOffer"

    static func apply(to model: HomeV2OfferModel, arguments: [String] = ProcessInfo.processInfo.arguments) {
        if arguments.contains("-lybUITestDailyReminderPromptFixture"), !arguments.contains("-lybUITestBeforeFirstWeighIn") {
            model.page = .reminder
        }
        guard let index = arguments.firstIndex(of: argument), arguments.indices.contains(index + 1) else { return }
        switch arguments[index + 1] {
        case "ask-reminder": model.show(.ask(.reminder))
        case "ask-action-button": model.show(.ask(.actionButton))
        case "reminder-on": model.show(.reminderOn("7:30 AM"))
        case "reminder-off": model.show(.later(.reminder))
        case "action-button-later": model.show(.later(.actionButton))
        case "action-button": model.page = .actionButton
        default: break
        }
    }
}
#endif
