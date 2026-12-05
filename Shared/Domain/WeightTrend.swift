import Foundation

/// Smooths noisy daily weigh-ins into a trend line.
///
/// Daily body weight moves by a kilo or more from water, salt and food volume alone, so a single
/// reading says little. The trend is an exponentially weighted moving average (the method used by
/// The Hacker's Diet and most trend-weight apps): each day the trend moves a fraction of the way
/// towards the new reading. Gaps between readings are handled by compounding that fraction.
nonisolated enum WeightTrend {
    struct Point: Hashable, Sendable {
        var day: Date
        var weight: Double
        var trend: Double
    }

    /// - Parameters:
    ///   - readings: weigh-ins as (day, kg); order does not matter.
    ///   - smoothing: fraction of the gap closed per day, 0.1 is the conventional value.
    static func points(from readings: [(day: Date, kg: Double)], smoothing: Double = 0.1) -> [Point] {
        let sorted = readings.sorted { $0.day < $1.day }
        guard let first = sorted.first else { return [] }
        var trend = first.kg
        var previousDay = first.day
        var result: [Point] = []
        result.reserveCapacity(sorted.count)
        for reading in sorted {
            let gap = max(1, Calendar.current.dateComponents([.day], from: previousDay, to: reading.day).day ?? 1)
            let alpha = reading.day == first.day ? 1 : 1 - pow(1 - smoothing, Double(gap))
            trend += alpha * (reading.kg - trend)
            result.append(Point(day: reading.day, weight: reading.kg, trend: trend))
            previousDay = reading.day
        }
        return result
    }

    /// Change in trend weight per week over the trailing window, in kg. Nil when there is too little data.
    static func weeklyRate(_ points: [Point], overDays window: Int = 21) -> Double? {
        guard let last = points.last else { return nil }
        let cutoff = last.day.addingDays(-window)
        let recent = points.filter { $0.day >= cutoff }
        guard let start = recent.first, recent.count >= 4 else { return nil }
        let days = Calendar.current.dateComponents([.day], from: start.day, to: last.day).day ?? 0
        guard days >= 7 else { return nil }
        return (last.trend - start.trend) / Double(days) * 7
    }
}

/// Estimates maintenance energy from what was actually eaten and how trend weight moved.
nonisolated enum EnergyBalance {
    /// Approximate energy in a kilogram of body-weight change. A convention, not a constant:
    /// the true figure depends on how much of the change is fat, muscle or water.
    static let kcalPerKg = 7700.0

    struct Estimate: Hashable, Sendable {
        var maintenanceKcal: Double
        var averageIntake: Double
        var weeklyRateKg: Double
        var loggedDays: Int
        var spanDays: Int

        /// More logged days over a longer span make the figure more trustworthy. Weigh-ins rarely land on
        /// both edge days of the four-week window (the longest span is 27 days), so `.good` allows a few
        /// days' slack at the ends; one missed edge weigh-in should not change the verdict.
        var confidence: Confidence {
            if spanDays >= 24 && loggedDays >= 22 { return .good }
            if spanDays >= 14 && loggedDays >= 10 { return .fair }
            return .low
        }
    }

    enum Confidence: String, Sendable { case low, fair, good }

    /// - Parameters:
    ///   - intakeByDay: total kcal for each day that was logged reasonably completely.
    ///   - trend: trend-weight points covering the same period.
    static func estimate(intakeByDay: [Date: Double], trend: [WeightTrend.Point]) -> Estimate? {
        guard let first = trend.first, let last = trend.last else { return nil }
        let span = Calendar.current.dateComponents([.day], from: first.day, to: last.day).day ?? 0
        let logged = intakeByDay.filter { $0.key >= first.day && $0.key <= last.day && $0.value > 0 }
        guard span >= 10, logged.count >= 7 else { return nil }
        let averageIntake = logged.values.reduce(0, +) / Double(logged.count)
        let dailyChangeKg = (last.trend - first.trend) / Double(span)
        let maintenance = averageIntake - dailyChangeKg * kcalPerKg
        return Estimate(
            maintenanceKcal: maintenance,
            averageIntake: averageIntake,
            weeklyRateKg: dailyChangeKg * 7,
            loggedDays: logged.count,
            spanDays: span
        )
    }
}
