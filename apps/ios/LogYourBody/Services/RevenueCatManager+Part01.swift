import Foundation
import Combine
import RevenueCat
import SwiftUI

extension RevenueCatManager {
// MARK: - Cached Properties

    var cachedIsSubscribed: Bool {
        get { userDefaults.bool(forKey: DefaultsKey.isSubscribed) }
        set { userDefaults.set(newValue, forKey: DefaultsKey.isSubscribed) }
    }

var lastFetchTimestamp: Double {
        get { userDefaults.double(forKey: DefaultsKey.lastFetchTimestamp) }
        set { userDefaults.set(newValue, forKey: DefaultsKey.lastFetchTimestamp) }
    }

var cachedSubscriptionAnalyticsPhase: String {
        get {
            userDefaults.string(forKey: DefaultsKey.subscriptionAnalyticsPhase)
                ?? RevenueCatSubscriptionAnalyticsPhase.none.rawValue
        }
        set { userDefaults.set(newValue, forKey: DefaultsKey.subscriptionAnalyticsPhase) }
    }

var cachedSubscriptionAnalyticsAppUserId: String {
        get { userDefaults.string(forKey: DefaultsKey.subscriptionAnalyticsAppUserId) ?? "" }
        set { userDefaults.set(newValue, forKey: DefaultsKey.subscriptionAnalyticsAppUserId) }
    }

var cachedTrialExpirationTimestamp: Double {
        get { userDefaults.double(forKey: DefaultsKey.trialExpirationTimestamp) }
        set { userDefaults.set(newValue, forKey: DefaultsKey.trialExpirationTimestamp) }
    }

// MARK: - Configuration

    /// Configure RevenueCat SDK - call this on app launch
    /// Note: Does NOT fetch customer info immediately to avoid blocking UI
    func configure(apiKey: String) {
        guard !isConfigured else { return }
        purchasesClient.configure(apiKey: apiKey, delegate: self)
        markAsConfigured()
    }

/// Mark SDK as configured after delegate setup completes
    @MainActor
    func markAsConfigured() {
        isConfigured = true
        startBillingIdentityWorkerIfNeeded()
        // print("✅ SDK marked as configured")
    }

/// Identify the customer with the shared identity subject.
    func identifyUser(userId: String) async {
        guard isConfigured, !Task.isCancelled else { return }
        let ownership = requestBillingIdentity(subject: userId)
        await waitForBillingIdentity(ownership)
    }

/// Log out the current user (call this on sign out).
    func logoutUser() async {
        let ownership = requestBillingIdentity(subject: nil)
        await waitForBillingIdentity(ownership)
    }

// MARK: - Subscription Status

    /// Refresh customer info and subscription status
    func refreshCustomerInfo() async {
        guard isConfigured else {
            // print("⚠️ SDK not configured yet, skipping refreshCustomerInfo()")
            return
        }

        guard let ownership = captureBillingSession() else {
            await retryPendingBillingIdentityIfNeeded()
            return
        }

        do {
            let customer = try await purchasesClient.customerInfo(entitlementID: proEntitlementID, read: .cached)
            guard ownsBillingSession(ownership), !Task.isCancelled else { return }
            updateSubscriptionStatus(customer: customer)
        } catch {
            guard ownsBillingSession(ownership), !Task.isCancelled else { return }
            let appError = AppError.billing(operation: "refreshCustomerInfo", underlying: error)
            let context = ErrorContext(
                feature: "billing",
                operation: "refreshCustomerInfo",
                screen: nil,
                userId: nil
            )
            ErrorReporter.shared.capture(appError, context: context)
            // Do not revoke cached access on transient RevenueCat/App Store/network failures.
            // A later successful refresh with an inactive entitlement still invalidates access.
        }
    }

/// Check if user has active subscription
    var hasActiveSubscription: Bool {
        return isSubscribed
    }

/// Get subscription expiration date
    var subscriptionExpirationDate: Date? {
        return currentEntitlementSnapshot?.expirationDate
    }

/// Check if subscription is in trial period
    var isInTrialPeriod: Bool {
        return currentEntitlementSnapshot?.periodType == .trial
    }

var currentSubscriptionProductIdentifier: String? {
        currentEntitlementSnapshot?.productIdentifier
    }

var paywallPackages: [PaywallPackageDisplay] {
    if CaptureState.name == "plans-loading" { return [] }
        let packages = primaryPaywallPackages
        let monthlyPackage = packages.first { billingPeriodLabel(for: $0) == "month" }

        // Yearly reads first, as drawn.
        return packages.reversed().map { package in
            makePaywallPackageDisplay(package: package, monthlyPackage: monthlyPackage)
        }
    }

var primaryPaywallPackages: [Package] {
        Self.supportedPaywallPackages(in: currentOffering)
    }

    static func supportedPaywallPackages(in offering: Offering?) -> [Package] {
        [
            (ProductRegistry.Paywall.monthlyPackageID, ProductRegistry.Paywall.monthlyProductID),
            (ProductRegistry.Paywall.annualPackageID, ProductRegistry.Paywall.annualProductID)
        ].compactMap { packageID, productID in
            guard let package = offering?.package(identifier: packageID),
                  package.storeProduct.productIdentifier == productID else { return nil }
            return package
        }
    }

    static func selectPaywallOffering(current: Offering?, fallback: Offering?) -> Offering? {
        let currentCount = supportedPaywallPackages(in: current).count
        let fallbackCount = supportedPaywallPackages(in: fallback).count
        if fallbackCount > currentCount { return fallback }
        return currentCount > 0 ? current : nil
    }

// MARK: - Offerings & Purchases

    /// Fetch available offerings from RevenueCat
    func fetchOfferings() async {
        #if DEBUG
        if shouldForceOfferingsUnavailableForUITests {
            currentOffering = nil
            errorMessage = "Failed to load subscription options"
            return
        }
        #endif

        // Wait for SDK to be configured (with timeout)
        var retries = 0
        while !isConfigured && retries < 50 {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            retries += 1
        }
        guard !Task.isCancelled else { return }
        guard isConfigured else {
            errorMessage = "Service not ready. Please try again."
            return
        }

        do {
            let offerings = try await purchasesClient.offerings()
            let offering = Self.selectPaywallOffering(current: offerings.current, fallback: offerings.all["main"])
            let products = Self.supportedPaywallPackages(in: offering).map(\.storeProduct)
            let eligible = await purchasesClient.trialEligibleProductIDs(for: products)
            guard !Task.isCancelled else { return }
            trialEligibleProductIDs = eligible
            currentOffering = offering
            if let currentOffering {
                cachePaywallOfferingDisplay(from: currentOffering)
            }
        } catch {
            guard !Task.isCancelled else { return }
            let appError = AppError.billing(operation: "fetchOfferings", underlying: error)
            let context = ErrorContext(
                feature: "billing",
                operation: "fetchOfferings",
                screen: nil,
                userId: nil
            )
            ErrorReporter.shared.capture(appError, context: context)

            errorMessage = "Failed to load subscription options"
        }
    }

func purchase(packageIdentifier: String) async -> Bool {
        guard let package = currentOffering?.package(identifier: packageIdentifier)
            ?? currentOffering?.availablePackages.first(where: { $0.identifier == packageIdentifier }) else {
            await MainActor.run {
                self.errorMessage = "Subscription option unavailable. Please try again."
            }
            return false
        }

        return await purchase(package: package)
    }

// MARK: - Subscription Management

    /// Get the annual package from current offering
    var annualPackage: Package? {
        return currentOffering?.annual
    }

/// Format price for display
    func formatPrice(package: Package) -> String {
        return package.localizedPriceString
    }

/// The free trial to offer with a package, or nil when Apple returns none or
    /// this person already used it.
    func trial(for package: Package) -> PaywallTrial? {
        #if DEBUG
        if let trialForUITests { return trialForUITests }
        #endif
        guard trialEligibleProductIDs.contains(package.storeProduct.productIdentifier) else { return nil }
        return PaywallTrial(discount: package.storeProduct.introductoryDiscount)
    }

    /// Pro was on before and isn't now.
    var hasEndedProPlan: Bool {
        currentEntitlementSnapshot.map { !$0.isActive } ?? false
    }

func makePaywallPackageDisplay(
        package: Package,
        monthlyPackage: Package?
    ) -> PaywallPackageDisplay {
        PaywallPackageDisplay(
            id: package.identifier,
            packageIdentifier: package.identifier,
            productIdentifier: package.storeProduct.productIdentifier,
            planTitle: planTitle(for: package),
            localizedPrice: formatPrice(package: package),
            billingPeriod: billingPeriodLabel(for: package),
            summaryText: packageSummaryText(for: package, monthlyPackage: monthlyPackage),
            trial: trial(for: package),
            accessibilityIdentifierSuffix: planIdentifierSuffix(for: package)
        )
    }

func packageSummaryText(for package: Package, monthlyPackage: Package?) -> String {
        let billingPeriod = billingPeriodLabel(for: package)
        guard !billingPeriod.isEmpty else { return "Billed by the App Store" }
        guard package.identifier == ProductRegistry.Paywall.annualPackageID else {
            return "Billed every \(billingPeriod)"
        }
        let equivalent = annualMonthlyEquivalentText(for: package).map { "\($0) a month" }
        let savings = monthlyPackage
            .flatMap {
                PaywallSavingsPolicy.savingsPercent(
                    monthlyPrice: $0.storeProduct.price, annualPrice: package.storeProduct.price
                )
            }
            .map { "\($0)% less" }
        let parts = [equivalent, savings].compactMap { $0 }
        return parts.isEmpty ? "Billed every \(billingPeriod)" : parts.joined(separator: ", ")
    }

func planTitle(for package: Package) -> String {
        switch billingPeriodLabel(for: package) {
        case "year":
            return "Yearly"
        case "month":
            return "Monthly"
        case "week":
            return "Weekly"
        default:
            return "Plan"
        }
    }

func planIdentifierSuffix(for package: Package) -> String {
        switch billingPeriodLabel(for: package) {
        case "year":
            return "annual"
        case "month":
            return "monthly"
        case "week":
            return "weekly"
        default:
            return "fallback"
        }
    }

func annualMonthlyEquivalentText(for package: Package) -> String? {
        guard package.identifier == ProductRegistry.Paywall.annualPackageID,
              let monthlyEquivalent = PaywallSavingsPolicy.monthlyEquivalent(annualPrice: package.storeProduct.price),
              let formatter = package.storeProduct.priceFormatter else {
            return nil
        }

        return formatter.string(from: monthlyEquivalent)
    }

func cachePaywallOfferingDisplay(_ display: CachedPaywallOfferingDisplay) {
        guard !display.isEmpty else {
            return
        }

        cachedPaywallOfferingDisplay = display

        do {
            let data = try JSONEncoder().encode(display)
            userDefaults.set(data, forKey: DefaultsKey.cachedPaywallOfferingDisplay)
        } catch {
            ErrorReporter.shared.capture(
                AppError.billing(operation: "cachePaywallOfferingDisplay", underlying: error),
                context: ErrorContext(
                    feature: "billing",
                    operation: "cachePaywallOfferingDisplay",
                    screen: "PaywallView",
                    userId: nil
                )
            )
        }
    }

#if DEBUG
func applyCachedPaywallOfferingUITestFixture() {
        shouldForceOfferingsUnavailableForUITests = true
        trialForUITests = nil
        currentOffering = nil
        errorMessage = "Failed to load subscription options"

        cachePaywallOfferingDisplay(
            CachedPaywallOfferingDisplay(
                generatedAt: Date(),
                packages: [
                    CachedPaywallOfferingDisplay.PackageDisplay(
                        packageIdentifier: ProductRegistry.Paywall.annualPackageID,
                        productIdentifier: ProductRegistry.Paywall.annualProductID,
                        localizedPrice: ProductRegistry.Paywall.annualReferenceLocalizedPrice,
                        billingPeriod: "year",
                        trialText: "3 days free"
                    ),
                    CachedPaywallOfferingDisplay.PackageDisplay(
                        packageIdentifier: ProductRegistry.Paywall.monthlyPackageID,
                        productIdentifier: ProductRegistry.Paywall.monthlyProductID,
                        localizedPrice: ProductRegistry.Paywall.monthlyReferenceLocalizedPrice,
                        billingPeriod: "month",
                        trialText: "3 days free"
                    )
                ]
            )
        )
    }

func applyPaywallPlansUITestFixture() {
        shouldForceOfferingsUnavailableForUITests = false
        trialForUITests = PaywallTrial(count: 3, unit: .day)
        errorMessage = nil

        let monthlyProduct = TestStoreProduct(
            localizedTitle: "LogYourBody Pro Monthly",
            price: fixtureDecimal(ProductRegistry.Paywall.monthlyReferencePrice),
            localizedPriceString: ProductRegistry.Paywall.monthlyReferenceLocalizedPrice,
            productIdentifier: ProductRegistry.Paywall.monthlyProductID,
            productType: .autoRenewableSubscription,
            localizedDescription: "Monthly LogYourBody Pro subscription",
            subscriptionGroupIdentifier: "logyourbody_pro",
            subscriptionPeriod: SubscriptionPeriod(value: 1, unit: .month),
            locale: Locale(identifier: "en_US")
        ).toStoreProduct()
        let annualProduct = TestStoreProduct(
            localizedTitle: "LogYourBody Pro Annual",
            price: fixtureDecimal(ProductRegistry.Paywall.annualReferencePrice),
            localizedPriceString: ProductRegistry.Paywall.annualReferenceLocalizedPrice,
            productIdentifier: ProductRegistry.Paywall.annualProductID,
            productType: .autoRenewableSubscription,
            localizedDescription: "Annual LogYourBody Pro subscription",
            subscriptionGroupIdentifier: "logyourbody_pro",
            subscriptionPeriod: SubscriptionPeriod(value: 1, unit: .year),
            locale: Locale(identifier: "en_US")
        ).toStoreProduct()
        let packages = [
            Package(
                identifier: ProductRegistry.Paywall.monthlyPackageID,
                packageType: .monthly,
                storeProduct: monthlyProduct,
                offeringIdentifier: "ui_test_paywall",
                webCheckoutUrl: nil
            ),
            Package(
                identifier: ProductRegistry.Paywall.annualPackageID,
                packageType: .annual,
                storeProduct: annualProduct,
                offeringIdentifier: "ui_test_paywall",
                webCheckoutUrl: nil
            )
        ]
        let offering = Offering(
            identifier: "ui_test_paywall",
            serverDescription: "UI test paywall",
            availablePackages: packages,
            webCheckoutUrl: nil
        )

        currentOffering = offering
        cachePaywallOfferingDisplay(from: offering)
    }

func fixtureDecimal(_ value: String) -> Decimal {
        Decimal(string: value) ?? 0
    }
#endif

// MARK: - Private Helper Methods

    func cachePaywallOfferingDisplay(from offering: Offering) {
        let packageDisplays = offering.availablePackages.map { package in
            CachedPaywallOfferingDisplay.PackageDisplay(
                packageIdentifier: package.identifier,
                productIdentifier: package.storeProduct.productIdentifier,
                localizedPrice: package.localizedPriceString,
                billingPeriod: billingPeriodLabel(for: package),
                trialText: trial(for: package)?.text
            )
        }

        cachePaywallOfferingDisplay(
            CachedPaywallOfferingDisplay(
                generatedAt: Date(),
                packages: packageDisplays
            )
        )
    }
}
