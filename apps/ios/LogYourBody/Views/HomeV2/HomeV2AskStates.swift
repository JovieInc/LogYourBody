//
// HomeV2AskStates.swift
// LogYourBody
//
import SwiftUI

extension HomeV2AskCopy {
    static let microphoneOff = "The microphone is off"
    static let speechOff = "Speech recognition is off"
    static let listening = "Listening"
    static let tooLong = "Keep it under 2,000 characters"
    static let notLoaded = "Your chat didn’t load"
    static let noAnswer = "No answer came back"
    static let stopped = "Answer stopped"
    static let notSent = "That question didn’t send"
    static let checkAgain = "Check again"
    static let signIn = "Sign in"
    static let deleteAsk = "Delete this chat?"
    static let deleteDetail = "Your numbers and photos stay."
    static let keepIt = "Keep it"
    static let notDeleted = "The chat is still here"
    static let notDeletedDetail = "Check your connection, then delete it again."
    static let needsConnection = "Ask needs\na connection"
    static let loggingWorks = "Logging still works."
    static let notAsked = "You haven’t asked about that"
    static let nothingAsked = "You haven’t asked anything yet"
    static let clear = "Clear"

    static func askAbout(_ query: String) -> String { "Ask about \(query)" }
}

/// The one thing to press beside a line about what went wrong.
enum HomeV2AskRecovery: Equatable {
    case retry
    case reload
    case checkAgain
    case signIn
    case openSettings

    static func next(
        hasFailedTurn: Bool, access: ChatHistoryAccess, presentation: ChatRecoveryPresentation
    ) -> HomeV2AskRecovery? {
        if hasFailedTurn { return .retry }
        if access == .reloadRequired { return presentation.kind == .pending ? .checkAgain : .reload }
        switch presentation.message {
        case ChatServiceError.authenticationExpired.errorDescription: return .signIn
        case HomeV2AskCopy.microphoneOff, HomeV2AskCopy.speechOff: return .openSettings
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .retry, .reload: HomeV2TodayCopy.tryAgain
        case .checkAgain: HomeV2AskCopy.checkAgain
        case .signIn: HomeV2AskCopy.signIn
        case .openSettings: HomeV2TodayCopy.turnOn
        }
    }

    var identifier: String {
        switch self {
        case .retry: "chat_retry_button"
        case .reload, .checkAgain: "chat_reload_button"
        case .signIn: "chat_sign_in_button"
        case .openSettings: "chat_settings_button"
        }
    }
}

extension VoiceCaptureError {
    /// Short enough to sit in the composer beside Turn on.
    var askMessage: String {
        switch self {
        case .microphoneDenied: HomeV2AskCopy.microphoneOff
        case .speechDenied: HomeV2AskCopy.speechOff
        default: localizedDescription
        }
    }
}

/// What the plus offers: the composer grows upward and the words typed so far stay put.
struct HomeV2LoggingMenu<Frames: ViewModifier>: View {
    let highlighted: ComposerLoggingMode?
    let frames: (ComposerLoggingMode) -> Frames
    let onSelect: (ComposerLoggingMode) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(ComposerLoggingMode.allCases) { mode in
                Button {
                    onSelect(mode)
                } label: {
                    HStack(spacing: HomeV2Tokens.Space.compact) {
                        Image(systemName: mode.systemImage)
                            .font(.system(size: 17, weight: .regular))
                            .foregroundStyle(HomeV2Tokens.Colors.secondary)
                            .frame(width: HomeV2Tokens.Space.margin)
                        Text(mode.title)
                            .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                            .foregroundStyle(HomeV2Tokens.Colors.ink)
                    }
                    .padding(.horizontal, HomeV2Tokens.Space.compact)
                    .frame(maxWidth: .infinity, minHeight: HomeV2LoggingMenuLayout.rowHeight, alignment: .leading)
                    .background(
                        highlighted == mode ? HomeV2Tokens.Colors.floating : .clear,
                        in: RoundedRectangle(cornerRadius: HomeV2Tokens.Composer.radius, style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .modifier(frames(mode))
                .accessibilityLabel("Log \(mode.title)")
                .accessibilityIdentifier(mode.accessibilityIdentifier)
            }
        }
        .padding(.top, HomeV2Tokens.Space.tight / 2)
    }
}

enum HomeV2LoggingMenuLayout {
    static let rowHeight: CGFloat = 46
}

extension ComposerLoggingMode {
    var systemImage: String {
        switch self {
        case .weight: "scalemass"
        case .bodyFat: "percent"
        case .photo: "camera"
        }
    }
}

/// Talking: the words as they are heard, the sound, and one button to stop.
struct HomeV2VoiceRow: View {
    let words: String
    let level: Double
    var isFinishing = false
    let onStop: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight) {
            Text(words.isEmpty ? HomeV2AskCopy.listening : words)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                .foregroundStyle(words.isEmpty ? HomeV2Tokens.Colors.tertiary : HomeV2Tokens.Colors.ink)
                .lineLimit(4)
                .truncationMode(.head)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("chat_voice_words")
            HStack(spacing: HomeV2Tokens.Space.row) {
                HomeV2VoiceWave(level: level)
                Button(action: onStop) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(HomeV2Tokens.Colors.ctaInk)
                        .frame(width: HomeV2Tokens.Composer.buttonHeight, height: HomeV2Tokens.Composer.buttonHeight)
                        .background(HomeV2Tokens.Colors.ctaFill, in: Circle())
                        .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isFinishing)
                .opacity(isFinishing ? 0.4 : 1)
                .accessibilityLabel("Stop Talk recording")
                .accessibilityIdentifier("chat_voice_button")
            }
        }
        .padding(.leading, HomeV2Tokens.Space.inset)
        .padding(.trailing, HomeV2Tokens.Space.tight)
        .padding(.top, HomeV2Tokens.Space.compact)
        .padding(.bottom, HomeV2Tokens.Space.tight / 2)
    }
}

/// The last second or so of sound, newest at the right.
private struct HomeV2VoiceWave: View {
    let level: Double
    @State private var levels = [Double](repeating: 0, count: 40)

    var body: some View {
        HStack(spacing: HomeV2Tokens.Space.tight / 2) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule()
                    .fill(HomeV2Tokens.Colors.ink.opacity(0.35 + 0.65 * Double(index) / Double(levels.count)))
                    .frame(width: 2, height: 4 + 22 * min(max(levels[index], 0), 1))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        .clipped()
        .onChange(of: level) { _, newest in
            levels.removeFirst()
            levels.append(newest)
        }
        .accessibilityHidden(true)
    }
}

/// The shape of a question and its answer while either is on its way.
struct HomeV2AskLoading: View {
    var showsQuestion = false

    var body: some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.row) {
            if showsQuestion {
                Capsule()
                    .fill(HomeV2Tokens.Colors.card)
                    .frame(width: 204, height: 38)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.bottom, HomeV2Tokens.Space.margin)
            }
            ForEach(Array([0.94, 0.86, 0.9, 0.62].enumerated()), id: \.offset) { index, share in
                Capsule()
                    .fill(HomeV2Tokens.Colors.elevated)
                    .frame(height: 10)
                    .containerRelativeFrame(.horizontal, alignment: .leading) { width, _ in
                        max(width - HomeV2Tokens.Space.inset * 2, 0) * share
                    }
                    .opacity(1 - Double(index) * 0.24)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
    }
}

/// Offline with nothing to read yet: what Ask needs, and what still works.
struct HomeV2AskOffline: View {
    var body: some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.row) {
            Text(HomeV2AskCopy.needsConnection)
                .font(HomeV2Tokens.Editor.display(
                    size: HomeV2TodayLayout.brandNewTitle, weight: .medium, relativeTo: .largeTitle))
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .accessibilityAddTraits(.isHeader)
            Text(HomeV2AskCopy.loggingWorks)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .padding(.bottom, HomeV2Tokens.Space.margin)
        .accessibilityIdentifier("home_v2_ask_offline")
    }
}

/// Deleting the chat, and what to do when it wouldn't go.
enum HomeV2DeleteChat: String, Identifiable {
    case ask
    case failed

    var id: String { rawValue }
}

struct HomeV2DeleteChatDrawer: View {
    let state: HomeV2DeleteChat
    let onDelete: () -> Void
    let onKeep: () -> Void

    var body: some View {
        SetupDrawer(
            title: state == .ask ? HomeV2AskCopy.deleteAsk : HomeV2AskCopy.notDeleted,
            detail: state == .ask ? HomeV2AskCopy.deleteDetail : HomeV2AskCopy.notDeletedDetail,
            main: SetupAction(
                title: state == .ask ? HomeV2AskCopy.deleteChat : HomeV2TodayCopy.tryAgain,
                identifier: "home_v2_ask_delete_confirm", action: onDelete
            ),
            quiet: SetupAction(title: HomeV2AskCopy.keepIt, identifier: "home_v2_ask_delete_keep", action: onKeep)
        )
    }
}

/// Search over the person's own earlier questions, on a page of its own.
struct HomeV2AskSearch: View {
    let questions: [HomeV2AskEarlierPolicy.Question]
    let hasQuestions: Bool
    @Binding var query: String
    let onBack: () -> Void
    let onSelect: (HomeV2AskEarlierPolicy.Question) -> Void
    let onAsk: (String) -> Void
    @FocusState private var isFocused: Bool

    private var words: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            header
            if questions.isEmpty {
                nothing
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(questions) { question in
                            HomeV2AskQuestionRow(question: question, match: words) { onSelect(question) }
                        }
                    }
                    .padding(.horizontal, HomeV2Tokens.Space.inset)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(HomeV2Tokens.Colors.canvas.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_v2_ask_search_page")
        .onAppear { isFocused = true }
    }

    private var header: some View {
        HStack(spacing: HomeV2Tokens.Space.tight) {
            HomeV2HeaderIconButton(
                systemImage: "arrow.left", label: HomeV2AskCopy.back, identifier: "home_v2_ask_search_back", action: onBack
            )
            HStack(spacing: 0) {
                TextField(HomeV2AskCopy.searchPrompt, text: $query)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .tint(HomeV2Tokens.Colors.ink)
                    .focused($isFocused)
                    .submitLabel(.search)
                    .accessibilityIdentifier("home_v2_ask_search_field")
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(HomeV2Tokens.Colors.secondary)
                            .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(HomeV2AskCopy.clear)
                }
            }
            .padding(.leading, HomeV2Tokens.Space.compact)
            .frame(minHeight: JovieTokens.minimumHitTarget)
            .background(HomeV2Tokens.Colors.composer, in: Capsule())
        }
        .frame(minHeight: HomeV2Tokens.Header.height)
        .padding(.leading, HomeV2Tokens.Space.inset - HomeV2Tokens.Header.iconInset)
        .padding(.trailing, HomeV2Tokens.Space.inset)
    }

    private var nothing: some View {
        VStack(spacing: HomeV2Tokens.Space.tight) {
            SetupWords(title: hasQuestions ? HomeV2AskCopy.notAsked : HomeV2AskCopy.nothingAsked)
                .accessibilityIdentifier("home_v2_ask_no_matches")
            if !words.isEmpty {
                HomeV2SmallButton(title: HomeV2AskCopy.askAbout(words), identifier: "home_v2_ask_about") { onAsk(words) }
            }
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .padding(.top, HomeV2TodayLayout.searchEmptyTop)
    }
}

/// One earlier question and the day it was asked. While searching, the part that matches stands out.
struct HomeV2AskQuestionRow: View {
    let question: HomeV2AskEarlierPolicy.Question
    var match = ""
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: HomeV2Tokens.Space.row) {
                Text(HomeV2AskQuestionText.styled(question.text, match: match))
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let date = question.date {
                    HomeV2DateTile(date: date, style: Calendar.current.isDateInToday(date) ? .highlighted : .quiet)
                }
            }
            .frame(minHeight: HomeV2Tokens.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home_v2_ask_earlier_question")
    }
}

enum HomeV2AskQuestionText {
    static func styled(_ text: String, match: String) -> AttributedString {
        var styled = AttributedString(text)
        styled.foregroundColor = match.isEmpty ? HomeV2Tokens.Colors.ink : HomeV2Tokens.Colors.secondary
        guard !match.isEmpty, let found = text.range(of: match, options: [.caseInsensitive, .diacriticInsensitive]),
              let range = Range(found, in: styled) else { return styled }
        styled[range].foregroundColor = HomeV2Tokens.Colors.ink
        styled[range].inlinePresentationIntent = .stronglyEmphasized
        return styled
    }
}
