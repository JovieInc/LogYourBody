//
// HomeV2AskParts.swift
// LogYourBody
//
import SwiftUI

/// The top of Ask (LYB-433): the next training session, when there is a
/// program, with Start.
struct HomeV2AskNextSession: View {
    let title: String
    let detail: String
    let onStart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight) {
            HomeV2AskSectionTitle(text: HomeV2AskCopy.nextSession)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: HomeV2Tokens.Space.row) {
                    words
                    Spacer(minLength: HomeV2Tokens.Space.tight)
                    start
                }
                VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight) {
                    words
                    start
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_v2_ask_next_session")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: .medium, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var start: some View {
        HomeV2SmallButton(
            title: HomeV2AskCopy.start, size: .inComposer, identifier: "home_v2_ask_start_session", action: onStart
        )
        .accessibilityLabel("\(HomeV2AskCopy.start) \(title)")
    }
}

/// Earlier questions, the person's own, each with the day it was asked.
struct HomeV2AskEarlier: View {
    let questions: [HomeV2AskEarlierPolicy.Question]
    let onSelect: (HomeV2AskEarlierPolicy.Question) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HomeV2AskSectionTitle(text: HomeV2AskCopy.earlier)
                .padding(.bottom, HomeV2Tokens.Space.tight)
            ForEach(questions) { question in
                HomeV2AskQuestionRow(question: question) { onSelect(question) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_v2_ask_earlier")
    }
}

/// A section name at the top of Ask: 14 in third gray.
struct HomeV2AskSectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
            .foregroundStyle(HomeV2Tokens.Colors.tertiary)
            .accessibilityAddTraits(.isHeader)
    }
}
