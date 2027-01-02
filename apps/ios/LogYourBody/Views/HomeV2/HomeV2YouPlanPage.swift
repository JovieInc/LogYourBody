//
// HomeV2YouPlanPage.swift
// LogYourBody
//
import SwiftUI

/// What the plan page says: the plan, when it renews, and what it costs.
struct HomeV2YouPlanFacts: Equatable {
    var period: String?
    var name: String
    var renewal: String?
    var price: String?

    @MainActor
    static func current(_ billing: SubscriptionManager = .shared) -> HomeV2YouPlanFacts {
        let entitlement = billing.currentEntitlementSnapshot
        let package = billing.paywallPackages.first { $0.productIdentifier == entitlement?.productIdentifier }
        return HomeV2YouPlanFacts(
            period: package?.planTitle, name: HomeV2YouPolicy.planTitle(isSubscribed: billing.isSubscribed),
            renewal: HomeV2YouPolicy.planDetail(
                isSubscribed: billing.isSubscribed, isTrial: billing.isInTrialPeriod,
                willRenew: entitlement?.willRenew ?? true, expiration: entitlement?.expirationDate
            ),
            price: package.map { "\($0.localizedPrice) a \($0.billingPeriod)" }
        )
    }
}

enum HomeV2YouPlanCopy {
    static let change = "Change plan"
    static let included = "Included"
    static let manage = "Manage in the App Store"
    static let benefits = [
        Benefit(title: "Every photo, side by side", systemImage: "photo.on.rectangle"),
        Benefit(title: "Body fat, lean mass and FFMI", systemImage: "chart.line.downtrend.xyaxis"),
        Benefit(title: "When to stop cutting", systemImage: "arrow.up.right")
    ]

    struct Benefit: Identifiable {
        let title: String
        let systemImage: String
        var id: String { title }
    }
}

extension PaywallProblem: Identifiable {
    var id: Self { self }
}

/// Plan, for someone subscribed: change it here or manage it in the App Store.
struct HomeV2YouPlanPage: View {
    @Environment(\.openURL) private var openURL
    @State private var facts: HomeV2YouPlanFacts?
    @State private var isShowingPaywall = false
    @State private var isRestoring = false
    @State private var note: HomeV2YouRowNote?
    @State private var problem: PaywallProblem?
    private let isFixed: Bool

    init(facts: HomeV2YouPlanFacts? = nil) {
        _facts = State(initialValue: facts)
        isFixed = facts != nil
    }

    var body: some View {
        HomeV2YouPage(title: HomeV2YouRow.plan.title) {
            plan
            Button { isShowingPaywall = true } label: {
                HomeV2YouRowContent(title: HomeV2YouPlanCopy.change, showsChevron: true) {
                    if let price = facts?.price { HomeV2YouValue(text: price) }
                }
            }
            .buttonStyle(.plain)
            .homeV2YouRowAccessibility(title: HomeV2YouPlanCopy.change, value: facts?.price, note: nil)
            .accessibilityIdentifier("home_v2_subscription_change")
            HomeV2YouRestoreRow(isRestoring: isRestoring, note: note, action: restore)
            HomeV2YouSectionHeader(title: HomeV2YouPlanCopy.included)
            ForEach(HomeV2YouPlanCopy.benefits) { benefit in
                HStack(spacing: HomeV2Tokens.Space.row) {
                    Image(systemName: benefit.systemImage)
                        .foregroundStyle(HomeV2Tokens.Colors.secondary)
                        .frame(width: HomeV2Tokens.Space.margin)
                        .accessibilityHidden(true)
                    Text(benefit.title)
                        .foregroundStyle(HomeV2Tokens.Colors.ink)
                }
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                .frame(maxWidth: .infinity, minHeight: HomeV2YouLayout.rowHeight, alignment: .leading)
                .padding(.horizontal, HomeV2Tokens.Space.inset)
            }
        } footer: {
            HomeV2YouFooter(
                main: SetupAction(title: HomeV2YouPlanCopy.manage, identifier: "settings_manage_subscription_button") {
                    if let url = URL(string: "https://apps.apple.com/account/subscriptions") { openURL(url) }
                },
                isMainQuiet: true
            )
        }
        .sheet(isPresented: $isShowingPaywall) {
            PaywallView()
                .environmentObject(SubscriptionManager.shared)
        }
        .sheet(item: $problem) { problem in
            SetupDrawer(
                title: problem.title, detail: problem.detail,
                main: SetupAction(title: problem.fixTitle, identifier: "home_v2_plan_restore_fix") {
                    self.problem = nil
                    if problem.fix == .seePlans { isShowingPaywall = true } else { restore() }
                },
                quiet: SetupAction(title: HomeV2YouPageCopy.notNow, identifier: "home_v2_plan_restore_not_now") {
                    self.problem = nil
                }
            )
        }
        .task {
            guard !isFixed else { return }
            facts = .current()
            // The price comes from the App Store, so it can arrive a moment later.
            if SubscriptionManager.shared.paywallPackages.isEmpty { await SubscriptionManager.shared.fetchOfferings() }
            facts = .current()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_v2_subscription")
    }

    private var plan: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let period = facts?.period { line(period) }
            // The space at the end gives the last letter room: tight lettering cuts it off.
            Text("\(facts?.name ?? HomeV2YouPolicy.planTitle(isSubscribed: true))\u{00A0}")
                .font(HomeV2Tokens.Editor.display(
                    size: HomeV2Tokens.TypeSize.bigNumberBodyFat, weight: .semibold, relativeTo: .largeTitle
                ))
                .kerning(-HomeV2Tokens.TypeSize.bigNumberBodyFat * 0.03)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let renewal = facts?.renewal { line(renewal) }
        }
        .accessibilityElement(children: .combine)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .padding(.top, HomeV2Tokens.Space.margin)
        .padding(.bottom, HomeV2YouLayout.sectionTop)
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
            .foregroundStyle(HomeV2Tokens.Colors.secondary)
    }

    private func restore() {
        guard !isRestoring else { return }
        isRestoring = true
        note = nil
        Task { @MainActor in
            let billing = SubscriptionManager.shared
            let isRestored = await billing.restorePurchases()
            isRestoring = false
            if isRestored {
                note = .message(HomeV2YouCopy.restored)
                facts = .current()
            } else {
                problem = billing.billingProblem ?? .restoreOffline
                billing.errorMessage = nil
            }
        }
    }
}
