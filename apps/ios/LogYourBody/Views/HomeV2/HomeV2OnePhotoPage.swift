//
// HomeV2OnePhotoPage.swift
// LogYourBody
//
import SwiftUI

/// Compare and Share need two photos. This shows the one there is, the space
/// beside it, and how to fill it.
struct HomeV2OnePhotoPage: View {
    let tool: HomeV2PhotoTool
    let photoURL: String?
    let onClose: () -> Void
    let onAddPhoto: () -> Void

    private static let tile = CGSize(width: 132, height: 182)

    var body: some View {
        VStack(spacing: 0) {
            HomeV2ScreenHeader(title: tool == .share ? HomeV2PhotoCopy.share : HomeV2PhotoCopy.compare) {
                HomeV2HeaderIconButton(
                    systemImage: "arrow.left", label: HomeV2PhotoCopy.back, identifier: "home_v2_photos_needed_back",
                    action: onClose
                )
            } trailing: {
                EmptyView()
            }
            ScrollView {
                VStack(spacing: HomeV2Tokens.Space.margin + HomeV2Tokens.Space.tight) {
                    HStack(spacing: HomeV2Tokens.Space.tight) {
                        SubjectPlateView(urlString: photoURL ?? "", size: Self.tile)
                            .clipShape(shape)
                            .accessibilityHidden(true)
                        Button(action: onAddPhoto) {
                            Image(systemName: "plus")
                                .font(.system(size: 22, weight: .regular))
                                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                                .frame(width: Self.tile.width, height: Self.tile.height)
                                .background(HomeV2Tokens.Colors.composer, in: shape)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(HomeV2PhotoCopy.addPhoto)
                        .accessibilityIdentifier("home_v2_photos_needed_tile")
                    }
                    SetupQuestion(title: HomeV2PhotoCopy.oneMore(for: tool), detail: HomeV2PhotoCopy.samePose, top: 0)
                        .frame(maxWidth: SetupLayout.detailWidth + HomeV2Tokens.Space.inset * 2)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("home_v2_photos_needed")
                }
                .frame(maxWidth: .infinity)
                .padding(.top, HomeV2Tokens.Space.dayZeroTop)
                .padding(.bottom, HomeV2Tokens.Space.margin)
            }
            .scrollBounceBehavior(.basedOnSize)
            SetupActionBar(main: SetupAction(
                title: HomeV2PhotoCopy.addPhoto, identifier: "home_v2_photos_needed_add", action: onAddPhoto
            ))
        }
        .readerWidth(.form)
        .background { HomeV2WeaveBackdrop() }
        .preferredColorScheme(.dark)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: HomeV2Tokens.Space.compact, style: .continuous)
    }
}
