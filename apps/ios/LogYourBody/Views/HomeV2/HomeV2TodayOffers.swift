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
    case appleHealth

    var id: String { rawValue }
}

/// What the composer says about an offer.
enum HomeV2OfferLine: Equatable, Sendable {
    case ask(HomeV2Offer)
    /// After "Not now": where to find it later.
    case later(HomeV2Offer)
    case reminderOn(String)
    case readingHealth
    case healthOn(Int)
    /// The last day a weigh-in came from Apple Health.
    case healthQuiet(Date)

    var title: String {
        switch self {
        case .ask(.reminder): "Want a reminder?"
        case .ask(.actionButton): "Log without the app"
        case .ask(.appleHealth): "Use a smart scale?"
        case .later(.reminder): "No reminder set"
        case .later(.actionButton), .later(.appleHealth): "It’s on your page"
        case .reminderOn: "Reminder on"
        case .readingHealth: "Bringing in your readings"
        case .healthOn: "Apple Health is on"
        case .healthQuiet(let date): "Nothing since \(date.formatted(.dateTime.month(.abbreviated).day()))"
        }
    }

    var detail: String {
        switch self {
        case .ask(.reminder): "Only on days you forget"
        case .ask(.actionButton): "Hold your Action button"
        case .ask(.appleHealth): "Apple Health can log for you"
        case .later(.reminder): "Turn it on any time from your page"
        case .later(.actionButton): "Under Action button, when you want it"
        case .later(.appleHealth): "Under Apple Health, when you want it"
        case .reminderOn(let time): "\(time), on days you forget"
        case .readingHealth: "You can keep using the app"
        case .healthOn(let count): "\(count) \(count == 1 ? "weigh-in" : "weigh-ins") added"
        case .healthQuiet: "From Apple Health"
        }
    }

    /// The button that says yes. Only a question has one.
    var acceptTitle: String? {
        switch self {
        case .ask(.reminder): "Pick a time"
        case .ask(.actionButton): "Show me"
        case .ask(.appleHealth): "Connect"
        case .healthQuiet: "Check"
        case .later, .reminderOn, .readingHealth, .healthOn: nil
        }
    }

    enum Mark { case done, working }

    var mark: Mark? {
        switch self {
        case .reminderOn, .healthOn: .done
        case .readingHealth: .working
        case .ask, .later, .healthQuiet: nil
        }
    }
}

enum HomeV2OfferCopy {
    static let notNow = "Not now"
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
    private static let quietKey = prefix + "healthQuietAnswered"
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

    /// The quiet stretch of Apple Health they said "Not now" to. A new one asks again.
    var answeredQuietDay: String? {
        get { defaults.string(forKey: Self.quietKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.quietKey) }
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
    @ObservationIgnored private let health: HomeV2HealthConnection
    private var answeredQuietDay: String?
    @ObservationIgnored private var settling: Task<Void, Never>?
    @ObservationIgnored private var isConnecting = false

    /// Long enough to read "Saved for today" and press Undo first.
    static let pauseAfterSaving = Duration.seconds(4)
    static let noticeTime = Duration.seconds(6)

    init(
        record: HomeV2OfferRecord = HomeV2OfferRecord(), health: HomeV2HealthConnection = .live,
        wanted: (() -> [HomeV2Offer])? = nil
    ) {
        self.record = record
        self.health = health
        answeredQuietDay = record.answeredQuietDay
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
        let health = HealthKitManager.shared
        let wasConnected = UserDefaults.standard.bool(forKey: HomeV2SystemStatePolicy.everAuthorizedKey)
        let wantsHealth = health.isHealthKitAvailable && !health.isAuthorized && !wasConnected
        return (wantsReminder ? [.reminder] : []) + (ActionButtonSupport.isAvailable ? [.actionButton] : [])
            + (wantsHealth ? [.appleHealth] : [])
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

    func accept(_ line: HomeV2OfferLine) {
        switch line {
        case .ask(.appleHealth), .healthQuiet:
            connectHealth(answering: line)
        case .ask(let offer):
            record.answered(offer)
            self.line = nil
            page = offer
        case .later, .reminderOn, .readingHealth, .healthOn:
            break
        }
    }

    func decline(_ line: HomeV2OfferLine) {
        if case .ask(let offer) = line { turnDown(offer) }
        if case .healthQuiet(let date) = line { answerQuiet(since: date) }
    }

    /// Nil once this quiet stretch was answered.
    func stillQuiet(since date: Date?) -> Date? {
        guard let date, BodyMetricLocalDate.key(for: date) != answeredQuietDay else { return nil }
        return date
    }

    func healthAdded(_ count: Int) {
        page = nil
        line = .healthOn(count)
        announce(.healthOn(count))
    }

    /// The Apple Health receipt has been seen by the time the app is left.
    func leftApp() {
        if case .healthOn = line { line = nil }
    }

    private func answerQuiet(since date: Date) {
        answeredQuietDay = BodyMetricLocalDate.key(for: date)
        record.answeredQuietDay = answeredQuietDay
    }

    private func connectHealth(answering question: HomeV2OfferLine) {
        guard !isConnecting else { return }
        isConnecting = true
        Task {
            let result = await health.connect { self.line = .readingHealth }
            isConnecting = false
            record.answered(.appleHealth)
            if case .healthQuiet(let date) = question { answerQuiet(since: date) }
            line = nil
            switch result {
            case .added(let count): healthAdded(count)
            case .nothing: page = .appleHealth
            case .failed: notice(.later(.appleHealth))
            }
        }
    }

    private func turnDown(_ offer: HomeV2Offer) {
        record.answered(offer)
        if offer == .reminder { NotificationManager.shared.skipDailyWeighInPrompt() }
        page = nil
        notice(.later(offer))
    }

    func finishReminder(isOn: Bool) {
        guard isOn else { return turnDown(.reminder) }
        page = nil
        notice(.reminderOn(NotificationManager.shared.dailyWeighInDisplayTime))
    }

    #if DEBUG
    func show(_ line: HomeV2OfferLine) { self.line = line }
    #endif

    private func announce(_ line: HomeV2OfferLine) {
        UIAccessibility.post(notification: .announcement, argument: "\(line.title). \(line.detail)")
    }

    private func notice(_ line: HomeV2OfferLine) {
        self.line = line
        announce(line)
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
    var onAccept: (HomeV2OfferLine) -> Void = { _ in }
    var onDecline: (HomeV2OfferLine) -> Void = { _ in }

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
            switch line.mark {
            case .done:
                Image(systemName: "checkmark")
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: .medium, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .accessibilityHidden(true)
            case .working:
                ProgressView()
                    .controlSize(.small)
                    .tint(HomeV2Tokens.Colors.secondary)
                    .accessibilityHidden(true)
            case nil:
                EmptyView()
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
        if let acceptTitle = line.acceptTitle {
            SetupQuietButton(action: SetupAction(title: HomeV2OfferCopy.notNow, identifier: "home_v2_offer_not_now") {
                onDecline(line)
            })
            HomeV2SmallButton(title: acceptTitle, size: .inComposer, identifier: "home_v2_offer_accept") {
                onAccept(line)
            }
        }
    }
}

/// The pages behind the offers, over Today.
struct HomeV2OfferPages: ViewModifier {
    @Bindable var model: HomeV2OfferModel
    let metrics: [BodyMetrics]
    @Environment(\.scenePhase) private var scenePhase

    /// When the person usually weighs in, to start the time wheel near it.
    private var typedWeighIns: [Date] {
        metrics.filter { $0.metricSource == .manual && $0.weight != nil }.map(\.date).sorted()
    }

    func body(content: Content) -> some View {
        content.onChange(of: scenePhase) { _, phase in
            if phase == .background { model.leftApp() }
        }
        .fullScreenCover(item: $model.page) { offer in
            switch offer {
            case .reminder:
                HomeV2ReminderPage(
                    suggestedTime: HomeV2OfferPolicy.reminderTime(
                        weighIns: typedWeighIns, fallback: NotificationManager.shared.dailyWeighInReminderDate
                    ),
                    onFinish: model.finishReminder
                )
            case .actionButton:
                HomeV2ActionButtonPage()
            case .appleHealth:
                HomeV2HealthEmptyPage(onAdded: model.healthAdded)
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
        case "ask-health": model.show(.ask(.appleHealth))
        case "reading-health": model.show(.readingHealth)
        case "health-on": model.show(.healthOn(214))
        case "health-quiet": model.show(.healthQuiet(Calendar.current.date(byAdding: .day, value: -14, to: Date()) ?? Date()))
        case "health-empty": model.page = .appleHealth
        default: break
        }
    }
}
#endif
