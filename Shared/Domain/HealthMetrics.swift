import Foundation

/// A glucose range the user typed in, in mmol/L. The app never chooses one for them.
nonisolated struct GlucoseRange: Equatable, Sendable {
    var low: Double
    var high: Double

    /// Nil unless low is below high and both are plausible meter values.
    init?(low: Double, high: Double) {
        let low = HealthMetrics.roundedGlucose(low), high = HealthMetrics.roundedGlucose(high)
        guard low < high, HealthReference.glucoseEntryRange.contains(low),
              HealthReference.glucoseEntryRange.contains(high) else { return nil }
        self.low = low
        self.high = high
    }
}

/// Where a reading sits relative to a range. Words, never verdicts.
nonisolated enum RangePosition: Equatable, Sendable {
    case below, within, above

    /// "Below your range", for use after a value.
    var phrase: String {
        switch self {
        case .below: "Below your range"
        case .within: "In your range"
        case .above: "Above your range"
        }
    }

    /// An arrow so colour is never the only cue.
    var symbol: String? {
        switch self {
        case .below: "arrow.down"
        case .within: nil
        case .above: "arrow.up"
        }
    }
}

/// The share of time sensor readings spent in each consensus band, as fractions of 1.
nonisolated struct TimeInRange: Equatable, Sendable {
    var veryLow: Double
    var low: Double
    var inRange: Double
    var high: Double
    var veryHigh: Double
    /// Readings counted.
    var count: Int
}

/// How completely a sensor covered a window, counted in 15-minute slots.
nonisolated struct SensorCoverage: Equatable, Sendable {
    var days: Int
    var fraction: Double

    /// Whether the consensus time-in-range figures may be shown for this data.
    var qualifies: Bool {
        days >= HealthReference.sensorMinimumDays && fraction >= HealthReference.sensorMinimumCoverage
    }
}

/// A blood pressure average over the last week, when there are enough days to judge.
nonisolated struct BloodPressureAverage: Equatable, Sendable {
    var systolic: Int
    var diastolic: Int
    var days: Int
    var readings: Int
}

/// Waist-to-height bands from NICE NG246, under the names NICE gives them.
nonisolated enum WaistToHeightBand: Equatable, Sendable {
    case healthy, increased, high

    var title: String {
        switch self {
        case .healthy: "Healthy central adiposity"
        case .increased: "Increased central adiposity"
        case .high: "High central adiposity"
        }
    }
}

/// Pure calculations for the Health area, kept apart from SwiftData and HealthKit so they can be tested.
nonisolated enum HealthMetrics {
    // MARK: Glucose

    /// Meters show one decimal place, so comparisons use the value rounded to 0.1.
    static func roundedGlucose(_ value: Double) -> Double { (value * 10).rounded() / 10 }

    static func position(of value: Double, in range: GlucoseRange) -> RangePosition {
        let value = roundedGlucose(value)
        if value < range.low { return .below }
        if value > range.high { return .above }
        return .within
    }

    /// "4 of 5 readings in your range": the count in range and the total.
    static func readingsInRange(_ values: [Double], range: GlucoseRange) -> (inRange: Int, total: Int) {
        (values.filter { position(of: $0, in: range) == .within }.count, values.count)
    }

    /// The share of readings in each consensus band (3.0, 3.9, 10.0 and 13.9 mmol/L). Nil with no readings.
    static func timeInRange(_ values: [Double]) -> TimeInRange? {
        guard !values.isEmpty else { return nil }
        var counts = (veryLow: 0, low: 0, inRange: 0, high: 0, veryHigh: 0)
        for raw in values {
            let value = roundedGlucose(raw)
            if value < HealthReference.sensorVeryLowBelow { counts.veryLow += 1 }
            else if value < HealthReference.sensorRangeLow { counts.low += 1 }
            else if value <= HealthReference.sensorRangeHigh { counts.inRange += 1 }
            else if value <= HealthReference.sensorVeryHighAbove { counts.high += 1 }
            else { counts.veryHigh += 1 }
        }
        let total = Double(values.count)
        return TimeInRange(veryLow: Double(counts.veryLow) / total, low: Double(counts.low) / total,
                           inRange: Double(counts.inRange) / total, high: Double(counts.high) / total,
                           veryHigh: Double(counts.veryHigh) / total, count: values.count)
    }

    /// How many of the 15-minute slots in the window ending at `end` hold at least one reading.
    static func sensorCoverage(_ times: [Date], days: Int, endingAt end: Date) -> SensorCoverage {
        guard days > 0 else { return SensorCoverage(days: 0, fraction: 0) }
        let slot = Double(HealthReference.sensorSlotMinutes * 60)
        let start = end.addingTimeInterval(-Double(days) * 86_400)
        let slotCount = Int((end.timeIntervalSince(start) / slot).rounded())
        let filled = Set(times.compactMap { time -> Int? in
            guard time >= start, time < end else { return nil }
            return Int(time.timeIntervalSince(start) / slot)
        })
        // Days with any reading, so a sensor worn for one week of two does not count as fourteen days.
        let calendar = Calendar.current
        let daysWithData = Set(times.filter { $0 >= start && $0 < end }.map { calendar.startOfDay(for: $0) }).count
        return SensorCoverage(days: daysWithData, fraction: slotCount > 0 ? Double(filled.count) / Double(slotCount) : 0)
    }

    /// A reasonable default context for a new reading, from the time and the most recent food logged.
    /// A reading this soon after food counts as after a meal.
    static let afterMealWindow: TimeInterval = 3 * 3_600

    static func defaultContext(at time: Date, lastFoodAt: Date?, calendar: Calendar = .current) -> GlucoseContext {
        if let lastFoodAt, lastFoodAt <= time, time.timeIntervalSince(lastFoodAt) <= afterMealWindow { return .afterMeal }
        let hour = calendar.component(.hour, from: time)
        let ateToday = lastFoodAt.map { calendar.isDate($0, inSameDayAs: time) && $0 <= time } ?? false
        if (4..<11).contains(hour), !ateToday { return .waking }
        if hour >= 21 || hour < 4 { return .bedtime }
        return .beforeMeal
    }

    // MARK: Blood pressure

    /// The average of every reading in the last 7 days ending at `end`, once readings exist on at
    /// least 4 of those days. Judging the average, not one reading, follows NICE NG136.
    static func bloodPressureAverage(_ readings: [(takenAt: Date, systolic: Int, diastolic: Int)],
                                     endingAt end: Date, calendar: Calendar = .current) -> BloodPressureAverage? {
        let lastDay = calendar.startOfDay(for: end)
        guard let firstDay = calendar.date(byAdding: .day, value: -(HealthReference.averageWindowDays - 1), to: lastDay),
              let afterLast = calendar.date(byAdding: .day, value: 1, to: lastDay) else { return nil }
        let recent = readings.filter { $0.takenAt >= firstDay && $0.takenAt < afterLast }
        let days = Set(recent.map { calendar.startOfDay(for: $0.takenAt) }).count
        guard days >= HealthReference.averageMinimumDays else { return nil }
        let count = Double(recent.count)
        let systolic = Double(recent.map(\.systolic).reduce(0, +)) / count
        let diastolic = Double(recent.map(\.diastolic).reduce(0, +)) / count
        return BloodPressureAverage(systolic: Int(systolic.rounded()), diastolic: Int(diastolic.rounded()),
                                    days: days, readings: recent.count)
    }

    /// At or above the NHS home level of 135/85: either number counts.
    static func isAtOrAboveHomeHigh(systolic: Int, diastolic: Int) -> Bool {
        systolic >= HealthReference.homeHighSystolic || diastolic >= HealthReference.homeHighDiastolic
    }

    /// Below the NHS low level of 90/60: either number counts.
    static func isBelowLow(systolic: Int, diastolic: Int) -> Bool {
        systolic < HealthReference.lowSystolicBelow || diastolic < HealthReference.lowDiastolicBelow
    }

    // MARK: Waist

    static func waistToHeight(waistCm: Double, heightCm: Double) -> Double? {
        guard waistCm > 0, heightCm > 0 else { return nil }
        return waistCm / heightCm
    }

    /// The NICE band, or nil where the bands do not apply (a BMI of 35 or more). Ratios are compared at
    /// two decimal places, as NICE quotes them.
    static func waistToHeightBand(ratio: Double, bmi: Double?) -> WaistToHeightBand? {
        if let bmi, bmi >= HealthReference.waistToHeightValidBelowBMI { return nil }
        let rounded = (ratio * 100).rounded() / 100
        if rounded >= HealthReference.waistToHeightHighFrom { return .high }
        if rounded >= HealthReference.waistToHeightIncreasedFrom { return .increased }
        return .healthy
    }

    // MARK: Apple Health measures

    /// "Your usual range": the 10th to 90th percentile of daily values, once there are 14 days.
    static func usualRange(_ dailyValues: [Double]) -> ClosedRange<Double>? {
        guard dailyValues.count >= HealthReference.usualRangeMinimumDays else { return nil }
        let sorted = dailyValues.sorted()
        func percentile(_ p: Double) -> Double {
            let position = p * Double(sorted.count - 1)
            let lower = Int(position.rounded(.down)), upper = Int(position.rounded(.up))
            let weight = position - Double(lower)
            return sorted[lower] + (sorted[upper] - sorted[lower]) * weight
        }
        return percentile(0.1)...percentile(0.9)
    }
}
