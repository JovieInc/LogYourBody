//
// HomeV2Switch.swift
// LogYourBody
//
import SwiftUI

/// The approved switch: a light track with a dark knob when on, and a quiet
/// dark track with a light knob when off. A tap anywhere in its 44 points
/// flips it. VoiceOver and UI tests get the system's switch in its place.
struct HomeV2Switch: View {
    @Binding var isOn: Bool
    let label: String
    let identifier: String
    var accessibilityValue: String?

    private static let size = CGSize(width: 51, height: 31)

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HomeV2SwitchVisual(isOn: isOn)
                .contentShape(Rectangle().inset(by: (Self.size.height - JovieTokens.minimumHitTarget) / 2))
        }
        .buttonStyle(.plain)
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityRepresentation { Toggle(label, isOn: $isOn) }
        .accessibilityValue(Text(accessibilityValue ?? ""), isEnabled: accessibilityValue != nil)
        .accessibilityIdentifier(identifier)
    }
}

private struct HomeV2SwitchVisual: View {
    let isOn: Bool

    var body: some View {
        Capsule()
            .fill(isOn ? HomeV2Tokens.Colors.ink : HomeV2Tokens.Colors.floating)
            .frame(width: 51, height: 31)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(isOn ? HomeV2Tokens.Colors.canvas : HomeV2Tokens.Colors.secondary)
                    .frame(width: 27, height: 27)
                    .padding(2)
            }
            .animation(.easeInOut(duration: 0.18), value: isOn)
    }
}
