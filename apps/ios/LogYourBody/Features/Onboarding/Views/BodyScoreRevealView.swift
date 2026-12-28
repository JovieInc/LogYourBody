import SwiftUI
#if DEBUG
import OSLog
#endif

enum BodyScoreRevealPolicy {
    /// Comparison-group copy follows the entered sex at birth, with a neutral
    /// fallback when no sex was provided.
    static func percentileGroupLabel(for sex: BiologicalSex?) -> String {
        switch sex {
        case .male:
            return "men your age and height"
        case .female:
            return "women your age and height"
        default:
            return "people your age and height"
        }
    }

    /// Population ranges describe a comparison reference, never a personal target.
    static func referenceText(range: BodyScoreResult.ReferenceRange) -> String {
        let lowerBound = Int(range.lowerBound)
        let upperBound = Int(range.upperBound)
        return "Reference: \(lowerBound)–\(upperBound)% (\(range.label))"
    }

    static func referenceAccessibilityText(range: BodyScoreResult.ReferenceRange) -> String {
        let lowerBound = Int(range.lowerBound)
        let upperBound = Int(range.upperBound)
        return "Reference body fat: \(lowerBound) to \(upperBound) percent. \(range.label)."
    }

    /// Builds the share-card payload from the onboarding input, converting
    /// weight into the preferred measurement system and falling back to "--"
    /// when a metric is missing.
    static func makeSharePayload(input: BodyScoreInput, result: BodyScoreResult) -> BodyScoreSharePayload {
        let system = input.measurementPreference

        let weightValue: String
        let weightUnit: String

        if let weightKg = input.weight.inKilograms {
            switch system {
            case .metric:
                weightValue = String(format: "%.1f", weightKg)
                weightUnit = "kg"
            case .imperial:
                let pounds = weightKg * 2.20462
                weightValue = String(format: "%.1f", pounds)
                weightUnit = "lbs"
            }
        } else {
            weightValue = "--"
            weightUnit = system == .metric ? "kg" : "lbs"
        }

        let bodyFatValue: String
        if let bodyFat = input.bodyFat.percentage {
            bodyFatValue = String(format: "%.1f", bodyFat)
        } else {
            bodyFatValue = "--"
        }

        return BodyScoreSharePayload(
            score: result.score,
            scoreText: "\(result.score)",
            tagline: result.statusTagline,
            ffmiValue: String(format: "%.1f", result.ffmi),
            ffmiCaption: result.ffmiStatus,
            bodyFatValue: bodyFatValue,
            bodyFatCaption: "%",
            weightValue: weightValue,
            weightCaption: weightUnit,
            deltaText: nil,
            bodyFatPercentage: input.bodyFat.percentage,
            gender: input.sex?.rawValue,
            photoImage: nil
        )
    }
}

/// The first-run composition summary: weight split into fat mass and lean mass,
/// with the body-fat source named so an estimate is never presented as a measurement.
struct FatVsMuscleSummary: Equatable {
    let fatText: String
    let leanText: String
    let unitText: String
    let bodyFatPercentText: String
    let fatFraction: Double
    let sourceText: String

    init?(input: BodyScoreInput) {
        guard let weightKg = input.weight.inKilograms, weightKg > 0,
              let bodyFat = input.bodyFat.percentage, bodyFat > 0, bodyFat < 100 else {
            return nil
        }
        let fraction = bodyFat / 100
        let displayWeight: Double
        switch input.measurementPreference {
        case .metric:
            displayWeight = weightKg
            unitText = "kg"
        case .imperial:
            displayWeight = weightKg * 2.20462
            unitText = "lb"
        }
        let fat = (displayWeight * fraction).rounded()
        fatText = String(format: "%.0f", fat)
        leanText = String(format: "%.0f", displayWeight.rounded() - fat)
        bodyFatPercentText = String(format: "%.0f%%", bodyFat)
        fatFraction = fraction
        sourceText = Self.sourceText(for: input.bodyFat.source)
    }

    static func sourceText(for source: BodyFatInputSource) -> String {
        switch source {
        case .scan:
            return "Body fat from your scan"
        case .healthKit:
            return "Body fat from Apple Health"
        case .manualValue:
            return "Body fat you entered"
        case .visualEstimate:
            return "Body fat is a visual estimate"
        case .unspecified:
            return "Body fat source not recorded"
        }
    }

    var accessibilityLabel: String {
        "Fat \(fatText) \(unitText). Lean mass \(leanText) \(unitText). Body fat \(bodyFatPercentText). \(sourceText)."
    }
}

@MainActor
struct BodyScoreRevealView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    @ObservedObject var viewModel: OnboardingFlowViewModel
    @State private var isRevealed = false
    @State private var revealFinished = false
    @State private var summaryIsVisible = false
    @AccessibilityFocusState private var summaryFocused: Bool
    var analyticsTracker: AnalyticsTracking = AppServicePorts.analyticsTracker

    var body: some View {
        Group {
            if let summary = FatVsMuscleSummary(input: viewModel.bodyScoreInput) {
                reveal(summary)
            } else {
                BodyScoreLoadingView(viewModel: viewModel)
            }
        }
        .onAppear {
            #if DEBUG
            BodyScoreRevealTransitionDiagnostic.record("reveal.appear step=\(viewModel.currentStep.rawValue)")
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && revealFinished { recordImpression() }
        }
        #if DEBUG
        .onDisappear {
            BodyScoreRevealTransitionDiagnostic.record("reveal.disappear step=\(viewModel.currentStep.rawValue)")
        }
        #endif
    }

    private func reveal(_ summary: FatVsMuscleSummary) -> some View {
        SetupScreen(
            progress: viewModel.progress(for: .bodyScore), onBack: viewModel.goBack, screen: .bodyScoreReveal
        ) {
            SetupBackdrop(picture: .formLow)
        } content: {
            SetupSplit(summary: summary, comparison: comparison)
                .scaleEffect(isRevealed ? 1 : 0.98, anchor: .leading)
                .opacity(isRevealed ? 1 : 0)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spokenSummary(summary))
                .accessibilityIdentifier("body_score_reveal_fat_vs_muscle")
                .accessibilityFocused($summaryFocused)
                .onScrollVisibilityChange(threshold: 0.5) { visible in
                    summaryIsVisible = visible
                    if revealFinished { recordImpression() }
                }
                .onAppear { triggerRevealFeedback() }
                .onDisappear { summaryIsVisible = false }
        } footer: {
            SetupActionBar(
                quiet: SetupAction(
                    title: SetupCopy.changeNumbers, identifier: "body_score_reveal_change_button",
                    action: viewModel.changeNumbers
                ),
                main: SetupAction(
                    title: SetupCopy.next, identifier: "body_score_reveal_continue_button", action: moveOn
                )
            )
        }
    }

    private var comparison: ScanComparison? {
        viewModel.scanImport.flatMap {
            ScanComparison(scanImport: $0, system: viewModel.bodyScoreInput.measurementPreference)
        }
    }

    private func spokenSummary(_ summary: FatVsMuscleSummary) -> String {
        let change = viewModel.scanImport.flatMap {
            ScanChangePolicy.changeText(for: $0, system: viewModel.bodyScoreInput.measurementPreference)
        }
        return [summary.accessibilityLabel, change].compactMap(\.self).joined(separator: " ")
    }

    private func moveOn() {
        #if DEBUG
        BodyScoreRevealTransitionDiagnostic.record(
            "continue.begin step=\(viewModel.currentStep.rawValue) " +
            "authenticatedEmail=\(viewModel.hasAuthenticatedAccountEmail)"
        )
        #endif
        viewModel.goToNextStep()
        #if DEBUG
        BodyScoreRevealTransitionDiagnostic.record("continue.return step=\(viewModel.currentStep.rawValue)")
        #endif
    }

    private func triggerRevealFeedback() {
        withAnimation(
            reduceMotion ? nil : .easeOut(duration: SetupSplitLayout.revealDuration), completionCriteria: .removed
        ) {
            isRevealed = true
        } completion: {
            revealFinished = true
            recordImpression()
            summaryFocused = true
        }
        HapticManager.shared.successAction()
    }

    private func recordImpression() {
        viewModel.firstInsightImpression.recordIfEligible(
            summaryIsVisible: summaryIsVisible && FatVsMuscleSummary(input: viewModel.bodyScoreInput) != nil,
            sceneIsActive: scenePhase == .active,
            tracker: analyticsTracker
        )
    }
}

private enum SetupSplitLayout {
    static let revealDuration: Double = 0.25
    static let barHeight: CGFloat = 12
    static let barRadius: CGFloat = 4
    static let weightUnitRatio: CGFloat = 0.27
    static let restSize: CGFloat = 48
    static let restUnitRatio: CGFloat = 0.46
    static let restInk: Double = 0.84
    static let restFill: Double = 0.42
    static let earlierFill: Double = 0.42
    static let block: CGFloat = 32
    static let dayWidth: CGFloat = 56
}

/// Fat in large type and everything else under it. With an earlier scan, two
/// bars show the change instead of the split.
private struct SetupSplit: View {
    let summary: FatVsMuscleSummary
    let comparison: ScanComparison?

    var body: some View {
        VStack(alignment: .leading, spacing: SetupSplitLayout.block) {
            VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight / 2) {
                caption(SetupCopy.fat)
                SetupBigNumber(model: SetupNumberModel(
                    text: summary.fatText, unit: summary.unitText, unitRatio: SetupSplitLayout.weightUnitRatio
                ))
                if let comparison { caption(comparison.fatChange) }
            }
            if let comparison {
                VStack(spacing: HomeV2Tokens.Space.row) {
                    ForEach(comparison.bars) { bar in
                        scanBar(bar, unit: comparison.unit)
                    }
                }
            } else {
                splitBar
            }
            VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight / 2) {
                caption(SetupCopy.everythingElse)
                SetupBigNumber(model: SetupNumberModel(
                    text: summary.leanText,
                    unit: summary.unitText,
                    size: SetupSplitLayout.restSize,
                    unitRatio: SetupSplitLayout.restUnitRatio,
                    ink: HomeV2Tokens.Colors.ink.opacity(SetupSplitLayout.restInk)
                ))
                if let comparison { caption(comparison.leanChange) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .padding(.top, HomeV2Tokens.Space.heroTop)
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
            .foregroundStyle(HomeV2Tokens.Colors.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var splitBar: some View {
        SetupShareLayout(share: summary.fatFraction, gap: 2) {
            UnevenRoundedRectangle(
                topLeadingRadius: SetupSplitLayout.barHeight / 2, bottomLeadingRadius: SetupSplitLayout.barHeight / 2,
                bottomTrailingRadius: 2, topTrailingRadius: 2
            )
            .fill(HomeV2Tokens.Metric.bodyFat)
            UnevenRoundedRectangle(
                topLeadingRadius: 2, bottomLeadingRadius: 2,
                bottomTrailingRadius: SetupSplitLayout.barHeight / 2, topTrailingRadius: SetupSplitLayout.barHeight / 2
            )
            .fill(HomeV2Tokens.Colors.tertiary.opacity(SetupSplitLayout.restFill))
        }
        .frame(height: SetupSplitLayout.barHeight)
    }

    private func scanBar(_ bar: ScanComparison.Bar, unit: String) -> some View {
        HStack(spacing: HomeV2Tokens.Space.row) {
            Text(bar.date)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .frame(minWidth: SetupSplitLayout.dayWidth, alignment: .leading)
            SetupShareLayout(share: bar.share, gap: 0) {
                RoundedRectangle(cornerRadius: SetupSplitLayout.barRadius, style: .continuous)
                    .fill(HomeV2Tokens.Metric.bodyFat.opacity(bar.isLatest ? 1 : SetupSplitLayout.earlierFill))
                Color.clear
            }
            .frame(height: SetupSplitLayout.barHeight)
            Text("\(bar.fat) \(unit)")
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: .medium, relativeTo: .body)
                .monospacedDigit()
                .foregroundStyle(HomeV2Tokens.Colors.ink)
        }
    }
}

/// Two views side by side; the first takes `share` of the width.
private struct SetupShareLayout: Layout {
    let share: Double
    let gap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let room = max(bounds.width - gap, 0)
        let first = room * min(max(share, 0), 1)
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: first, height: bounds.height))
        subviews[1].place(
            at: CGPoint(x: bounds.minX + first + gap, y: bounds.minY),
            proposal: ProposedViewSize(width: room - first, height: bounds.height)
        )
    }
}

/// Once per in-memory first-run flow, never per account. Calculation and
/// navigation cannot invoke this: the revealed summary owns the callback.
struct FirstInsightImpression {
    static let gateKey = "growth_first_insight_rendered_v1"
    private(set) var hasRecorded = false

    mutating func recordIfEligible(
        summaryIsVisible: Bool,
        sceneIsActive: Bool,
        tracker: AnalyticsTracking
    ) {
        guard summaryIsVisible, sceneIsActive, !hasRecorded,
              tracker.isFeatureEnabled(flagKey: Self.gateKey) else { return }
        hasRecorded = true
        tracker.track(event: "first_insight_rendered")
    }
}

#Preview {
    let vm = OnboardingFlowViewModel()
    vm.bodyScoreInput.weight = WeightValue(value: 182, unit: .pounds)
    vm.bodyScoreInput.bodyFat = BodyFatValue(percentage: 18, source: .manualValue)
    vm.bodyScoreResult = BodyScoreResult(
        score: 82,
        ffmi: 21.4,
        leanPercentile: 78,
        ffmiStatus: "Advanced",
        bodyFatReferenceRange: .init(lowerBound: 10, upperBound: 15, label: "Lean"),
        statusTagline: "Solid base. Room to tighten up."
    )
    return BodyScoreRevealView(viewModel: vm)
        .preferredColorScheme(.dark)
}

#if DEBUG
/// Observes only the explicitly selected real XCTest onboarding fixture.
private enum BodyScoreRevealTransitionDiagnostic {
    private static let logger = Logger(subsystem: "com.logyourbody.reveal-transition-diagnostic", category: "fixture")

    @MainActor
    static func record(_ message: @autoclosure () -> String) {
        let process = ProcessInfo.processInfo
        guard process.arguments.contains("-lybUITestBodyScoreOnboardingFixture"),
              process.arguments.contains("-lybUITestRevealTransitionDiagnostic"),
              let session = process.environment["XCTestSessionIdentifier"],
              UUID(uuidString: session) != nil,
              let bundle = process.environment["XCTestBundlePath"],
              bundle.hasSuffix("/LogYourBodyUITests.xctest") else { return }
        let value = message()
        logger.notice("\(value, privacy: .public)")
    }
}
#endif
