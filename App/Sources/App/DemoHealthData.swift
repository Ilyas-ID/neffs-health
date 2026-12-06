#if DEBUG
import Foundation
import SwiftData

/// Health readings for screenshots and development, applied once with `-demoHealth YES`. They are
/// written to the app's database only, never to Apple Health, and the Apple Health values below live
/// in memory only (`AppleHealthModel.applyDemo`).
///
/// Readings line up with `DemoData`'s meal times (breakfast 08:00, lunch 12:00, dinner 16:00, snacks
/// 20:00), so after-meal readings and the event lane on the glucose chart read sensibly. Nothing is
/// dated later than the moment of seeding.
enum DemoHealthData {
    /// Set in `AppStore.defaults` once the readings are seeded, so later launches leave them alone.
    static let appliedKey = "demoHealthApplied"

    static func applyLaunchArguments(to context: ModelContext) {
        guard UserDefaults.standard.bool(forKey: "demoHealth"), !AppStore.defaults.bool(forKey: appliedKey) else { return }
        populate(context, now: .now)
        // The glucose and insulin logs are off by default; the demo shows them with a typed-in range.
        HealthPreferences.glucoseEnabled = true
        HealthPreferences.insulinEnabled = true
        HealthPreferences.glucoseRange = GlucoseRange(low: 4.0, high: 7.0)
        AppStore.defaults.set(true, forKey: appliedKey)
    }

    /// Thirty days of finger-prick glucose, insulin, morning blood pressure, a fortnightly waist,
    /// two HbA1c results months apart and energy ratings, ending at `now`.
    static func populate(_ context: ModelContext, now: Date) {
        var generator = DemoHealthGenerator(seed: 7)
        let today = now.dayStart
        func at(_ day: Date, _ hour: Double) -> Date { day.addingTimeInterval(hour * 3_600) }
        func value(_ range: ClosedRange<Double>) -> Double {
            HealthMetrics.roundedGlucose(Double.random(in: range, using: &generator))
        }

        for offset in stride(from: 29, through: 0, by: -1) {
            let day = today.addingDays(-offset)

            // Glucose: a waking reading every day, and one to three more around meals and bedtime.
            var glucose: [(hour: Double, context: GlucoseContext, value: Double)] = [
                (7.3, .waking, offset == 1 ? 3.8 : value(5.0...6.6)),
            ]
            let extras: [(hour: Double, context: GlucoseContext, range: ClosedRange<Double>)] = [
                (11.75, .beforeMeal, 4.6...6.8), (13.7, .afterMeal, 6.4...9.4),
                (17.8, .afterMeal, 6.2...8.8), (22.4, .bedtime, 5.6...7.6),
            ]
            let count = Int.random(in: 1...3, using: &generator)
            for extra in extras.shuffled(using: &generator).prefix(count) {
                glucose.append((extra.hour, extra.context, value(extra.range)))
            }
            for reading in glucose where at(day, reading.hour) <= now {
                let jitter = Double.random(in: -0.15...0.15, using: &generator)
                context.insert(GlucoseReading(mmolPerL: reading.value, context: reading.context,
                                              takenAt: at(day, reading.hour + jitter)))
            }

            // Insulin: a long-acting dose each evening and rapid-acting with some meals, as typed in.
            if at(day, 22.25) <= now {
                context.insert(InsulinDose(units: 16, kind: .long, takenAt: at(day, 22.25)))
            }
            for meal in [7.9, 11.9, 15.9] where Double.random(in: 0...1, using: &generator) < 0.45 {
                let units = Double(Int.random(in: 8...14, using: &generator)) / 2
                if at(day, meal) <= now { context.insert(InsulinDose(units: units, kind: .rapid, takenAt: at(day, meal))) }
            }

            // Blood pressure most mornings. The last week sits around 136/86, so its 7-day average
            // reaches the NHS home level and the information line shows.
            let recent = offset <= 6
            if recent || Double.random(in: 0...1, using: &generator) < 0.8 {
                let systolic = recent ? Int.random(in: 134...139, using: &generator) : Int.random(in: 117...128, using: &generator)
                let diastolic = recent ? Int.random(in: 85...89, using: &generator) : Int.random(in: 73...81, using: &generator)
                let time = at(day, 7.1 + Double.random(in: 0...0.4, using: &generator))
                if time <= now {
                    context.insert(BloodPressureReading(systolic: systolic, diastolic: diastolic,
                                                        pulse: Int.random(in: 58...68, using: &generator), takenAt: time))
                }
            }

            // Energy on most days, never today (it has not been rated yet).
            if offset > 0, Double.random(in: 0...1, using: &generator) < 0.85 {
                let energy = [2, 3, 3, 4, 4, 4, 5].randomElement(using: &generator) ?? 3
                context.dayRecord(on: day, createIfMissing: true)?.energy = energy
            }
        }

        // Waist every two weeks, easing down.
        for (offset, cm) in [(29, 89.5), (15, 89.0), (1, 88.5)] {
            context.insert(BodyMeasurement(kind: .waist, value: cm, takenAt: at(today.addingDays(-offset), 7.5)))
        }
        // Two HbA1c results from blood tests months apart.
        context.insert(LabResult(kind: .hba1c, value: 44, takenAt: at(today.addingDays(-160), 9.5)))
        context.insert(LabResult(kind: .hba1c, value: 41, takenAt: at(today.addingDays(-70), 10)))
        context.saveQuietly()
    }

    /// Apple Health values to show in memory alongside the readings.
    static func appleHealth() -> AppleHealthDemo { appleHealth(now: .now) }

    /// Ninety days of steps, active energy, resting heart rate, heart rate variability, cardio fitness
    /// and sleep, and sensor glucose every 15 minutes for the last three days only, so the sensor never
    /// qualifies for time in range. Sensor apps share with a delay, so the newest sample is 3 hours old.
    static func appleHealth(now: Date) -> AppleHealthDemo {
        var generator = DemoHealthGenerator(seed: 11)
        let calendar = Calendar.current
        let today = now.dayStart
        let dayFraction = min(1, max(0, now.timeIntervalSince(today) / 86_400))
        func random(_ range: ClosedRange<Double>) -> Double { Double.random(in: range, using: &generator) }

        // The most recent morning: before 07:00 today's night, resting rate and variability do not exist yet.
        let morning = now >= today.addingTimeInterval(7 * 3_600) ? today : today.addingDays(-1)
        var daily: [AppleHealthMetric: [AppleHealthDailyValue]] = [:]
        for offset in stride(from: 89, through: 0, by: -1) {
            let day = today.addingDays(-offset)
            let weekend = [1, 7].contains(calendar.component(.weekday, from: day))
            // Today's totals are only part of a day.
            let part = offset == 0 ? dayFraction : 1
            daily[.steps, default: []].append(.init(day: day, value: (random(5_800...11_500) + (weekend ? 1_800 : 0)).rounded() * part))
            daily[.activeEnergy, default: []].append(.init(day: day, value: random(360...720).rounded() * part))
            let restingRate = random(55...61).rounded()
            // Variability dips a little in the last week, so one measure shows "Below your usual range".
            let variability = (offset <= 6 ? random(30...37) : random(38...58)).rounded()
            let sleep = (random(6.1...8.2) * 12).rounded() / 12
            guard day <= morning else { continue }
            daily[.restingHeartRate, default: []].append(.init(day: day, value: restingRate))
            daily[.heartRateVariability, default: []].append(.init(day: day, value: variability))
            daily[.sleep, default: []].append(.init(day: day, value: sleep))
            if offset % 3 == 0 {
                daily[.cardioFitness, default: []].append(.init(day: day, value: ((43.0 + Double(89 - offset) * 0.015 + random(-0.3...0.3)) * 10).rounded() / 10))
            }
        }

        // Last night: the most recent night that has ended by now.
        let sleepHours = daily[.sleep]?.last(where: { $0.day == morning })?.value ?? 7.2
        let wake = morning.addingTimeInterval(6.75 * 3_600)
        let lastNight = AppleHealthSleepNight(day: morning, asleepHours: sleepHours,
                                              start: wake.addingTimeInterval(-(sleepHours + 0.4) * 3_600), end: wake)

        var latest: [AppleHealthMetric: AppleHealthLatest] = [:]
        for metric in AppleHealthMetric.allCases {
            guard let last = daily[metric]?.last else { continue }
            let date: Date = switch metric {
            case .steps, .activeEnergy: now.addingTimeInterval(-12 * 60)
            case .sleep: lastNight.end
            case .restingHeartRate: min(now, last.day.addingTimeInterval(7.2 * 3_600))
            case .heartRateVariability: min(now, last.day.addingTimeInterval(4 * 3_600))
            case .cardioFitness: last.day.addingTimeInterval(18.5 * 3_600)
            }
            latest[metric] = AppleHealthLatest(value: metric == .sleep ? sleepHours : last.value, date: date)
        }

        // Sensor glucose: a gentle baseline with a rise after each meal.
        var glucose: [AppleHealthGlucoseSample] = []
        let newest = now.addingTimeInterval(-3 * 3_600)
        var time = calendar.date(byAdding: .day, value: -3, to: now) ?? now
        while time <= newest {
            let hour = time.timeIntervalSince(time.dayStart) / 3_600
            var value = 5.4 + 0.3 * sin(hour / 24 * 2 * .pi)
            for meal in [8.0, 12.0, 16.0, 20.0] {
                let since = hour - meal
                if since > 0, since < 3 { value += 2.4 * (since / 0.75) * exp(1 - since / 0.75) * 0.9 }
            }
            value += random(-0.2...0.2)
            glucose.append(AppleHealthGlucoseSample(date: time, mmolPerL: HealthMetrics.roundedGlucose(value)))
            time = time.addingTimeInterval(15 * 60)
        }

        // Three evening readings from another blood pressure app, so those rows and points are seen.
        let bloodPressure = [(20, 126, 80), (12, 129, 82), (4, 131, 83)].map { offset, systolic, diastolic in
            AppleHealthBloodPressureSample(date: today.addingDays(-offset).addingTimeInterval(19.5 * 3_600),
                                           systolic: systolic, diastolic: diastolic)
        }

        return AppleHealthDemo(stepsToday: daily[.steps]?.last?.value, daily: daily, latest: latest,
                               lastNight: lastNight, glucose: glucose, bloodPressure: bloodPressure)
    }
}

/// The same small generator `DemoData` uses, so every launch draws the same readings.
private struct DemoHealthGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
#endif
