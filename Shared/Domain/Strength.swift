import Foundation

/// Strength estimates derived from logged sets.
nonisolated enum Strength {
    /// Reps are clamped here so a very long set cannot run away.
    static let maximumEstimateReps = 30

    /// Estimated one-rep max in kg (Epley). Past about 12 reps the estimate runs high, but it still
    /// rises with every extra rep, which is what a trend on one lift needs, and isolation work is
    /// prescribed up to 15 to 17 reps. The coach's strength index uses this same number, so the
    /// exercise chart and the coach always agree.
    static func estimatedOneRepMax(weightKg: Double, reps: Int) -> Double? {
        guard weightKg > 0, reps >= 1 else { return nil }
        if reps == 1 { return weightKg }
        return weightKg * (1 + Double(min(reps, maximumEstimateReps)) / 30)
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
