//
// HomeV2Composer.swift
// LogYourBody
//
import SwiftUI

/// The composer: 52 high, `composer` fill, a "+" on the left and the mic or
/// send on the right. A prompt (the check-in ask, "Logs 181.0 lb for today",
/// "Saved for today") sits inside it, above the text line.
struct HomeV2Composer<Prompt: View>: View {
    @Binding var text: String
    let placeholder: String
    var focus: FocusState<Bool>.Binding
    var onPlus: (() -> Void)?
    var onMic: (() -> Void)?
    let onSubmit: () -> Void
    @ViewBuilder let prompt: () -> Prompt

    private var hasText: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            prompt()
            HStack(spacing: HomeV2Tokens.Space.row) {
                if let onPlus {
                    Button(action: onPlus) {
                        Image(systemName: "plus")
                            .font(.system(size: 18, weight: .regular))
                            .foregroundStyle(HomeV2Tokens.Colors.secondary)
                            .frame(width: JovieTokens.minimumHitTarget - 12, height: JovieTokens.minimumHitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(HomeV2PartsCopy.add)
                    .accessibilityIdentifier("home_v2_composer_plus")
                }
                TextField(
                    "",
                    text: $text,
                    prompt: Text(placeholder).foregroundStyle(HomeV2Tokens.Colors.tertiary),
                    axis: .vertical
                )
                .lineLimit(1...4)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .tint(HomeV2Tokens.Colors.ink)
                .focused(focus)
                .submitLabel(.send)
                .onSubmit { if hasText { onSubmit() } }
                .accessibilityLabel(placeholder)
                .accessibilityIdentifier("home_v2_composer_field")
                trailingControl
            }
            .padding(.leading, onPlus == nil ? HomeV2Tokens.Space.compact : HomeV2Tokens.Space.tight)
            .padding(.trailing, HomeV2Tokens.Space.tight)
            .frame(minHeight: HomeV2Tokens.Composer.height)
        }
        .background(
            HomeV2Tokens.Colors.composer,
            in: RoundedRectangle(cornerRadius: HomeV2Tokens.Composer.radius, style: .continuous)
        )
        .padding(.horizontal, HomeV2Tokens.Composer.sideInset)
    }

    @ViewBuilder private var trailingControl: some View {
        if hasText {
            Button(action: onSubmit) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(HomeV2Tokens.Colors.ctaInk)
                    .frame(width: HomeV2Tokens.Composer.buttonHeight, height: HomeV2Tokens.Composer.buttonHeight)
                    .background(HomeV2Tokens.Colors.ctaFill, in: Circle())
                    .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(HomeV2PartsCopy.send)
            .accessibilityIdentifier("home_v2_composer_send")
        } else if let onMic {
            Button(action: onMic) {
                Image(systemName: "mic")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                    .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(HomeV2PartsCopy.dictate)
            .accessibilityIdentifier("home_v2_composer_mic")
        }
    }
}

extension HomeV2Composer where Prompt == EmptyView {
    init(
        text: Binding<String>,
        placeholder: String,
        focus: FocusState<Bool>.Binding,
        onPlus: (() -> Void)? = nil,
        onMic: (() -> Void)? = nil,
        onSubmit: @escaping () -> Void
    ) {
        self.init(
            text: text, placeholder: placeholder, focus: focus,
            onPlus: onPlus, onMic: onMic, onSubmit: onSubmit, prompt: { EmptyView() }
        )
    }
}

/// One line inside the composer, above the text line: words on the left and,
/// when there is one, a small button on the right.
struct HomeV2ComposerPrompt<Action: View>: View {
    let text: String
    var isQuiet = false
    let identifier: String
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(spacing: HomeV2Tokens.Space.row) {
            Text(text)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                .foregroundStyle(isQuiet ? HomeV2Tokens.Colors.secondary : HomeV2Tokens.Colors.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            action()
        }
        .padding(.leading, HomeV2Tokens.Space.inset)
        .padding(.trailing, HomeV2Tokens.Space.tight)
        .frame(minHeight: HomeV2Tokens.Composer.height)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}

enum HomeV2PartsCopy {
    static let profileAndSettings = "Profile and settings"
    static let add = "Add"
    static let send = "Send"
    static let dictate = "Dictate"
}
