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
    var plusIdentifier = "home_v2_composer_plus"
    var plusLabel = HomeV2PartsCopy.add
    /// Today's composer opens Ask instead of taking text (LYB-433).
    var onOpen: (() -> Void)?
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
                    .accessibilityLabel(plusLabel)
                    .accessibilityIdentifier(plusIdentifier)
                }
                if let onOpen {
                    Button(action: onOpen) {
                        placeholderText
                            .padding(.vertical, HomeV2Tokens.Space.tight / 2)
                            .frame(maxWidth: .infinity, minHeight: JovieTokens.minimumHitTarget, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(placeholder)
                    .accessibilityHint(HomeV2PartsCopy.opensAsk)
                    .accessibilityIdentifier("home_v2_composer_field")
                } else {
                    field
                }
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

    private var placeholderText: some View {
        Text(placeholder)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
            .foregroundStyle(HomeV2Tokens.Colors.tertiary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var field: some View {
        ZStack(alignment: .topLeading) {
            // The field's own prompt stays one line, so the drawn one wraps at large text sizes.
            if text.isEmpty {
                placeholderText
                    .contentShape(Rectangle())
                    .onTapGesture { focus.wrappedValue = true }
                    .accessibilityHidden(true)
            }
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(.clear), axis: .vertical)
                .lineLimit(1...4)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .tint(HomeV2Tokens.Colors.ink)
                .focused(focus)
                .submitLabel(.send)
                .onSubmit { if hasText { onSubmit() } }
                .accessibilityLabel(placeholder)
                .accessibilityIdentifier("home_v2_composer_field")
        }
        .padding(.vertical, HomeV2Tokens.Space.tight / 2)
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
    /// Identifies the words alone, for a test or a receipt read back.
    var textIdentifier: String?
    /// What VoiceOver reads when it differs from the words ("Logged 181.0 lb for today").
    var spokenText: String?
    /// The part of the words drawn in ink on a quiet line, such as the typed value.
    var emphasis: String?
    @ViewBuilder let action: () -> Action

    /// Words and button share a line when they fit; otherwise the button moves
    /// under the words, leading-aligned, so neither is ever cut off.
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: HomeV2Tokens.Space.row) {
                words
                action()
            }
            VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight / 2) {
                words
                action()
            }
            .padding(.vertical, HomeV2Tokens.Space.tight)
        }
        .padding(.leading, HomeV2Tokens.Space.inset)
        .padding(.trailing, HomeV2Tokens.Space.tight)
        .frame(minHeight: HomeV2Tokens.Composer.height)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}

extension HomeV2ComposerPrompt {
    private var words: some View {
        label
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
            .foregroundStyle(isQuiet ? HomeV2Tokens.Colors.secondary : HomeV2Tokens.Colors.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(spokenText ?? text)
            .accessibilityIdentifier(textIdentifier ?? identifier + "_text")
    }

    private var label: Text {
        guard let emphasis, let range = text.range(of: emphasis) else { return Text(text) }
        let before = String(text[..<range.lowerBound])
        let after = String(text[range.upperBound...])
        return Text("\(before)\(Text(emphasis).foregroundStyle(HomeV2Tokens.Colors.ink))\(after)")
    }
}

enum HomeV2PartsCopy {
    static let profileAndSettings = "Profile and settings"
    static let add = "Add"
    static let send = "Send"
    static let dictate = "Dictate"
    static let opensAsk = "Opens Ask"
}
