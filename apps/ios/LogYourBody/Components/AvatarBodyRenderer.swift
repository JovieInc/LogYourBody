//
//  AvatarBodyRenderer.swift
//  LogYourBody
//
//  Renders static body-fat bucket avatars.
//

import SwiftUI

enum AvatarBodyRenderMode {
    case fit
    case fillWidth
}

struct AvatarBodyRenderer: View {
    let bodyFatPercentage: Double?
    let gender: String?
    let height: CGFloat
    var padding: CGFloat = 12
    var verticalPadding: CGFloat = 0
    var horizontalFillScale: CGFloat = 1
    var alignment: Alignment = .center
    var renderMode: AvatarBodyRenderMode = .fit

    private var avatar: AvatarBodyFatCatalog.Match {
        AvatarBodyFatCatalog.match(bodyFatPercentage: bodyFatPercentage, gender: gender)
    }

    private var clampedHorizontalFillScale: CGFloat {
        max(horizontalFillScale, 1)
    }

    var body: some View {
        GeometryReader { geometry in
            let contentWidth = max(0, geometry.size.width - padding * 2)
            let contentHeight = max(0, geometry.size.height - verticalPadding * 2)

            Image(avatar.assetName)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: renderMode == .fillWidth ? .fill : .fit)
                .frame(
                    width: contentWidth * clampedHorizontalFillScale,
                    height: contentHeight,
                    alignment: alignment
                )
                .frame(width: contentWidth, height: contentHeight, alignment: alignment)
                .clipped()
                .padding(.horizontal, padding)
                .padding(.vertical, verticalPadding)
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: alignment)
                .clipped()
                .accessibilityHidden(true)
        }
        .frame(height: height)
        .accessibilityLabel(avatar.accessibilityLabel)
    }
}

struct HomeV2BodyStage: View {
    @AppStorage(WireframeAvatarStorage.presentation) private var storedPresentation = "male"
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        GeometryReader { geometry in
            let portrait = Self.portraitSize(in: geometry.size)
            ZStack(alignment: .bottomTrailing) {
                HomeV2Tokens.Colors.card
                RadialGradient(
                    colors: [HomeV2Tokens.Colors.ion.opacity(0.12), .clear],
                    center: UnitPoint(x: 0.76, y: 0.42),
                    startRadius: 0,
                    endRadius: max(geometry.size.width, geometry.size.height) * 0.62
                )
                AvatarBodyRenderer(
                    bodyFatPercentage: nil,
                    gender: WireframeAvatarMotion.presentation(stored: storedPresentation),
                    height: portrait.height,
                    padding: 0,
                    alignment: .bottom,
                    renderMode: .fit
                )
                .frame(width: portrait.width)
                .padding(.trailing, HomeV2Tokens.Space.tight)
                .padding(.bottom, HomeV2Tokens.Space.compact)
                .saturation(0.58)
                .opacity(dynamicTypeSize.isAccessibilitySize ? 0.42 : 0.82)

                textScrim
                footerScrim
            }
        }
        .clipped()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    nonisolated static func portraitSize(in stage: CGSize) -> CGSize {
        let width = max(0, stage.width - HomeV2Tokens.Space.tight)
        let height = max(0, stage.height - HomeV2Tokens.Space.compact)
        return CGSize(width: min(width * 0.68, 400), height: height * 0.86)
    }

    private var textScrim: some View {
        LinearGradient(
            stops: [
                .init(color: HomeV2Tokens.Colors.shell, location: 0),
                .init(color: HomeV2Tokens.Colors.shell.opacity(0.90), location: 0.28),
                .init(color: .clear, location: 0.78)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private var footerScrim: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0.66),
                .init(color: HomeV2Tokens.Colors.shell, location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

// MARK: - Preview

#Preview {
    VStack(spacing: 20) {
        AvatarBodyRenderer(bodyFatPercentage: 12, gender: "male", height: 200)
        AvatarBodyRenderer(bodyFatPercentage: 22, gender: "female", height: 200)
        AvatarBodyRenderer(bodyFatPercentage: nil, gender: "male", height: 200)
    }
    .padding()
    .background(Color.gray)
}
