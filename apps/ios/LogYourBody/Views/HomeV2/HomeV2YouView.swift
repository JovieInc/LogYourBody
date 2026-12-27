//
// HomeV2YouView.swift
// LogYourBody
//
import SwiftUI
import UIKit

/// The You page behind Today's profile photo (LYB-433, nm-you and nm-you2).
/// Every setting from Settings lives here; changes save as they are made.
struct HomeV2YouView: View {
    /// Set when the page opens from the plans; the Plan row goes back to them.
    var onOpenPlans: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var store = HomeV2YouStore()
    @AppStorage(Constants.preferredMeasurementSystemKey) private var measurementSystem = PreferencesView.defaultMeasurementSystem
    @AppStorage("biometricLockEnabled") private var biometricLockEnabled = false
    @AppStorage(Constants.healthKitSyncEnabledKey) private var healthKitSyncEnabled = true
    @AppStorage(Constants.deletePhotosAfterImportKey) private var deletePhotosAfterImport = false
    @AppStorage(Constants.goalWeightKilogramsKey) private var weightGoalKilograms: Double?
    @AppStorage(Constants.goalBodyFatPercentageKey) private var bodyFatGoal: Double?
    @AppStorage(Constants.goalFFMIKey) private var ffmiGoal: Double?

    @State private var notes = HomeV2YouNotes()
    @State private var showsNameInTitle = false
    @State private var activeEditor: PreferencesProfileEditor?
    @State private var editorName = ""
    @State private var editorDateOfBirth = Date()
    @State private var editorHeightCm = 170
    @State private var editorUsesMetricHeight = false
    @State private var editorHasChanges = false
    @State private var reminderDate = Date()
    @State private var isUploadingPhoto = false
    @State private var isRestoringPurchases = false
    @State private var restoreAlertMessage = ""
    @State private var showingRestoreAlert = false
    @State private var showingNotificationSettingsAlert = false
    @State private var showingLogoutConfirmation = false
    @State private var showingHelp = false
    @State private var showingPaywall = false

    private var snapshot: HomeV2YouSnapshot { store.snapshot }

    private var system: MeasurementSystem {
        MeasurementSystem.fromStored(rawValue: measurementSystem)
    }

    var body: some View {
        VStack(spacing: 0) {
            HomeV2ScreenHeader(title: showsNameInTitle ? snapshot.name : nil) {
                HomeV2HeaderIconButton(systemImage: "xmark", label: "Close", identifier: "home_v2_you_close") {
                    dismiss()
                }
            } trailing: {
                EmptyView()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    identity
                    ForEach(HomeV2YouPolicy.visibleSections(availability: availability)) { section in
                        HomeV2YouSectionHeader(title: section.title)
                        ForEach(HomeV2YouPolicy.rows(in: section, availability: availability)) { row in
                            rowView(row)
                        }
                    }
                    HomeV2SmallButton(title: "Log out", style: .quiet, identifier: "settings_logout_button") {
                        showingLogoutConfirmation = true
                    }
                    .padding(.horizontal, HomeV2Tokens.Space.inset)
                    .padding(.top, HomeV2YouLayout.sectionTop)
                    .padding(.bottom, HomeV2Tokens.Space.margin)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(HomeV2Tokens.Colors.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: HomeV2YouRoute.self) { route in
            HomeV2YouDestination(route: route) {
                Task { await store.loadDatedOutcome() }
            }
        }
        .sheet(item: $activeEditor) { editor in
            profileEditorSheet(for: editor)
                .presentationDetents(editor == .height ? [.large] : [.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingHelp) {
            BugReportPromptSheet()
                .environmentObject(BugReportManager.shared)
        }
        .sheet(isPresented: $showingPaywall) {
            PaywallView()
                .environmentObject(SubscriptionManager.shared)
        }
        .modifier(HomeV2YouAlerts(
            showingRestoreAlert: $showingRestoreAlert,
            restoreAlertMessage: restoreAlertMessage,
            showingNotificationSettingsAlert: $showingNotificationSettingsAlert,
            showingLogoutConfirmation: $showingLogoutConfirmation
        ))
        .task {
            reminderDate = snapshot.reminderDate
            await NotificationManager.shared.refreshAuthorizationStatus()
            HealthKitManager.shared.checkAuthorizationStatus()
            await store.load()
        }
        .onChange(of: snapshot.reminderDate) { _, newValue in
            reminderDate = newValue
        }
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_v2_you")
    }

    private var availability: HomeV2YouAvailability {
        HomeV2YouAvailability(
            showsPhotoImport: BulkProgressPhotoImportPolicy.isUnlocked(progressPhotoCount: store.progressPhotoCount),
            isAccountOnly: onOpenPlans != nil
        )
    }

    // MARK: - Identity

    private var identity: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: HomeV2Tokens.Space.row) {
                    photo
                    identityText
                }
            } else {
                HStack(alignment: .center, spacing: HomeV2Tokens.Space.compact) {
                    photo
                    identityText
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .padding(.top, HomeV2Tokens.Space.tight)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(WorldClassScreen.settings.accessibilityIdentifier)
    }

    private var photo: some View {
        VStack(alignment: .leading, spacing: 4) {
            AppPhotosPicker(maxSelectionCount: 1) { assets in
                await changePhoto(assets.first)
            } label: {
                HomeV2YouAvatar(url: snapshot.avatarURL, initials: HomeV2YouPolicy.initials(for: snapshot.name),
                                isUploading: isUploadingPhoto)
            }
            .disabled(isUploadingPhoto)
            .accessibilityLabel("Change profile photo")
            .accessibilityValue(notes[.photo]?.text ?? (isUploadingPhoto ? "Uploading" : ""))
            .accessibilityIdentifier("home_v2_you_photo")
            if let note = notes[.photo] {
                HomeV2YouNoteLine(note: note)
                    .frame(maxWidth: HomeV2YouLayout.photo * 3, alignment: .leading)
                    .accessibilityHidden(true)
            }
        }
    }

    private var identityText: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                beginEditor(.fullName)
            } label: {
                Text(snapshot.name)
                    .font(HomeV2Tokens.Editor.display(size: HomeV2YouLayout.nameSize, weight: .medium, relativeTo: .title))
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: JovieTokens.minimumHitTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .homeV2YouRowAccessibility(title: "Full name", value: snapshot.name, note: notes[.name])
            .accessibilityIdentifier(SettingsSurfacePolicy.profileNameRowIdentifier)
            .onGeometryChange(for: Bool.self) { proxy in
                HomeV2YouPolicy.showsNameInTitle(nameBottom: proxy.frame(in: .scrollView).maxY)
            } action: { shows in
                showsNameInTitle = shows
            }
            if !snapshot.email.isEmpty {
                Text(snapshot.email)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let note = notes[.name] {
                HomeV2YouNoteLine(note: note)
                    .accessibilityHidden(true)
            }
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private func rowView(_ row: HomeV2YouRow) -> some View {
        switch row {
        case .birthday:
            profileRow(row, editor: .dateOfBirth, value: snapshot.dateOfBirth.map { ProfileBirthDatePolicy.formatted($0) })
        case .height:
            profileRow(row, editor: .height, value: snapshot.heightCentimeters.flatMap {
                ProfileSettingsPolicy.storedHeightText($0, useMetric: system == .metric, spaces: true)
            })
        case .goals:
            goalsRow
        case .units:
            HomeV2YouUnitsRow(system: Binding(
                get: { system },
                set: { measurementSystem = $0.rawValue }
            ))
        case .dailyWeighIn:
            HomeV2YouReminderRow(
                isOn: reminderBinding,
                time: $reminderDate,
                detail: HomeV2YouPolicy.reminderDetail(
                    isEnabled: snapshot.reminderEnabled, notificationsDenied: snapshot.notificationsDenied
                ),
                note: notes[.row(.dailyWeighIn)],
                onTimeChange: changeReminderTime
            )
        case .faceID:
            HomeV2YouToggleRow(row: row, isOn: $biometricLockEnabled)
        case .removeFromPhotos:
            HomeV2YouToggleRow(row: row, isOn: $deletePhotosAfterImport)
                .onChange(of: deletePhotosAfterImport) { _, _ in HapticManager.shared.selection() }
        case .appleHealth:
            let text = HomeV2YouPolicy.appleHealthText(isAuthorized: snapshot.healthAuthorized, syncEnabled: healthKitSyncEnabled)
            linkRow(row, route: .connections, value: text)
        case .otherConnections:
            linkRow(row, route: .connections, value: HomeV2YouPolicy.countText(snapshot.bodySpecConnected ? 1 : 0))
        case .plan:
            planRow
        case .restorePurchases:
            restoreRow
        case .importPhotos:
            linkRow(row, route: .importPhotos, value: nil)
        case .scanHistory:
            linkRow(row, route: .scanHistory, value: HomeV2YouPolicy.countText(store.scanCount))
        case .export:
            linkRow(row, route: .export, value: nil)
        case .activeSessions:
            linkRow(row, route: .sessions, value: nil)
        case .help:
            HomeV2YouButtonRow(row: row, action: { showingHelp = true }, trailing: { EmptyView() })
        case .legal:
            linkRow(row, route: .legal, value: nil)
        case .deleteAccount:
            linkRow(row, route: .deleteAccount, value: nil)
                .simultaneousGesture(TapGesture().onEnded { HapticManager.shared.notification(type: .error) })
        }
    }

    private func profileRow(_ row: HomeV2YouRow, editor: PreferencesProfileEditor, value: String?) -> some View {
        let shown = value ?? HomeV2SettingsCopy.notSet
        return HomeV2YouButtonRow(row: row, spokenValue: shown, note: notes[.row(row)], action: {
            beginEditor(editor)
        }, trailing: {
            HomeV2YouValue(text: shown, isStrong: value != nil)
        })
    }

    private func linkRow(_ row: HomeV2YouRow, route: HomeV2YouRoute, value: String?) -> some View {
        HomeV2YouLinkRow(row: row, route: route, spokenValue: value) {
            if let value {
                HomeV2YouValue(text: value)
            }
        }
    }

    private var goalsRow: some View {
        let summary = HomeV2YouPolicy.goalSummary(
            datedOutcome: store.datedOutcome,
            weightGoalKilograms: weightGoalKilograms,
            bodyFatGoal: bodyFatGoal,
            ffmiGoal: ffmiGoal,
            system: system
        )
        let spokenDate = summary.date.map {
            HomeV2DateTileText.parts(for: $0, calendar: HomeV2YouPolicy.outcomeDateCalendar).spoken
        }
        return HomeV2YouLinkRow(
            row: .goals, route: .goals, spokenValue: [summary.text, spokenDate].compactMap { $0 }.joined(separator: ", by ")
        ) {
            HStack(spacing: HomeV2Tokens.Space.row) {
                HomeV2RowValue(value: summary.value, unit: summary.unit)
                if let date = summary.date {
                    HomeV2DateTile(date: date, calendar: HomeV2YouPolicy.outcomeDateCalendar)
                }
            }
        }
    }

    private var planRow: some View {
        let detail = HomeV2YouPolicy.planDetail(
            isSubscribed: snapshot.isSubscribed, isTrial: snapshot.isTrial,
            willRenew: snapshot.willRenew, expiration: snapshot.expiration
        )
        let title = HomeV2YouPolicy.planTitle(isSubscribed: snapshot.isSubscribed)
        return Group {
            if snapshot.isSubscribed {
                NavigationLink(value: HomeV2YouRoute.plan) {
                    HomeV2YouRowContent(title: title, showsChevron: true) { planValue(detail) }
                }
            } else {
                Button {
                    if let onOpenPlans { onOpenPlans() } else { showingPaywall = true }
                } label: {
                    HomeV2YouRowContent(title: title, showsChevron: true) { planValue(detail) }
                }
            }
        }
        .buttonStyle(.plain)
        .homeV2YouRowAccessibility(title: "\(HomeV2YouRow.plan.title), \(title)", value: detail, note: nil)
        .accessibilityIdentifier(HomeV2YouRow.plan.identifier)
    }

    @ViewBuilder
    private func planValue(_ detail: String?) -> some View {
        if let detail { HomeV2YouValue(text: detail) }
    }

    private var restoreRow: some View {
        HomeV2YouButtonRow(
            row: .restorePurchases,
            spokenValue: isRestoringPurchases ? "In progress" : nil,
            note: notes[.row(.restorePurchases)],
            action: restorePurchases
        ) {
            if isRestoringPurchases {
                ProgressView()
            }
        }
        .disabled(isRestoringPurchases)
        .accessibilityHint("Attempts to restore your active subscription.")
    }

    @ViewBuilder
    private func profileEditorSheet(for editor: PreferencesProfileEditor) -> some View {
        switch editor {
        case .fullName:
            ProfileNameEditorSheet(name: $editorName, hasChanges: $editorHasChanges, onCommit: {
                saveProfile(.fullName(editorName.trimmingCharacters(in: .whitespacesAndNewlines)), field: .name)
            })
        case .dateOfBirth:
            DatePickerSheet(date: $editorDateOfBirth, hasChanges: $editorHasChanges, onCommit: {
                saveProfile(.dateOfBirth(editorDateOfBirth), field: .row(.birthday))
            })
        case .height:
            ProfileHeightPickerSheet(
                heightCm: $editorHeightCm, useMetric: $editorUsesMetricHeight, hasChanges: $editorHasChanges, onCommit: {
                    saveProfile(.height(centimeters: editorHeightCm, usesMetric: editorUsesMetricHeight), field: .row(.height))
                }
            )
        }
    }
}

// MARK: - Saving

private extension HomeV2YouView {
    func beginEditor(_ editor: PreferencesProfileEditor) {
        let user = AuthManager.shared.currentUser
        editorName = user?.profile?.fullName ?? user?.name ?? ""
        editorDateOfBirth = user?.profile?.dateOfBirth ?? Date()
        editorHeightCm = ProfileSettingsPolicy.heightEditorSeed(user?.profile?.height)
        editorUsesMetricHeight = user?.profile?.heightUnit == "cm"
        editorHasChanges = false
        activeEditor = editor
    }

    func saveProfile(_ edit: ProfileFieldEdit, field: HomeV2YouField) {
        if case .fullName(let name) = edit, name.isEmpty { return }
        guard let save = ProfileFieldSaver.save(edit, authManager: AuthManager.shared, showsQueuedChange: true) else {
            notes.set(HomeV2YouPolicy.profileNote(for: nil), for: field)
            return
        }
        notes.set(nil, for: field)
        Task { @MainActor in
            let outcome = await save.value
            notes.set(HomeV2YouPolicy.profileNote(for: outcome), for: field)
        }
    }

    var reminderBinding: Binding<Bool> {
        Binding(
            get: { snapshot.reminderEnabled },
            set: { isEnabled in
                HapticManager.shared.selection()
                let previous = snapshot.reminderEnabled
                Task { @MainActor in
                    let didApply = await NotificationManager.shared.setDailyWeighInReminderEnabled(isEnabled)
                    store.refresh()
                    reminderDate = NotificationManager.shared.dailyWeighInReminderDate
                    let result = HomeV2YouPolicy.settle(previous: previous, attempted: isEnabled, didSave: didApply)
                    notes.set(result.note, for: .row(.dailyWeighIn))
                    if isEnabled && !didApply {
                        HapticManager.shared.notification(type: .warning)
                        showingNotificationSettingsAlert = true
                    }
                }
            }
        )
    }

    func changeReminderTime(from previous: Date, to newValue: Date) {
        Task { @MainActor in
            let didSave = await NotificationManager.shared.updateDailyWeighInReminderTime(to: newValue)
            let result = HomeV2YouPolicy.settle(previous: previous, attempted: newValue, didSave: didSave)
            if !didSave {
                await NotificationManager.shared.updateDailyWeighInReminderTime(to: previous)
                reminderDate = result.value
            }
            notes.set(result.note, for: .row(.dailyWeighIn))
            store.refresh()
        }
    }

    func changePhoto(_ asset: AppPhotoAsset?) async {
        guard let asset else { return }
        isUploadingPhoto = true
        defer { isUploadingPhoto = false }
        let newURL = try? await AuthManager.shared.uploadProfilePicture(asset.image)
        notes.set(newURL == nil ? .couldNotUpload : nil, for: .photo)
        store.refresh()
    }

    func restorePurchases() {
        guard !isRestoringPurchases else { return }
        isRestoringPurchases = true
        HapticManager.shared.selection()
        Task { @MainActor in
            let success = await SubscriptionManager.shared.restorePurchases()
            isRestoringPurchases = false
            let message = success
                ? "Your subscription has been restored"
                : (SubscriptionManager.shared.errorMessage ?? "No active subscription found")
            restoreAlertMessage = message
            notes.set(success ? nil : .message(message), for: .row(.restorePurchases))
            showingRestoreAlert = true
            store.refresh()
        }
    }
}

/// The page's alerts, with the ids and words Settings used.
private struct HomeV2YouAlerts: ViewModifier {
    @Binding var showingRestoreAlert: Bool
    let restoreAlertMessage: String
    @Binding var showingNotificationSettingsAlert: Bool
    @Binding var showingLogoutConfirmation: Bool
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content
            .alert("Restore Purchases", isPresented: $showingRestoreAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(restoreAlertMessage)
                    .accessibilityIdentifier("home_v2_subscription_restore_message")
            }
            .alert("Notifications are off", isPresented: $showingNotificationSettingsAlert) {
                Button("Open Settings") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    openURL(url)
                }
                Button("Not Now", role: .cancel) {}
            } message: {
                Text("Allow notifications in iOS Settings to receive your daily weigh-in reminder.")
            }
            .alert("Log out of LogYourBody?", isPresented: $showingLogoutConfirmation) {
                Button("Log Out", role: .destructive) {
                    Task {
                        await AuthManager.shared.logout()
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("settings_logout_confirm")
                Button("Cancel", role: .cancel) {}
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("settings_logout_cancel")
            }
    }
}

#Preview {
    NavigationStack {
        HomeV2YouView()
    }
}
