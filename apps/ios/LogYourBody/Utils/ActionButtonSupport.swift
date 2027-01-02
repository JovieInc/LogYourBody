//
// ActionButtonSupport.swift
// LogYourBody
//
import Foundation

/// Whether this phone has an Action button to set up. iOS has no call for it, so this reads the model.
/// iPhone 15 Pro was the first with one. The list is Apple's "Models with an Action button".
enum ActionButtonSupport {
    private static let firstGeneration = 16
    /// iPhone Duo is newer than the first generation and has no Action button.
    private static let modelsWithout: Set<String> = ["iPhone19,4"]

    static var isAvailable: Bool { isAvailable(model: currentModel) }

    static func isAvailable(model: String) -> Bool {
        guard model.hasPrefix("iPhone"), !modelsWithout.contains(model),
              let number = model.dropFirst("iPhone".count).split(separator: ",").first,
              let generation = Int(number) else { return false }
        return generation >= firstGeneration
    }

    private static var currentModel: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { bytes in
            String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8) ?? ""
        }
    }
}
