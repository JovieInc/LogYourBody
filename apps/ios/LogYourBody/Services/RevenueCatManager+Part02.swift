import Foundation
import Combine
import RevenueCat
import SwiftUI

extension RevenueCatManager {
func loadCachedPaywallOfferingDisplay() -> CachedPaywallOfferingDisplay? {
        guard let data = userDefaults.data(forKey: DefaultsKey.cachedPaywallOfferingDisplay) else {
            return nil
        }

        return try? JSONDecoder().decode(CachedPaywallOfferingDisplay.self, from: data)
    }

func billingPeriodLabel(for package: Package) -> String {
        let identifier = "\(package.identifier) \(package.storeProduct.productIdentifier)".lowercased()

        if identifier.contains("annual") || identifier.contains("year") {
            return "year"
        }

        if identifier.contains("month") {
            return "month"
        }

        if identifier.contains("week") {
            return "week"
        }

        return ""
    }

/// Update subscription status and cache it for faster app startup
    /// Call this method whenever customerInfo is updated to keep cache in sync
    func updateSubscriptionStatus(customer: RevenueCatCustomerSnapshot) {
        self.customerInfo = customer.customerInfo
        let entitlement = customer.entitlement
        let isActive = entitlement?.isActive == true
        self.currentEntitlementSnapshot = entitlement
        trackTrialAnalyticsIfNeeded(customer: customer, entitlement: entitlement, now: Date())
        self.isSubscribed = isActive
        self.cachedIsSubscribed = isActive
        userDefaults.set(billingAccountSubject, forKey: DefaultsKey.subscriptionOwner)
        self.lastFetchTimestamp = Date().timeIntervalSince1970
        // print("💰 Updated subscription status: \(isActive) (cached)")
    }

/// Check if cache is expired (older than 24 hours)
    var isCacheExpired: Bool {
        let currentTime = Date().timeIntervalSince1970
        return (currentTime - lastFetchTimestamp) > cacheExpiryDuration
    }

func trackTrialAnalyticsIfNeeded(
        customer: RevenueCatCustomerSnapshot,
        entitlement: RevenueCatEntitlementSnapshot?,
        now: Date
    ) {
        resetSubscriptionAnalyticsCacheIfNeeded(for: customer.originalAppUserId)

        let previousPhase = RevenueCatSubscriptionAnalyticsPhase(rawValue: cachedSubscriptionAnalyticsPhase) ?? .none
        let currentPhase = subscriptionAnalyticsPhase(
            entitlement: entitlement,
            previousPhase: previousPhase,
            now: now
        )

        if let event = RevenueCatSubscriptionAnalyticsTransition.event(from: previousPhase, to: currentPhase) {
            AnalyticsService.shared.track(
                event: event.rawValue,
                properties: trialAnalyticsProperties(
                    customer: customer,
                    entitlement: entitlement,
                    previousPhase: previousPhase,
                    currentPhase: currentPhase
                )
            )
        }

        persistSubscriptionAnalyticsPhase(
            currentPhase,
            appUserId: customer.originalAppUserId,
            entitlement: entitlement
        )
    }

func resetSubscriptionAnalyticsCacheIfNeeded(for appUserId: String) {
        guard !cachedSubscriptionAnalyticsAppUserId.isEmpty,
              cachedSubscriptionAnalyticsAppUserId != appUserId else {
            return
        }

        resetSubscriptionAnalyticsCache()
    }

func resetSubscriptionAnalyticsCache() {
        cachedSubscriptionAnalyticsPhase = RevenueCatSubscriptionAnalyticsPhase.none.rawValue
        cachedSubscriptionAnalyticsAppUserId = ""
        cachedTrialExpirationTimestamp = 0
    }

func clearLocalSubscriptionState() {
        customerInfo = nil
        isSubscribed = false
        cachedIsSubscribed = false
        userDefaults.removeObject(forKey: DefaultsKey.subscriptionOwner)
        currentOffering = nil
        currentEntitlementSnapshot = nil
        resetSubscriptionAnalyticsCache()
    }

func subscriptionAnalyticsPhase(
        entitlement: RevenueCatEntitlementSnapshot?,
        previousPhase: RevenueCatSubscriptionAnalyticsPhase,
        now: Date
    ) -> RevenueCatSubscriptionAnalyticsPhase {
        guard let entitlement else {
            return .none
        }

        if entitlement.isActive {
            return entitlement.periodType == .trial ? .trial : .paid
        }

        guard previousPhase == .trial else {
            return .none
        }

        let expirationTimestamp = entitlement.expirationDate?.timeIntervalSince1970
            ?? cachedTrialExpirationTimestamp

        guard expirationTimestamp > 0 else {
            return .none
        }

        return now.timeIntervalSince1970 >= expirationTimestamp ? .expiredUnpaid : .trial
    }

func persistSubscriptionAnalyticsPhase(
        _ phase: RevenueCatSubscriptionAnalyticsPhase,
        appUserId: String,
        entitlement: RevenueCatEntitlementSnapshot?
    ) {
        cachedSubscriptionAnalyticsPhase = phase.rawValue
        cachedSubscriptionAnalyticsAppUserId = appUserId

        if phase == .trial, let expirationDate = entitlement?.expirationDate {
            cachedTrialExpirationTimestamp = expirationDate.timeIntervalSince1970
        } else if phase != .trial {
            cachedTrialExpirationTimestamp = 0
        }
    }

func trialAnalyticsProperties(
        customer: RevenueCatCustomerSnapshot,
        entitlement: RevenueCatEntitlementSnapshot?,
        previousPhase: RevenueCatSubscriptionAnalyticsPhase,
        currentPhase: RevenueCatSubscriptionAnalyticsPhase
    ) -> [String: String] {
        var properties = [
            "entitlement_id": proEntitlementID,
            "previous_phase": previousPhase.rawValue,
            "current_phase": currentPhase.rawValue,
            "app_user_id": customer.originalAppUserId
        ]

        if let entitlement {
            properties["is_active"] = String(entitlement.isActive)
            properties["will_renew"] = String(entitlement.willRenew)
            properties["period_type"] = periodTypeName(entitlement.periodType)
            properties["product_identifier"] = entitlement.productIdentifier

            if let expirationDate = entitlement.expirationDate {
                properties["expiration_at"] = ISO8601DateFormatter().string(from: expirationDate)
            }

            if let unsubscribeDetectedAt = entitlement.unsubscribeDetectedAt {
                properties["unsubscribe_detected_at"] = ISO8601DateFormatter().string(from: unsubscribeDetectedAt)
            }
        } else if cachedTrialExpirationTimestamp > 0 {
            properties["expiration_at"] = ISO8601DateFormatter().string(
                from: Date(timeIntervalSince1970: cachedTrialExpirationTimestamp)
            )
        }

        return properties
    }

func periodTypeName(_ periodType: PeriodType) -> String {
        switch periodType {
        case .normal:
            return "normal"
        case .intro:
            return "intro"
        case .trial:
            return "trial"
        case .prepaid:
            return "prepaid"
        @unknown default:
            return "unknown"
        }
    }
}

struct PaywallPackageDisplay: Identifiable, Equatable {
    let id: String
    let packageIdentifier: String
    let productIdentifier: String
    let planTitle: String
    let localizedPrice: String
    let billingPeriod: String
    let summaryText: String
    /// Only when Apple returns a free trial and this person can still get it.
    let trial: PaywallTrial?
    let accessibilityIdentifierSuffix: String
}

/// A free trial as Apple returns it: three of `day`, one of `week`.
struct PaywallTrial: Equatable, Sendable {
    enum Unit: String, Sendable {
        case day, week, month, year

        var calendarComponent: Calendar.Component {
            switch self {
            case .day: .day
            case .week: .weekOfYear
            case .month: .month
            case .year: .year
            }
        }
    }

    let count: Int
    let unit: Unit

    init?(count: Int, unit: Unit) {
        guard count > 0 else { return nil }
        self.count = count
        self.unit = unit
    }

    init?(discount: StoreProductDiscount?) {
        guard let discount, discount.paymentMode == .freeTrial else { return nil }
        let unit: Unit
        switch discount.subscriptionPeriod.unit {
        case .day: unit = .day
        case .week: unit = .week
        case .month: unit = .month
        case .year: unit = .year
        @unknown default: return nil
        }
        self.init(count: discount.subscriptionPeriod.value * discount.numberOfPeriods, unit: unit)
    }

    /// "3 days free"
    var text: String { "\(count) \(unit.rawValue)\(count == 1 ? "" : "s") free" }

    func end(from start: Date, calendar: Calendar) -> Date? {
        calendar.date(byAdding: unit.calendarComponent, value: count, to: start)
    }
}

/// The words around a plan. Every price and trial in them comes from Apple.
enum PaywallCopy {
    static let endedTitle = "Your Pro plan has ended"
    static let startTitle = "Start your timeline"
    static let restoredTitle = "Pro is back"
    static let restoredDetail = "Everything you logged is here."
    static let carryOn = "Carry on"
    static let getHelp = "Get help"
    static let gettingPrices = "Getting today’s prices"
    static let waitingForStore = "Waiting for the App Store"
    static let unavailableTitle = "Plans didn’t load"
    static let unavailableDetail = "Check your connection, then try again. Everything you logged is safe."

    static func endedDetail(loggedDays: Int?) -> String {
        switch loggedDays {
        case .some(let days) where days > 1: "Your \(days.formatted()) days are still here."
        case .some(1): "Your first day is still here."
        default: "Everything you logged is still here."
        }
    }

    static func purchaseTitle(planTitle: String, trial: PaywallTrial?) -> String {
        if let trial { return "Start \(trial.count)-\(trial.unit.rawValue) free trial" }
        return "Subscribe \(planTitle.lowercased())"
    }

    static func terms(
        price: String,
        billingPeriod: String,
        trial: PaywallTrial?,
        now: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        let renews = "Renews until you cancel."
        guard !billingPeriod.isEmpty else { return "\(price). \(renews)" }
        guard let end = trial?.end(from: now, calendar: calendar) else {
            return "\(price) today, then every \(billingPeriod).\n\(renews)"
        }
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let day = end.formatted(style.month(.abbreviated).day())
        return "Free until \(day), then \(price) a \(billingPeriod).\n\(renews)"
    }
}

enum PaywallSavingsPolicy {
    static func monthlyEquivalent(annualPrice: Decimal) -> NSDecimalNumber? {
        let annual = NSDecimalNumber(decimal: annualPrice)
        guard annual.compare(NSDecimalNumber.zero) == .orderedDescending else {
            return nil
        }

        return annual.dividing(by: NSDecimalNumber(value: 12))
    }

    static func savingsPercent(monthlyPrice: Decimal, annualPrice: Decimal) -> Int? {
        let monthly = NSDecimalNumber(decimal: monthlyPrice)
        let annual = NSDecimalNumber(decimal: annualPrice)

        guard monthly.compare(NSDecimalNumber.zero) == .orderedDescending,
              annual.compare(NSDecimalNumber.zero) == .orderedDescending else {
            return nil
        }

        let fullYearAtMonthlyPrice = monthly.multiplying(by: NSDecimalNumber(value: 12))
        guard fullYearAtMonthlyPrice.compare(annual) == .orderedDescending else {
            return nil
        }

        let rawPercent = fullYearAtMonthlyPrice
            .subtracting(annual)
            .dividing(by: fullYearAtMonthlyPrice)
            .multiplying(by: NSDecimalNumber(value: 100))

        let roundedPercent = rawPercent.rounding(
            accordingToBehavior: NSDecimalNumberHandler(
                roundingMode: .plain,
                scale: 0,
                raiseOnExactness: false,
                raiseOnOverflow: false,
                raiseOnUnderflow: false,
                raiseOnDivideByZero: false
            )
        )

        return max(roundedPercent.intValue, 0)
    }
}
