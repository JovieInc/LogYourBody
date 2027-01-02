//
// HomeV2YouView.swift
// LogYourBody
//
import SwiftUI
import UIKit

/// The You page behind Today's profile photo (LYB-433, nm-you and nm-you2).
/// Every setting from Settings lives here; changes save as they are made.
struct HomeV2YouView: View {
    /// Set when the page opens from the plans: no plan, so only the account rows.
    let isAccountOnly: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var store: HomeV2YouStore
    @AppStorage(Constants.preferredMeasurementSystemKey) private var measurementSystem = PreferencesView.defaultMeasurementSystem
    @AppStorage("biometricLockEnabled") private var biometricLockEnabled = false
    @AppStorage(Constants.deletePhotosAfterImportKey) private var deletePhotosAfterImport = false
    @AppStorage(Constants.goalWeightKilogramsKey) private var weightGoalKilograms: Double?
    @AppStorage(Constants.goalBodyFatPercentageKey) private var bodyFatGoal: Double?
    @AppStorage(Constants.goalFFMIKey) private var ffmiGoal: Double?

    @State private var notes: HomeV2YouNotes
    @State private var showsNameInTitle = false
    @State private var drawer: HomeV2YouDrawer?
    /// Runs once the drawer is gone, for what can't open over it.
    @State private var afterDrawer: (() -> Void)?
    /// Changes that didn't save, for Try again.
    @State private var unsaved: [HomeV2YouField: ProfileFieldEdit] = [:]
    @State private var reminderDate = Date()
    @State private var isUploadingPhoto: Bool
    @State private var unsavedPhoto: UIImage?
    @State private var isRestoringPurchases: Bool
    @State private var showsNotificationsOff = false
    @State private var showingPaywall = false

    init(
        isAccountOnly: Bool = false, store: HomeV2YouStore? = nil, notes: HomeV2YouNotes = HomeV2YouNotes(),
        drawer: HomeV2YouDrawer? = nil, isUploadingPhoto: Bool = false, isRestoring: Bool = false
    ) {
        self.isAccountOnly = isAccountOnly
        _store = State(initialValue: store ?? HomeV2YouStore())
        _notes = State(initialValue: notes)
        _drawer = State(initialValue: drawer)
        _isUploadingPhoto = State(initialValue: isUploadingPhoto)
        _isRestoringPurchases = State(initialValue: isRestoring)
    }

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
                        drawer = .logOut
                    }
                    .padding(.horizontal, HomeV2Tokens.Space.inset)
                    .padding(.top, HomeV2YouLayout.sectionTop)
                    .padding(.bottom, HomeV2Tokens.Space.margin)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .readerWidth()
        .background(HomeV2Tokens.Colors.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: HomeV2YouRoute.self) { route in
            destination(route)
        }
        .sheet(item: $drawer, onDismiss: {
            afterDrawer?()
            afterDrawer = nil
        }, content: drawerView)
        .sheet(isPresented: $showingPaywall) {
            PaywallView()
                .environmentObject(SubscriptionManager.shared)
        }
        .modifier(HomeV2NotificationsOffDrawer(
            isPresented: $showsNotificationsOff, onAllowed: { reminderBinding.wrappedValue = true }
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
            showsActionButton: ActionButtonSupport.isAvailable,
            isAccountOnly: isAccountOnly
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
        AppPhotosPicker(maxSelectionCount: 1) { assets in
            await changePhoto(assets.first?.image)
        } label: {
            HomeV2YouAvatar(
                url: snapshot.avatarURL, initials: HomeV2YouPolicy.initials(for: snapshot.name), isUploading: isUploadingPhoto
            )
        }
        .disabled(isUploadingPhoto)
        .accessibilityLabel("Change profile photo")
        .accessibilityValue(isUploadingPhoto ? HomeV2YouCopy.savingPhoto : "")
        .accessibilityIdentifier("home_v2_you_photo")
    }

    private var identityText: some View {
        VStack(alignment: .leading, spacing: 2) {
            NavigationLink(value: HomeV2YouRoute.name) {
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
            if isUploadingPhoto || !snapshot.email.isEmpty {
                Text(isUploadingPhoto ? HomeV2YouCopy.savingPhoto : snapshot.email)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let note = notes[.name] {
                HomeV2YouNoteLine(note: note)
                    .accessibilityHidden(true)
                if unsaved[.name] != nil { saveAgain(.name) }
            }
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private func rowView(_ row: HomeV2YouRow) -> some View {
        switch row {
        case .birthday:
            profileRow(row, value: snapshot.dateOfBirth.map { ProfileBirthDatePolicy.formatted($0) }) { drawer = .birthday }
        case .height:
            heightRow
        case .healthyRange:
            profileRow(row, value: snapshot.healthyRange?.rowText) { drawer = .range }
        case .goals:
            HomeV2YouGoalsRow(
                goals: PreferenceGoalValues(weightKilograms: weightGoalKilograms, bodyFat: bodyFatGoal, ffmi: ffmiGoal),
                datedOutcome: store.datedOutcome, system: system
            )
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
        case .actionButton:
            linkRow(row, route: .actionButton, value: nil)
        case .faceID:
            HomeV2YouToggleRow(row: row, isOn: $biometricLockEnabled)
        case .removeFromPhotos:
            HomeV2YouToggleRow(row: row, isOn: $deletePhotosAfterImport)
                .onChange(of: deletePhotosAfterImport) { _, _ in HapticManager.shared.selection() }
        case .appleHealth:
            HomeV2YouHealthRow(isAuthorized: snapshot.healthAuthorized)
        case .otherConnections:
            linkRow(row, route: .connections, value: HomeV2YouPolicy.countText(snapshot.bodySpecConnected ? 1 : 0))
        case .plan:
            HomeV2YouPlanRow(snapshot: snapshot) { showingPaywall = true }
        case .restorePurchases:
            HomeV2YouRestoreRow(
                isRestoring: isRestoringPurchases, note: notes[.row(.restorePurchases)], action: restorePurchases
            )
        case .importPhotos:
            linkRow(row, route: .importPhotos, value: nil)
        case .scanHistory:
            linkRow(row, route: .scanHistory, value: HomeV2YouPolicy.countText(store.scanCount))
        case .export:
            linkRow(row, route: .export, value: nil)
        case .activeSessions:
            linkRow(row, route: .sessions, value: nil)
        case .help:
            linkRow(row, route: .help, value: nil)
        case .legal:
            linkRow(row, route: .legal, value: nil)
        case .deleteAccount:
            linkRow(row, route: .deleteAccount, value: nil)
                .simultaneousGesture(TapGesture().onEnded { HapticManager.shared.notification(type: .error) })
        }
    }

    @ViewBuilder
    private func profileRow(_ row: HomeV2YouRow, value: String?, open: @escaping () -> Void) -> some View {
        if unsaved[.row(row)] != nil {
            unsavedRow(row)
        } else {
            let shown = value ?? HomeV2SettingsCopy.notSet
            HomeV2YouButtonRow(row: row, spokenValue: shown, note: notes[.row(row)], action: open, trailing: {
                HomeV2YouValue(text: shown, isStrong: value != nil)
            })
        }
    }

    @ViewBuilder private var heightRow: some View {
        if unsaved[.row(.height)] != nil {
            unsavedRow(.height)
        } else {
            let value = snapshot.heightCentimeters.flatMap { HomeV2YouPolicy.heightText($0, system: system) }
            let shown = value ?? HomeV2SettingsCopy.notSet
            NavigationLink(value: HomeV2YouRoute.height) {
                HomeV2YouRowContent(title: HomeV2YouRow.height.title, note: notes[.row(.height)]) {
                    HomeV2YouValue(text: shown, isStrong: value != nil)
                }
            }
            .buttonStyle(.plain)
            .homeV2YouRowAccessibility(title: HomeV2YouRow.height.title, value: shown, note: notes[.row(.height)])
            .accessibilityIdentifier(HomeV2YouRow.height.identifier)
        }
    }

    /// What was typed stays under the name until it is saved.
    private func unsavedRow(_ row: HomeV2YouRow) -> some View {
        HomeV2YouRowContent(title: row.title, note: notes[.row(row)]) { saveAgain(.row(row)) }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(row.identifier)
    }

    private func saveAgain(_ field: HomeV2YouField) -> some View {
        HomeV2SmallButton(title: HomeV2YouPageCopy.tryAgain, style: .quiet, identifier: "home_v2_you_save_again") {
            if let edit = unsaved[field] { saveProfile(edit, field: field) }
        }
    }

    private func linkRow(_ row: HomeV2YouRow, route: HomeV2YouRoute, value: String?) -> some View {
        HomeV2YouLinkRow(row: row, route: route, spokenValue: value) {
            if let value {
                HomeV2YouValue(text: value)
            }
        }
    }
}

// MARK: - Pages and drawers

private extension HomeV2YouView {
    @ViewBuilder
    func destination(_ route: HomeV2YouRoute) -> some View {
        switch route {
        case .name:
            let user = AuthManager.shared.currentUser
            HomeV2YouNamePage(name: user?.profile?.fullName ?? user?.name ?? "") {
                saveProfile(.fullName($0), field: .name)
            }
        case .height:
            HomeV2YouHeightPage(
                centimeters: snapshot.heightCentimeters, unit: system == .metric ? .centimeters : .inches
            ) { entry in
                guard let centimeters = entry.centimeters else { return }
                saveProfile(
                    .height(centimeters: Int(centimeters.rounded()), usesMetric: entry.unit == .centimeters), field: .row(.height)
                )
            }
        default:
            HomeV2YouDestination(route: route) {
                Task { await store.loadGoals() }
            }
        }
    }

    @ViewBuilder
    func drawerView(_ drawer: HomeV2YouDrawer) -> some View {
        switch drawer {
        case .birthday:
            HomeV2YouBirthdayDrawer(date: snapshot.dateOfBirth ?? HomeV2YouPolicy.birthdayStart(), onSave: {
                self.drawer = nil
                saveProfile(.dateOfBirth($0), field: .row(.birthday))
            }, onCancel: { self.drawer = nil })
        case .range:
            HomeV2YouRangeDrawer(choice: snapshot.healthyRange ?? .noRange) {
                self.drawer = nil
                saveProfile(.healthyRange($0), field: .row(.healthyRange))
            }
        case .photoFailed:
            notice(
                HomeV2YouCopy.photoTitle, HomeV2YouPageCopy.checkConnection, main: HomeV2YouPageCopy.tryAgain,
                quiet: HomeV2YouCopy.keepOldPhoto
            ) { Task { await changePhoto(unsavedPhoto) } }
        case .restore(let problem):
            notice(problem.title, problem.detail, main: problem.fixTitle, quiet: HomeV2YouPageCopy.notNow) {
                if problem.fix == .seePlans { showingPaywall = true } else { restorePurchases() }
            }
        case .logOut:
            SetupDrawer(
                title: HomeV2YouCopy.logOutTitle,
                detail: RealtimeSyncManager.shared.pendingSyncCount > 0 ? HomeV2YouCopy.logOutWaiting : HomeV2YouCopy.logOutSaved,
                main: SetupAction(title: HomeV2YouCopy.logOut, identifier: "settings_logout_confirm") {
                    self.drawer = nil
                    Task { await AuthManager.shared.logout() }
                },
                quiet: SetupAction(title: HomeV2YouCopy.stay, identifier: "settings_logout_cancel") { self.drawer = nil }
            )
        }
    }

    /// The main button acts once the drawer is gone.
    func notice(
        _ title: String, _ detail: String, main: String, quiet: String, action: @escaping () -> Void
    ) -> some View {
        SetupDrawer(
            title: title, detail: detail,
            main: SetupAction(title: main, identifier: "home_v2_you_drawer_main") {
                afterDrawer = action
                drawer = nil
            },
            quiet: SetupAction(title: quiet, identifier: "home_v2_you_drawer_quiet") { drawer = nil }
        )
    }
}

// MARK: - Saving

private extension HomeV2YouView {
    func saveProfile(_ edit: ProfileFieldEdit, field: HomeV2YouField) {
        let typed = HomeV2YouPolicy.typedText(edit)
        guard let save = ProfileFieldSaver.save(edit, authManager: AuthManager.shared, showsQueuedChange: true) else {
            unsaved[field] = edit
            notes.set(HomeV2YouPolicy.profileNote(for: nil, typed: typed), for: field)
            return
        }
        unsaved[field] = nil
        notes.set(nil, for: field)
        Task { @MainActor in
            let outcome = await save.value
            notes.set(HomeV2YouPolicy.profileNote(for: outcome, typed: typed), for: field)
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
                    // iOS said no to notifications: the drawer explains it, so the row doesn't too.
                    notes.set(isEnabled ? nil : result.note, for: .row(.dailyWeighIn))
                    if isEnabled && !didApply {
                        HapticManager.shared.notification(type: .warning)
                        showsNotificationsOff = true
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

    func changePhoto(_ image: UIImage?) async {
        guard let image else { return }
        unsavedPhoto = image
        isUploadingPhoto = true
        defer { isUploadingPhoto = false }
        if await HomeV2YouPhotoSaver.save(image) {
            unsavedPhoto = nil
        } else {
            drawer = .photoFailed
        }
        store.refresh()
    }

    func restorePurchases() {
        guard !isRestoringPurchases else { return }
        isRestoringPurchases = true
        notes.set(nil, for: .row(.restorePurchases))
        HapticManager.shared.selection()
        Task { @MainActor in
            let billing = SubscriptionManager.shared
            let isRestored = await billing.restorePurchases()
            isRestoringPurchases = false
            if isRestored {
                notes.set(.message(HomeV2YouCopy.restored), for: .row(.restorePurchases))
            } else {
                drawer = .restore(billing.billingProblem ?? .restoreOffline)
                billing.errorMessage = nil
            }
            store.refresh()
        }
    }
}

#Preview {
    NavigationStack {
        HomeV2YouView()
    }
}
