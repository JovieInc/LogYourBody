//
// HomeV2TodayComposerPrompt.swift
// LogYourBody
//
import SwiftUI

/// The line inside Today's composer for each `HomeV2TodayPrompt`.
struct HomeV2TodayComposerPrompt: View {
    let prompt: HomeV2TodayPrompt
    let clash: HomeV2TodayContent.Clash?
    var isBusy = false
    var onLogWeight: () -> Void = {}
    var onUndo: () -> Void = {}
    var onShareCard: () -> Void = {}
    var onRetry: () -> Void = {}
    var onConnectHealth: () -> Void = {}
    var onKeep: (String) -> Void = { _ in }
    var onAccept: (HomeV2OfferLine) -> Void = { _ in }
    var onDecline: (HomeV2OfferLine) -> Void = { _ in }

    var body: some View {
        switch prompt {
        case .none:
            EmptyView()
        case .nothingToday:
            HomeV2ComposerPrompt(
                text: HomeV2TodayCopy.nothingToday, identifier: "home_v2_checkin_ask", textIdentifier: "home_v2_checkin_ask_text"
            ) {
                HomeV2SmallButton(
                    title: HomeV2TodayCopy.logWeight, size: .inComposer, identifier: "home_v2_ask_log_weight", action: onLogWeight
                )
            }
        case .offer(let offer):
            HomeV2ComposerPrompt(
                text: offer.sentence, isQuiet: true, identifier: "home_v2_log_offer",
                textIdentifier: "home_v2_log_offer_text", emphasis: "\(offer.displayValue) \(offer.unit)"
            ) {
                EmptyView()
            }
        case .saved(let spoken):
            HomeV2ComposerPrompt(
                text: HomeV2TodayCopy.savedForToday, identifier: "home_v2_logged",
                textIdentifier: "home_v2_logged_sentence", spokenText: spoken
            ) {
                HomeV2SmallButton(
                    title: HomeV2TodayCopy.undo, style: .quiet, size: .inComposer, identifier: "home_v2_undo", action: onUndo
                )
            }
        case .savedPhoto(let photo):
            HomeV2SavedPhotoPrompt(photo: photo, isBusy: isBusy, onUndo: onUndo)
        case .failed(let offer):
            HomeV2ComposerPrompt(
                text: HomeV2TodayCopy.notSaved(offer),
                identifier: "home_v2_save_failed", textIdentifier: "home_v2_save_failed_text"
            ) {
                HomeV2SmallButton(
                    title: HomeV2TodayCopy.tryAgain, size: .inComposer, isEnabled: !isBusy,
                    identifier: "home_v2_retry_save", action: onRetry
                )
            }
        case .undoFailed:
            HomeV2ComposerPrompt(
                text: HomeV2TodayCopy.undoFailed, identifier: "home_v2_undo_failed", textIdentifier: "home_v2_undo_failed_text"
            ) {
                HomeV2SmallButton(
                    title: HomeV2TodayCopy.tryAgain, size: .inComposer, identifier: "home_v2_undo", action: onUndo
                )
            }
        case .shareCard(let title):
            HomeV2ShareCardPrompt(title: title, onShare: onShareCard)
        case .clash:
            if let clash {
                HomeV2TodayClashCard(clash: clash, isBusy: isBusy, onKeep: onKeep)
            }
        case .setUp(let line):
            HomeV2OfferPrompt(line: line, onAccept: onAccept, onDecline: onDecline)
        case .healthOff:
            HomeV2ComposerPrompt(
                text: HomeV2TodayCopy.healthOff, identifier: "home_v2_health_off_prompt", textIdentifier: "home_v2_health_off"
            ) {
                HomeV2SmallButton(
                    title: HomeV2TodayCopy.turnOn, size: .inComposer,
                    identifier: "home_v2_connect_health", action: onConnectHealth
                )
                .accessibilityLabel(HomeV2TodayCopy.turnOnHealth)
            }
        }
    }
}

/// The photo that was just saved, small, and a way to take it back.
struct HomeV2SavedPhotoPrompt: View {
    let photo: HomeV2SavedPhoto
    var isBusy = false
    let onUndo: () -> Void

    private static let size = CGSize(width: 28, height: 36)

    var body: some View {
        HomeV2ComposerPrompt(
            text: AddPhotoCopy.saved, identifier: "home_v2_photo_saved", textIdentifier: "home_v2_photo_saved_text"
        ) {
            if photo.canUndo {
                HomeV2SmallButton(
                    title: HomeV2TodayCopy.undo, size: .inComposer, isEnabled: !isBusy, identifier: "home_v2_undo",
                    action: onUndo
                )
            }
        }
        .padding(.leading, photo.url == nil ? 0 : Self.size.width - HomeV2Tokens.Space.tight / 2)
        .overlay(alignment: .leading) {
            if let url = photo.url {
                SubjectPlateView(urlString: url, size: Self.size)
                    .clipShape(RoundedRectangle(cornerRadius: HomeV2Tokens.thumbRadius, style: .continuous))
                    .padding(.leading, HomeV2Tokens.Space.compact)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// After a screenshot: one line and Share. Leaving it alone is the "no".
struct HomeV2ShareCardPrompt: View {
    let title: String
    let onShare: () -> Void

    var body: some View {
        HomeV2ComposerPrompt(
            text: HomeV2TodayCopy.makeCard(of: title), identifier: "home_v2_share_card_offer"
        ) {
            HomeV2SmallButton(
                title: HomeV2TodayCopy.share, size: .inComposer, identifier: "home_v2_share_card", action: onShare
            )
        }
    }
}

/// Two different weights for one time. Each shows its value and source with
/// its own Keep; Today never picks for the person.
struct HomeV2TodayClashCard: View {
    let clash: HomeV2TodayContent.Clash
    var isBusy = false
    let onKeep: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(clash.title)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, HomeV2Tokens.Space.compact)
                .padding(.bottom, HomeV2Tokens.Space.tight / 2)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("home_v2_clash_title")
            ForEach(clash.options) { option in
                optionRow(option)
            }
        }
        .padding(.leading, HomeV2Tokens.Space.inset)
        .padding(.trailing, HomeV2Tokens.Space.tight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_v2_clash")
    }

    /// One line per reading when it fits; at large text sizes the value, its
    /// source and Keep stack so nothing is cut off or drawn over.
    private func optionRow(_ option: HomeV2TodayContent.ClashOption) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: HomeV2Tokens.Space.row) {
                HStack(alignment: .firstTextBaseline, spacing: HomeV2Tokens.Space.row) {
                    value(option)
                    source(option)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: HomeV2Tokens.Space.tight)
                keepButton(option)
            }
            .frame(minHeight: HomeV2Tokens.rowHeight)
            VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight / 2) {
                VStack(alignment: .leading, spacing: 2) {
                    value(option)
                    source(option)
                }
                .accessibilityElement(children: .combine)
                keepButton(option)
            }
            .padding(.vertical, HomeV2Tokens.Space.tight)
        }
    }

    private func value(_ option: HomeV2TodayContent.ClashOption) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(option.value)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, weight: .semibold, relativeTo: .body)
                .monospacedDigit()
                .foregroundStyle(HomeV2Tokens.Colors.ink)
            Text(option.unit)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.tertiary)
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }

    private func source(_ option: HomeV2TodayContent.ClashOption) -> some View {
        Text(option.source)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
            .foregroundStyle(HomeV2Tokens.Colors.tertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func keepButton(_ option: HomeV2TodayContent.ClashOption) -> some View {
        HomeV2SmallButton(
            title: HomeV2TodayCopy.keep, size: .inComposer, isEnabled: !isBusy,
            identifier: "home_v2_clash_keep_\(option.id)"
        ) {
            onKeep(option.id)
        }
        .accessibilityLabel(HomeV2TodayCopy.keep(value: option.value, unit: option.unit, source: option.source))
    }
}
