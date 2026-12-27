import SwiftUI

/// The plans over the person's own Today. Closing opens Your page, where they
/// can restore, export, delete the account or log out, and come back here.
struct SubscriptionGateView: View {
    @EnvironmentObject private var authManager: AuthManager
    @AppStorage(Constants.preferredMeasurementSystemKey) private var measurementSystem = PreferencesView.defaultMeasurementSystem
    @State private var backdrop = PaywallBackdrop()
    @State private var showsYourPage = false

    var body: some View {
        ZStack(alignment: .bottom) {
            today
            PaywallView(
                presentation: .drawer(loggedDays: backdrop.loggedDays),
                onClose: { showsYourPage = true }
            )
        }
        .background(HomeV2Tokens.Colors.canvas.ignoresSafeArea())
        .ignoresSafeArea(.container, edges: .bottom)
        .fullScreenCover(isPresented: $showsYourPage) {
            NavigationStack {
                HomeV2YouView(onOpenPlans: { showsYourPage = false })
            }
            .environmentObject(authManager)
        }
        .task(id: authManager.currentUser?.id) {
            guard let user = authManager.currentUser else { return }
            let loaded = await PaywallBackdrop.load(
                userID: user.id,
                heightCm: user.profile?.height,
                system: MeasurementSystem.fromStored(rawValue: measurementSystem)
            )
            guard !Task.isCancelled else { return }
            backdrop = loaded
        }
        .preferredColorScheme(.dark)
    }

    private var today: some View {
        let user = authManager.currentUser
        let name = HomeV2YouPolicy.displayName(fullName: user?.profile?.fullName, name: user?.name, email: user?.email)
        return VStack(spacing: 0) {
            HomeV2TodayHeader(
                avatarURL: user?.avatarUrl.flatMap { URL(string: $0) },
                initials: HomeV2YouPolicy.initials(for: name),
                showsOnlyProfile: true,
                profileIdentifier: "paywall_profile_button",
                onProfile: { showsYourPage = true },
                onPhotos: {},
                onEntries: {}
            )
            HomeV2TodayBackdrop(content: backdrop.content)
        }
    }
}

/// The plans: a glass drawer over Today, or a sheet from Your page.
struct PaywallView: View {
    enum Presentation: Equatable {
        case drawer(loggedDays: Int?)
        case sheet
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var subscriptionManager: SubscriptionManager

    var presentation = Presentation.sheet
    var onClose: (() -> Void)?

    @State private var isLoading = true
    @State private var offeringsAttempt = 0
    @State private var showRestoreSuccess = false
    @State private var showRestoreError = false
    @State private var showPurchaseError = false
    @State private var showTermsSheet = false
    @State private var showPrivacySheet = false
    @State private var sheetHeight = PaywallLayout.initialSheetHeight
    @State private var selectedPackageIdentifier = ProductRegistry.Paywall.annualPackageID
    @State private var legalSheetDetent = NativeSheetPresentationPolicy.initialDetent(for: .paywallLegal)

    var body: some View {
        surface
            .alert("Purchase Error", isPresented: $showPurchaseError) {
                Button("OK", role: .cancel) { subscriptionManager.errorMessage = nil }
            } message: {
                paywallStatusMessage(subscriptionManager.errorMessage ?? "An error occurred")
            }
            .alert("Restore Successful", isPresented: $showRestoreSuccess) {
                Button("OK", role: .cancel) {}
            } message: {
                paywallStatusMessage("Your subscription has been restored.")
            }
            .alert("No Subscription Found", isPresented: $showRestoreError) {
                Button("OK", role: .cancel) { subscriptionManager.errorMessage = nil }
            } message: {
                paywallStatusMessage(subscriptionManager.errorMessage ?? "No active subscription found")
            }
            .task { AppServicePorts.analyticsTracker.track(event: "paywall_view") }
            .task(id: offeringsAttempt) {
                if subscriptionManager.paywallPackages.isEmpty {
                    isLoading = true
                    await subscriptionManager.fetchOfferings()
                }
                isLoading = false
            }
            .sheet(isPresented: $showTermsSheet) {
                legalDocumentSheet(.terms)
            }
            .sheet(isPresented: $showPrivacySheet) {
                legalDocumentSheet(.privacy)
            }
            .worldClassScreen(.paywall)
    }

    // MARK: - Surface

    @ViewBuilder
    private var surface: some View {
        switch presentation {
        case .drawer:
            let shape = RoundedRectangle(cornerRadius: PaywallLayout.drawerRadius, style: .continuous)
            ViewThatFits(in: .vertical) {
                plans
                scrollingPlans
            }
            .overlay(alignment: .topTrailing) { closeButton }
            .clipShape(shape)
            .appliedJovieGlass(reduceTransparency: reduceTransparency, spec: PaywallLayout.glass, in: shape)
            .frame(maxWidth: PaywallLayout.maximumWidth)
            .padding(HomeV2Tokens.Space.tight)
        case .sheet:
            scrollingPlans
                .overlay(alignment: .topTrailing) { closeButton }
                .presentationDetents([.height(sheetHeight)])
                .preferredColorScheme(.dark)
        }
    }

    private var scrollingPlans: some View {
        ScrollView(showsIndicators: false) {
            plans
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    sheetHeight = height
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier("paywall_screen")
    }

    private var closeButton: some View {
        Button(action: onClose ?? { dismiss() }) {
            Image(systemName: "xmark")
                .font(.system(size: HomeV2Tokens.TypeSize.caption, weight: .semibold))
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .frame(width: HomeV2Tokens.Header.avatar, height: HomeV2Tokens.Header.avatar)
                .background(HomeV2Tokens.Colors.ink.opacity(PaywallLayout.quietFill), in: Circle())
                .jovieTouchTarget()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
        .accessibilityIdentifier("paywall_close_button")
        .padding(HomeV2Tokens.Space.tight)
    }

    // MARK: - Content

    private var packages: [PaywallPackageDisplay] { subscriptionManager.paywallPackages }
    private var isUnavailable: Bool { packages.isEmpty && !isLoading }

    private var selectedPackage: PaywallPackageDisplay? {
        packages.first { $0.packageIdentifier == selectedPackageIdentifier } ?? packages.first
    }

    private var plans: some View {
        VStack(spacing: 0) {
            header
            if isUnavailable {
                retryButton
                    .padding(.top, HomeV2Tokens.Space.inset)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("paywall_plans_unavailable_state")
            } else if let package = selectedPackage {
                planRows
                    .padding(.top, HomeV2Tokens.Space.compact)
                purchaseButton(package: package)
                    .padding(.top, HomeV2Tokens.Space.tight)
                Text(PaywallCopy.terms(
                    price: package.localizedPrice, billingPeriod: package.billingPeriod, trial: package.trial
                ))
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("paywall_plan_terms")
                .padding(.top, HomeV2Tokens.Space.tight / 2)
            } else {
                ProgressView()
                    .tint(HomeV2Tokens.Colors.ink)
                    .frame(maxWidth: .infinity, minHeight: PaywallLayout.rowHeight * 2)
                    .accessibilityLabel("Loading plans")
            }
            footer
        }
        .padding(.horizontal, HomeV2Tokens.Space.compact)
        .padding(.top, HomeV2Tokens.Space.margin)
        .padding(.bottom, presentation == .sheet ? HomeV2Tokens.Space.tight : HomeV2Tokens.Space.compact)
        .frame(maxWidth: .infinity)
    }

    private var headline: (title: String, detail: String) {
        if isUnavailable { return (PaywallCopy.unavailableTitle, PaywallCopy.unavailableDetail) }
        if case .drawer(let loggedDays) = presentation, subscriptionManager.hasEndedProPlan {
            return (PaywallCopy.endedTitle, PaywallCopy.endedDetail(loggedDays: loggedDays))
        }
        return (ProductRegistry.Paywall.title, ProductRegistry.Paywall.subtitle)
    }

    private var header: some View {
        VStack(spacing: HomeV2Tokens.Space.tight / 2) {
            Text(headline.title)
                .font(HomeV2Tokens.Editor.display(size: PaywallLayout.titleSize, weight: .medium, relativeTo: .title2))
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, HomeV2Tokens.Space.margin)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("paywall_title")

            Text(headline.detail)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(isUnavailable ? "home_v2_paywall_plans_unavailable" : "paywall_subtitle")
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_v2_paywall")
    }

    private var planRows: some View {
        VStack(spacing: HomeV2Tokens.Space.tight / 2) {
            ForEach(packages) { package in
                PaywallPlanRow(
                    package: package,
                    isSelected: package.packageIdentifier == selectedPackage?.packageIdentifier
                ) {
                    HapticManager.shared.impact(style: .light)
                    withAnimation(reduceMotion ? nil : .easeOut(duration: JovieTokens.subtleDuration)) {
                        selectedPackageIdentifier = package.packageIdentifier
                    }
                }
            }
        }
        .disabled(subscriptionManager.isPurchasing)
        .accessibilityElement(children: .contain)
    }

    private func purchaseButton(package: PaywallPackageDisplay) -> some View {
        PaywallWideButton(
            title: PaywallCopy.purchaseTitle(planTitle: package.planTitle, trial: package.trial),
            titleIdentifier: "home_v2_paywall_purchase",
            isBusy: subscriptionManager.isPurchasing
        ) {
            Task { await purchase(package) }
        }
        .accessibilityIdentifier("paywall_purchase_button")
    }

    private var retryButton: some View {
        PaywallWideButton(title: "Try again") {
            offeringsAttempt += 1
        }
        .accessibilityHint("Loads the subscription plans again.")
        .accessibilityIdentifier("paywall_retry_offerings_button")
        .worldClassScreen(.planUnavailable)
    }

    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: HomeV2Tokens.Space.tight) { footerLinks }
            VStack(spacing: 0) { footerLinks }
        }
        .padding(.top, HomeV2Tokens.Space.tight / 2)
    }

    @ViewBuilder
    private var footerLinks: some View {
        footerButton("Restore", spoken: "Restore purchases", textIdentifier: "home_v2_paywall_restore") {
            Task { await restorePurchases() }
        }
        .disabled(subscriptionManager.isPurchasing)
        .accessibilityIdentifier("paywall_restore_purchases_button")
        .worldClassScreen(.restorePurchases)
        footerButton("Terms", spoken: "Terms of Service") { showTermsSheet = true }
        footerButton("Privacy", spoken: "Privacy Policy") { showPrivacySheet = true }
    }

    private func footerButton(
        _ title: String, spoken: String, textIdentifier: String? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .lineLimit(1)
                .fixedSize()
                .accessibilityIdentifier(textIdentifier ?? "")
                .padding(.horizontal, HomeV2Tokens.Space.tight)
                .jovieTouchTarget()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken)
    }

    // MARK: - Actions

    private func purchase(_ package: PaywallPackageDisplay) async {
        AppServicePorts.analyticsTracker.track(
            event: "purchase_start",
            properties: ["package_id": package.packageIdentifier]
        )

        let success = await subscriptionManager.purchase(packageIdentifier: package.packageIdentifier)
        if success, presentation == .sheet { dismiss() }
        if !success, subscriptionManager.errorMessage != nil {
            showPurchaseError = true
        }

        AppServicePorts.analyticsTracker.track(
            event: success ? "purchase_success" : "purchase_failed",
            properties: ["package_id": package.packageIdentifier]
        )
    }

    private func restorePurchases() async {
        let success = await subscriptionManager.restorePurchases()
        if success {
            showRestoreSuccess = true
        } else if subscriptionManager.errorMessage != nil {
            showRestoreError = true
        }
        AppServicePorts.analyticsTracker.track(event: success ? "restore_success" : "restore_failed")
    }

    private func paywallStatusMessage(_ message: String) -> some View {
        Text(message)
            .accessibilityIdentifier("home_v2_paywall_status")
    }

    private func legalDocumentSheet(_ documentType: LegalDocumentView.LegalDocumentType) -> some View {
        NavigationStack {
            LegalDocumentView(documentType: documentType)
                // The navigation-bar Done accessibility frame stays 36 points tall.
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Button {
                        showTermsSheet = false
                        showPrivacySheet = false
                    } label: {
                        Text("Done")
                            .frame(maxWidth: .infinity, minHeight: JovieTokens.minimumHitTarget)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityIdentifier("paywall_legal_done_button")
                    .padding(.horizontal, JovieTokens.screenInset)
                    .padding(.vertical, JovieTokens.itemGap)
                }
        }
        .nativeSheetChrome(for: .paywallLegal, detent: $legalSheetDetent)
    }
}

private enum PaywallLayout {
    static let drawerRadius: CGFloat = 48
    static let rowRadius: CGFloat = 20
    static let rowHeight: CGFloat = 60
    static let selectionMark: CGFloat = 20
    static let titleSize: CGFloat = 24
    static let priceSize: CGFloat = 19
    static let maximumWidth: CGFloat = 480
    static let initialSheetHeight: CGFloat = 420
    static let quietFill: Double = 0.09
    static var glass: JovieGlassSurfaceSpec {
        JovieGlassSurfaceSpec(
            tint: HomeV2Tokens.Colors.elevated,
            tintOpacity: 0.55,
            solidFill: HomeV2Tokens.Colors.elevated,
            fallbackMaterial: .ultraThinMaterial,
            fallbackTintOpacity: 0.7
        )
    }
}

/// One plan: a mark, its name and what it works out to, and the billed price.
private struct PaywallPlanRow: View {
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

/// The drawer's one main action: 32 high, as wide as the drawer allows.
private struct PaywallWideButton: View {
    let title: String
    var titleIdentifier = ""
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .scaledSystemFont(
                    size: HomeV2Tokens.TypeSize.body, weight: JovieTokens.actionLabelWeight, relativeTo: .subheadline
                )
                .foregroundStyle(HomeV2Tokens.Colors.ctaInk)
                .opacity(isBusy ? 0 : 1)
                .overlay {
                    if isBusy { ProgressView().tint(HomeV2Tokens.Colors.ctaInk) }
                }
                .accessibilityIdentifier(titleIdentifier)
                .padding(.horizontal, HomeV2Tokens.Space.compact)
                .frame(maxWidth: .infinity, minHeight: JovieTokens.actionControlHeight)
                .background(HomeV2Tokens.Colors.ctaFill, in: Capsule())
                .frame(minHeight: JovieTokens.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .padding(.horizontal, HomeV2Tokens.Space.row)
    }
}

#Preview {
    PaywallView()
        .environmentObject(SubscriptionManager.shared)
}
