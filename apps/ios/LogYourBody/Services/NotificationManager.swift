import Foundation
import UserNotifications

enum NotificationReminderKind: String, CaseIterable {
    case dailyWeighIn = "daily_weigh_in"

    var requestIdentifier: String {
        "lyb.notification.\(rawValue)"
    }
}

enum DailyReminderPolicy {
    static let defaultHour = 7
    static let defaultMinute = 0

    /// The reminder is offered after the first weigh-in someone logs in the
    /// app, when a reminder has an obvious job, not between the paywall and Today.
    static func shouldShowPostPaywallPrompt(
        isSubscribed: Bool,
        hasCompletedPrompt: Bool,
        hasLoggedFirstWeighIn: Bool
    ) -> Bool {
        isSubscribed && !hasCompletedPrompt && hasLoggedFirstWeighIn
    }

    static func normalizedTime(hour: Int, minute: Int) -> (hour: Int, minute: Int) {
        (
            hour: min(max(hour, 0), 23),
            minute: min(max(minute, 0), 59)
        )
    }

    static func triggerDateComponents(hour: Int, minute: Int) -> DateComponents {
        let normalized = normalizedTime(hour: hour, minute: minute)
        var components = DateComponents()
        components.hour = normalized.hour
        components.minute = normalized.minute
        return components
    }

    /// How far ahead reminders are set. Opening the app or weighing in sets them again.
    static let daysAhead = 30

    /// The next reminder times, one a day. A day that already has a weigh-in is left out.
    static func upcomingTriggers(
        now: Date, hour: Int, minute: Int, weighedInToday: Bool, calendar: Calendar = .current
    ) -> [DateComponents] {
        let time = normalizedTime(hour: hour, minute: minute)
        let today = calendar.startOfDay(for: now)
        let triggers = (0...daysAhead).compactMap { offset -> DateComponents? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            var trigger = calendar.dateComponents([.year, .month, .day], from: day)
            trigger.hour = time.hour
            trigger.minute = time.minute
            guard offset == 0 else { return trigger }
            let isStillAhead = calendar.date(from: trigger).map { $0 > now } ?? false
            return isStillAhead && !weighedInToday ? trigger : nil
        }
        return Array(triggers.prefix(daysAhead))
    }

    static func displayTime(hour: Int, minute: Int, calendar: Calendar = .current) -> String {
        let normalized = normalizedTime(hour: hour, minute: minute)
        var components = DateComponents()
        components.hour = normalized.hour
        components.minute = normalized.minute

        guard let date = calendar.date(from: components) else {
            return String(format: "%02d:%02d", normalized.hour, normalized.minute)
        }

        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: date)
    }
}

protocol NotificationSchedulingClient {
    func notificationSettings() async -> UNNotificationSettings
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func add(_ request: UNNotificationRequest) async throws
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
}

extension UNUserNotificationCenter: NotificationSchedulingClient {}

@MainActor
final class NotificationManager: ObservableObject {
    static let shared = NotificationManager()

    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var isDailyWeighInReminderEnabled: Bool
    @Published private(set) var dailyWeighInHour: Int
    @Published private(set) var dailyWeighInMinute: Int
    @Published private(set) var hasCompletedDailyWeighInPrompt: Bool
    @Published private(set) var hasLoggedFirstWeighIn: Bool

    private let center: NotificationSchedulingClient
    private let defaults: UserDefaults
    private let now: () -> Date
    /// The plan handed to iOS, or on its way there, so opening the app only sets reminders again when a day or time changed.
    private var plannedTriggers: [DateComponents] = []
    private var scheduling: Task<Void, Error>?
    private var scheduleGeneration = 0

    /// One slot per day, plus the single repeating request earlier versions set.
    static let reminderIdentifiers = [NotificationReminderKind.dailyWeighIn.requestIdentifier]
        + (0..<DailyReminderPolicy.daysAhead).map(reminderIdentifier)

    static func reminderIdentifier(slot: Int) -> String {
        "\(NotificationReminderKind.dailyWeighIn.requestIdentifier).\(slot)"
    }

    init(
        center: NotificationSchedulingClient = UNUserNotificationCenter.current(),
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init
    ) {
        self.center = center
        self.defaults = defaults
        self.now = now

        isDailyWeighInReminderEnabled = defaults.bool(forKey: Constants.dailyWeighInReminderEnabledKey)
        dailyWeighInHour = defaults.object(forKey: Constants.dailyWeighInReminderHourKey) as? Int
            ?? DailyReminderPolicy.defaultHour
        dailyWeighInMinute = defaults.object(forKey: Constants.dailyWeighInReminderMinuteKey) as? Int
            ?? DailyReminderPolicy.defaultMinute
        hasCompletedDailyWeighInPrompt = defaults.bool(forKey: Constants.dailyWeighInReminderPromptCompletedKey)
        hasLoggedFirstWeighIn = defaults.bool(forKey: Constants.hasLoggedFirstWeighInKey)

        let normalized = DailyReminderPolicy.normalizedTime(hour: dailyWeighInHour, minute: dailyWeighInMinute)
        dailyWeighInHour = normalized.hour
        dailyWeighInMinute = normalized.minute
    }

    var dailyWeighInDisplayTime: String {
        DailyReminderPolicy.displayTime(hour: dailyWeighInHour, minute: dailyWeighInMinute)
    }

    var dailyWeighInReminderDate: Date {
        let components = DailyReminderPolicy.triggerDateComponents(
            hour: dailyWeighInHour,
            minute: dailyWeighInMinute
        )
        return Calendar.current.date(from: components) ?? Date()
    }

    func shouldShowPostPaywallPrompt(isSubscribed: Bool) -> Bool {
        DailyReminderPolicy.shouldShowPostPaywallPrompt(
            isSubscribed: isSubscribed,
            hasCompletedPrompt: hasCompletedDailyWeighInPrompt,
            hasLoggedFirstWeighIn: hasLoggedFirstWeighIn
        )
    }

    /// Call after a weigh-in is saved from the app. It unlocks the reminder offer and drops today's reminder.
    func recordWeighInLogged(on date: Date = Date()) {
        recordImportedWeighIn(on: date)
        guard !hasLoggedFirstWeighIn else { return }
        hasLoggedFirstWeighIn = true
        defaults.set(true, forKey: Constants.hasLoggedFirstWeighInKey)
    }

    /// A scale's weigh-in answers today's reminder too, but doesn't unlock the offer.
    func recordImportedWeighIn(on date: Date?) {
        guard let date, Calendar.current.isDate(date, inSameDayAs: now()) else { return }
        defaults.set(BodyMetricLocalDate.key(for: date), forKey: Constants.latestWeighInDayKey)
        Task { await refreshDailyWeighInSchedule() }
    }

    /// Keeps the coming days set. Does nothing while the reminder is off or the plan hasn't changed.
    func refreshDailyWeighInSchedule() async {
        guard isDailyWeighInReminderEnabled else { return }
        guard upcomingTriggers() != plannedTriggers else {
            // The same plan may still be on its way; done means it arrived.
            _ = try? await scheduling?.value
            return
        }
        try? await scheduleDailyWeighInReminder()
    }

    #if DEBUG
    func resetDailyWeighInPromptForUITests(afterFirstWeighIn: Bool) {
        hasCompletedDailyWeighInPrompt = false
        hasLoggedFirstWeighIn = afterFirstWeighIn
        defaults.set(false, forKey: Constants.dailyWeighInReminderPromptCompletedKey)
        defaults.set(afterFirstWeighIn, forKey: Constants.hasLoggedFirstWeighInKey)
    }
    #endif

    func refreshAuthorizationStatus() async {
        let settings = await center.notificationSettings()
        authorizationStatus = settings.authorizationStatus

        if settings.authorizationStatus == .denied, isDailyWeighInReminderEnabled {
            setDailyWeighInReminder(enabled: false)
        }
    }

    @discardableResult
    func requestDailyWeighInReminder(at date: Date) async -> Bool {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return await requestDailyWeighInReminder(
            hour: components.hour ?? DailyReminderPolicy.defaultHour,
            minute: components.minute ?? DailyReminderPolicy.defaultMinute
        )
    }

    @discardableResult
    func requestDailyWeighInReminder(hour: Int, minute: Int) async -> Bool {
        markDailyWeighInPromptCompleted()

        do {
            let granted = try await center.requestAuthorization(options: [.alert, .badge, .sound])
            await refreshAuthorizationStatus()

            guard granted else {
                setDailyWeighInReminder(enabled: false)
                return false
            }

            let normalized = DailyReminderPolicy.normalizedTime(hour: hour, minute: minute)
            setDailyWeighInReminder(enabled: true, hour: normalized.hour, minute: normalized.minute)
            try await scheduleDailyWeighInReminder()

            AnalyticsService.shared.track(
                event: "notification_permission_granted",
                properties: ["notification_type": NotificationReminderKind.dailyWeighIn.rawValue]
            )
            return true
        } catch {
            setDailyWeighInReminder(enabled: false)
            return false
        }
    }

    @discardableResult
    func setDailyWeighInReminderEnabled(_ isEnabled: Bool) async -> Bool {
        if isEnabled {
            return await requestDailyWeighInReminder(
                hour: dailyWeighInHour,
                minute: dailyWeighInMinute
            )
        }

        markDailyWeighInPromptCompleted()
        setDailyWeighInReminder(enabled: false)
        cancelScheduledReminders()
        return true
    }

    /// Returns false when the reminder is on but iOS would not schedule it.
    @discardableResult
    func updateDailyWeighInReminderTime(to date: Date) async -> Bool {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        let normalized = DailyReminderPolicy.normalizedTime(
            hour: components.hour ?? DailyReminderPolicy.defaultHour,
            minute: components.minute ?? DailyReminderPolicy.defaultMinute
        )
        setDailyWeighInReminder(
            enabled: isDailyWeighInReminderEnabled,
            hour: normalized.hour,
            minute: normalized.minute
        )

        guard isDailyWeighInReminderEnabled else { return true }
        do {
            try await scheduleDailyWeighInReminder()
            return true
        } catch {
            return false
        }
    }

    func skipDailyWeighInPrompt() {
        markDailyWeighInPromptCompleted()
        setDailyWeighInReminder(enabled: false)
    }

    private func upcomingTriggers() -> [DateComponents] {
        let today = now()
        return DailyReminderPolicy.upcomingTriggers(
            now: today, hour: dailyWeighInHour, minute: dailyWeighInMinute,
            weighedInToday: defaults.string(forKey: Constants.latestWeighInDayKey) == BodyMetricLocalDate.key(for: today)
        )
    }

    private func cancelScheduledReminders() {
        scheduleGeneration += 1
        plannedTriggers = []
        center.removePendingNotificationRequests(withIdentifiers: Self.reminderIdentifiers)
    }

    private func scheduleDailyWeighInReminder() async throws {
        cancelScheduledReminders()
        let generation = scheduleGeneration
        let triggers = upcomingTriggers()
        plannedTriggers = triggers
        let task = Task { try await add(triggers, generation: generation) }
        scheduling = task
        try await task.value
    }

    private func add(_ triggers: [DateComponents], generation: Int) async throws {
        let content = UNMutableNotificationContent()
        content.title = "Time to weigh in"
        content.body = "Nothing logged yet today."
        content.sound = .default
        content.categoryIdentifier = NotificationReminderKind.dailyWeighIn.rawValue

        for (slot, components) in triggers.enumerated() {
            do {
                try await center.add(UNNotificationRequest(
                    identifier: Self.reminderIdentifier(slot: slot),
                    content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                ))
            } catch {
                if generation == scheduleGeneration { cancelScheduledReminders() }
                throw error
            }
            // A weigh-in, a new time or turning it off while this ran has already replaced the plan.
            guard generation == scheduleGeneration else { return }
        }
    }

    private func markDailyWeighInPromptCompleted() {
        hasCompletedDailyWeighInPrompt = true
        defaults.set(true, forKey: Constants.dailyWeighInReminderPromptCompletedKey)
    }

    private func setDailyWeighInReminder(enabled: Bool, hour: Int? = nil, minute: Int? = nil) {
        let normalized = DailyReminderPolicy.normalizedTime(
            hour: hour ?? dailyWeighInHour,
            minute: minute ?? dailyWeighInMinute
        )

        isDailyWeighInReminderEnabled = enabled
        dailyWeighInHour = normalized.hour
        dailyWeighInMinute = normalized.minute

        defaults.set(enabled, forKey: Constants.dailyWeighInReminderEnabledKey)
        defaults.set(normalized.hour, forKey: Constants.dailyWeighInReminderHourKey)
        defaults.set(normalized.minute, forKey: Constants.dailyWeighInReminderMinuteKey)
    }
}
