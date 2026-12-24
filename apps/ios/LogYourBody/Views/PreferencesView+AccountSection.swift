//
// PreferencesView+AccountSection.swift
// LogYourBody
//
import SwiftUI

extension PreferencesView {
    func accountSection(showingLogoutConfirmation: Binding<Bool>) -> some View {
        SettingsSection(header: "Account") {
            accountEmailRow
            changeProfilePhotoRow
            logoutRow(showingLogoutConfirmation: showingLogoutConfirmation)
        }
    }

    var accountEmailRow: some View {
        SettingsRow(
            icon: "envelope.fill",
            title: "Email",
            value: userEmail
        )
    }

    var changeProfilePhotoRow: some View {
        AppPhotosPicker(maxSelectionCount: 1) { assets in
            await handlePhotoSelection(assets.first)
        } label: {
            SettingsRow(
                icon: "camera.fill",
                title: isUploadingPhoto ? "Uploading..." : "Change profile photo",
                value: isUploadingPhoto ? "\(Int(avatarUploadProgress * 100))%" : nil
            )
        }
        .disabled(isUploadingPhoto)
    }

    func logoutRow(showingLogoutConfirmation: Binding<Bool>) -> some View {
        SettingsButtonRow(
            icon: "rectangle.portrait.and.arrow.right",
            title: "Log out",
            role: .destructive
        ) {
            showingLogoutConfirmation.wrappedValue = true
        }
        .accessibilityIdentifier("settings_logout_button")
    }

    var profileSection: some View {
        SettingsSection(header: "Profile") {
            profileFullNameRow
            profileDateOfBirthRow
            profileHeightRow
        }
    }

    var profileFullNameRow: some View {
        profileRow(
            icon: "person.fill",
            title: "Full name",
            value: authManager.currentUser?.profile?.fullName ?? authManager.currentUser?.name ?? "Not set"
        ) {
            beginProfileEditor(.fullName)
        }
        .accessibilityIdentifier(SettingsSurfacePolicy.profileNameRowIdentifier)
    }

    var profileDateOfBirthRow: some View {
        profileRow(
            icon: "calendar",
            title: "Date of birth",
            value: dateOfBirthDisplay
        ) {
            beginProfileEditor(.dateOfBirth)
        }
        .accessibilityIdentifier(SettingsSurfacePolicy.profileDateOfBirthRowIdentifier)
    }

    var profileHeightRow: some View {
        profileRow(
            icon: "ruler",
            title: "Height",
            value: heightDisplayText
        ) {
            beginProfileEditor(.height)
        }
        .accessibilityIdentifier(SettingsSurfacePolicy.profileHeightRowIdentifier)
    }

    func profileRow(
        icon: String,
        title: String,
        value: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            SettingsRow(
                icon: icon,
                title: title,
                value: value,
                showChevron: false
            )
        }
        .foregroundStyle(.primary)
    }

    func beginProfileEditor(_ editor: PreferencesProfileEditor) {
        let profile = authManager.currentUser?.profile
        profileEditorName = profile?.fullName ?? authManager.currentUser?.name ?? ""
        profileEditorDateOfBirth = profile?.dateOfBirth ?? Date()
        profileEditorHeightCm = ProfileSettingsPolicy.heightEditorSeed(profile?.height)
        profileEditorUsesMetricHeight = profile?.heightUnit == "cm"
        profileEditorHasChanges = false
        activeProfileEditor = editor
    }

    func saveProfileName() {
        let name = profileEditorName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            profileEditorErrorMessage = "Enter a name before saving."
            return
        }

        saveProfileField(.fullName(name))
    }

    func saveProfileDateOfBirth() {
        saveProfileField(.dateOfBirth(profileEditorDateOfBirth))
    }

    func saveProfileHeight() {
        saveProfileField(.height(centimeters: profileEditorHeightCm, usesMetric: profileEditorUsesMetricHeight))
    }

    private func saveProfileField(_ edit: ProfileFieldEdit) {
        guard let save = ProfileFieldSaver.save(edit, authManager: authManager) else { return }

        Task { @MainActor in
            if await save.value == .queued {
                profileEditorErrorMessage = "Your change is saved locally and will retry when the connection is available."
            }
        }
    }
}

struct ProfileNameEditorSheet: View {
    @Binding var name: String
    @Binding var hasChanges: Bool
    let onCommit: () -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Full name", text: $name)
                        .textContentType(.name)
                        .focused($isFocused)
                        .onChange(of: name) { _, _ in hasChanges = true }
                        .frame(minHeight: JovieTokens.minimumHitTarget)
                }
            }
            .navigationTitle("Full Name")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ProfileEditorSheetChrome.cancelButton(action: dismiss.callAsFunction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    ProfileEditorSheetChrome.doneButton(
                        isEnabled: !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ) {
                        onCommit()
                        dismiss()
                    }
                }
            }
            .onAppear {
                isFocused = true
            }
            .accessibilityIdentifier(SettingsSurfacePolicy.profileNameEditorIdentifier)
        }
        .worldClassScreen(.editProfile)
    }
}
