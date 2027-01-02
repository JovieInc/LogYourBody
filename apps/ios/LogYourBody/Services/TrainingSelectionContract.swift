import Foundation

enum TrainingSelectionPolicy {
    static let featureGate = "exercise_selection_v1"
}

struct TrainingSelectionContext: Codable, Equatable, Sendable {
    var gymId: String
    var availableEquipment: [String]
    var excludedConcerns: [String]
    var setupNote: String?
}

struct TrainingSelectionRequest: Encodable, Equatable, Sendable {
    let sessionId: String
    let exerciseId: String
    let context: TrainingSelectionContext
}

struct TrainingSelectionResponse: Decodable, Equatable, Sendable {
    struct Review: Decodable, Equatable, Sendable {
        struct Option: Decodable, Equatable, Identifiable, Sendable {
            let variantId: String
            let reason: String
            let name: String
            let setup: TrainingVariantSetup
            var id: String { variantId }
            var reasonText: String {
                switch reason {
                case "supported_exercise_previously_tolerated": "Different exercise · repeatedly tolerated in this gym"
                case "supported_setup_previously_tolerated": "Same exercise setup · repeatedly tolerated in this gym"
                case "supported_exercise_trial": "Different exercise · supported option to try"
                default: "Same exercise setup · supported option to try"
                }
            }
        }
        let sessionId: String
        let exerciseId: String
        let revision: Int
        let status: String
        let context: TrainingSelectionContext
        let preferredContext: TrainingSelectionContext?
        let options: [Option]
        let message: String
    }
    let version: Int
    let review: Review
}

struct TrainingVariantSetup: Codable, Equatable, Sendable {
    struct Metadata: Codable, Equatable, Sendable {
        let targetRegion: String
        let support: String
        let romSetupCaveat: String
    }
    struct Demand: Codable, Equatable, Sendable {
        let level: String
        let basis: String
        let note: String
    }
    struct Pulley: Codable, Equatable, Sendable {
        let height: String
        let attachment: String
    }
    let requires: [String]
    let bodyPosition: String
    let torsoSupport: String
    let trunkDemand: Demand
    let benchAngleDeg: Double?
    let pulley: Pulley?
    let cues: [String]
    var variantMetadata: Metadata?
}

struct TrainingFeedbackContext: Codable, Equatable, Sendable {
    let exerciseId: String
    let setNumber: Int
    var reps: Int?
    var loadKg: Double?
    var rir: Int?
    var gymId: String?
    var availableEquipment: [String]?
    var setup: String?
    var romRestriction: String?
}

struct TrainingWorkoutActionRequest: Encodable, Equatable, Sendable {
    let sessionId: String
    let eventId: String
    let expectedRevision: Int
    let action: TrainingWorkoutAction
}

/// A comparison template contains no executable LYB prescriptions or workout records.
struct TrainingBenchmarkPlan: Codable, Sendable {
    struct Day: Codable, Identifiable, Sendable {
        var id: String { title }
        let title: String
        let lifts: [Lift]
    }

    struct Lift: Codable, Sendable {
        let name: String
        let sets: Int
        let low: Int
        let high: Int
    }

    let version: Int
    let days: [Day]

    static func read(_ url: URL) throws -> Self {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw TrainingBenchmarkError.invalidPlan
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return try decode(file.read(upToCount: 65_537) ?? Data())
    }

    static func validName(_ text: String) -> Bool {
        (1...80).contains(text.count) && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            text.rangeOfCharacter(from: .controlCharacters) == nil
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= 65_536, let plan = try? JSONDecoder().decode(Self.self, from: data),
              plan.version == 1, (1...7).contains(plan.days.count),
              Set(plan.days.map(\.title)).count == plan.days.count else { throw TrainingBenchmarkError.invalidPlan }
        for day in plan.days {
            guard validName(day.title), (1...16).contains(day.lifts.count) else { throw TrainingBenchmarkError.invalidPlan }
            for lift in day.lifts {
                guard validName(lift.name), (1...20).contains(lift.sets), (1...50).contains(lift.low),
                      (lift.low...50).contains(lift.high) else { throw TrainingBenchmarkError.invalidPlan }
            }
        }
        return plan
    }
}

enum TrainingBenchmarkError: LocalizedError {
    case invalidPlan, invalidTarget, duplicate, tooLate, changed

    var errorDescription: String? {
        switch self {
        case .invalidPlan: "Choose a valid comparison template in JSON format."
        case .invalidTarget: "Check movement names, targets and loads. Leave unknown values blank."
        case .duplicate: "Match each LYB exercise only once."
        case .tooLate: "Save both plans before entering the first set. This session can still be logged."
        case .changed: "This workout changed. Close the comparison and open it again."
        }
    }
}

/// Values copied from RP before training. A blank load is unknown and differs from bodyweight.
struct TrainingBenchmarkInput: Identifiable, Sendable {
    let id = UUID()
    var name = ""
    var exerciseId = ""
    var sets = 2
    var range = ""
    var reps = ""
    var rir = ""
    var load = ""
    var bodyweight = false
    var conditionsConfirmed = false

    init() {}

    init(_ lift: TrainingBenchmarkPlan.Lift) {
        name = lift.name
        sets = lift.sets
        range = "\(lift.low)–\(lift.high)"
    }

    func target(pounds: Bool) throws -> TrainingBenchmark.Target {
        let amount = Double(load.replacingOccurrences(of: ",", with: "."))
        let kilos = bodyweight ? nil : amount.map { pounds ? $0 * 0.45359237 : $0 }
        guard TrainingBenchmarkPlan.validName(name), (1...20).contains(sets),
              reps.isEmpty || (1...50).contains(Int(reps) ?? -1),
              rir.isEmpty || (0...6).contains(Int(rir) ?? -1),
              bodyweight || load.isEmpty || kilos.map({ $0.isFinite && $0 > 0 && $0 <= 500 }) == true else {
            throw TrainingBenchmarkError.invalidTarget
        }
        return TrainingBenchmark.Target(
            name: name, exerciseId: exerciseId, sets: sets, reps: Int(reps), rir: Int(rir),
            loadKg: kilos, bodyweight: bodyweight, confirmed: conditionsConfirmed
        )
    }
}
