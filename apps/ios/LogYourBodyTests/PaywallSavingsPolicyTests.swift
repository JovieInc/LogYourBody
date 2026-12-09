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
}
