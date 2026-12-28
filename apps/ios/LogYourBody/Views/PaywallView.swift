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
                HomeV2YouView(isAccountOnly: true)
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
            HomeV2TodayBackdrop(content: backdrop.content, isEmpty: backdrop.loggedDays == 0)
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
    @State private var problem: PaywallProblem?
    @State private var isRestored = false
    @State private var showsHelp = false
    @State private var showTermsSheet = false
    @State private var showPrivacySheet = false
    @State private var sheetHeight = PaywallLayout.initialSheetHeight
    @State private var selectedPackageIdentifier = ProductRegistry.Paywall.annualPackageID
    @State private var legalSheetDetent = NativeSheetPresentationPolicy.initialDetent(for: .paywallLegal)

    var body: some View {
        surface
            .animation(reduceMotion ? nil : .easeOut(duration: JovieTokens.subtleDuration), value: problem)
            .animation(reduceMotion ? nil : .easeOut(duration: JovieTokens.subtleDuration), value: isRestored)
            .task { AppServicePorts.analyticsTracker.track(event: "paywall_view") }
            .task(id: offeringsAttempt) {
                switch CaptureState.name {
                case "plans-loading":
                    return
                case "plans-buying": subscriptionManager.isPurchasing = true
                case "plans-payment": problem = .payment
                case "plans-offline": problem = .offline
                case "plans-not-allowed": problem = .notAllowed
                case "plans-not-active": problem = .notActive
                case "plans-nothing-to-restore": problem = .nothingToRestore
                case "plans-restored": isRestored = true
                default: break
                }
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
            .sheet(isPresented: $showsHelp) {
                BugReportPromptSheet()
                    .environmentObject(BugReportManager.shared)
            }
            .onDisappear { PlanReturn.shared.isShowing = false }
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

    /// Gone while the App Store has the purchase and once Pro is back.
    @ViewBuilder private var closeButton: some View {
        if !subscriptionManager.isPurchasing, !isRestored {
            closeControl
        }
    }

    private var closeControl: some View {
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
        .padding(HomeV2Tokens.Space.row)
    }

    // MARK: - Content

    private var packages: [PaywallPackageDisplay] { subscriptionManager.paywallPackages }
    private var isUnavailable: Bool { packages.isEmpty && !isLoading }

    private var selectedPackage: PaywallPackageDisplay? {
        packages.first { $0.packageIdentifier == selectedPackageIdentifier } ?? packages.first
    }

    private var plans: some View {
        VStack(spacing: 0) {
            if isRestored {
                restoredNotice
            } else if let problem, problem.fix != .buyAgain, !subscriptionManager.isPurchasing {
                notice(for: problem)
            } else {
                offer
            }
        }
        .padding(.horizontal, HomeV2Tokens.Space.compact)
        .padding(.top, HomeV2Tokens.Space.margin)
        .padding(.bottom, presentation == .sheet ? HomeV2Tokens.Space.tight : HomeV2Tokens.Space.compact)
        .frame(maxWidth: .infinity)
    }

    private var restoredNotice: some View {
        PaywallNotice(
            title: PaywallCopy.restoredTitle,
            detail: PaywallCopy.restoredDetail,
            main: SetupAction(title: PaywallCopy.carryOn, identifier: "paywall_carry_on_button") {
                PlanReturn.shared.isShowing = false
                if presentation == .sheet { dismiss() }
            }
        )
    }

    private func notice(for problem: PaywallProblem) -> some View {
        PaywallNotice(
            title: problem.title,
            detail: problem.detail,
            main: SetupAction(title: problem.fixTitle, identifier: "paywall_fix_button") {
                if problem.fix == .restore {
                    Task { await restorePurchases() }
                } else {
                    clearProblem()
                }
            },
            quiet: SetupAction(title: PaywallCopy.getHelp, identifier: "paywall_help_button") { showsHelp = true }
        )
    }

    private var offer: some View {
        VStack(spacing: 0) {
            PaywallWords(
                title: headline.title, detail: headline.detail,
                detailIdentifier: detailIdentifier
            )
            if isUnavailable {
                retryButton
                    .padding(.top, HomeV2Tokens.Space.inset)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("paywall_plans_unavailable_state")
            } else if let package = selectedPackage {
                planRows
                    .opacity(subscriptionManager.isPurchasing ? PaywallLayout.waitingRows : 1)
                    .padding(.top, HomeV2Tokens.Space.compact)
                purchaseControl(package: package)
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
                PaywallLoadingRows()
                    .padding(.top, HomeV2Tokens.Space.compact)
                HomeV2WaitingLabel(title: PaywallCopy.gettingPrices)
                    .padding(.horizontal, HomeV2Tokens.Space.row)
                    .padding(.top, HomeV2Tokens.Space.tight)
                // Holds the two lines of terms, so nothing jumps when they arrive.
                Text(verbatim: "\n")
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                    .padding(.top, HomeV2Tokens.Space.tight / 2)
                    .accessibilityHidden(true)
            }
            footer
        }
    }

    private var detailIdentifier: String {
        if isUnavailable { return "home_v2_paywall_plans_unavailable" }
        return problem == nil ? "paywall_subtitle" : "home_v2_paywall_status"
    }

    private var headline: (title: String, detail: String) {
        if isUnavailable { return (PaywallCopy.unavailableTitle, PaywallCopy.unavailableDetail) }
        if let problem { return (problem.title, problem.detail) }
        if case .drawer(let loggedDays) = presentation {
            if subscriptionManager.hasEndedProPlan {
                return (PaywallCopy.endedTitle, PaywallCopy.endedDetail(loggedDays: loggedDays))
            }
            if loggedDays == 0 { return (PaywallCopy.startTitle, ProductRegistry.Paywall.subtitle) }
        }
        return (ProductRegistry.Paywall.title, ProductRegistry.Paywall.subtitle)
    }

    private var planRows: some View {
        VStack(spacing: HomeV2Tokens.Space.tight / 2) {
            ForEach(packages) { package in
                PaywallPlanRow(
                    package: package,
                    isSelected: package.packageIdentifier == selectedPackage?.packageIdentifier
                ) {
                    HapticManager.shared.impact(style: .light)
                    clearProblem()
                    withAnimation(reduceMotion ? nil : .easeOut(duration: JovieTokens.subtleDuration)) {
                        selectedPackageIdentifier = package.packageIdentifier
                    }
                }
            }
        }
        .disabled(subscriptionManager.isPurchasing)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func purchaseControl(package: PaywallPackageDisplay) -> some View {
        if subscriptionManager.isPurchasing {
            HomeV2WaitingLabel(title: PaywallCopy.waitingForStore)
                .padding(.horizontal, HomeV2Tokens.Space.row)
        } else {
            HomeV2WideButton(
                title: problem?.fixTitle
                    ?? PaywallCopy.purchaseTitle(planTitle: package.planTitle, trial: package.trial)
            ) {
                Task { await purchase(package) }
            }
            .accessibilityIdentifier("paywall_purchase_button")
        }
    }

    private var retryButton: some View {
        HomeV2WideButton(title: "Try again") {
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
        footerButton("Restore", spoken: "Restore purchases") {
            Task { await restorePurchases() }
        }
        .disabled(subscriptionManager.isPurchasing)
        .accessibilityIdentifier("paywall_restore_purchases_button")
        .worldClassScreen(.restorePurchases)
        footerButton("Terms", spoken: "Terms of Service") { showTermsSheet = true }
        footerButton("Privacy", spoken: "Privacy Policy") { showPrivacySheet = true }
    }

    private func footerButton(
        _ title: String, spoken: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .lineLimit(1)
                .fixedSize()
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

        clearProblem()
        let success = await subscriptionManager.purchase(packageIdentifier: package.packageIdentifier)
        if success, presentation == .sheet { dismiss() }
        if !success, subscriptionManager.errorMessage != nil {
            problem = subscriptionManager.billingProblem ?? .offline
        }

        AppServicePorts.analyticsTracker.track(
            event: success ? "purchase_success" : "purchase_failed",
            properties: ["package_id": package.packageIdentifier]
        )
    }

    private func restorePurchases() async {
        clearProblem()
        // Held before the restore, because the plans leave the moment Pro turns on.
        PlanReturn.shared.isShowing = true
        let success = await subscriptionManager.restorePurchases()
        isRestored = success
        PlanReturn.shared.isShowing = success
        if !success, subscriptionManager.errorMessage != nil {
            problem = subscriptionManager.billingProblem ?? .restoreOffline
        }
        AppServicePorts.analyticsTracker.track(event: success ? "restore_success" : "restore_failed")
    }

    private func clearProblem() {
        problem = nil
        subscriptionManager.errorMessage = nil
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

enum PaywallLayout {
    static let drawerRadius: CGFloat = 48
    static let rowRadius: CGFloat = 20
    static let rowHeight: CGFloat = 60
    static let selectionMark: CGFloat = 20
    static let titleSize = HomeV2Tokens.TypeSize.sheetTitle
    static let priceSize: CGFloat = 19
    static let maximumWidth: CGFloat = 480
    static let initialSheetHeight: CGFloat = 420
    static let quietFill: Double = 0.09
    static let waitingRows: Double = 0.45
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

#Preview {
    PaywallView()
        .environmentObject(SubscriptionManager.shared)
}
