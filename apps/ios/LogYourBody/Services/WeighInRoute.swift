//
// WeighInRoute.swift
// LogYourBody
//
import Observation
import SwiftUI
import UserNotifications

/// A reminder's tap, or a shortcut that couldn't save, opens the number box.
/// It goes through the same link as everything else that opens it, so sign-in,
/// setup and the lock still come first.
@MainActor
@Observable
final class WeighInRoute: NSObject, UNUserNotificationCenterDelegate {
    static let shared = WeighInRoute()
    static let link = "logyourbody://log/weight"
    private(set) var isRequested = false

    /// Set at launch, before iOS hands over the tap that opened the app.
    func start() { UNUserNotificationCenter.current().delegate = self }

    func open() { isRequested = true }

    func consume() -> URL? {
        guard isRequested else { return nil }
        isRequested = false
        return URL(string: Self.link)
    }

    nonisolated static func opensNumberBox(category: String, action: String) -> Bool {
        category == NotificationReminderKind.dailyWeighIn.rawValue && action == UNNotificationDefaultActionIdentifier
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if Self.opensNumberBox(
            category: response.notification.request.content.categoryIdentifier, action: response.actionIdentifier
        ) {
            Task { @MainActor in WeighInRoute.shared.open() }
        }
        completionHandler()
    }
}

struct WeighInRouteOpener: ViewModifier {
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content.task(id: WeighInRoute.shared.isRequested) {
            if let url = WeighInRoute.shared.consume() { openURL(url) }
        }
    }
}
