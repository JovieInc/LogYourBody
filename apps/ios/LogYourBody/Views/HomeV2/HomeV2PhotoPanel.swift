//
// HomeV2PhotoPanel.swift
// LogYourBody
//
import SwiftUI

/// A few settings in place of the controls: for the timelapse and the camera.
struct HomeV2PhotoPanel<Rows: View>: View {
    @ViewBuilder let rows: () -> Rows

    var body: some View {
        VStack(spacing: 0, content: rows)
            .padding(.vertical, HomeV2Tokens.Space.tight)
            .background(
                HomeV2Tokens.Colors.composer,
                in: RoundedRectangle(cornerRadius: HomeV2PhotoLayout.panelRadius, style: .continuous)
            )
            .padding(.horizontal, HomeV2Tokens.Space.compact)
            .accessibilityElement(children: .contain)
    }
}

/// A name, then a handful of short choices beside it, or under it when the
/// text is large.
struct HomeV2PanelChoice<Value: Hashable>: View {
    let title: String
    let options: [Value]
    @Binding var selection: Value
    let label: (Value) -> String
    let identifier: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: HomeV2Tokens.Space.tight) {
                name
                Spacer(minLength: HomeV2Tokens.Space.tight)
                choices
            }
            VStack(alignment: .leading, spacing: 0) {
                name
                choices
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, HomeV2Tokens.Space.margin)
        .padding(.trailing, HomeV2Tokens.Space.compact)
        .frame(minHeight: HomeV2Tokens.rowHeight)
    }

    private var name: some View {
        Text(title)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: .medium, relativeTo: .subheadline)
            .foregroundStyle(HomeV2Tokens.Colors.ink)
    }

    private var choices: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    selection = option
                    HapticManager.shared.selection()
                } label: {
                    Text(label(option))
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, weight: .medium, relativeTo: .footnote)
                        .foregroundStyle(isSelected ? HomeV2Tokens.Colors.ink : HomeV2Tokens.Colors.tertiary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, HomeV2Tokens.Space.row)
                        .frame(minWidth: 46, minHeight: JovieTokens.actionControlHeight)
                        .background(isSelected ? HomeV2Tokens.Colors.floating : .clear, in: Capsule())
                        .jovieTouchTarget()
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("\(identifier)_\(label(option))")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

struct HomeV2PanelSwitch: View {
    let title: String
    @Binding var isOn: Bool
    let identifier: String
    var inset = HomeV2Tokens.Space.margin

    var body: some View {
        HStack(spacing: HomeV2Tokens.Space.row) {
            Text(title)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: .medium, relativeTo: .subheadline)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            HomeV2Switch(isOn: $isOn, label: title, identifier: identifier)
        }
        .padding(.horizontal, inset)
        .frame(minHeight: HomeV2Tokens.rowHeight)
    }
}
