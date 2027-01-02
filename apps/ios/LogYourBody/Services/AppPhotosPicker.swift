//
// AppPhotosPicker.swift
// LogYourBody
//
import PhotosUI
import SwiftUI

/// Why an original stayed in Photos after its copy was saved here.
enum PhotoOriginalsError: Error, Equatable {
    case noAccess
}

/// Reads what the person picked. The library is named so each pick keeps its
/// identifier; without it the picker returns none, and an original can't be found again.
enum AppPhotosReader {
    static func assets(from items: [PhotosPickerItem]) async -> [AppPhotoAsset] {
        var assets: [AppPhotoAsset] = []
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                continue
            }
            assets.append(
                AppPhotoAsset(
                    id: item.itemIdentifier ?? UUID().uuidString,
                    data: data,
                    image: image,
                    localIdentifier: item.itemIdentifier
                )
            )
        }
        return assets
    }

    /// A small copy for tiles: full photos take tens of megabytes each once drawn.
    static func thumbnail(of image: UIImage, shortSide: CGFloat) async -> UIImage {
        let scale = min(shortSide / max(min(image.size.width, image.size.height), 1), 1)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return await image.byPreparingThumbnail(ofSize: size) ?? image
    }

    /// A photo taken here, in the same shape as a picked one. It has no original in Photos.
    static func asset(fromCamera image: UIImage) async -> AppPhotoAsset? {
        guard let data = image.jpegData(compressionQuality: 0.95) else { return nil }
        return AppPhotoAsset(id: UUID().uuidString, data: data, image: image, localIdentifier: nil)
    }
}

struct AppPhotosPicker<Label: View>: View {
    private let maxSelectionCount: Int?
    private let onSelection: ([AppPhotoAsset]) async -> Void
    private let label: () -> Label

    @State private var selectedItems: [PhotosPickerItem] = []

    init(
        maxSelectionCount: Int? = nil,
        onSelection: @escaping ([AppPhotoAsset]) async -> Void,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.maxSelectionCount = maxSelectionCount
        self.onSelection = onSelection
        self.label = label
    }

    var body: some View {
        PhotosPicker(
            selection: $selectedItems,
            maxSelectionCount: maxSelectionCount,
            matching: .images,
            photoLibrary: .shared()
        ) {
            label()
        }
        .onChange(of: selectedItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            Task {
                await onSelection(await AppPhotosReader.assets(from: newItems))
                await MainActor.run {
                    selectedItems = []
                }
            }
        }
    }
}

/// The same picker, opened by a button that lives somewhere else on the screen.
private struct AppPhotosPickerSheet: ViewModifier {
    @Binding var isPresented: Bool
    let maxSelectionCount: Int
    let onStart: () -> Void
    let onSelection: ([AppPhotoAsset]) async -> Void

    @State private var selectedItems: [PhotosPickerItem] = []

    func body(content: Content) -> some View {
        content
            .photosPicker(
                isPresented: $isPresented,
                selection: $selectedItems,
                maxSelectionCount: maxSelectionCount,
                matching: .images,
                photoLibrary: .shared()
            )
            .onChange(of: selectedItems) { _, newItems in
                guard !newItems.isEmpty else { return }
                onStart()
                Task { @MainActor in
                    await onSelection(await AppPhotosReader.assets(from: newItems))
                    selectedItems = []
                }
            }
    }
}

extension View {
    /// `onStart` runs as soon as the picker closes; reading full photos can take a moment.
    func appPhotosPicker(
        isPresented: Binding<Bool>,
        maxSelectionCount: Int,
        onStart: @escaping () -> Void,
        onSelection: @escaping ([AppPhotoAsset]) async -> Void
    ) -> some View {
        modifier(AppPhotosPickerSheet(
            isPresented: isPresented, maxSelectionCount: maxSelectionCount, onStart: onStart, onSelection: onSelection
        ))
    }
}
