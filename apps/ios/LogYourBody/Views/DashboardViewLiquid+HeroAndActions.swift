import SwiftUI
import UIKit

extension DashboardViewLiquid {
    func bodyScoreText() -> (score: Int, scoreText: String, tagline: String) {
        _ = bodyScoreRefreshToken
        let hasHeight = authManager.currentUser?.profile?.height != nil

        if let dynamic = dynamicBodyScoreResult() {
            return (dynamic.score, "\(dynamic.score)", dynamic.statusTagline)
        }

        if hasHeight, let result = latestBodyScoreResult() {
            return (result.score, "\(result.score)", result.statusTagline)
        }

        let missingTagline = hasHeight ? "Complete onboarding to unlock" : "Add your height to unlock"
        return (0, "--", missingTagline)
    }

    func heroFFMIValue() -> String {
        if let metric = currentMetric, let ffmi = heroInterpolationCache.values(for: metric).ffmi {
            return String(format: "%.1f", ffmi)
        }

        if let result = latestBodyScoreResult() {
            return String(format: "%.1f", result.ffmi)
        }

        return "--"
    }

    func heroFFMICaption() -> String {
        if let metric = currentMetric, let ffmi = heroInterpolationCache.values(for: metric).ffmi {
            let genderString = authManager.currentUser?.profile?.gender?.lowercased() ?? ""
            let isFemale = genderString.contains("female") || genderString.contains("woman")
            let sex: BiologicalSex = isFemale ? .female : .male
            let status = descriptiveHeroFFMIStatus(ffmi, sex: sex)

            if let delta = heroFFMIDelta30d() {
                let trend = heroTrendCaption(delta: delta, unit: "")
                return "\(trend) · \(status)"
            }

            return status
        }

        if let result = latestBodyScoreResult() {
            return result.ffmiStatus
        }

        return "FFMI"
    }

    private func descriptiveHeroFFMIStatus(_ ffmi: Double, sex: BiologicalSex) -> String {
        switch sex {
        case .male:
            switch ffmi {
            case ..<18:
                return "Developing"
            case 18..<20:
                return "Solid base"
            case 20..<22.5:
                return "Athletic"
            case 22.5..<25:
                return "Advanced"
            default:
                return "Elite"
            }
        case .female:
            switch ffmi {
            case ..<13:
                return "Developing"
            case 13..<15:
                return "Solid base"
            case 15..<17:
                return "Athletic"
            case 17..<19:
                return "Advanced"
            default:
                return "Elite"
            }
        }
    }

    func heroBodyFatValue() -> String {
        let base = formatBodyFatValue(currentMetric?.bodyFatPercentage)
        guard base != "–" else { return base }
        return "\(base)%"
    }

    func heroBodyFatCaption() -> String {
        PhotoTimelineHUDPolicy.metricCaption(
            trend: heroBodyFatDelta30d().map { heroTrendCaption(delta: $0, unit: "%") }
        )
    }

    private var heroWeightMetric: BodyMetrics? {
        // A deliberate timeline selection remains historical. The default hero
        // uses the newest eligible measurement, regardless of import order.
        if selectedIndex > 0 || (HomeV2Policy.isEnabled() && !isHomeV2CheckIn) { return currentMetric }
        return DashboardMetricFormatting.currentWeight(in: bodyMetrics)
    }

    func heroWeightValue() -> String {
        let base = heroWeightMetric.map {
            formatTrendWeightHeadline($0, usesTrend: weightUsesTrend)
        } ?? "–"
        guard base != "–" else { return base }
        return "\(base) \(weightUnit)"
    }

    func heroWeightCaption() -> String {
        guard let metric = heroWeightMetric else { return "Weight" }
        let date = DashboardMetricFormatting.readingDateLabel(effectiveDate: metric.effectiveDate)
        let trend = PhotoTimelineHUDPolicy.metricCaption(
            trend: heroWeightDelta30d().map { heroTrendCaption(delta: $0, unit: currentMeasurementSystem.weightUnit) }
        )
        return "\(date) · \(trend)"
    }

    func latestBodyScoreResult() -> BodyScoreResult? {
        BodyScoreCache.shared.latestResult(for: authManager.currentUser?.id)
    }

    private func dynamicBodyScoreResult() -> BodyScoreResult? {
        guard let metric = currentMetric else {
            return nil
        }

        return bodyScoreResult(for: metric)
    }

    func bodyScoreResult(for metric: BodyMetrics) -> BodyScoreResult? {
        guard let sexAndBirthYear = resolveSexAndBirthYear(),
              let heightCm = resolveHeightCm(),
              let bodyFat = resolveBodyFat(for: metric),
              let weightKg = resolveWeightKg(for: metric) else {
            return nil
        }

        let heightValue = HeightValue(value: heightCm, unit: .centimeters)
        let weightValue = WeightValue(value: weightKg, unit: .kilograms)
        let bodyFatValue = BodyFatValue(percentage: bodyFat, source: .manualValue)
        let healthSnapshot = HealthImportSnapshot(
            heightCm: heightCm,
            weightKg: weightKg,
            bodyFatPercentage: bodyFat,
            birthYear: sexAndBirthYear.birthYear
        )

        let system = currentMeasurementSystem
        let input = BodyScoreInput(
            sex: sexAndBirthYear.sex,
            birthYear: sexAndBirthYear.birthYear,
            height: heightValue,
            weight: weightValue,
            bodyFat: bodyFatValue,
            measurementPreference: system,
            healthSnapshot: healthSnapshot
        )

        guard input.isReadyForCalculation else { return nil }

        let context = BodyScoreCalculationContext(input: input, calculationDate: metric.date)
        let calculator = BodyScoreCalculator()

        guard let result = try? calculator.calculateScore(context: context) else {
            return nil
        }

        return result
    }

    private func resolveSexAndBirthYear() -> (sex: BiologicalSex, birthYear: Int)? {
        guard let profile = authManager.currentUser?.profile else {
            return nil
        }

        let genderString = profile.gender?.lowercased() ?? ""
        let sex: BiologicalSex
        if genderString.contains("female") || genderString.contains("woman") {
            sex = .female
        } else if genderString.contains("male") || genderString.contains("man") {
            sex = .male
        } else {
            return nil
        }

        let birthYear: Int?
        if let dateOfBirth = profile.dateOfBirth {
            birthYear = ProfileBirthDatePolicy.year(from: dateOfBirth)
        } else {
            birthYear = nil
        }

        guard let resolvedBirthYear = birthYear else {
            return nil
        }

        return (sex: sex, birthYear: resolvedBirthYear)
    }

    private func resolveHeightCm() -> Double? {
        guard let heightCm = authManager.currentUser?.profile?.height, heightCm > 0 else {
            return nil
        }
        return heightCm
    }

    private func resolveBodyFat(for metric: BodyMetrics) -> Double? {
        metric.bodyFatPercentage ?? heroInterpolationCache.values(for: metric).bodyFat
    }

    private func resolveWeightKg(for metric: BodyMetrics) -> Double? {
        heroInterpolationCache.values(for: metric).trendWeight ?? metric.weight
    }

    func heroBodyScoreDeltaText() -> String? {
        let scorePoints = filteredMetrics(for: .month1)
            .sorted { $0.date < $1.date }
            .compactMap { metric -> (date: Date, score: Int)? in
                guard let result = bodyScoreResult(for: metric) else {
                    return nil
                }
                return (metric.date, result.score)
            }

        guard let first = scorePoints.first,
              let last = scorePoints.last,
              scorePoints.count >= 2,
              first.date < last.date else {
            return nil
        }

        let delta = last.score - first.score
        guard delta != 0 else {
            return nil
        }

        return "\(formatDelta(delta: Double(delta), unit: "")) last 30d"
    }

    // MARK: - Hero Tile 30d Trends

    private func heroTrendCaption(delta: Double, unit: String) -> String {
        if abs(delta) < 0.001 {
            return "No change last 30d"
        }

        let directionSymbol = delta > 0 ? "↑" : "↓"
        let formatted = formatDelta(delta: delta, unit: unit)
        return "\(directionSymbol) \(formatted) last 30d"
    }

    func heroWeightDelta30d() -> Double? {
        let system = currentMeasurementSystem
        let recentMetrics = filteredMetrics(for: .month1)

        let stats = computeRangeStats(
            metrics: recentMetrics,
            valueProvider: { metric in
                guard let weight = metric.weight else { return nil }
                return convertWeight(weight, to: system) ?? weight
            }
        )

        guard let stats else {
            return nil
        }

        return stats.delta
    }

    func heroBodyFatDelta30d() -> Double? {
        let recentMetrics = filteredMetrics(for: .month1)

        let stats = computeRangeStats(
            metrics: recentMetrics,
            valueProvider: { heroInterpolationCache.values(for: $0).bodyFat }
        )

        guard let stats else {
            return nil
        }

        return stats.delta
    }

    func heroFFMIDelta30d() -> Double? {
        let recentMetrics = filteredMetrics(for: .month1)

        let stats = computeRangeStats(
            metrics: recentMetrics,
            valueProvider: { heroInterpolationCache.values(for: $0).ffmi }
        )

        guard let stats else {
            return nil
        }

        return stats.delta
    }

    func makeBodyScoreSharePayload(
        metric: BodyMetrics? = nil,
        photoImageOverride: UIImage? = nil
    ) -> BodyScoreSharePayload? {
        let selectedMetric = metric ?? currentMetric
        let calculatedResult = selectedMetric.flatMap { bodyScoreResult(for: $0) }
        let cachedResult = latestBodyScoreResult()

        let bodyScore: (score: Int, scoreText: String, tagline: String)
        if let result = calculatedResult ?? cachedResult {
            bodyScore = (result.score, "\(result.score)", result.statusTagline)
        } else {
            bodyScore = bodyScoreText()
        }

        // Avoid prompting to share when the score is effectively missing
        guard bodyScore.score > 0 else {
            return nil
        }

        let ffmiValue = calculatedResult.map { String(format: "%.1f", $0.ffmi) } ?? heroFFMIValue()
        let ffmiCaption = calculatedResult?.ffmiStatus ?? heroFFMICaption()
        let bodyFatValue = heroBodyFatValue()
        let bodyFatCaption = heroBodyFatCaption()
        let weightValue = heroWeightValue()
        let weightCaption = heroWeightCaption()
        let deltaText = heroBodyScoreDeltaText()

        return BodyScoreSharePayload(
            score: bodyScore.score,
            scoreText: bodyScore.scoreText,
            tagline: bodyScore.tagline,
            ffmiValue: ffmiValue,
            ffmiCaption: ffmiCaption,
            bodyFatValue: bodyFatValue,
            bodyFatCaption: bodyFatCaption,
            weightValue: weightValue,
            weightCaption: weightCaption,
            deltaText: deltaText,
            bodyFatPercentage: selectedMetric?.bodyFatPercentage ?? currentMetric?.bodyFatPercentage,
            gender: authManager.currentUser?.profile?.gender,
            photoImage: photoImageOverride ?? sharePhotoImage(for: selectedMetric)
        )
    }

    private func sharePhotoImage(for metric: BodyMetrics?) -> UIImage? {
        guard selectedDefaultHomeMode == .photo,
              let photoUrl = metric?.photoUrl,
              !photoUrl.isEmpty else {
            return nil
        }

        return OptimizedProgressPhotoView.cachedImage(for: photoUrl)
    }
}
