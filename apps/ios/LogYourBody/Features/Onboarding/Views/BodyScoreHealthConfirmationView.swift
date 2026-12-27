import SwiftUI

enum HealthConfirmationDisplayPolicy {
    enum Source: Equatable {
        case healthKit
        case entered
        case scan
        case visualEstimate
        case unknown
    }

    struct ResolvedMetric: Equatable {
        let value: Double
        let source: Source
        let date: Date?
    }

    /// Explicit entries override older Health snapshots; legacy inputs without
    /// provenance retain snapshot priority. The value uses the requested unit.
    static func weight(
        input: BodyScoreInput, preferredUnit: WeightUnit = .kilograms
    ) -> ResolvedMetric? {
        let stored = preferredUnit == .kilograms ? input.weight.inKilograms : input.weight.inPounds
        if let stored {
            switch input.weightSource {
            case .manual:
                return ResolvedMetric(value: stored, source: .entered, date: nil)
            case .scan:
                return ResolvedMetric(value: stored, source: .scan, date: nil)
            case .healthKit, nil:
                break
            }
        }
        if let kilograms = input.healthSnapshot.weightKg {
            let value = preferredUnit == .kilograms ? kilograms : kilograms * 2.2046226218
            return ResolvedMetric(value: value, source: .healthKit, date: input.healthSnapshot.weightDate)
        }
        guard let stored else { return nil }
        let source: Source = input.weightSource == .healthKit ? .healthKit : .unknown
        return ResolvedMetric(value: stored, source: source, date: nil)
    }

    static func bodyFat(input: BodyScoreInput) -> ResolvedMetric? {
        if let percentage = input.bodyFat.percentage {
            switch input.bodyFat.source {
            case .manualValue:
                return ResolvedMetric(value: percentage, source: .entered, date: nil)
            case .scan:
                return ResolvedMetric(value: percentage, source: .scan, date: nil)
            case .visualEstimate:
                return ResolvedMetric(value: percentage, source: .visualEstimate, date: nil)
            case .healthKit, .unspecified:
                break
            }
        }
        if let percentage = input.healthSnapshot.bodyFatPercentage {
            return ResolvedMetric(value: percentage, source: .healthKit, date: input.healthSnapshot.bodyFatDate)
        }
        guard let percentage = input.bodyFat.percentage else { return nil }
        let source: Source = input.bodyFat.source == .healthKit ? .healthKit : .unknown
        return ResolvedMetric(value: percentage, source: source, date: nil)
    }

    static func sourceText(for metric: ResolvedMetric, now: Date = Date()) -> String {
        switch metric.source {
        case .healthKit:
            guard let date = metric.date else { return "From Apple Health" }
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .full
            let relativeDate = formatter.localizedString(for: date, relativeTo: now)
            return "From Apple Health · Last logged \(relativeDate)"
        case .entered:
            return "Entered by you"
        case .scan:
            return "From your scan"
        case .visualEstimate:
            return "Visual estimate"
        case .unknown:
            return "Source not recorded"
        }
    }

    /// Renders a centimeter height as feet/inches, e.g. 178 cm → 5' 10".
    static func imperialHeightString(fromCentimeters centimeters: Double) -> String {
        guard centimeters > 0, HeightEntryPolicy.isRepresentableCentimeters(centimeters),
              let inchesTotal = Int(exactly: (centimeters / 2.54).rounded()) else { return "—" }
        let feet = inchesTotal / 12
        let inches = inchesTotal % 12
        return "\(feet)' \(inches)\""
    }

    /// Shows the preferred unit first with the converted value in parentheses.
    static func formattedHeight(centimeters: Double, system: MeasurementSystem) -> String {
        guard centimeters > 0, HeightEntryPolicy.isRepresentableCentimeters(centimeters),
              let roundedCentimeters = Int(exactly: centimeters.rounded()) else { return "—" }
        switch system {
        case .metric:
            return "\(roundedCentimeters) cm (\(imperialHeightString(fromCentimeters: centimeters)))"
        case .imperial:
            let imperial = imperialHeightString(fromCentimeters: centimeters)
            return "\(imperial) (\(roundedCentimeters) cm)"
        }
    }

    /// One height in the person's own unit: 5′ 10″ or 178 cm.
    static func shortHeight(centimeters: Double?, system: MeasurementSystem) -> String? {
        guard let centimeters, centimeters > 0, HeightEntryPolicy.isRepresentableCentimeters(centimeters),
              let inches = Int(exactly: (centimeters / 2.54).rounded()),
              let rounded = Int(exactly: centimeters.rounded()) else { return nil }
        return system == .metric ? "\(rounded) cm" : "\(inches / 12)′ \(inches % 12)″"
    }

    /// Whole-number weight display in the requested unit.
    static func formatWeight(value: Double, unit: WeightUnit) -> String {
        let rounded = value.rounded()
        switch unit {
        case .kilograms:
            return String(format: "%.0f kg", rounded)
        case .pounds:
            return String(format: "%.0f lbs", rounded)
        }
    }

    static func formatWeight(fromKilograms kilograms: Double, unit: WeightUnit) -> String {
        switch unit {
        case .kilograms:
            return formatWeight(value: kilograms, unit: .kilograms)
        case .pounds:
            return formatWeight(value: kilograms * 2.2046226218, unit: .pounds)
        }
    }

    static func preferredWeightString(input: BodyScoreInput, preferredUnit: WeightUnit) -> String? {
        guard let metric = weight(input: input, preferredUnit: preferredUnit) else { return nil }
        return formatWeight(value: metric.value, unit: preferredUnit)
    }

    /// Health-imported height wins over the stored entry; nil when neither exists.
    static func preferredHeightString(input: BodyScoreInput, system: MeasurementSystem) -> String? {
        let centimeters = input.healthSnapshot.heightCm ?? input.height.inCentimeters
        guard let centimeters, centimeters > 0,
              HeightEntryPolicy.isRepresentableCentimeters(centimeters) else { return nil }
        return formattedHeight(centimeters: centimeters, system: system)
    }

    static func preferredBodyFatString(input: BodyScoreInput) -> String? {
        guard let metric = bodyFat(input: input) else { return nil }
        return String(format: "%.1f%%", metric.value)
    }
}

struct BodyScoreHealthConfirmationView: View {
    @ObservedObject var viewModel: OnboardingFlowViewModel

    private struct Reading: Identifiable {
        let title: String
        let value: String
        var unit: String?
        var date: Date?
        let id: String
    }

    var body: some View {
        if readings.isEmpty {
            nothingCameIn
        } else {
            whatCameIn
        }
    }

    private var whatCameIn: some View {
        SetupScreen(
            progress: viewModel.progress(for: .healthConfirmation),
            onBack: viewModel.goBack,
            screen: .confirmImportedData
        ) {
            SetupBackdrop(picture: .formLow, isMirrored: true)
        } content: {
            VStack(spacing: 0) {
                SetupQuestion(title: SetupCopy.importedTitle)
                    .padding(.bottom, HomeV2Tokens.Space.margin)
                ForEach(readings) { reading in
                    SetupValueRow(
                        title: reading.title, value: reading.value, unit: reading.unit, date: reading.date,
                        identifier: reading.id
                    )
                }
                if let steps = viewModel.healthKitManager.latestStepCount {
                    SetupValueRow(
                        title: "Steps", value: steps.formatted(), date: Date(), identifier: "setup_health_steps"
                    )
                }
            }
        } footer: {
            SetupActionBar(
                quiet: SetupAction(
                    title: SetupCopy.fixSomething, identifier: "body_score_onboarding_fix_import_button",
                    action: viewModel.changeNumbers
                ),
                main: SetupAction(
                    title: SetupCopy.thatsMe, identifier: "body_score_onboarding_confirm_import_button",
                    action: viewModel.goToNextStep
                )
            )
        }
    }

    private var nothingCameIn: some View {
        SetupScreen(
            progress: viewModel.progress(for: .healthConfirmation),
            onBack: viewModel.goBack,
            screen: .confirmImportedData,
            contentAlignment: .bottom
        ) {
            SetupBackdrop(picture: .formTall, isMirrored: true)
        } content: {
            SetupHeadline(title: SetupCopy.importedEmpty)
                .padding(.horizontal, SetupLayout.headlineInset)
                .padding(.bottom, SetupLayout.headlineBottom)
        } footer: {
            SetupActionBar(
                main: SetupAction(
                    title: SetupCopy.typeNumbers, identifier: "body_score_onboarding_enter_manually_button",
                    action: viewModel.skipHealthKit
                )
            )
        }
    }

    private var readings: [Reading] {
        let input = viewModel.bodyScoreInput
        var readings: [Reading] = []
        if let weight = HealthConfirmationDisplayPolicy.weight(input: input, preferredUnit: viewModel.weightUnit) {
            readings.append(Reading(
                title: "Weight", value: Self.oneDecimal(weight.value),
                unit: viewModel.weightUnit == .kilograms ? "kg" : "lb", date: weight.date, id: "setup_health_weight"
            ))
        }
        if let bodyFat = HealthConfirmationDisplayPolicy.bodyFat(input: input) {
            readings.append(Reading(
                title: SetupCopy.bodyFat, value: Self.oneDecimal(bodyFat.value), unit: "%", date: bodyFat.date,
                id: "setup_health_body_fat"
            ))
        }
        if let height = HealthConfirmationDisplayPolicy.shortHeight(
            centimeters: input.healthSnapshot.heightCm ?? input.height.inCentimeters,
            system: input.measurementPreference
        ) {
            readings.append(Reading(title: "Height", value: height, id: "setup_health_height"))
        }
        return readings
    }

    private static func oneDecimal(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }
}

#Preview {
    BodyScoreHealthConfirmationView(viewModel: OnboardingFlowViewModel())
        .preferredColorScheme(.dark)
}
