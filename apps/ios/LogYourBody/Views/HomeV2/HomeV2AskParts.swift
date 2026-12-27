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

/// Earlier questions, the person's own, with search. Shown only when there
/// is at least one, or while searching.
struct HomeV2AskEarlier: View {
    let questions: [HomeV2AskEarlierPolicy.Question]
    let hasQuestions: Bool
    let isSearching: Bool
    @Binding var query: String
    let onSelect: (HomeV2AskEarlierPolicy.Question) -> Void
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasQuestions {
                HomeV2AskSectionTitle(text: HomeV2AskCopy.earlier)
                    .padding(.bottom, HomeV2Tokens.Space.tight)
            }
            if isSearching {
                searchField
            }
            if questions.isEmpty {
                Text(hasQuestions ? HomeV2AskCopy.noMatches : HomeV2AskCopy.noQuestions)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                    .frame(minHeight: JovieTokens.minimumHitTarget)
                    .accessibilityIdentifier("home_v2_ask_no_matches")
            }
            ForEach(questions) { question in
                Button {
                    onSelect(question)
                } label: {
                    Text(question.text)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                        .foregroundStyle(HomeV2Tokens.Colors.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home_v2_ask_earlier_question")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_v2_ask_earlier")
        .onAppear { if isSearching { isSearchFocused = true } }
        .onChange(of: isSearching) { _, searching in
            isSearchFocused = searching
            if !searching { query = "" }
        }
    }

    private var searchField: some View {
        HStack(spacing: HomeV2Tokens.Space.tight) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                .accessibilityHidden(true)
            TextField(HomeV2AskCopy.searchPrompt, text: $query)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .focused($isSearchFocused)
                .submitLabel(.search)
                .accessibilityIdentifier("home_v2_ask_search_field")
        }
        .padding(.horizontal, HomeV2Tokens.Space.row)
        .frame(minHeight: JovieTokens.minimumHitTarget)
        .background(HomeV2Tokens.Colors.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.bottom, HomeV2Tokens.Space.tight)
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
