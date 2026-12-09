import SwiftUI

struct SubscriptionGateView: View {
    @State private var showsPlans = true

    var body: some View {
        if showsPlans {
            PaywallView { showsPlans = false }
        } else {
            ContentUnavailableView {
                Label("Subscription required", systemImage: "lock")
            } description: {
                Text("A Pro subscription unlocks LogYourBody.")
            } actions: {
                Button("View plans") { showsPlans = true }
                    .buttonStyle(.glass)
                    .jovieTouchTarget()
                    .accessibilityIdentifier("subscription_gate_view_plans_button")
            }
        }
    }
}

struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.theme) private var theme
    @EnvironmentObject private var authManager: AuthManager
    @EnvironmentObject private var subscriptionManager: SubscriptionManager

    var onClose: (() -> Void)?

    @State private var isLoading = true
    @State private var offeringsAttempt = 0
    @State private var showRestoreSuccess = false
    @State private var showRestoreError = false
    @State private var showPurchaseError = false
    @State private var showTermsSheet = false
    @State private var showPrivacySheet = false
    @State private var showLogoutConfirmation = false
    @State private var selectedPackageIdentifier = ProductRegistry.Paywall.annualPackageID
    @State private var legalSheetDetent = NativeSheetPresentationPolicy.initialDetent(for: .paywallLegal)

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: JovieTokens.sectionGap) {
                    header
                    valueProposition

                    if !subscriptionManager.paywallPackages.isEmpty {
                        pricingOptions
                    } else if isLoading {
                        ProgressView("Loading plans…")
                            .tint(theme.colors.text)
                            .foregroundStyle(theme.colors.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: 96)
                    } else {
                        plansUnavailableState
                    }

                    if let package = selectedPackage {
                        purchaseButton(package: package)
                    }

                    recoveryActions
                    legalLinks
                }
                .padding(.horizontal, JovieTokens.screenInset)
                .padding(.top, JovieTokens.sectionGap)
                .padding(.bottom, JovieTokens.sectionGap)
            }
            .scrollBounceBehavior(.basedOnSize)
            .allowsHitTesting(!subscriptionManager.isPurchasing)
            .accessibilityIdentifier("paywall_screen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: onClose ?? dismiss.callAsFunction)
                        .jovieTouchTarget()
                        .accessibilityIdentifier("paywall_close_button")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Menu {
                        Button("Log out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                            showLogoutConfirmation = true
                        }
                        .disabled(subscriptionManager.isPurchasing)
                        .accessibilityIdentifier("paywall_logout_button")

                        Button("Terms of Service", systemImage: "doc.text") {
                            showTermsSheet = true
                        }

                        Button("Privacy Policy", systemImage: "hand.raised") {
                            showPrivacySheet = true
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                    .accessibilityLabel("Paywall account and legal actions")
                    .accessibilityIdentifier("paywall_more_menu")
                }
            }
        }
        .background(theme.colors.background)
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
        .alert(
            "Log out of \(ProductRegistry.appName)?",
            isPresented: $showLogoutConfirmation
        ) {
            Button("Log Out", role: .destructive) {
                Task {
                    AppServicePorts.analyticsTracker.track(event: "paywall_logout")
                    await authManager.logout()
                }
            }
            .accessibilityIdentifier("paywall_logout_confirm")
            Button("Cancel", role: .cancel) {}
                .accessibilityIdentifier("paywall_logout_cancel")
        } message: {
            Text("Use this to switch accounts on this device.")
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

    private var selectedPackage: PaywallPackageDisplay? {
        let packages = subscriptionManager.paywallPackages
        return packages.first { $0.packageIdentifier == selectedPackageIdentifier }
            ?? packages.first { $0.packageIdentifier == ProductRegistry.Paywall.annualPackageID }
            ?? packages.first
    }

    private var header: some View {
        VStack(spacing: 12) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(.title, design: .default).weight(.semibold))
                .foregroundStyle(theme.colors.text)
                .frame(width: 52, height: 52)
                .background(Circle().fill(theme.colors.text.opacity(0.08)))

            Text(ProductRegistry.Paywall.title)
                .font(theme.typography.headlineLarge)
                .foregroundStyle(theme.colors.text)
                .accessibilityIdentifier("paywall_title")

            Text(ProductRegistry.Paywall.subtitle)
                .font(theme.typography.bodySmall)
                .foregroundStyle(theme.colors.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_v2_paywall")
    }

    private var valueProposition: some View {
        Text(ProductRegistry.Paywall.valueProposition)
            .font(theme.typography.bodyMedium)
            .foregroundStyle(theme.colors.textSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    private var pricingOptions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: JovieTokens.itemGap) {
                ForEach(subscriptionManager.paywallPackages) { package in
                    pricingOption(package)
                        .frame(minWidth: 156)
                }
            }

            VStack(spacing: JovieTokens.itemGap) {
                ForEach(subscriptionManager.paywallPackages) { package in
                    pricingOption(package)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func pricingOption(_ package: PaywallPackageDisplay) -> some View {
        let isSelected = package.packageIdentifier == selectedPackage?.packageIdentifier

        return Button {
            selectedPackageIdentifier = package.packageIdentifier
            HapticManager.shared.impact(style: .light)
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(package.planTitle)
                        .font(theme.typography.labelLarge)
                        .foregroundStyle(theme.colors.text)
                        .accessibilityIdentifier("home_v2_paywall_plan_\(package.accessibilityIdentifierSuffix)")

                    Spacer(minLength: 4)

                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(.headline, design: .default).weight(.semibold))
                        .foregroundStyle(isSelected ? theme.colors.text : theme.colors.textTertiary)
                }

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(package.localizedPrice)
                        .font(theme.typography.displaySmall)
                        .foregroundStyle(theme.colors.text)
                        .monospacedDigit()

                    Text(package.billingPeriodSuffix)
                        .font(theme.typography.bodySmall)
                        .foregroundStyle(theme.colors.textSecondary)
                }

                Text(package.summaryText)
                    .font(theme.typography.captionLarge)
                    .foregroundStyle(theme.colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let savingsText = package.savingsBadgeText {
                    Text(savingsText)
                        .font(theme.typography.labelSmall)
                        .foregroundStyle(theme.colors.background)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(theme.colors.text))
                } else if let trialText = package.trialText {
                    Text(trialText)
                        .font(theme.typography.labelSmall)
                        .foregroundStyle(theme.colors.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
            .padding(16)
            .systemBGlassSurface(
                cornerRadius: JovieTokens.cardRadius,
                tint: theme.colors.text,
                tintOpacity: isSelected ? 0.08 : 0.03,
                borderColor: isSelected ? theme.colors.text : theme.colors.border,
                borderOpacity: isSelected ? 0.62 : 0.6,
                borderWidth: isSelected ? 1.5 : 1,
                shadowOpacity: isSelected ? 0.12 : 0.04,
                shadowRadius: isSelected ? 14 : 8,
                shadowY: 5
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(package.planTitle) plan")
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityHint("Double tap to select this plan")
        .accessibilityIdentifier("paywall_plan_\(package.accessibilityIdentifierSuffix)")
    }

    private func purchaseButton(package: PaywallPackageDisplay) -> some View {
        BaseButton(
            configuration: ButtonConfiguration(
                style: .custom(background: .jovieAction, foreground: .jovieActionText),
                size: .large,
                isLoading: subscriptionManager.isPurchasing,
                isEnabled: !subscriptionManager.isPurchasing,
                fullWidth: true,
                cornerRadius: 9_999
            ),
            action: {
                Task { await purchase(package) }
            },
            label: {
                Label {
                    Text(package.purchaseButtonTitle)
                        .accessibilityIdentifier("home_v2_paywall_purchase")
                } icon: {
                    Image(systemName: "checkmark")
                }
            }
        )
        .accessibilityIdentifier("paywall_purchase_button")
    }

    private var plansUnavailableState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Plans aren’t loading.", systemImage: "wifi.exclamationmark")
                .font(theme.typography.labelLarge)
                .foregroundStyle(theme.colors.text)
                .accessibilityIdentifier("paywall_plans_unavailable_state")

            Text("Your Body Score and data are safe. Check your connection and try again, or restore a previous purchase.")
                .font(theme.typography.bodySmall)
                .foregroundStyle(theme.colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("home_v2_paywall_plans_unavailable")

            unavailablePlanActions
        }
        .padding(16)
        .systemBGlassSurface(
            cornerRadius: JovieTokens.cardRadius,
            tint: theme.colors.text,
            tintOpacity: 0.035,
            borderColor: theme.colors.border,
            borderOpacity: 0.65,
            shadowOpacity: 0.06,
            shadowRadius: 10,
            shadowY: 4
        )
        .worldClassScreen(.planUnavailable)
    }

    private var unavailablePlanActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                retryOfferingsButton
                contactSupportButton
            }

            VStack(spacing: 8) {
                retryOfferingsButton
                contactSupportButton
            }
        }
    }

    private var retryOfferingsButton: some View {
        Button {
            offeringsAttempt += 1
        } label: {
            Label("Retry", systemImage: "arrow.clockwise")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glass)
        .controlSize(.large)
        .disabled(isLoading)
        .accessibilityLabel("Retry loading subscription plans")
        .accessibilityHint("Attempts to load the available subscription plans again.")
        .accessibilityIdentifier("paywall_retry_offerings_button")
    }

    private var contactSupportButton: some View {
        Button(action: contactSupportAboutUnavailablePlans) {
            Label("Contact support", systemImage: "envelope")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glass)
        .controlSize(.large)
        .accessibilityLabel("Contact support")
        .accessibilityHint("Opens email support for unavailable subscription plans.")
        .accessibilityIdentifier("paywall_contact_support_button")
    }

    private var recoveryActions: some View {
        VStack(spacing: 4) {
            Button {
                Task { await restorePurchases() }
            } label: {
                Label {
                    Text("Restore Purchases")
                        .accessibilityIdentifier("home_v2_paywall_restore")
                } icon: {
                    Image(systemName: "arrow.clockwise")
                }
                .font(theme.typography.labelLarge)
                .foregroundStyle(theme.colors.text)
                .frame(maxWidth: .infinity, minHeight: JovieTokens.minimumHitTarget)
            }
            .buttonStyle(.plain)
            .disabled(subscriptionManager.isPurchasing)
            .accessibilityIdentifier("paywall_restore_purchases_button")
            .worldClassScreen(.restorePurchases)
        }
    }

    private var legalLinks: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                termsButton
                Text("•").foregroundStyle(theme.colors.textTertiary)
                privacyButton
            }

            VStack(spacing: 2) {
                termsButton
                privacyButton
            }
        }
        .font(theme.typography.captionLarge)
    }

    private var termsButton: some View {
        Button("Terms of Service") { showTermsSheet = true }
            .foregroundStyle(theme.colors.textSecondary)
            .frame(minHeight: JovieTokens.minimumHitTarget)
    }

    private var privacyButton: some View {
        Button("Privacy Policy") { showPrivacySheet = true }
            .foregroundStyle(theme.colors.textSecondary)
            .frame(minHeight: JovieTokens.minimumHitTarget)
    }

    private func purchase(_ package: PaywallPackageDisplay) async {
        AppServicePorts.analyticsTracker.track(
            event: "purchase_start",
            properties: ["package_id": package.packageIdentifier]
        )

        let success = await subscriptionManager.purchase(packageIdentifier: package.packageIdentifier)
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

    private func contactSupportAboutUnavailablePlans() {
        let subject = "Subscription plans unavailable"
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "Subscription%20plans%20unavailable"
        let body = "I cannot load subscription plans in the iOS app."
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let url = URL(
            string: "mailto:\(ProductRegistry.supportEmail)?subject=\(subject)&body=\(body)"
        ) else {
            return
        }
        openURL(url)
    }
}

#Preview {
    PaywallView()
        .environmentObject(AuthManager())
        .environmentObject(SubscriptionManager.shared)
}
