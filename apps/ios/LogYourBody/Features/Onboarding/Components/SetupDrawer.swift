//
// SetupDrawer.swift
// LogYourBody
//
import SwiftUI

/// A small drawer over a setup screen: what happened in the title, what to do
/// under it, one wide button and an optional quiet choice.
struct SetupDrawer<Extra: View>: View {
    let title: String
    var detail: String?
    var reasons: [SetupReason] = []
    let main: SetupAction
    var quiet: SetupAction?
    @ViewBuilder let extra: () -> Extra
    @State private var height: CGFloat = 220

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                words
                if !reasons.isEmpty {
                    list
                }
                extra()
                HomeV2WideButton(title: main.title, action: main.action)
                    .accessibilityIdentifier(main.identifier)
                    .padding(.top, HomeV2Tokens.Space.compact)
                if let quiet {
                    SetupQuietButton(action: quiet)
                }
            }
            .padding(.horizontal, HomeV2Tokens.Space.compact)
            .padding(.top, HomeV2Tokens.Space.margin)
            .padding(.bottom, HomeV2Tokens.Space.tight)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { measured in
                height = measured
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.hidden)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("setup_drawer")
    }

    private var words: some View {
        VStack(spacing: HomeV2Tokens.Space.tight / 2) {
            Text(title)
                .font(HomeV2Tokens.Editor.display(size: HomeV2Tokens.TypeSize.sheetTitle, weight: .medium, relativeTo: .title2))
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, HomeV2Tokens.Space.row)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.compact) {
            ForEach(reasons) { reason in
                VStack(alignment: .leading, spacing: 2) {
                    Text(reason.title)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: .medium, relativeTo: .body)
                        .foregroundStyle(HomeV2Tokens.Colors.ink)
                    Text(reason.detail)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                        .foregroundStyle(HomeV2Tokens.Colors.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, HomeV2Tokens.Space.row)
        .padding(.top, HomeV2Tokens.Space.compact)
    }
}

extension SetupDrawer where Extra == EmptyView {
    init(
        title: String, detail: String? = nil, reasons: [SetupReason] = [],
        main: SetupAction, quiet: SetupAction? = nil
    ) {
        self.init(title: title, detail: detail, reasons: reasons, main: main, quiet: quiet) { EmptyView() }
    }
}

/// The drawer's one main action: 32 high, as wide as the drawer allows.
struct HomeV2WideButton: View {
    let title: String
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .scaledSystemFont(
                    size: HomeV2Tokens.TypeSize.body, weight: JovieTokens.actionLabelWeight, relativeTo: .subheadline
                )
                .foregroundStyle(HomeV2Tokens.Colors.ctaInk)
                .opacity(isBusy ? 0 : 1)
                .overlay {
                    if isBusy { ProgressView().tint(HomeV2Tokens.Colors.ctaInk) }
                }
                .padding(.horizontal, HomeV2Tokens.Space.compact)
                .frame(maxWidth: .infinity, minHeight: JovieTokens.actionControlHeight)
                .background(HomeV2Tokens.Colors.ctaFill, in: Capsule())
                .frame(minHeight: JovieTokens.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .padding(.horizontal, HomeV2Tokens.Space.row)
    }
}
