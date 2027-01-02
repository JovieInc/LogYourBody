//
// BodyMetricAppIntents.swift
// LogYourBody
//
import AppIntents
import Foundation
import SwiftUI
import UIKit

enum BodyMetricIntentWeightUnit: String, AppEnum {
    case pounds
    case kilograms

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Weight Unit")
    static var caseDisplayRepresentations: [BodyMetricIntentWeightUnit: DisplayRepresentation] = [
        .pounds: DisplayRepresentation(title: "Pounds", subtitle: "lbs"),
        .kilograms: DisplayRepresentation(title: "Kilograms", subtitle: "kg")
    ]

    var storageUnit: String {
        switch self {
        case .pounds:
            return "lbs"
        case .kilograms:
            return "kg"
        }
    }
}

struct LogWeightIntent: AppIntent {
    static var title: LocalizedStringResource = "Log Weight"
    static var description = IntentDescription("Log a body weight measurement in LogYourBody.")
    /// Stays out of the app; it opens only to type a weight that didn't save.
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }
    /// On a locked phone iOS asks for Face ID or the passcode first, then logs, instead of refusing.
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$weight) \(\.$unit)")
    }

    /// Empty from the Action button, so `perform()` can ask with the unit in the question.
    @Parameter(title: "Weight")
    var weight: Double?

    @Parameter(title: "Unit")
    var unit: BodyMetricIntentWeightUnit

    /// Set once per intent instance. `perform()` is nonmutating, so a retry of
    /// this invocation keeps the same record and operation. A new intent is a new log.
    let recordId: String
    let operationId: String

    init() {
        recordId = UUID().uuidString
        operationId = UUID().uuidString
        unit = MeasurementSystem.preferredFromDefaults == .metric ? .kilograms : .pounds
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let protectedDataAvailable = await MainActor.run {
            UIApplication.shared.isProtectedDataAvailable
        }
        let service = BodyMetricLoggingService.shared
        let lastWeight = try await service.lastWeightInKilograms()
        let value: Double
        if let weight {
            value = weight
        } else {
            value = try await $weight.requestValue(IntentDialog(stringLiteral: WeighInShortcutCopy.question(unit)))
        }
        if let lastWeight, WeighInShortcutPolicy.isFarOff(value, unit: unit, lastKilograms: lastWeight) {
            try await requestConfirmation(
                actionName: .log,
                dialog: IntentDialog(stringLiteral: WeighInShortcutCopy.farOff(value, unit: unit, lastKilograms: lastWeight))
            )
        }

        do {
            let result = try await service.log(
                weight: String(value),
                bodyFat: nil,
                unit: unit.storageUnit,
                identity: BodyMetricLogIdentity(recordId: recordId, operationId: operationId),
                protectedDataAvailable: protectedDataAvailable
            )
            return .result(dialog: IntentDialog(stringLiteral: result.dialog))
        } catch where WeighInShortcutPolicy.isFailedSave(error) {
            guard systemContext.currentMode.canContinueInForeground else { throw BodyMetricLoggingError.notSaved }
            try await continueInForeground(IntentDialog(stringLiteral: WeighInShortcutCopy.notSaved), alwaysConfirm: true)
            await WeighInRoute.shared.open()
            return .result(dialog: IntentDialog(stringLiteral: WeighInShortcutCopy.typeItHere))
        }
    }
}

struct LogBodyFatIntent: AppIntent {
    static var title: LocalizedStringResource = "Log Body Fat"
    static var description = IntentDescription("Log a body fat percentage in LogYourBody.")
    static var openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$bodyFatPercentage)% body fat")
    }

    @Parameter(
        title: "Body Fat Percentage",
        requestValueDialog: "What body fat percentage do you want to log?"
    )
    var bodyFatPercentage: Double

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let result = try await BodyMetricLoggingService.shared.log(
            weight: nil,
            bodyFat: String(bodyFatPercentage),
            unit: MeasurementSystem.preferredFromDefaults.weightUnit
        )

        return .result(dialog: IntentDialog(stringLiteral: result.dialog))
    }
}

struct ShowLatestMetricsIntent: AppIntent {
    static var title: LocalizedStringResource = "Show Latest Metrics"
    static var description = IntentDescription("Show the latest logged weight and body fat values.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let latest = try await BodyMetricLoggingService.shared.latestMetricsSummary()

        return .result(dialog: IntentDialog(stringLiteral: latest.dialog)) {
            LatestMetricsIntentSnippet(summary: latest)
        }
    }
}

/// The newest numbers on a card: weight and when it was, body fat beside it.
/// Siri draws the card itself, light or dark, so the words follow it.
struct LatestMetricsIntentSnippet: View {
    let summary: BodyMetricLatestSummary
    var system = MeasurementSystem.preferredFromDefaults
    var now = Date()
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: HomeV2Tokens.Space.row))
            : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: HomeV2Tokens.Space.compact))
        layout {
            if let weight = summary.metrics.weight {
                number(
                    ScanText.mass(weight, system: system), ScanText.unit(system),
                    size: HomeV2Tokens.TypeSize.progressValue, label: LatestMetricsText.time(summary.metrics.date, now: now)
                )
            }
            if summary.metrics.weight != nil { Spacer(minLength: 0) }
            if let bodyFat = summary.metrics.bodyFatPercentage {
                number(ScanText.percent(bodyFat), "%", size: HomeV2Tokens.Space.margin, label: HomeV2ContextCopy.bodyFat)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(HomeV2Tokens.Space.inset)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary.dialog)
    }

    private func number(_ value: String, _ unit: String, size: CGFloat, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.custom(HomeV2Tokens.Editor.familyName, fixedSize: size).weight(.semibold))
                Text(unit)
                    .font(.custom(HomeV2Tokens.Editor.familyName, fixedSize: size * HomeV2Tokens.TypeSize.bigNumberUnitRatio))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Text(label)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                .foregroundStyle(.secondary)
        }
    }
}

enum LatestMetricsText {
    /// Today, 7:04 AM. Another day says its date.
    static func time(_ date: Date, now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let day = calendar.isDate(date, inSameDayAs: now) ? "Today" : date.formatted(style.month(.abbreviated).day())
        guard let time = HomeV2Provenance.timeText(for: date, calendar: calendar) else { return day }
        return "\(day), \(time)"
    }
}

struct LogYourBodyAppShortcuts: AppShortcutsProvider {
    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogWeightIntent(),
            phrases: [
                "Log my weight in \(.applicationName)",
                "Record my weight with \(.applicationName)"
            ],
            shortTitle: "Log Weight",
            systemImageName: "scalemass"
        )

        AppShortcut(
            intent: LogBodyFatIntent(),
            phrases: [
                "Log my body fat in \(.applicationName)",
                "Record body fat with \(.applicationName)"
            ],
            shortTitle: "Log Body Fat",
            systemImageName: "percent"
        )

        AppShortcut(
            intent: ShowLatestMetricsIntent(),
            phrases: [
                "Show my latest metrics in \(.applicationName)",
                "Show my current weight in \(.applicationName)"
            ],
            shortTitle: "Latest Metrics",
            systemImageName: "chart.line.uptrend.xyaxis"
        )
    }
}
