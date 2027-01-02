//
// Color+Theme.swift
// LogYourBody
//
import SwiftUI

public extension Color {
    // MARK: - Jovie canonical surface tokens
    //
    // These are intentionally neutral. Accent colour is reserved for metric meaning
    // and system state; primary actions use the high-contrast white-on-black pair.
    static let jovieCanvas = Color(hex: "#000000")
    static let jovieSurface = Color(hex: "#141414")
    static let jovieSurfaceElevated = Color(hex: "#1C1C1E")
    static let jovieHairline = Color(hex: "#2A2A2C")
    static let jovieText = Color(hex: "#F7F7F8")
    static let jovieTextSecondary = Color(hex: "#A7A7AD")
    static let jovieAction = Color.white
    static let jovieActionText = Color.black
    static let jovieMetricAccent = Color(hex: "#1EB4EA")
    static let jovieCream = Color(hex: JoviePalette.creamHex)

    // MARK: - Primary Colors
    static let linearPurple = Color(hex: "#5B63D3")
    static let linearBlue = Color(hex: "#3B82F6")
    static let linearAccent = Color(hex: "#7C7CEA")

    // MARK: - Background Colors
    static let linearBg = Color(hex: "#111111")  // Premium near-black
    static let linearCard = Color(hex: "#1A1A1A")  // Slightly lighter for cards
    static let linearBorder = Color(hex: "#2A2A2A")  // Subtle borders

    // MARK: - Text Colors
    static let linearText = Color(hex: "#F7F8F8")
    static let linearTextSecondary = Color(hex: "#9CA0A8")
    static let linearTextTertiary = Color(hex: "#8B8E95")  // Updated for WCAG AA compliance (4.5:1 contrast ratio)

    // MARK: - Liquid Glass Dark Mode (Apple Health-inspired)
    static let liquidBg = Color(hex: "#000000")  // True black for OLED
    static let liquidTextPrimary = Color(hex: "#F5F5F7")  // Off-white for reduced eye strain
    static let liquidAccent = Color(hex: "#00AFFF")  // Splash-ring blue accent

    // MARK: - Semantic Colors
    static let success = Color(hex: "#4CAF50")
    static let warning = Color(hex: "#FF9800")
    static let error = Color(hex: "#F44336")

    // MARK: - Metric Detail Palette
    static let metricCanvas = Color(hex: "#000000")
    static let metricCard = Color(hex: "#14161A")
    static let metricSurface = Color(hex: "#050507")
    static let metricAccent = Color(hex: "#1EB4EA")  // Blue 500 primary
    static let metricChartLine = Color(hex: "#1EB4EA")  // Blue 500 for primary series
    static let metricChartFillTop = Color(hex: "#301EB4EA")  // Blue 500 @ ~18% opacity (ARGB)
    static let metricChartFillBottom = Color(hex: "#001EB4EA")  // Blue 500 @ 0% opacity (ARGB)
    static let metricDeltaPositive = Color(hex: "#30D158")  // Green
    static let metricDeltaNegative = Color(hex: "#FF453A")  // System red
    static let metricTextPrimary = Color(hex: "#FFFFFF")
    static let metricTextSecondary = Color(hex: "#9AA0AA")
    static let metricTextTertiary = Color(hex: "#8A9099")
    static let metricCardBorder = Color(hex: "#1F2228")
    static let metricGridMajor = Color(hex: "#242830")
    static let metricGridMinor = Color(hex: "#1C1F26")
    static let metricAccentSteps = Color(hex: "#FF9F0A")
    // Same hues as Theme accentViolet/accentPink. #AF52DE was 4.39:1 on the metric card.
    static let metricAccentWeight = Color(hex: "#BF5AF2")
    static let metricAccentBodyFat = Color(hex: "#F45A9E")
    // Explicit values keep chart/icon accents above the non-text contrast
    // floor on the canonical metric card surface in light and dark contexts.
    static let metricAccentFFMI = Color(hex: "#54D9CE")
    static let metricAccentWaist = Color(hex: "#6EA8FF")

    // MARK: - State Colors
    static let linearDisabled = Color(hex: "#3A3A3A")
    static let linearDisabledText = Color(hex: "#5A5A5A")

    // MARK: - App Specific (Aliases for consistency)
    static let appBackground = jovieCanvas
    static let appCard = jovieSurface
    static let appBorder = jovieHairline
    static let appPrimary = jovieMetricAccent
    static let appSurfaceSecondary = jovieSurface
    static let appText = jovieText
    static let appTextPrimary = jovieText
    static let appTextSecondary = jovieTextSecondary
    static let appTextTertiary = linearTextTertiary
    static let appDisabled = linearDisabled
    static let appDisabledText = linearDisabledText
    static let appSuccess = success
    static let appWarning = warning
    static let appError = error
    static let appInfo = appPrimary
}

// MARK: - Hex Color Extension
extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let alpha, red, green, blue: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (alpha, red, green, blue) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (alpha, red, green, blue) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (alpha, red, green, blue) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (alpha, red, green, blue) = (1, 1, 1, 0)
        }

        self.init(
            .sRGB,
            red: Double(red) / 255,
            green: Double(green) / 255,
            blue: Double(blue) / 255,
            opacity: Double(alpha) / 255
        )
    }
}

/// Jovie design-system palette for the v2 surfaces (mirrors the LogYourBody
/// iOS .pen tokens). `JoviePalette` keeps serving the gate-off screens.
enum HomeV2Palette {
    static let canvas = Color(hex: "#060708")
    static let shell = Color(hex: "#07080A")
    static let card = Color(hex: "#131417")
    static let elevated = Color(hex: "#1A1B1E")
    static let floating = Color(hex: "#232427")
    static let ink = Color(hex: "#F4F5F7")
    static let secondary = Color(hex: "#A2A6AE")
    static let muted = Color(hex: "#8F95A0")
    static let quiet = Color(hex: "#858D9B")
    static let border = Color(hex: "#A8B0C3").opacity(0.10)
    static let borderStrong = Color(hex: "#A8B0C3").opacity(0.20)
    static let ion = Color(hex: "#2EA8FF")
    static let ultra = Color(hex: "#A67BFF")
    static let peri = Color(hex: "#7381FF")
    static let red = Color(hex: "#F72A36")
    /// Red for words on `floating`, where `red` falls under 4.5:1.
    static let redInk = Color(hex: "#FF6A64")
    static let pulse = Color(hex: "#F06AB4")
    static let composer = Color(hex: "#17181C")
    /// Third gray for units, placeholders and axis dates on `canvas` and `composer`.
    static let tertiary = Color(hex: "#7E828B")
    static let ctaFill = Color(hex: "#F8FAFD")
    static let ctaInk = Color(hex: "#030407")
    /// Sign-in drawer, recovery link and legal line (JOV-17949 drawer, 4.5:1 floor for legal).
    static let signInDrawer = Color(hex: "#0B0C0F")
    static let signInTrouble = Color(hex: "#A1A1AA")
    static let signInLegal = Color(hex: "#7A7A82")
}
