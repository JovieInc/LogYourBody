//
// DashboardViewLiquid+HomeV2Settings.swift
// LogYourBody
//
import SwiftUI

extension DashboardViewLiquid {
    /// The page behind Today's photo (LYB-433): profile, account and settings
    /// on one page. The older menu keeps the older settings list.
    @ViewBuilder
    var homeV2SettingsView: some View {
        NavigationStack {
            if HomeV2Policy.isEnabled() {
                HomeV2YouView()
            } else {
                PreferencesView()
            }
        }
        .environmentObject(authManager)
    }
}
