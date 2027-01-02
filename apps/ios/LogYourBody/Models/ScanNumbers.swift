//
// ScanNumbers.swift
// LogYourBody
//
import Foundation

/// One scan's numbers, in kilograms, from a report or from what is saved.
struct ScanNumbers: Identifiable, Equatable, Sendable {
    let id: String
    let date: Date?
    let weight: Double?
    let bodyFat: Double?
    let lean: Double?
    let bone: Double?

    var fat: Double? {
        guard let weight, let bodyFat else { return nil }
        return weight * bodyFat / 100
    }

    /// Everything that isn't fat, the way the rest of the app counts it. A
    /// report's own lean number stands in when it came without a weight.
    private static func lean(weight: Double?, bodyFat: Double?, reported: Double?) -> Double? {
        guard let weight, let bodyFat else { return reported }
        return weight * (1 - bodyFat / 100)
    }

    init(id: String, date: Date?, weight: Double?, bodyFat: Double?, reportedLean: Double? = nil, bone: Double? = nil) {
        self.id = id
        self.date = date
        self.weight = weight
        self.bodyFat = bodyFat
        self.lean = Self.lean(weight: weight, bodyFat: bodyFat, reported: reportedLean)
        self.bone = bone
    }

    init(_ scan: DexaPDFScan, index: Int) {
        self.init(
            id: "\(index)-\(scan.date)",
            date: Self.day(scan.date),
            weight: scan.weight > 0 ? Self.kilograms(scan.weight, unit: scan.weightUnit) : nil,
            bodyFat: scan.bodyFatPercentage,
            bone: scan.boneMass.map { Self.kilograms($0, unit: scan.weightUnit) }
        )
    }

    init(_ result: DexaResult) {
        let unit = result.scanWeightUnit ?? "kg"
        let reported = result.reportedMeasurements?.knownMeasurements.first { $0.kind == .leanMass || $0.kind == .fatFreeMass }
        self.init(
            id: result.id,
            date: result.acquireTime.map { Self.day($0, source: result.externalSource) },
            weight: result.scanWeight.map { Self.kilograms($0, unit: unit) },
            bodyFat: result.bodyFatPercentage,
            reportedLean: reported.map { Self.kilograms($0.value, unit: $0.unit.rawValue) },
            bone: result.boneMass.map { Self.kilograms($0, unit: unit) }
        )
    }

    /// A report says only the day, like 2026-12-15, so it is that day here too.
    static func day(_ text: String, calendar: Calendar = .current) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, parts[0] > 1_900, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    /// Report days are kept as midnight in Greenwich, which is the day before in America.
    static func day(_ time: Date, source: String, calendar: Calendar = .current) -> Date {
        guard source.lowercased().hasSuffix("pdf") || source == BodyMetricSource.pdfImport.rawValue else { return time }
        var greenwich = Calendar(identifier: .gregorian)
        greenwich.timeZone = .gmt
        let parts = greenwich.dateComponents([.year, .month, .day, .hour, .minute, .second], from: time)
        guard parts.hour == 0, parts.minute == 0, parts.second == 0 else { return time }
        return calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: 12)) ?? time
    }

    private static func kilograms(_ value: Double, unit: String) -> Double {
        let unit = unit.lowercased()
        if unit == "g" { return value / 1_000 }
        return unit.hasPrefix("lb") || unit.hasPrefix("pound") ? UnitConversion.lbsToKg(value) : value
    }
}

enum ScanText {
    static func percent(_ value: Double) -> String { String(format: "%.1f", value) }

    static func mass(_ kilograms: Double, system: MeasurementSystem) -> String {
        String(format: "%.1f", system == .imperial ? UnitConversion.kgToLbs(kilograms) : kilograms)
    }

    static func unit(_ system: MeasurementSystem) -> String { system == .imperial ? "lb" : "kg" }

    static func day(_ date: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        return date.formatted(style.month(.wide).day())
    }
}
