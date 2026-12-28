//
// PaywallMoments.swift
// LogYourBody
//
import SwiftUI

/// Capture branch only: opens a screen in a state that needs a failure or a wait to reach.
enum CaptureState {
    static let name = UserDefaults.standard.string(forKey: "lybCaptureState") ?? ""
    static var store: CoreDataManager.PersistentStoreLoadState? {
        name == "opening" ? .loading : name == "opening-failed" ? .failed(message: "Made up") : nil
    }
}

/// Keeps the plans up for the moment after a restore, so "Pro is back" can be
/// read before the app opens.
@MainActor
@Observable
final class PlanReturn {
    static let shared = PlanReturn()

    var isShowing = false
}

/// What stopped a purchase or a restore, said as what to do about it.
enum PaywallProblem: Equatable {
    case payment
    case offline
    case notAllowed
    /// Apple took the purchase and Pro still isn't on.
    case notActive
    case nothingToRestore
    case restoreOffline

    enum Fix: Equatable {
        case buyAgain
        case restore
        case seePlans
    }

    var title: String {
        switch self {
        case .payment, .offline: "Apple couldn’t finish that"
        case .notAllowed: "Purchases are off"
        case .notActive: "Your plan isn’t on yet"
        case .nothingToRestore: "No plan to restore"
        case .restoreOffline: "We couldn’t check"
        }
    }

    var detail: String {
        switch self {
        case .payment: "Check your payment method in Settings, under your name, then try again."
        case .offline: "Check your connection, then try again."
        case .notAllowed: "Turn them on in Settings, under Screen Time, then try again."
        case .notActive: "If Apple charged you, restore your purchase. That turns it on."
        case .nothingToRestore:
            "We looked on the Apple Account signed in on this iPhone. "
                + "If you paid with another one, switch to it in Settings, then restore again."
        case .restoreOffline: "Check your connection, then restore again."
        }
    }

    var fix: Fix {
        switch self {
        case .payment, .offline, .notAllowed: .buyAgain
        case .notActive, .restoreOffline: .restore
        case .nothingToRestore: .seePlans
        }
    }

    var fixTitle: String {
        switch self {
        case .payment, .offline, .notAllowed, .restoreOffline: "Try again"
        case .notActive: "Restore purchase"
        case .nothingToRestore: "See plans"
        }
    }

    static func purchase(_ error: RevenueCatPurchasingError, isOnline: Bool) -> PaywallProblem? {
        switch error {
        case .purchaseCancelled: nil
        case .purchaseNotAllowed: .notAllowed
        case .storeProblem, .purchaseInvalid, .unexpected: isOnline ? .payment : .offline
        }
    }
}

/// A moment without the plans: what happened, one wide button and an optional
/// quiet way out.
struct PaywallNotice: View {
    let title: String
    let detail: String
    let main: SetupAction
    var quiet: SetupAction?

    var body: some View {
        VStack(spacing: 0) {
            PaywallWords(title: title, detail: detail, detailIdentifier: "home_v2_paywall_status")
            HomeV2WideButton(title: main.title, action: main.action)
                .accessibilityIdentifier(main.identifier)
                .padding(.top, HomeV2Tokens.Space.compact)
            if let quiet {
                SetupQuietButton(action: quiet)
            }
        }
    }
}

struct PaywallWords: View {
    let title: String
    let detail: String
    let detailIdentifier: String
    @ScaledMetric(relativeTo: .subheadline) private var detailWidth = SetupLayout.detailWidth

    var body: some View {
        VStack(spacing: HomeV2Tokens.Space.tight / 2) {
            Text(title)
                .font(HomeV2Tokens.Editor.display(size: PaywallLayout.titleSize, weight: .medium, relativeTo: .title2))
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, HomeV2Tokens.Space.margin)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("paywall_title")
            Text(detail)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: detailWidth)
                .padding(.horizontal, HomeV2Tokens.Space.row)
                .accessibilityIdentifier(detailIdentifier)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_v2_paywall")
    }
}

/// Two plans' worth of gray shapes while Apple's prices load.
struct PaywallLoadingRows: View {
    var body: some View {
        VStack(spacing: HomeV2Tokens.Space.tight / 2) {
            row(name: 56, detail: 132)
            row(name: 64, detail: 104)
        }
        .accessibilityHidden(true)
    }

    private func row(name: CGFloat, detail: CGFloat) -> some View {
        HStack(spacing: HomeV2Tokens.Space.row) {
            Circle()
                .frame(width: HomeV2Tokens.Space.inset, height: HomeV2Tokens.Space.inset)
            VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight) {
                bar(name, height: HomeV2Tokens.Space.row)
                bar(detail, height: HomeV2Tokens.Space.tight)
            }
            Spacer(minLength: HomeV2Tokens.Space.tight)
            bar(88, height: HomeV2Tokens.Space.row)
        }
        .foregroundStyle(HomeV2Tokens.Colors.floating)
        .padding(.horizontal, HomeV2Tokens.Space.row)
        .frame(minHeight: PaywallLayout.rowHeight)
    }

    private func bar(_ width: CGFloat, height: CGFloat) -> some View {
        Capsule().frame(width: width, height: height)
    }
}

/// The main button's place while something else has to finish first: gray, with
/// a spinner and what it waits for. Nothing to press.
struct HomeV2WaitingLabel: View {
    let title: String
    var height = JovieTokens.actionControlHeight

    var body: some View {
        HStack(spacing: HomeV2Tokens.Space.tight) {
            ProgressView()
                .controlSize(.mini)
                .tint(HomeV2Tokens.Colors.secondary)
            Text(title)
                .scaledSystemFont(
                    size: HomeV2Tokens.TypeSize.body, weight: JovieTokens.actionLabelWeight, relativeTo: .subheadline
                )
                .foregroundStyle(HomeV2Tokens.Colors.ink.opacity(0.86))
        }
        .padding(.horizontal, HomeV2Tokens.Space.compact)
        .frame(maxWidth: .infinity, minHeight: height)
        .background(HomeV2Tokens.Colors.floating, in: Capsule())
        .frame(minHeight: JovieTokens.minimumHitTarget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityIdentifier("home_v2_waiting")
    }
}

/// One plan: a mark, its name and what it works out to, and the billed price.
struct PaywallPlanRow: View {
    let package: PaywallPackageDisplay
    let isSelected: Bool
    let onSelect: () -> Void
    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: HomeV2Tokens.Space.row) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: PaywallLayout.selectionMark, weight: .regular))
                    .foregroundStyle(isSelected ? HomeV2Tokens.Colors.ink : HomeV2Tokens.Colors.tertiary)
                    .accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: HomeV2Tokens.Space.tight) {
                        name
                        Spacer(minLength: HomeV2Tokens.Space.tight)
                        price
                    }
                    VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight / 2) {
                        name
                        price
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, HomeV2Tokens.Space.row)
            .padding(.vertical, HomeV2Tokens.Space.tight)
            .frame(maxWidth: .infinity, minHeight: PaywallLayout.rowHeight)
            .background(
                HomeV2Tokens.Colors.ink.opacity(isSelected ? PaywallLayout.quietFill : 0),
                in: RoundedRectangle(cornerRadius: PaywallLayout.rowRadius, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(package.planTitle) plan")
        .accessibilityValue("\(package.localizedPrice) a \(package.billingPeriod), \(package.summaryText)")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("paywall_plan_\(package.accessibilityIdentifierSuffix)")
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(package.planTitle)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, weight: .medium, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .accessibilityIdentifier("home_v2_paywall_plan_\(package.accessibilityIdentifierSuffix)")
            Text(package.summaryText)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
        }
        .multilineTextAlignment(.leading)
    }

    private var price: some View {
        HStack(alignment: .firstTextBaseline, spacing: HomeV2Tokens.Space.tight / 2) {
            Text(package.localizedPrice)
                .font(HomeV2Tokens.Editor.display(size: PaywallLayout.priceSize, weight: .semibold, relativeTo: .title3))
                .foregroundStyle(HomeV2Tokens.Colors.ink)
            Text("a \(package.billingPeriod)")
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
        }
    }
}
