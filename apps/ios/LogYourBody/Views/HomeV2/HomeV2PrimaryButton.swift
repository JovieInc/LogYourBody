//
// HomeV2PrimaryButton.swift
// LogYourBody
//
import SwiftUI

/// The one high-emphasis action per screen (Pencil "Primary action"): a
/// 52pt pill, light fill, dark ink. Consumers supply the label and identifier.
struct HomeV2PrimaryButton: View {
    let title: String
    var systemImage: String?
    var isEnabled = true
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: HomeV2Tokens.Space.tight) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 18, weight: .semibold))
                }
                Text(title)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, weight: .semibold, relativeTo: .headline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, HomeV2Tokens.Space.row)
            .padding(.vertical, HomeV2Tokens.Space.tight)
            .foregroundStyle(HomeV2Tokens.Colors.ctaInk)
            .frame(maxWidth: .infinity, minHeight: JovieTokens.controlHeight)
            .background(HomeV2Tokens.Colors.ctaFill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityIdentifier(identifier)
    }
}

/// The action dock at the bottom of a Home state: the primary button on the
/// canvas with the design's margins, above the home indicator.
struct HomeV2Dock: View {
    let title: String
    let identifier: String
    let action: () -> Void

    var body: some View {
        HomeV2PrimaryButton(title: title, identifier: identifier, action: action)
            .padding(.horizontal, HomeV2Tokens.Space.margin)
            .padding(.top, HomeV2Tokens.Space.tight)
            .padding(.bottom, HomeV2Tokens.Space.tight)
    }
}

/// A quiet text row with a trailing chevron: the design's disclosure to a
/// destination that exists ("View progress", "Connect Apple Health instead").
struct HomeV2DisclosureLink: View {
    let title: String
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: HomeV2Tokens.Space.tight) {
                Text(title)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(HomeV2Tokens.Colors.quiet)
            }
            .frame(minHeight: JovieTokens.minimumHitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

/// The reserved stage's add action. Same identifier as the legacy empty stage.
struct HomeV2AddPhotoButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(HomeV2EmptyPhotoLibrary.title)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, weight: .semibold, relativeTo: .subheadline)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, HomeV2Tokens.Space.compact)
                .frame(minHeight: JovieTokens.minimumHitTarget)
                .background(HomeV2Tokens.Colors.shell.opacity(0.92), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(HomeV2EmptyPhotoLibrary.title)
        .accessibilityHint(HomeV2EmptyPhotoLibrary.captureOrImport)
        .accessibilityIdentifier("launch_timeline_add_photo")
    }
}

/// Today for someone brand new: one line on the plain page, above the
/// composer that takes their first weight.
struct HomeV2DayZero: View {
    var body: some View {
        Text(HomeV2TodayCopy.brandNewTitle)
            .font(HomeV2Tokens.Editor.display(size: HomeV2TodayLayout.brandNewTitle, weight: .medium, relativeTo: .largeTitle))
            .foregroundStyle(HomeV2Tokens.Colors.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .padding(.bottom, HomeV2Tokens.Space.margin)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("home_v2_day_zero")
    }
}
