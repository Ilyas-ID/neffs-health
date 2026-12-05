import Foundation

/// The energy figures every screen shows about the maintenance estimate, derived once.
///
/// Progress (overview and the maintenance card) and Settings used to compute and round these on their
/// own, so the same quantity read 2,711 on one screen and 2,767 on another. `maintenanceEstimate` is
/// the single source: it counts only well-logged days. Screens render these values, never the raw
/// estimate, so rounding cannot drift apart.
nonisolated struct EnergyFigures: Equatable, Sendable {
    /// Maintenance is an estimate with a margin of error well beyond 50 kcal, so it is only ever shown
    /// to the nearest 50.
    static let maintenanceStep = 50.0

    /// Maintenance, rounded to the nearest 50 kcal.
    let maintenanceKcal: Double
    /// Average intake on well-logged days, in whole kcal.
    let averageIntakeKcal: Double
    let loggedDays: Int
    let spanDays: Int
    /// Change in trend weight across the `spanDays` the estimate covers, in kg.
    let trendChangeKg: Double
    let confidence: EnergyBalance.Confidence

    init(_ estimate: EnergyBalance.Estimate) {
        maintenanceKcal = Self.roundedMaintenance(estimate.maintenanceKcal)
        averageIntakeKcal = estimate.averageIntake.rounded()
        loggedDays = estimate.loggedDays
        spanDays = estimate.spanDays
        trendChangeKg = estimate.weeklyRateKg / 7 * Double(estimate.spanDays)
        confidence = estimate.confidence
    }

    static func roundedMaintenance(_ kcal: Double) -> Double {
        (kcal / maintenanceStep).rounded() * maintenanceStep
    }

    /// "about 2,600 kcal"
    var maintenanceText: String { "about \(Format.kcal(maintenanceKcal)) kcal" }
    /// "2,750 kcal"
    var averageIntakeText: String { "\(Format.kcal(averageIntakeKcal)) kcal" }
    /// "28 days"
    var loggedDaysText: String { "\(loggedDays) \(loggedDays == 1 ? "day" : "days")" }
    /// Calendar days the estimate covers, first weigh-in to last inclusive. `spanDays` counts the gaps
    /// between them, which is right for the maths but reads one day short beside a count of logged days.
    var coveredDays: Int { spanDays + 1 }
    /// "28 days"
    var spanText: String { "\(coveredDays) days" }

    /// How far to trust the estimate. Progress and Settings both show this sentence, so the same
    /// confidence is never described in two ways.
    var confidenceText: String {
        switch confidence {
        case .low: "Low confidence from only a few logged days."
        case .fair: "Fair confidence from repeated logs."
        case .good: "Good confidence from consistent logs."
        }
    }
}

nonisolated extension EnergyFigures {
    /// Days with less than half the energy target logged are treated as incomplete rather than as
    /// low-intake days. Mirrors `ModelContext.maintenanceEstimate`.
    static func wellLoggedFloor(kcalTarget: Double) -> Double { kcalTarget * 0.5 }
}
