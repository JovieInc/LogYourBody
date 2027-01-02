//
// CheckInPhotos.swift
// LogYourBody
//
import SwiftUI
import UIKit

/// One picked photo and where its save stands.
struct CheckInPhoto: Identifiable {
    enum State: Equatable {
        case picked
        case waiting
        case saving
        case saved
        case failed
    }

    let asset: AppPhotoAsset
    let thumbnail: UIImage
    /// When it was taken, if the photo says so. It is saved on that day.
    let takenAt: Date?
    var state = State.picked

    var id: String { asset.id }
}

/// Everything the Photos tab holds between picking and finishing.
struct CheckInPhotoBatch {
    static let limit = 10

    private(set) var photos: [CheckInPhoto] = []
    /// The picker closed and the full photos are still being read.
    var isReading = false

    var isEmpty: Bool { photos.isEmpty }
    var savedCount: Int { photos.filter { $0.state == .saved }.count }
    var failedCount: Int { photos.filter { $0.state == .failed }.count }
    var room: Int { max(Self.limit - photos.count, 0) }
    var hasStarted: Bool { photos.contains { $0.state != .picked } }

    mutating func add(_ new: [CheckInPhoto]) {
        var known = Set(photos.map(\.id))
        let fresh = new.filter { known.insert($0.id).inserted }
        photos.append(contentsOf: fresh.prefix(room))
    }

    mutating func remove(_ id: String) {
        photos.removeAll { $0.id == id && $0.state != .saved }
    }

    /// Everything not in yet waits its turn. Returns what still has to be saved.
    mutating func start() -> [AppPhotoAsset] {
        for index in photos.indices where photos[index].state != .saved {
            photos[index].state = .waiting
        }
        return photos.filter { $0.state == .waiting }.map(\.asset)
    }

    mutating func mark(_ id: String, _ state: CheckInPhoto.State) {
        guard let index = photos.firstIndex(where: { $0.id == id }) else { return }
        photos[index].state = state
    }

    mutating func leaveOutFailed() {
        photos.removeAll { $0.state == .failed }
    }

    // MARK: - Words

    var saveTitle: String {
        if failedCount > 0 { return CheckInCopy.tryAgain }
        return photos.count > 1 ? "Save \(photos.count) photos" : "Save photo"
    }

    var savingTitle: String {
        guard photos.count > 1 else { return CheckInCopy.saving }
        let settled = photos.filter { $0.state == .saved || $0.state == .failed }.count
        return "\(CheckInCopy.saving) \(min(settled + 1, photos.count)) of \(photos.count)"
    }

    /// What is in already, then what to do about the rest.
    var failureMessage: String? {
        guard failedCount > 0 else { return nil }
        guard savedCount > 0 else {
            return photos.count == 1
                ? "It isn’t saved yet. Check your connection, then try again."
                : "None are saved yet. Check your connection, then try again."
        }
        let words = ["One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"]
        let saved = words.indices.contains(savedCount - 1) ? words[savedCount - 1] : String(savedCount)
        let rest = failedCount == 1 ? "the last one" : "the other \(words[min(failedCount, words.count) - 1].lowercased())"
        return "\(saved) \(savedCount == 1 ? "is" : "are") in. Check your connection, then try \(rest) again."
    }

    var savedTitle: String {
        savedCount == 1 ? "Your photo is in" : "Your \(savedCount) photos are in"
    }
}

extension CheckInPhoto {
    @MainActor
    static func make(from asset: AppPhotoAsset) async -> CheckInPhoto {
        CheckInPhoto(
            asset: asset,
            thumbnail: await AppPhotosReader.thumbnail(of: asset.image, shortSide: CheckInLayout.photoThumbnailSide),
            takenAt: PhotoMetadataService.shared.extractDate(from: asset.data)
        )
    }
}

/// The person's newest saved photo, to stand the same way again.
struct CheckInLastPhoto: Equatable, Sendable {
    let url: String
    let date: Date
}

/// Nothing picked yet: the last photo, dimmed, with its day.
struct CheckInLastPhotoStage: View {
    let last: CheckInLastPhoto?

    var body: some View {
        Color.clear
            .aspectRatio(CheckInLayout.photoStageRatio, contentMode: .fit)
            .overlay {
                if let last {
                    GeometryReader { proxy in
                        SubjectPlateView(urlString: last.url, size: proxy.size)
                    }
                    .opacity(CheckInLayout.photoDimmed)
                    LinearGradient(
                        stops: [.init(color: .clear, location: 0.55), .init(color: HomeV2Tokens.Colors.canvas, location: 1.1)],
                        startPoint: .top, endPoint: .bottom
                    )
                }
            }
            .background(HomeV2Tokens.Colors.shell)
            .overlay(alignment: .bottom) {
                HStack {
                    Text(last == nil ? CheckInCopy.firstPhoto : CheckInCopy.lastPhoto)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, weight: .medium, relativeTo: .body)
                        .foregroundStyle(HomeV2Tokens.Colors.ink)
                    Spacer(minLength: HomeV2Tokens.Space.row)
                    if let last {
                        HomeV2DateTile(date: last.date)
                    }
                }
                .padding(HomeV2Tokens.Space.compact)
            }
            .clipShape(RoundedRectangle(cornerRadius: CheckInLayout.photoRadius, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("check_in_last_photo")
    }
}

/// The picked photos, two to a row, each showing how its own save is going.
struct CheckInPhotoGrid: View {
    let photos: [CheckInPhoto]
    let day: Date
    var canEdit = true
    var canAdd = true
    var message: String?
    /// How far the photo being saved has got, 0 to 1.
    var progress: Double = 0
    var onRemove: (String) -> Void = { _ in }
    var onAdd: () -> Void = {}

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: HomeV2Tokens.Space.tight, alignment: .top), count: 2
    )

    var body: some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.compact) {
            LazyVGrid(columns: columns, spacing: HomeV2Tokens.Space.tight) {
                ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                    tile(photo, number: index + 1)
                }
                if canEdit, canAdd {
                    addTile
                }
            }
            if let message {
                Text(message)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("check_in_photos_message")
            }
        }
    }

    private func tile(_ photo: CheckInPhoto, number: Int) -> some View {
        Color.clear
            .aspectRatio(CheckInLayout.photoTileRatio, contentMode: .fit)
            .overlay {
                Image(uiImage: photo.thumbnail)
                    .resizable()
                    .scaledToFill()
                    .opacity(opacity(photo.state))
            }
            .clipShape(RoundedRectangle(cornerRadius: CheckInLayout.photoRadius, style: .continuous))
            .overlay(alignment: .bottom) { foot(photo) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Photo \(number)")
            .accessibilityValue(CheckInCopy.photoState(photo.state))
            .overlay(alignment: .topTrailing) { corner(photo, number: number) }
            .animation(.easeOut(duration: 0.15), value: photo.state)
    }

    private func opacity(_ state: CheckInPhoto.State) -> Double {
        switch state {
        case .picked, .saved: 1
        case .waiting, .saving, .failed: CheckInLayout.photoDimmed
        }
    }

    @ViewBuilder private func foot(_ photo: CheckInPhoto) -> some View {
        Group {
            switch photo.state {
            case .picked:
                if let takenAt = photo.takenAt, !Calendar.current.isDate(takenAt, inSameDayAs: day) {
                    HomeV2DateTile(date: takenAt)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            case .waiting:
                bar(0)
            case .saving:
                bar(progress)
            case .failed:
                Text(CheckInCopy.photoNotSaved)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: .medium, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            case .saved:
                EmptyView()
            }
        }
        .padding(HomeV2Tokens.Space.row)
    }

    private func bar(_ fraction: Double) -> some View {
        Capsule()
            .fill(HomeV2Tokens.Colors.ink.opacity(0.24))
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(HomeV2Tokens.Colors.ink)
                    .scaleEffect(x: min(max(fraction, 0), 1), anchor: .leading)
            }
            .frame(height: CheckInLayout.photoBarHeight)
            .animation(.easeOut(duration: 0.25), value: fraction)
    }

    @ViewBuilder private func corner(_ photo: CheckInPhoto, number: Int) -> some View {
        if photo.state == .saved {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(HomeV2Tokens.Colors.ctaInk)
                .frame(width: 24, height: 24)
                .background(HomeV2Tokens.Colors.ctaFill, in: Circle())
                .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                .accessibilityHidden(true)
        } else if canEdit {
            Button {
                onRemove(photo.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .frame(width: 24, height: 24)
                    .background(HomeV2Tokens.Colors.canvas.opacity(0.72), in: Circle())
                    .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove photo \(number)")
        }
    }

    private var addTile: some View {
        Button(action: onAdd) {
            Color.clear
                .aspectRatio(CheckInLayout.photoTileRatio, contentMode: .fit)
                .overlay {
                    Image(systemName: "plus")
                        .font(.system(size: HomeV2Tokens.Header.glyph))
                        .foregroundStyle(HomeV2Tokens.Colors.secondary)
                }
                .background(
                    HomeV2Tokens.Colors.composer,
                    in: RoundedRectangle(cornerRadius: CheckInLayout.photoRadius, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(CheckInCopy.addPhotos)
        .accessibilityIdentifier("check_in_add_photos")
    }
}
