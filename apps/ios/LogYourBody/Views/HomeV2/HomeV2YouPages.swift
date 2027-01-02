//
// HomeV2YouPages.swift
// LogYourBody
//
import SwiftUI

/// Pages the You page pushes in its own navigation stack.
enum HomeV2YouRoute: Hashable {
    case goals
    case actionButton
    case plan
    case connections
    case importPhotos
    case scanHistory
    case export
    case sessions
    case legal
    case legalDocument(LegalDocumentView.LegalDocumentType)
    case deleteAccount
}

struct HomeV2YouDestination: View {
    let route: HomeV2YouRoute
    var onGoalsChanged: () -> Void = {}

    var body: some View {
        switch route {
        case .goals:
            HomeV2YouGoalsPage(onOutcomeSaved: onGoalsChanged)
        case .actionButton:
            HomeV2ActionButtonPage()
        case .plan:
            HomeV2YouPlanPage()
        case .connections:
            IntegrationsView()
                .environmentObject(AuthManager.shared)
        case .importPhotos:
            BulkPhotoImportView()
                .environmentObject(AuthManager.shared)
        case .scanHistory:
            if Constants.isBodySpecEnabled {
                BodySpecIntegrationView()
                    .environmentObject(AuthManager.shared)
            } else {
                IntegrationsView()
                    .environmentObject(AuthManager.shared)
            }
        case .export:
            ExportDataView()
                .environmentObject(AuthManager.shared)
        case .sessions:
            SecuritySessionsView()
                .environmentObject(AuthManager.shared)
        case .legal:
            HomeV2YouLegalPage()
        case .legalDocument(let type):
            LegalDocumentView(documentType: type)
        case .deleteAccount:
            DeleteAccountView()
                .environmentObject(AuthManager.shared)
        }
    }
}

/// Goals: the Tracking content from Settings, on its own page.
struct HomeV2YouGoalsPage: View {
    var onOutcomeSaved: () -> Void = {}
    @AppStorage(Constants.preferredMeasurementSystemKey) private var measurementSystem = PreferencesView.defaultMeasurementSystem
    @AppStorage("stepGoal") private var stepGoal = 10_000
    @AppStorage(Constants.goalWeightKilogramsKey) private var weightKilograms: Double?
    @AppStorage(Constants.goalWeightKey) private var legacyWeight: Double?
    @AppStorage(Constants.goalBodyFatPercentageKey) private var bodyFat: Double?
    @AppStorage(Constants.goalFFMIKey) private var ffmi: Double?
    @State private var activeGoal: PreferenceGoalKind?

    private var system: MeasurementSystem {
        MeasurementSystem.fromStored(rawValue: measurementSystem)
    }

    private var values: PreferenceGoalValues {
        get {
            PreferenceGoalValues(weightKilograms: weightKilograms, legacyWeight: legacyWeight, bodyFat: bodyFat, ffmi: ffmi)
        }
        nonmutating set {
            weightKilograms = newValue.weightKilograms
            legacyWeight = newValue.legacyWeight
            bodyFat = newValue.bodyFat
            ffmi = newValue.ffmi
        }
    }

    var body: some View {
        Form {
            Section {
                if DatedOutcomeEntry.isEnabled() {
                    Button("Outcome and date") { activeGoal = .weight }
                        .accessibilityIdentifier("settings_dated_outcome")
                } else {
                    ForEach(PreferenceGoalKind.allCases) { goal in
                        PreferenceGoalRow(goal: goal, valueText: values.valueText(for: goal, system: system)) {
                            activeGoal = goal
                        }
                    }
                    if values.hasCustomGoal {
                        SettingsButtonRow(title: HomeV2SettingsCopy.removeTarget) {
                            values.resetAll()
                        }
                        .accessibilityIdentifier("home_v2_target_remove")
                    }
                }
                PreferenceStepGoalRow(
                    stepGoal: $stepGoal,
                    formattedValue: FormatterCache.stepsFormatter.string(from: NSNumber(value: stepGoal)) ?? "\(stepGoal) steps"
                )
            } footer: {
                Text("Set targets that reflect your goals.")
            }
        }
        .scrollContentBackground(.hidden)
        .readerWidth()
        .background(HomeV2Tokens.Colors.canvas)
        .navigationTitle(HomeV2YouRow.goals.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $activeGoal) { goal in
            editor(for: goal)
        }
        .onAppear {
            var migrated = values
            if migrated.migrateLegacyWeight(system: system) {
                values = migrated
            }
        }
        .worldClassScreen(.trackingAndGoals)
    }

    @ViewBuilder
    private func editor(for goal: PreferenceGoalKind) -> some View {
        if DatedOutcomeEntry.isEnabled() {
            if let owner = AuthManager.shared.captureAccountSession() {
                DatedOutcomeEditorHost(
                    store: RealtimeSyncManager.shared.datedOutcomeStore, auth: AuthManager.shared, owner: owner
                ) {
                    activeGoal = nil
                    onOutcomeSaved()
                }
            } else {
                Button("Close") { activeGoal = nil }
            }
        } else {
            let current = values
            PreferenceGoalEditorSheet(
                goal: goal,
                initialText: current.initialEditorText(for: goal, system: system),
                unitLabel: PreferenceGoalValues.unitLabel(for: goal, system: system),
                resetTitle: current.isCustom(goal) ? goal.resetActionTitle : nil,
                reset: current.isCustom(goal) ? { values.reset(goal) } : nil
            ) { value in
                values.save(value, for: goal, system: system)
            }
        }
    }
}

/// Plan, for someone subscribed: change plan or manage it in the App Store.
struct HomeV2YouPlanPage: View {
    @Environment(\.openURL) private var openURL
    @State private var isShowingPaywall = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    isShowingPaywall = true
                } label: {
                    HomeV2YouRowContent(title: "Change plan", showsChevron: true) { EmptyView() }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home_v2_subscription_change")

                Button {
                    if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
                        openURL(url)
                    }
                } label: {
                    HomeV2YouRowContent(title: "Manage subscription", showsChevron: true) {
                        HomeV2YouValue(text: "App Store")
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Manage subscription")
                .accessibilityValue("Opens App Store")
                .accessibilityIdentifier("settings_manage_subscription_button")
            }
            .padding(.top, HomeV2Tokens.Space.tight)
        }
        .readerWidth()
        .background(HomeV2Tokens.Colors.canvas)
        .navigationTitle(HomeV2YouRow.plan.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isShowingPaywall) {
            PaywallView()
                .environmentObject(SubscriptionManager.shared)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_v2_subscription")
    }
}

/// Terms and privacy: both documents on one small page.
struct HomeV2YouLegalPage: View {
    private let documents: [LegalDocumentView.LegalDocumentType] = [.terms, .privacy]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(documents, id: \.self) { document in
                    NavigationLink(value: HomeV2YouRoute.legalDocument(document)) {
                        HomeV2YouRowContent(title: document.title, showsChevron: true) { EmptyView() }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(document.title)
                }
            }
            .padding(.top, HomeV2Tokens.Space.tight)
        }
        .readerWidth()
        .background(HomeV2Tokens.Colors.canvas)
        .navigationTitle(HomeV2YouRow.legal.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
