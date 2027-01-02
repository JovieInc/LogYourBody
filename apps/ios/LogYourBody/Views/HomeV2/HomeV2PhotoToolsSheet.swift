//
// HomeV2PhotoToolsSheet.swift
// LogYourBody
//
import SwiftUI

/// The small button that opens the photo tools, from the grid or from one photo.
struct HomeV2PhotoToolsButton: View {
    let identifier: String
    let action: () -> Void

    var body: some View {
        HomeV2SmallButton(title: HomeV2PhotoCopy.tools, style: .quiet, identifier: identifier, action: action)
            .accessibilityLabel(HomeV2PhotoCopy.photoTools)
            .padding(.trailing, HomeV2Tokens.Header.iconInset)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Everything the photos can do, in one short drawer.
struct HomeV2PhotoToolsSheet: View {
    let photoCount: Int
    let onSelect: (HomeV2PhotoTool) -> Void
    let onClose: () -> Void
    @State private var height: CGFloat = 440

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                HomeV2ScreenHeader(title: HomeV2PhotoCopy.photoTools, titleIdentifier: "home_v2_photo_tools") {
                    HomeV2HeaderIconButton(
                        systemImage: "xmark", label: HomeV2PhotoCopy.close, identifier: "home_v2_photo_tools_close",
                        action: onClose
                    )
                } trailing: {
                    Text(HomeV2PhotoCopy.count(photoCount))
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                        .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                        .lineLimit(1)
                        .padding(.trailing, HomeV2Tokens.Header.iconInset)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
                .padding(.vertical, HomeV2Tokens.Space.tight)

                ForEach(HomeV2PhotoTool.allCases, content: row)
            }
            .padding(.bottom, HomeV2Tokens.Space.compact)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { measured in
                height = measured
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .drawerHitTargets()
        .presentationDragIndicator(.hidden)
        .presentationBackground(HomeV2Tokens.Colors.elevated)
        .preferredColorScheme(.dark)
    }

    private func row(_ tool: HomeV2PhotoTool) -> some View {
        Button {
            onSelect(tool)
        } label: {
            HStack(spacing: HomeV2Tokens.Space.compact) {
                Image(systemName: tool.systemImage)
                    .font(.system(size: HomeV2Tokens.Header.glyph - 2, weight: .regular))
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                    .frame(width: HomeV2Tokens.Header.glyph)
                    .accessibilityHidden(true)
                Text(tool.title)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                Spacer(minLength: HomeV2Tokens.Space.tight)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .frame(minHeight: HomeV2PhotoLayout.toolRow)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home_v2_photo_tool_\(tool.identifier)")
    }
}
