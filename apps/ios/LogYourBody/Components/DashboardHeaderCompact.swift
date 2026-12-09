import SwiftUI

struct DashboardHeaderCompact: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let scrollProgress: CGFloat
    let avatarURL: URL?
    let userFirstName: String
    let hasAge: Bool
    let hasHeight: Bool
    let syncStatusTitle: String
    let syncStatusDetail: String?
    let syncStatusColor: Color
    let isSyncError: Bool
    let onShowSyncDetails: () -> Void
    let onAddEntry: () -> Void

    private var clampedScrollProgress: CGFloat {
        min(max(scrollProgress, 0), 1)
    }

    private var shouldShowPersistentSyncStatus: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-lybUITestSyncDetailsFixture") {
            return true
        }
        #endif
        return isSyncError || syncStatusTitle == "Offline"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                NavigationLink(destination: PreferencesView()) {
                    avatarView
                }
                .buttonStyle(.plain)
                .frame(width: 44, height: 44)
                .accessibilityLabel("Open profile and settings")

                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome back")
                        .scaledSystemFont(size: 12, weight: .medium, relativeTo: .caption)
                        .foregroundColor(
                            Color.liquidTextPrimary.opacity(0.7 - 0.2 * clampedScrollProgress)
                        )
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)

                    Text(userFirstName)
                        .scaledSystemFont(size: 16, weight: .semibold, relativeTo: .callout)
                        .foregroundColor(Color.liquidTextPrimary)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        .minimumScaleFactor(0.8)
                        .offset(y: -3 * clampedScrollProgress)
                }
                .animation(
                    reduceMotion ? nil : .easeOut(duration: 0.2),
                    value: clampedScrollProgress
                )

                Spacer(minLength: 8)

                Button {
                    onAddEntry()
                } label: {
                    Image(systemName: "plus")
                        .scaledSystemFont(size: 16, weight: .semibold, relativeTo: .callout)
                        .foregroundColor(Color.white)
                        .frame(minWidth: 28, minHeight: 28)
                        .dashboardChromeGlass(
                            in: Circle(),
                            cornerRadius: 14,
                            tint: Color.appPrimary,
                            tintOpacity: 0.28
                        )
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Circle())
                .buttonStyle(.plain)
                .accessibilityLabel("New Entry")
                .accessibilityHint("Opens a new body metric entry")
            }

            if shouldShowPersistentSyncStatus {
                syncStatusNotice
            }

            if !hasAge || !hasHeight {
                profileCompletionBadges
            }
        }
    }

    /// Two capsules cannot share one row at accessibility sizes, so the completion
    /// links stack instead of truncating.
    @ViewBuilder
    private var profileCompletionBadges: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) { completionLinks }
        } else {
            HStack(spacing: 8) { completionLinks }
        }
    }

    @ViewBuilder
    private var completionLinks: some View {
        if !hasAge {
            profileBadge("Add age", label: "Add your age")
        }
        if !hasHeight {
            profileBadge("Add height", label: "Add your height")
        }
    }

    private func profileBadge(_ title: String, label: String) -> some View {
        NavigationLink(destination: PreferencesView()) {
            Text(title)
                .scaledSystemFont(size: 12, weight: .medium, relativeTo: .caption)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .foregroundColor(Color.liquidTextPrimary.opacity(0.8))
                .dashboardChromeGlass(in: Capsule(style: .continuous), cornerRadius: 999)
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .contentShape(Capsule())
        .accessibilityLabel(label)
    }

    private var avatarView: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.1))
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(0.2), lineWidth: 1.5)
                )
                .frame(width: 36, height: 36)

            if let url = avatarURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure, .empty:
                        Image(systemName: "person.fill")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(Color.liquidTextPrimary.opacity(0.7))
                    @unknown default:
                        Image(systemName: "person.fill")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(Color.liquidTextPrimary.opacity(0.7))
                    }
                }
                .frame(width: 36, height: 36)
                .clipShape(Circle())
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(Color.liquidTextPrimary.opacity(0.7))
            }
        }
    }

    private var syncStatusNotice: some View {
        Button {
            onShowSyncDetails()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: syncStatusSymbolName)
                    .scaledSystemFont(size: 15, weight: .semibold, relativeTo: .subheadline)
                    .foregroundColor(syncStatusColor)
                    .frame(minWidth: 20, minHeight: 20)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 4) {
                    Text(syncStatusTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(Color.liquidTextPrimary)

                    Text(syncStatusDetailText)
                        .font(.footnote)
                        .foregroundColor(Color.liquidTextPrimary.opacity(0.72))
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(Color.liquidTextPrimary.opacity(0.55))
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .dashboardChromeGlass(
                in: RoundedRectangle(cornerRadius: 14, style: .continuous),
                cornerRadius: 14,
                tint: syncStatusColor,
                tintOpacity: 0.16
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(syncStatusTitle). \(syncStatusDetailText)")
        .accessibilityHint("Opens sync details and recovery options")
        .accessibilityIdentifier("dashboard_sync_status")
    }

    private var syncStatusSymbolName: String {
        if isSyncError {
            return "exclamationmark.triangle.fill"
        }

        return "icloud.slash.fill"
    }

    private var syncStatusDetailText: String {
        if let syncStatusDetail, !syncStatusDetail.isEmpty {
            return syncStatusDetail
        }

        return isSyncError
            ? "Tap for sync details and retry options."
            : "Changes are queued until you are back online."
    }
}
