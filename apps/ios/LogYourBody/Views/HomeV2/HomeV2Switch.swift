//
// HomeV2Switch.swift
// LogYourBody
//
import SwiftUI
import UIKit

/// The approved switch: a light track with a dark knob when on, and a quiet
/// dark track with a light knob when off. The visible switch is SwiftUI so it
/// renders in ImageRenderer; a nearly transparent UISwitch on top keeps the
/// native switch role, label, value and UI-test identity. Its opacity stays
/// above UIKit's 0.01 hit-test floor so taps reach it.
struct HomeV2Switch: View {
    @Binding var isOn: Bool
    let label: String
    let identifier: String
    var accessibilityValue: String?

    var body: some View {
        ZStack {
            HomeV2SwitchVisual(isOn: isOn)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            HomeV2NativeSwitch(
                isOn: $isOn,
                label: label,
                identifier: identifier,
                accessibilityValue: accessibilityValue
            )
            .opacity(0.02)
        }
        .frame(width: 51, height: 31)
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

private struct HomeV2NativeSwitch: UIViewRepresentable {
    @Binding var isOn: Bool
    let label: String
    let identifier: String
    var accessibilityValue: String?

    func makeCoordinator() -> Coordinator {
        Coordinator(isOn: $isOn)
    }

    func makeUIView(context: Context) -> UISwitch {
        let control = UISwitch()
        control.overrideUserInterfaceStyle = .dark
        control.onTintColor = .clear
        control.thumbTintColor = .clear
        control.addTarget(context.coordinator, action: #selector(Coordinator.valueChanged(_:)), for: .valueChanged)
        control.accessibilityLabel = label
        control.accessibilityIdentifier = identifier
        control.accessibilityValue = accessibilityValue ?? (isOn ? "1" : "0")
        return control
    }

    func updateUIView(_ control: UISwitch, context: Context) {
        context.coordinator.isOn = $isOn
        control.setOn(isOn, animated: false)
        control.accessibilityLabel = label
        control.accessibilityIdentifier = identifier
        control.accessibilityValue = accessibilityValue ?? (isOn ? "1" : "0")
    }

    final class Coordinator: NSObject {
        var isOn: Binding<Bool>

        init(isOn: Binding<Bool>) {
            self.isOn = isOn
        }

        @objc func valueChanged(_ sender: UISwitch) {
            isOn.wrappedValue = sender.isOn
        }
    }
}
