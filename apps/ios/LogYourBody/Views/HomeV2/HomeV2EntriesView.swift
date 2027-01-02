//
// HomeV2EntriesView.swift
// LogYourBody
//
import SwiftUI

/// Every logged day, one month after another, newest first. A row opens its day.
struct HomeV2EntriesView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let sections: [HomeV2EntriesSection]
    let onSelect: (HomeV2EntriesRow) -> Void
    let onLog: () -> Void
    let onBack: () -> Void
    var now = Date()

    private enum Layout {
        static let row: CGFloat = 56
        static let bodyFat: CGFloat = 60
        static let monthTop: CGFloat = 28
    }

    var body: some View {
        VStack(spacing: 0) {
            HomeV2ScreenHeader(title: HomeV2ContextCopy.entries, titleIdentifier: "home_v2_entries") {
                HomeV2HeaderIconButton(
                    systemImage: "arrow.left", label: HomeV2YouPageCopy.back, identifier: "home_v2_entries_back", action: onBack
                )
            } trailing: {
                EmptyView()
            }
            if sections.isEmpty {
                firstDay
            } else {
                list
            }
        }
        .readerWidth()
        .background {
            if sections.isEmpty {
                HomeV2RoomBackdrop(image: "QuietWindow")
            } else {
                HomeV2Tokens.Colors.canvas.ignoresSafeArea()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
    }

    private var firstDay: some View {
        VStack(spacing: 0) {
            Spacer(minLength: HomeV2Tokens.Space.margin)
            SetupHeadline(title: HomeV2ContextCopy.firstDay, size: SetupLayout.startHeadlineSize)
                .padding(.horizontal, SetupLayout.headlineInset)
                .padding(.bottom, SetupLayout.headlineBottom)
                .accessibilityIdentifier("home_v2_entries_empty")
            HomeV2YouFooter(
                main: SetupAction(title: HomeV2ContextCopy.logNumber, identifier: "home_v2_entries_log", action: onLog)
            )
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(sections) { section in
                    month(section)
                    ForEach(section.rows) { row in
                        entry(row)
                    }
                }
            }
            .padding(.bottom, HomeV2Tokens.Space.margin)
        }
    }

    private func month(_ section: HomeV2EntriesSection) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: HomeV2Tokens.Space.tight) {
            Text(section.title)
                .font(HomeV2Tokens.Editor.display(size: HomeV2Tokens.TypeSize.sheetTitle, weight: .medium, relativeTo: .title2))
                .kerning(-0.4)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: HomeV2Tokens.Space.tight)
            if let delta = section.delta {
                Text(delta)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.tertiary)
            }
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .padding(.top, section.id == sections.first?.id ? HomeV2Tokens.Space.compact : Layout.monthTop)
        .padding(.bottom, HomeV2Tokens.Space.tight)
    }

    private func entry(_ row: HomeV2EntriesRow) -> some View {
        Button {
            onSelect(row)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: HomeV2Tokens.Space.row) {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 2) {
                            weight(row)
                            bodyFat(row)
                        }
                        Spacer(minLength: HomeV2Tokens.Space.tight)
                    } else {
                        weight(row)
                        Spacer(minLength: HomeV2Tokens.Space.tight)
                        thumbnail(row)
                        bodyFat(row)
                            .frame(minWidth: Layout.bodyFat, alignment: .trailing)
                    }
                    HomeV2DateTile(
                        date: row.date,
                        style: Calendar.current.isDate(row.date, inSameDayAs: now) ? .highlighted : .quiet
                    )
                }
                .frame(minHeight: Layout.row)
                if let review = row.review {
                    Text(review)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                        .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, HomeV2Tokens.Space.tight)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(row.spoken)
        .accessibilityHint("Opens this day")
        .accessibilityIdentifier("home_v2_entries_row")
    }

    @ViewBuilder private func weight(_ row: HomeV2EntriesRow) -> some View {
        if row.hasWeight {
            HomeV2NumberWithUnit(text: row.valueText)
        } else {
            Text(HomeV2ContextCopy.noWeight)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.tertiary)
        }
    }

    @ViewBuilder private func bodyFat(_ row: HomeV2EntriesRow) -> some View {
        if let bodyFat = row.bodyFatText {
            Text(bodyFat)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                .monospacedDigit()
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder private func thumbnail(_ row: HomeV2EntriesRow) -> some View {
        if let photoURL = row.photoURL {
            SubjectPlateView(urlString: photoURL, size: HomeV2Tokens.thumbSize)
                .clipShape(RoundedRectangle(cornerRadius: HomeV2Tokens.thumbRadius, style: .continuous))
        }
    }
}

/// "182.5 lb" as one piece of text, with the unit in third gray.
struct HomeV2NumberWithUnit: View {
    let text: String

    var body: some View {
        let split = text.lastIndex(of: " ") ?? text.endIndex
        let number = Text(text[..<split]).fontWeight(.semibold)
        let unit = Text(text[split...]).foregroundStyle(HomeV2Tokens.Colors.tertiary)
        Text("\(number)\(unit)")
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
            .monospacedDigit()
            .foregroundStyle(HomeV2Tokens.Colors.ink)
            .lineLimit(1)
    }
}
