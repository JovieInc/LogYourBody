//
//  PersonalBodyStage.swift
//  LogYourBody
//
//  Estimated outline inside the existing 4:5 stage. Vertical drag turns the
//  body. A horizontal drag stays with the timeline.
//

import SwiftUI
import UIKit

struct PersonalBodyModeControl: View {
    let mode: String
    var showsAppearance = false
    let onChange: (String) -> Void

    var body: some View {
        HStack(spacing: 4) {
            chip("Photo", mode: "photo", id: "personal_body_mode_photo")
            chip("Estimated 3D", mode: "estimate", id: "personal_body_mode_estimate")
            if showsAppearance {
                chip("Photo 3D", mode: "appearance", id: "personal_body_mode_appearance")
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func chip(_ title: String, mode selected: String, id: String) -> some View {
        Button {
            onChange(selected)
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 8)
                .frame(minHeight: JovieTokens.minimumHitTarget)
                .background(
                    mode == selected ? HomeV2Tokens.Colors.ink.opacity(0.16) : Color.black.opacity(0.35),
                    in: Capsule(style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

struct PersonalBodyCanvas: View {
    let shape: PersonalBodyShape
    let label: String
    @Binding var yaw: Double
    let scale: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(WireframeAvatarStorage.presentation) private var storedPresentation = "male"
    @State private var dragYaw = 0.0
    @State private var asset: WireframeAvatarAsset?

    var body: some View {
        canvas
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) { controls }
            .overlay(alignment: .bottomLeading) { caption }
            .task { asset = await WireframeAvatarCache.shared.asset() }
            .simultaneousGesture(drag)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("personal_body_stage")
    }

    private var canvas: some View {
        Canvas { context, size in
            let segments = segments(in: size)
            for segment in segments {
                var path = Path()
                path.move(to: CGPoint(x: segment.x1, y: segment.y1))
                path.addLine(to: CGPoint(x: segment.x2, y: segment.y2))
                context.stroke(path, with: .color(HomeV2Tokens.Colors.ink.opacity(segment.opacity)), lineWidth: 1.15)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Estimated outline. Not a body-fat measurement.")
        .accessibilityValue(label)
        .accessibilityHint("Drag vertically to turn. A horizontal swipe stays with the timeline.")
        .accessibilityAction(named: "Front") { turn("front") }
        .accessibilityAction(named: "Side") { turn("side") }
        .accessibilityAction(named: "Reset") { turn("reset") }
    }

    private var controls: some View {
        HStack(spacing: 4) {
            turnChip("Front", "personal_body_front", "front")
            turnChip("Side", "personal_body_side", "side")
            turnChip("Reset", "personal_body_reset", "reset")
        }
        .padding(8)
    }

    private var caption: some View {
        Text(label)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(HomeV2Tokens.Colors.ink)
            .padding(.horizontal, 8)
            .frame(minHeight: JovieTokens.minimumHitTarget)
            .background(Color.black.opacity(0.35), in: Capsule(style: .continuous))
            .padding(8)
            .accessibilityIdentifier("personal_body_evidence")
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                yaw = PersonalBodyEstimate.applyDrag(
                    yaw: dragYaw,
                    dx: value.translation.width,
                    dy: value.translation.height
                )
            }
            .onEnded { _ in dragYaw = yaw }
    }

    private func segments(in size: CGSize) -> [WireframeSegment] {
        let presentation = WireframeAvatarMotion.presentation(stored: storedPresentation)
        let vertices: [SIMD3<Double>]
        let wires: [[Int]]
        if let asset, asset.topologyId == PersonalBodyEstimate.topologyId {
            let resolved = WireframeAvatarLibrary.vertices(
                asset: asset,
                presentation: presentation,
                adiposity: shape.adiposity,
                muscularity: shape.muscularity,
                frame: shape.frame
            )
            let depth = PersonalBodyEstimate.depthScale(shape.depth) * scale
            vertices = resolved.map { SIMD3($0.x, $0.y, $0.z * depth) }
            wires = asset.wires
        } else {
            vertices = WireframeAvatarLibrary.fallbackVertices()
            wires = WireframeAvatarLibrary.fallbackWires()
        }
        return WireframeAvatarLibrary.project(
            vertices: vertices, wires: wires, yaw: yaw, width: size.width, height: size.height
        )
    }

    private func turn(_ action: String) {
        let next = PersonalBodyEstimate.yaw(for: action)
        let duration = WireframeAvatarMotion.animationDuration(reduceMotion: reduceMotion)
        if duration == 0 {
            yaw = next
        } else {
            withAnimation(.easeOut(duration: duration)) { yaw = next }
        }
        dragYaw = next
    }

    private func turnChip(_ title: String, _ id: String, _ action: String) -> some View {
        Button { turn(action) } label: {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .padding(.horizontal, 8)
                .frame(minHeight: JovieTokens.minimumHitTarget)
                .background(Color.black.opacity(0.35), in: Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}
