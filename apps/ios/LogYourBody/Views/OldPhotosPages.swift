//
// OldPhotosPages.swift
// LogYourBody
//
import SwiftUI

enum OldPhotosLayout {
    static let centerWidth: CGFloat = 180
    static let sideWidth: CGFloat = 128
    static let sideOffset: CGFloat = 93
    static let sideOpacity: Double = 0.4
    static let fanTop: CGFloat = 32
    static let fanHeight: CGFloat = 300
    static let photoRatio: CGFloat = 3 / 4
    static let tick: CGFloat = 22
    static let gap: CGFloat = 2
    static let numberSize: CGFloat = 132
    static let restingOpacity: Double = 0.5
}

/// Three photos, the middle one in front, over what they are about.
struct OldPhotosFanPage: View {
    /// The person's own photos once there are some.
    var photos: [UIImage] = []
    let title: String
    var detail: String?
    var identifier = "old_photos_start"
    var quiet: SetupAction?
    let main: SetupAction
    var isBusy = false

    var body: some View {
        HomeV2YouPage(title: "", leave: .close, leaveIdentifier: "old_photos_close", backdrop: .plain) {
            fan
            SetupQuestion(title: title, detail: detail, top: 0)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(identifier)
        } footer: {
            OldPhotosFooter(quiet: quiet, main: main, isBusy: isBusy)
        }
    }

    private var fan: some View {
        ZStack {
            picture(1, width: OldPhotosLayout.sideWidth)
                .opacity(OldPhotosLayout.sideOpacity)
                .offset(x: -OldPhotosLayout.sideOffset)
            picture(2, width: OldPhotosLayout.sideWidth)
                .opacity(OldPhotosLayout.sideOpacity)
                .offset(x: OldPhotosLayout.sideOffset)
            picture(0, width: OldPhotosLayout.centerWidth)
        }
        .frame(maxWidth: .infinity)
        .frame(height: OldPhotosLayout.fanHeight)
        .padding(.top, OldPhotosLayout.fanTop)
        .accessibilityHidden(true)
    }

    private func picture(_ index: Int, width: CGFloat) -> some View {
        image(index)
            .resizable()
            .scaledToFill()
            .frame(width: width, height: width / OldPhotosLayout.photoRatio)
            .background(HomeV2Tokens.Colors.canvas)
            .clipShape(RoundedRectangle(cornerRadius: SetupLayout.fieldRadius, style: .continuous))
    }

    private func image(_ index: Int) -> Image {
        guard let first = photos.first else { return Image("SetupFirstPhoto") }
        return Image(uiImage: photos.indices.contains(index) ? photos[index] : first)
    }
}

/// Words on the left, the main button on the right.
private struct OldPhotosFooter: View {
    var quiet: SetupAction?
    let main: SetupAction
    var isBusy = false

    var body: some View {
        if isBusy {
            HomeV2YouFooter(main: main, isBusy: true)
        } else {
            SetupActionBar(quiet: quiet, main: main)
        }
    }
}

/// One number over the training room: how far the look or the import is.
struct OldPhotosNumberPage: View {
    let number: Int
    let unit: String
    let detail: String
    let spoken: String
    let button: SetupAction

    var body: some View {
        HomeV2YouPage(
            title: "", leave: .close, leaveIdentifier: "old_photos_close", placement: .bottom, backdrop: .room
        ) {
            VStack(spacing: HomeV2Tokens.Space.tight) {
                HomeV2BigNumber(
                    value: "\(number)", unit: unit, size: OldPhotosLayout.numberSize, usesTabularDigits: true
                )
                Text(detail)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .padding(.bottom, HomeV2Tokens.Space.margin)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityIdentifier("old_photos_progress")
        } footer: {
            HomeV2YouFooter(main: button, isMainQuiet: true)
        }
    }
}

/// Large words over a picture, for when there is nothing to show or to read.
struct OldPhotosWordsPage: View {
    let title: String
    var detail: String?
    let backdrop: HomeV2YouPageBackdrop
    var leaveIdentifier = "old_photos_close"
    var quiet: SetupAction?
    let main: SetupAction
    var isBusy = false

    var body: some View {
        HomeV2YouPage(
            title: "", leave: .close, leaveIdentifier: leaveIdentifier, placement: .bottom, backdrop: backdrop
        ) {
            SetupHeadline(title: title, detail: detail)
                .padding(.horizontal, SetupLayout.headlineInset)
                .padding(.bottom, HomeV2Tokens.Space.margin)
        } footer: {
            OldPhotosFooter(quiet: quiet, main: main, isBusy: isBusy)
        }
    }
}

/// Every photo that could go in, three across. Nothing is chosen until it is tapped.
struct OldPhotosPickPage: View {
    let title: String
    let photos: [ScannedPhoto]
    @Binding var chosen: Set<UUID>
    let isBusy: Bool
    let onPickMore: () -> Void
    let onAdd: () -> Void

    private var hasAll: Bool { !photos.isEmpty && chosen.count == photos.count }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: OldPhotosLayout.gap), count: 3)

    var body: some View {
        HomeV2YouPage(title: title, leave: .close, leaveIdentifier: "old_photos_close", backdrop: .plain) {
            Button(hasAll ? OldPhotosCopy.clear : OldPhotosCopy.all) {
                HapticManager.shared.selection()
                chosen = hasAll ? [] : Set(photos.map(\.id))
            }
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
            .foregroundStyle(HomeV2Tokens.Colors.secondary)
            .frame(minWidth: JovieTokens.minimumHitTarget, minHeight: JovieTokens.minimumHitTarget)
            .contentShape(Rectangle())
            .buttonStyle(.plain)
            .accessibilityLabel(hasAll ? "Choose none" : "Choose all")
            .accessibilityIdentifier("old_photos_all")
        } content: {
            LazyVGrid(columns: columns, spacing: OldPhotosLayout.gap) {
                ForEach(photos) { photo in
                    OldPhotosTile(
                        photo: photo, isChosen: chosen.contains(photo.id), isResting: !chosen.isEmpty
                    ) { toggle(photo.id) }
                }
            }
            .padding(.bottom, HomeV2Tokens.Space.dayZeroTop)
        } footer: {
            EmptyView()
        }
        .overlay(alignment: .bottom) { footer }
    }

    private var footer: some View {
        OldPhotosFooter(
            quiet: SetupAction(
                title: OldPhotosCopy.pickMore, identifier: "bulk_photo_import_manual_pick", action: onPickMore
            ),
            main: SetupAction(
                title: isBusy ? OldPhotosCopy.opening : OldPhotosCopy.add(chosen.count),
                isEnabled: !chosen.isEmpty, identifier: "old_photos_add", action: onAdd
            ),
            isBusy: isBusy
        )
        .readerWidth(.form)
        .background {
            LinearGradient(
                colors: [HomeV2Tokens.Colors.canvas.opacity(0), HomeV2Tokens.Colors.canvas], startPoint: .top, endPoint: .bottom
            )
            .padding(.top, -HomeV2Tokens.Space.dayZeroTop)
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }

    private func toggle(_ id: UUID) {
        HapticManager.shared.selection()
        if chosen.remove(id) == nil { chosen.insert(id) }
    }
}

/// One photo, with a white tick when it is going in. The rest step back once some are.
private struct OldPhotosTile: View {
    let photo: ScannedPhoto
    let isChosen: Bool
    let isResting: Bool
    let onTap: () -> Void
    @State private var thumbnail: UIImage?

    var body: some View {
        Button(action: onTap) {
            HomeV2Tokens.Colors.composer
                .aspectRatio(OldPhotosLayout.photoRatio, contentMode: .fit)
                .overlay {
                    if let thumbnail {
                        Image(uiImage: thumbnail).resizable().scaledToFill()
                    }
                }
                .clipped()
                .opacity(isChosen || !isResting ? 1 : OldPhotosLayout.restingOpacity)
                .overlay(alignment: .bottomTrailing) {
                    if isChosen { tick }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Photo from \(photo.date.formatted(.dateTime.month(.wide).day().year()))")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .task(id: photo.id) {
            if let original = photo.original {
                thumbnail = original.thumbnail
            } else {
                thumbnail = await PhotoLibraryScanner.shared.loadThumbnail(for: photo.asset)
            }
        }
    }

    private var tick: some View {
        Image(systemName: "checkmark")
            .font(.system(size: HomeV2Tokens.TypeSize.small, weight: .bold))
            .foregroundStyle(HomeV2Tokens.Colors.ctaInk)
            .frame(width: OldPhotosLayout.tick, height: OldPhotosLayout.tick)
            .background(
                HomeV2Tokens.Colors.ctaFill, in: RoundedRectangle(cornerRadius: HomeV2Tokens.thumbRadius, style: .continuous)
            )
            .padding(HomeV2Tokens.Space.tight)
            .accessibilityHidden(true)
    }
}
