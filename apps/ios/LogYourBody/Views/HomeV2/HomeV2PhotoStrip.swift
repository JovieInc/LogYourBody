//
// HomeV2PhotoStrip.swift
// LogYourBody
//
import SwiftUI

/// Every photo in a row under the one being looked at. A tap or a sideways
/// drag picks another; an up or down drag stays with the page.
struct HomeV2PhotoStrip: View {
    let photoURLs: [String?]
    let dates: [Date]
    let selected: Int
    let onSelect: (Int) -> Void
    @Environment(\.layoutDirection) private var layoutDirection

    private var isRTL: Bool { layoutDirection == .rightToLeft }

    var body: some View {
        GeometryReader { geometry in
            if let layout = HomeV2FilmstripPolicy.Layout(count: photoURLs.count, width: geometry.size.width) {
                let others = layout.indices.filter { $0 != selected }
                ZStack {
                    ForEach(others, id: \.self) { index in
                        thumb(at: index)
                            .position(
                                x: layout.center(for: index, rightToLeft: isRTL) + nudge(index),
                                y: geometry.size.height / 2
                            )
                    }
                    if photoURLs.indices.contains(selected) {
                        thumb(at: selected)
                            .position(x: layout.center(for: selected, rightToLeft: isRTL), y: geometry.size.height / 2)
                    }
                }
                .contentShape(Rectangle())
                .gesture(HomeV2HorizontalPhotoScrub { position in select(at: position, in: layout) })
                .simultaneousGesture(
                    SpatialTapGesture().onEnded { value in select(at: value.location.x, in: layout) }
                )
            }
        }
        .frame(height: HomeV2PhotoLayout.stripCell.height)
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HomeV2PhotoCopy.photos)
        .accessibilityValue(dates.indices.contains(selected) ? HomeV2PhotoDate.text(dates[selected]) : "")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if selected + 1 < photoURLs.count { onSelect(selected + 1) }
            case .decrement: if selected > 0 { onSelect(selected - 1) }
            @unknown default: break
            }
        }
        .accessibilityIdentifier("home_v2_photo_strip")
        .task(id: adjacentURLs) {
            for url in adjacentURLs {
                guard !Task.isCancelled else { return }
                _ = await ImageCacheService.shared.loadThumbnail(from: url)
            }
        }
    }

    private func select(at position: CGFloat, in layout: HomeV2FilmstripPolicy.Layout) {
        guard let index = layout.index(at: position, rightToLeft: isRTL), index != selected else { return }
        onSelect(index)
        HapticManager.shared.selection()
    }

    /// The chosen photo is wider, so the ones beside it make room.
    private func nudge(_ index: Int) -> CGFloat {
        let room = (HomeV2PhotoLayout.stripSelectedWidth - HomeV2PhotoLayout.stripCell.width) / 2
        return (index < selected) == isRTL ? room : -room
    }

    private var adjacentURLs: [String] {
        guard photoURLs.indices.contains(selected) else { return [] }
        return (max(0, selected - 1)...min(photoURLs.count - 1, selected + 1))
            .compactMap { photoURLs[$0] }.filter { !$0.isEmpty }
    }

    private func thumb(at index: Int) -> some View {
        CachedAsyncImage(urlString: photoURLs[index], usesThumbnail: true) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            HomeV2Tokens.Colors.composer
        }
        .id(thumbIdentity(at: index))
        .frame(
            width: index == selected ? HomeV2PhotoLayout.stripSelectedWidth : HomeV2PhotoLayout.stripCell.width,
            height: HomeV2PhotoLayout.stripCell.height
        )
        .clipShape(RoundedRectangle(cornerRadius: HomeV2PhotoLayout.stripRadius, style: .continuous))
        .opacity(index == selected ? 1 : HomeV2PhotoLayout.stripQuiet)
    }

    /// Index plus URL, so days that share or lack a photo do not collapse into one view.
    private func thumbIdentity(at index: Int) -> String {
        "\(index)|\(photoURLs[index] ?? "")"
    }
}

/// The day's numbers under its photo. A number that wasn't logged is left out.
struct HomeV2PhotoNumbers: View {
    struct Item: Identifiable {
        let id: String
        let title: String
        let value: String
    }

    let items: [Item]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: HomeV2Tokens.Space.compact) {
                ForEach(items) { item in
                    cell(item).fixedSize()
                    if item.id != items.last?.id { Spacer(minLength: 0) }
                }
            }
            VStack(alignment: .leading, spacing: HomeV2Tokens.Space.row) {
                ForEach(items) { item in cell(item) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
    }

    private func cell(_ item: Item) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                .foregroundStyle(HomeV2Tokens.Colors.tertiary)
            Text(item.value)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, weight: .semibold, relativeTo: .body)
                .monospacedDigit()
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .accessibilityIdentifier("home_v2_viewer_\(item.id)")
        }
    }
}

/// Where a photo should be: what happened and the one press that fixes it.
struct HomeV2PhotoDidNotLoad: View {
    let action: () -> Void

    var body: some View {
        VStack(spacing: HomeV2Tokens.Space.tight) {
            Text(HomeV2PhotoCopy.didNotLoad)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .multilineTextAlignment(.center)
                .allowsHitTesting(false)
            HomeV2SmallButton(
                title: HomeV2PhotoCopy.tryAgain, style: .quiet, identifier: "home_v2_photo_try_again", action: action
            )
        }
        .padding(HomeV2Tokens.Space.inset)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_v2_photo_did_not_load")
    }
}
