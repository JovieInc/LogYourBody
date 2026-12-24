//
// HomeV2SystemStates.swift
// LogYourBody
//
import Foundation
import SwiftUI

enum HomeV2SystemCopy {
    static let offline = "Offline. Showing what’s saved on this device."
    static let healthOffTitle = "Apple Health is off"
    static let healthOffSubline = "Weight and steps aren’t syncing"
    static let logWeightManually = "Log weight manually"
    static let connectAppleHealth = "Connect Apple Health"
    static let loadingHistory = "Loading your history…"
    static let loading = "Loading…"
}

/// A status Home must never hide (Pencil H62RV, GNxb7, RuP46).
enum HomeV2SystemState: String, Equatable {
    case offline
    case healthOff
    case loading
}

enum HomeV2SystemStatePolicy {
    static let offlineFixtureArgument = "-lybUITestHomeV2OfflineFixture"
    static let healthOffFixtureArgument = "-lybUITestHomeV2HealthOffFixture"
    static let loadingFixtureArgument = "-lybUITestHomeV2LoadingFixture"
    /// Set once Apple Health has ever been authorized on this device, so "off"
    /// only ever means "was on".
    static let everAuthorizedKey = "homeV2HealthEverAuthorized"

    /// Loading wins, then offline, then Apple Health off. "Off" means sync is
    /// wanted, authorization was granted before and is missing now, and Apple
    /// Health data exists, so a manual-only person is never nagged.
    static func state(
        hasLoadedInitialData: Bool,
        isOnline: Bool,
        healthSyncEnabled: Bool,
        healthAuthorized: Bool,
        healthEverAuthorized: Bool,
        hasHealthData: Bool,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> HomeV2SystemState? {
        #if DEBUG
        if arguments.contains(loadingFixtureArgument) { return .loading }
        if arguments.contains(offlineFixtureArgument) { return .offline }
        if arguments.contains(healthOffFixtureArgument) { return .healthOff }
        #endif
        if !hasLoadedInitialData { return .loading }
        if !isOnline { return .offline }
        if healthSyncEnabled, healthEverAuthorized, !healthAuthorized, hasHealthData { return .healthOff }
        return nil
    }

    /// Remembers an authorization so a later revocation reads as "off".
    static func recordAuthorization(_ isAuthorized: Bool, defaults: UserDefaults = .standard) {
        guard isAuthorized else { return }
        defaults.set(true, forKey: everAuthorizedKey)
    }
}

/// 48pt banner under the header: the app is offline and says so.
struct HomeV2OfflineBanner: View {
    var body: some View {
        HStack(spacing: HomeV2Tokens.Space.row) {
            Image(systemName: "icloud.slash")
                .font(.system(size: 14, weight: .medium))
            Text(HomeV2SystemCopy.offline)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(HomeV2Tokens.Colors.secondary)
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .overlay(alignment: .bottom) { HomeV2Hairline() }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home_v2_offline_banner")
    }
}

/// 60pt status row: Apple Health sync is wanted but not authorized.
struct HomeV2HealthOffRow: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(HomeV2SystemCopy.healthOffTitle)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
            Text(HomeV2SystemCopy.healthOffSubline)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.small, relativeTo: .caption)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
        }
        .padding(.horizontal, HomeV2Tokens.Space.margin)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .overlay(alignment: .bottom) { HomeV2Hairline() }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home_v2_health_off")
    }
}

/// Today while the first load runs: quiet blocks where the number, its
/// sentence and the rows will be. The composer below still works.
struct HomeV2LoadingHome: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            skeleton(width: 64, height: 10)
                .padding(.top, HomeV2TodayLayout.captionTop + HomeV2Tokens.Space.tight)
            skeleton(width: 224, height: 80, radius: HomeV2Tokens.photoSlotRadius)
                .padding(.top, HomeV2Tokens.Space.compact)
            skeleton(width: 180, height: 10)
                .padding(.top, HomeV2Tokens.Space.compact)
            VStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { index in
                    HStack(spacing: HomeV2Tokens.Space.row) {
                        skeleton(width: 56, height: 10)
                        Spacer(minLength: HomeV2Tokens.Space.tight)
                        skeleton(width: 116, height: 10)
                    }
                    .frame(height: HomeV2Tokens.rowHeight)
                    .opacity(1 - Double(index) * 0.22)
                }
            }
            .padding(.top, HomeV2Tokens.Space.margin * 3)
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HomeV2SystemCopy.loadingHistory)
        .accessibilityIdentifier("home_v2_loading")
    }

    private func skeleton(width: CGFloat, height: CGFloat, radius: CGFloat = 5) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(HomeV2Tokens.Colors.elevated)
            .frame(width: width, height: height)
    }
}
