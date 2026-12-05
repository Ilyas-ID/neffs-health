import Foundation

/// Strength estimates derived from logged sets.
nonisolated enum Strength {
    /// Estimated one-rep max in kg (Epley). Estimates get unreliable at high reps, so sets above
    /// 12 reps are not used.
    static func estimatedOneRepMax(weightKg: Double, reps: Int) -> Double? {
        guard weightKg > 0, reps >= 1, reps <= 12 else { return nil }
        if reps == 1 { return weightKg }
        return weightKg * (1 + Double(reps) / 30)
    }

    /// Total load moved: sum of weight × reps.
    static func volume(_ sets: [(weightKg: Double, reps: Int)]) -> Double {
        sets.reduce(0) { $0 + $1.weightKg * Double($1.reps) }
    }

    /// Rounds to the nearest loadable step (2.5 kg by default).
    static func rounded(_ kg: Double, step: Double = 2.5) -> Double {
        (kg / step).rounded() * step
    }
}
