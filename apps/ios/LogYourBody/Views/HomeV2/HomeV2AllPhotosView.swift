//
// HomeV2AllPhotosView.swift
// LogYourBody
//
import SwiftUI

/// Every photo by month. Browsing opens one; picking chooses a side of Compare.
struct HomeV2AllPhotosView: View {
    enum Mode: Equatable {
        case browse
        /// The photo on the other side can't be picked twice.
        case pick(HomeV2PhotoSide, other: Int)
    }

    let bodyMetrics: [BodyMetrics]
    let formatters: HomeV2Formatters
    let mode: Mode
    let onSelect: (Int) -> Void
    let onClose: () -> Void
    var onTool: ((HomeV2PhotoTool) -> Void)?
    var onAddPhoto: (() -> Void)?
    @State private var showsTools = false
    @State private var pendingTool: HomeV2PhotoTool?

    private var chronological: [Int] { HomeV2PhotoIndex.chronologicalPhotoIndices(in: bodyMetrics) }
    private var isEmpty: Bool { HomeV2EmptyPhotoLibrary.showsEmptyState(photoCount: chronological.count) }

    private var title: String {
        switch mode {
        case .browse: HomeV2PhotoCopy.photos
        case .pick(.first, _): HomeV2PhotoCopy.pickFirst
        case .pick(.second, _): HomeV2PhotoCopy.pickSecond
        }
    }

    private var sections: [(title: String, delta: String?, indices: [Int])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: chronological) { index -> String in
            let parts = calendar.dateComponents([.year, .month], from: bodyMetrics[index].date)
            return "\(parts.year ?? 0)-\(String(format: "%02d", parts.month ?? 0))"
        }
        return grouped.keys.sorted(by: >).compactMap { key in
            guard let indices = grouped[key], let first = indices.first else { return nil }
            let weights = indices.filter { !bodyMetrics[$0].isExcluded }
                .compactMap { formatters.weightValue(bodyMetrics[$0]) }
            return (
                title: HomeV2ContextCopy.monthTitle(for: bodyMetrics[first].date),
                delta: weights.count > 1 && mode == .browse
                    ? HomeV2ContextCopy.monthDelta(first: weights.first, last: weights.last, unit: formatters.weightUnit)
                    : nil,
                indices: indices.reversed()
            )
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if isEmpty {
                HomeV2NoPhotosYet(onAddPhoto: onAddPhoto)
            } else {
                GeometryReader { geometry in
                    grid(width: geometry.size.width)
                }
            }
        }
        .readerWidth(.media)
        .background {
            if isEmpty {
                HomeV2RoomBackdrop()
            } else {
                HomeV2Tokens.Colors.canvas.ignoresSafeArea()
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showsTools, onDismiss: {
            guard let tool = pendingTool else { return }
            pendingTool = nil
            onTool?(tool)
        }, content: {
            HomeV2PhotoToolsSheet(
                photoCount: chronological.count,
                onSelect: { tool in
                    // These already are all the photos.
                    if tool != .allPhotos { pendingTool = tool }
                    showsTools = false
                },
                onClose: { showsTools = false }
            )
        })
    }

    private var header: some View {
        HomeV2ScreenHeader(title: title, titleIdentifier: "home_v2_all_photos") {
            HomeV2HeaderIconButton(
                systemImage: mode == .browse ? "arrow.left" : "xmark",
                label: mode == .browse ? HomeV2PhotoCopy.back : HomeV2PhotoCopy.close,
                identifier: "home_v2_all_photos_close", action: onClose
            )
        } trailing: {
            if onTool != nil, mode == .browse, !isEmpty {
                HomeV2PhotoToolsButton(identifier: "home_v2_all_photos_tools") { showsTools = true }
            }
        }
    }

    private func grid(width: CGFloat) -> some View {
        let gaps = HomeV2PhotoLayout.gridGap * CGFloat(HomeV2PhotoLayout.gridColumns - 1)
        let side = max(0, (width - gaps) / CGFloat(HomeV2PhotoLayout.gridColumns))
        let cell = CGSize(width: side, height: side / HomeV2PhotoLayout.stageRatio)
        let columns = Array(
            repeating: GridItem(.fixed(cell.width), spacing: HomeV2PhotoLayout.gridGap), count: HomeV2PhotoLayout.gridColumns
        )
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(sections, id: \.title) { section in
                    monthRow(section.title, delta: section.delta)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: HomeV2PhotoLayout.gridGap) {
                        ForEach(section.indices, id: \.self) { index in
                            photoCell(index, size: cell)
                        }
                    }
                    .padding(.bottom, HomeV2Tokens.Space.tight)
                }
            }
            .padding(.bottom, HomeV2Tokens.Space.margin)
        }
    }

    private func monthRow(_ title: String, delta: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: HomeV2Tokens.Space.tight) {
            Text(title)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, weight: .semibold, relativeTo: .headline)
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: HomeV2Tokens.Space.tight)
            if let delta {
                Text(delta)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.tertiary)
            }
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .frame(minHeight: HomeV2PhotoLayout.monthRow)
    }

    private func photoCell(_ index: Int, size: CGSize) -> some View {
        let metric = bodyMetrics[index]
        let isTaken = if case .pick(_, let other) = mode { other == index } else { false }
        return Button {
            HapticManager.shared.selection()
            onSelect(index)
        } label: {
            SubjectPlateView(urlString: metric.photoUrl ?? "", size: size)
                .opacity(isTaken ? HomeV2PhotoLayout.waiting : 1)
        }
        .buttonStyle(.plain)
        .disabled(isTaken)
        .accessibilityLabel(label(for: metric))
        .accessibilityHint(mode == .browse ? "Opens this photo" : "Chooses this photo")
        .accessibilityIdentifier("home_v2_all_photos_cell")
    }

    private func label(for metric: BodyMetrics) -> String {
        let day = HomeV2PhotoDate.text(metric.date)
        guard formatters.weightValue(metric) != nil else { return day }
        return "\(day), \(formatters.weightText(metric)) \(formatters.weightUnit)"
    }
}

/// Which side of Compare a photo goes on.
enum HomeV2PhotoSide: String, Equatable {
    case first
    case second
}

/// The empty room where the first photo gets taken.
struct HomeV2NoPhotosYet: View {
    let onAddPhoto: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            SetupHeadline(title: HomeV2PhotoCopy.onePhotoAWeek, detail: HomeV2PhotoCopy.sameSpot)
                .padding(.horizontal, SetupLayout.headlineInset)
                .padding(.bottom, HomeV2Tokens.Space.tight)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("home_v2_empty_photo_library")
            if let onAddPhoto {
                SetupActionBar(main: SetupAction(
                    title: HomeV2PhotoCopy.addPhoto, identifier: "home_v2_empty_library_add", action: onAddPhoto
                ))
            }
        }
    }
}

struct HomeV2RoomBackdrop: View {
    var image = "QuietRoom"

    var body: some View {
        HomeV2Tokens.Colors.canvas
            .overlay { Image(image).resizable().scaledToFill() }
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: HomeV2Tokens.Colors.canvas.opacity(0), location: 0.4),
                        .init(color: HomeV2Tokens.Colors.canvas.opacity(0.9), location: 0.74),
                        .init(color: HomeV2Tokens.Colors.canvas, location: 0.92)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}
