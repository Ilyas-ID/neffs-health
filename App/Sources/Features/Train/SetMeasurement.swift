import Foundation

nonisolated enum SetMeasurement: Hashable {
    case load, addedLoad, reps, seconds, distance

    static func fields(for kind: ExerciseKind) -> [Self] {
        switch kind {
        case .weightReps: [.load, .reps]
        case .bodyweightReps: [.addedLoad, .reps]
        case .timed: [.seconds]
        case .distance: [.distance, .seconds]
        }
    }

    /// The value a set cannot be completed without. Load can legitimately be zero; reps, time or distance cannot.
    static func required(for kind: ExerciseKind) -> Self {
        switch kind {
        case .weightReps, .bodyweightReps: .reps
        case .timed: .seconds
        case .distance: .distance
        }
    }

    var title: String {
        switch self {
        case .load: "Weight"
        case .addedLoad: "Added weight"
        case .reps: "Reps"
        case .seconds: "Time"
        case .distance: "Distance"
        }
    }

    var unit: String {
        switch self {
        case .load, .addedLoad: "kg"
        case .reps: "reps"
        case .seconds: "s"
        case .distance: "m"
        }
    }

    var step: Double {
        switch self {
        case .load, .addedLoad: 2.5
        case .reps: 1
        case .seconds: 15
        case .distance: 100
        }
    }

    var fractional: Bool { self == .load || self == .addedLoad || self == .distance }

    func parse(_ input: String) -> Double? {
        let text = input.replacingOccurrences(of: ",", with: ".")
        guard text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
              text.filter({ $0 == "." }).count <= 1,
              fractional || !text.contains(".") else { return nil }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count < 2 || parts[1].count <= 3 else { return nil }
        guard let value = Double(text.isEmpty || text == "." ? "0" : text),
              value.isFinite, value <= 99_999_999 else { return nil }
        return value
    }

    @MainActor func value(in set: WorkoutSet) -> Double {
        switch self {
        case .load, .addedLoad: set.weightKg
        case .reps: Double(set.reps)
        case .seconds: Double(set.seconds ?? 0)
        case .distance: set.distanceMetres ?? 0
        }
    }

    @MainActor func write(_ value: Double, to set: WorkoutSet) {
        switch self {
        case .load, .addedLoad: set.weightKg = value
        case .reps: set.reps = Int(value)
        case .seconds: set.seconds = Int(value)
        case .distance: set.distanceMetres = value
        }
    }
}
