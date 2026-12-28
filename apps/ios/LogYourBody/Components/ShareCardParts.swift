//
// ShareCardParts.swift
// LogYourBody
//
import SwiftUI

/// What to say when a card didn't make it out, and the one press that fixes it.
struct ShareCardProblem: Equatable {
    enum Fix: Equatable {
        case openSettings
        case tryAgain
        case shareInstead
        case dismiss
    }

    let title: String
    let detail: String
    let fix: Fix

    init(_ failure: BodyScoreShareFailure) {
        switch failure {
        case .photosDenied:
            (title, detail, fix) = (
                Self.notSaved, "Let LogYourBody add to Photos in Settings, then save it again.", .openSettings
            )
        case .photosRestricted:
            (title, detail, fix) = (Self.notSaved, "This iPhone keeps apps out of Photos. Share it instead.", .shareInstead)
        case .photosWrite:
            (title, detail, fix) = (Self.notSaved, "Free up some space on this iPhone, then save it again.", .tryAgain)
        case .render, .file:
            (title, detail, fix) = (
                "Your card isn’t ready", "Free up some space on this iPhone, then try again.", .tryAgain
            )
        case .systemShare:
            (title, detail, fix) = (
                "The card wasn’t shared", "Try again, or save it to Photos and send it from there.", .tryAgain
            )
        case .sessionLimit:
            (title, detail, fix) = ("That’s a lot of cards", "Close this and open it again to save more.", .dismiss)
        }
    }

    private static let notSaved = "The card wasn’t saved"

    var button: String {
        switch fix {
        case .openSettings: "Open Settings"
        case .tryAgain: "Try again"
        case .shareInstead: "Share it"
        case .dismiss: "Got it"
        }
    }
}

struct ShareCardProblemDrawer: View {
    let problem: ShareCardProblem
    let onFix: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        SetupDrawer(
            title: problem.title, detail: problem.detail,
            main: SetupAction(title: problem.button, identifier: "share_card_problem_fix", action: onFix),
            quiet: problem.fix == .dismiss ? nil
                : SetupAction(title: "Not now", identifier: "share_card_problem_dismiss", action: onDismiss)
        )
    }
}

/// A plain title between the x and nothing, so the card is the first thing seen.
struct ShareCardHeader: View {
    let subject: String
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Text("Share")
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, weight: .medium, relativeTo: .headline)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .accessibilityLabel("Share \(subject)")
                .accessibilityAddTraits(.isHeader)
            HomeV2HeaderIconButton(
                systemImage: "xmark", label: "Close share sheet", identifier: "body_score_share_close_button", action: onClose
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, HomeV2Tokens.Space.inset - HomeV2Tokens.Header.iconInset)
        }
        .frame(minHeight: HomeV2Tokens.Header.height)
    }
}

/// The card's shape, as a row that opens its three choices.
struct ShareCardShapeRow: View {
    @Binding var aspect: BodyScoreShareAspect

    var body: some View {
        Menu {
            Picker("Shape", selection: $aspect) {
                ForEach(BodyScoreShareAspect.allCases) { Text($0.shapeName).tag($0) }
            }
        } label: {
            HStack(spacing: HomeV2Tokens.Space.row) {
                Text("Shape").foregroundStyle(HomeV2Tokens.Colors.ink)
                Spacer(minLength: HomeV2Tokens.Space.tight)
                Text(aspect.shapeName).foregroundStyle(HomeV2Tokens.Colors.secondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                    .accessibilityHidden(true)
            }
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .frame(minHeight: HomeV2Tokens.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Shape")
        .accessibilityValue(aspect.shapeName)
        .accessibilityIdentifier("share_card_shape")
    }
}

extension BodyScoreShareAspect {
    var shapeName: String {
        switch self {
        case .square: "Square"
        case .portrait: "Portrait"
        case .story: "Story"
        }
    }
}

/// Save on the left, Share on the right. Saving leaves a receipt where Save was.
struct ShareCardActions: View {
    let state: BodyScoreShareState
    let isBusy: Bool
    let wasSaved: Bool
    let includes: String
    let onSave: () -> Void
    let onShare: () -> Void

    private var isDone: Bool { state == .succeeded }

    var body: some View {
        HStack(spacing: HomeV2Tokens.Space.row) {
            if isDone, wasSaved {
                Label("Saved to Photos", systemImage: "checkmark")
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .frame(minHeight: JovieTokens.minimumHitTarget)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("body_score_share_export_status")
            } else if !isBusy {
                HomeV2SmallButton(
                    title: "Save", style: .quiet, identifier: "body_score_share_save_button", action: onSave
                )
                .accessibilityHint("Saves a card with \(includes) to Photos")
            }
            Spacer(minLength: 0)
            HomeV2SmallButton(
                title: isBusy ? "Making your card" : isDone ? "Share again" : "Share",
                isBusy: isBusy, isEnabled: !isBusy, identifier: "body_score_share_system_button", action: onShare
            )
            .accessibilityHint("Shares a card with \(includes)")
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .frame(minHeight: HomeV2Tokens.rowHeight)
    }
}
