//
// RevenueCatFlowTests.swift
// LogYourBodyTests
//
import XCTest
import AVFoundation
import CoreData
import HealthKit
import RevenueCat
import SwiftUI
import UIKit
@testable import LogYourBody


final class PaywallSavingsPolicyTests: XCTestCase {
    @MainActor
    func testOfferingSelectionPrefersCurrentWhenBothPlansAreAvailable() {
        let packages = [makePackage(monthly: true), makePackage(monthly: false)]
        let current = makeOffering(id: "targeted", packages: packages)
        let fallback = makeOffering(id: "main", packages: packages)

        XCTAssertEqual(RevenueCatManager.selectPaywallOffering(current: current, fallback: fallback)?.identifier, "targeted")
    }

    @MainActor
    func testOfferingSelectionRecoversBothPlansFromMainWhenCurrentIsMissingOrPartial() {
        let monthly = makePackage(monthly: true)
        let annual = makePackage(monthly: false)
        let current = makeOffering(id: "targeted", packages: [monthly])
        let fallback = makeOffering(id: "main", packages: [monthly, annual])

        for candidate in [nil, current] {
            let selected = RevenueCatManager.selectPaywallOffering(current: candidate, fallback: fallback)
            XCTAssertEqual(selected?.identifier, "main")
            XCTAssertEqual(
                RevenueCatManager.supportedPaywallPackages(in: selected).map(\.identifier),
                [ProductRegistry.Paywall.monthlyPackageID, ProductRegistry.Paywall.annualPackageID]
            )
        }
    }

    @MainActor
    func testOfferingSelectionRejectsMismatchedProductsAndPreservesValidPartialAvailability() {
        let invalid = makePackage(monthly: true, productID: "unknown-product")
        let current = makeOffering(id: "targeted", packages: [invalid])
        XCTAssertNil(RevenueCatManager.selectPaywallOffering(current: current, fallback: nil))
        XCTAssertTrue(RevenueCatManager.supportedPaywallPackages(in: current).isEmpty)

        let fallback = makeOffering(id: "main", packages: [makePackage(monthly: false)])
        let selected = RevenueCatManager.selectPaywallOffering(current: current, fallback: fallback)
        XCTAssertEqual(
            RevenueCatManager.supportedPaywallPackages(in: selected).map(\.identifier),
            [ProductRegistry.Paywall.annualPackageID]
        )
    }

    private func makeOffering(id: String, packages: [Package]) -> Offering {
        Offering(identifier: id, serverDescription: "Test offering", availablePackages: packages, webCheckoutUrl: nil)
    }

    private func makePackage(monthly: Bool, productID: String? = nil) -> Package {
        let expectedProductID = monthly ? ProductRegistry.Paywall.monthlyProductID : ProductRegistry.Paywall.annualProductID
        let product = TestStoreProduct(
            localizedTitle: "Test plan",
            price: 1,
            localizedPriceString: "$1.00",
            productIdentifier: productID ?? expectedProductID,
            productType: .autoRenewableSubscription,
            localizedDescription: "Test subscription",
            subscriptionGroupIdentifier: "logyourbody_pro",
            subscriptionPeriod: SubscriptionPeriod(value: 1, unit: monthly ? .month : .year),
            locale: Locale(identifier: "en_US")
        ).toStoreProduct()
        return Package(
            identifier: monthly ? ProductRegistry.Paywall.monthlyPackageID : ProductRegistry.Paywall.annualPackageID,
            packageType: monthly ? .monthly : .annual,
            storeProduct: product,
            offeringIdentifier: "test",
            webCheckoutUrl: nil
        )
    }

    func testSavingsPercentUsesLiveMonthlyAndAnnualPrices() throws {
        let monthly = try XCTUnwrap(Decimal(string: "9.99"))
        let annual = try XCTUnwrap(Decimal(string: "69.99"))

        XCTAssertEqual(
            PaywallSavingsPolicy.savingsPercent(monthlyPrice: monthly, annualPrice: annual),
            42
        )
    }

    func testMonthlyEquivalentUsesAnnualPriceDividedByTwelve() throws {
        let annual = try XCTUnwrap(Decimal(string: "69.99"))
        let monthlyEquivalent = try XCTUnwrap(PaywallSavingsPolicy.monthlyEquivalent(annualPrice: annual))
        let rounded = monthlyEquivalent.rounding(
            accordingToBehavior: NSDecimalNumberHandler(
                roundingMode: .plain,
                scale: 2,
                raiseOnExactness: false,
                raiseOnOverflow: false,
                raiseOnUnderflow: false,
                raiseOnDivideByZero: false
            )
        )

        XCTAssertEqual(rounded, NSDecimalNumber(string: "5.83"))
    }

    func testSavingsPercentOmitsNonDiscountedAnnualPrice() throws {
        let monthly = try XCTUnwrap(Decimal(string: "9.99"))
        let annual = try XCTUnwrap(Decimal(string: "119.88"))

        XCTAssertNil(PaywallSavingsPolicy.savingsPercent(monthlyPrice: monthly, annualPrice: annual))
    }

    func testSavingsPercentOmitsInvalidPrices() throws {
        let annual = try XCTUnwrap(Decimal(string: "69.99"))

        XCTAssertNil(PaywallSavingsPolicy.savingsPercent(monthlyPrice: 0, annualPrice: annual))
        XCTAssertNil(PaywallSavingsPolicy.monthlyEquivalent(annualPrice: 0))
    }

    func testPaywallLegalSheetsUseNativeChromeWithoutCustomDimming() {
        XCTAssertEqual(
            NativeSheetPresentationPolicy.detents(for: .paywallLegal),
            [.medium, .large]
        )
        XCTAssertEqual(
            NativeSheetPresentationPolicy.dragIndicator(for: .paywallLegal),
            .visible
        )
        XCTAssertFalse(NativeSheetPresentationPolicy.usesCustomDimOverlay(.paywallLegal))
        XCTAssertFalse(NativeSheetPresentationPolicy.usesCustomGrabber(.paywallLegal))
        XCTAssertTrue(NativeSheetPresentationPolicy.usesNativeNavigationChrome(.paywallLegal))
    }

    // MARK: - Words around a plan: what Apple returned, never a typed-in trial

    private let locale = Locale(identifier: "en_US")
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }

    func testTrialNamesItsLengthAndTheDayItEnds() throws {
        let now = Date(timeIntervalSince1970: 1_798_329_600) // Dec 27, 2026
        let threeDays = try XCTUnwrap(PaywallTrial(count: 3, unit: .day))
        let oneWeek = try XCTUnwrap(PaywallTrial(count: 1, unit: .week))

        XCTAssertEqual(PaywallCopy.purchaseTitle(planTitle: "Yearly", trial: threeDays), "Start 3-day free trial")
        XCTAssertEqual(PaywallCopy.purchaseTitle(planTitle: "Yearly", trial: oneWeek), "Start 1-week free trial")
        XCTAssertEqual(threeDays.text, "3 days free")
        XCTAssertEqual(oneWeek.text, "1 week free")
        XCTAssertEqual(
            PaywallCopy.terms(price: "$69.99", billingPeriod: "year", trial: threeDays, now: now, calendar: utc, locale: locale),
            "Free until Dec 30, then $69.99 a year.\nRenews until you cancel."
        )
        XCTAssertEqual(
            PaywallCopy.terms(price: "9,99 €", billingPeriod: "month", trial: oneWeek, now: now, calendar: utc, locale: locale),
            "Free until Jan 3, then 9,99 € a month.\nRenews until you cancel."
        )
    }

    func testWithNoTrialTheScreenNeverMentionsOne() {
        XCTAssertNil(PaywallTrial(count: 0, unit: .day))
        XCTAssertNil(PaywallTrial(discount: nil))
        XCTAssertEqual(PaywallCopy.purchaseTitle(planTitle: "Yearly", trial: nil), "Subscribe yearly")
        XCTAssertEqual(
            PaywallCopy.terms(price: "$69.99", billingPeriod: "year", trial: nil),
            "$69.99 today, then every year.\nRenews until you cancel."
        )
    }

    func testAnEndedPlanCountsTheDaysLogged() {
        XCTAssertEqual(PaywallCopy.endedDetail(loggedDays: 214), "Your 214 days are still here.")
        XCTAssertEqual(PaywallCopy.endedDetail(loggedDays: 1), "Your first day is still here.")
        XCTAssertEqual(PaywallCopy.endedDetail(loggedDays: nil), "Everything you logged is still here.")
        XCTAssertEqual(PaywallCopy.endedDetail(loggedDays: 0), "Everything you logged is still here.")
    }

    func testBackdropWithNothingLoggedStaysEmpty() {
        let backdrop = PaywallBackdrop.build(metrics: [], userID: "user", heightCm: nil, system: .imperial)
        XCTAssertEqual(backdrop, PaywallBackdrop(loggedDays: 0), "Counted, and there are none")
        XCTAssertNil(backdrop.loggedDays)
    }

    func testPurchaseProblemsSayHowToFixThem() {
        XCTAssertNil(PaywallProblem.purchase(.purchaseCancelled, isOnline: true), "Changing your mind isn't a problem")
        XCTAssertEqual(PaywallProblem.purchase(.storeProblem, isOnline: true), .payment)
        XCTAssertEqual(PaywallProblem.purchase(.unexpected("x"), isOnline: false), .offline)
        XCTAssertEqual(PaywallProblem.purchase(.purchaseNotAllowed, isOnline: true), .notAllowed)

        XCTAssertEqual(PaywallProblem.payment.fix, .buyAgain, "The plans stay up to try again")
        XCTAssertEqual(PaywallProblem.notActive.fix, .restore, "Buying twice would charge twice")
        XCTAssertEqual(PaywallProblem.nothingToRestore.fix, .seePlans)
        for problem in [
            PaywallProblem.payment, .offline, .notAllowed, .notActive, .nothingToRestore, .restoreOffline
        ] {
            XCTAssertFalse(problem.title.isEmpty)
            XCTAssertTrue(problem.detail.hasSuffix("."), problem.detail)
        }
    }
}
