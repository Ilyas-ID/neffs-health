import Foundation

// Plain values read from Apple Health. They live in memory only: nothing from Apple Health is saved to
// the app's database or shown on widgets, and none of it is ever sent to an AI service.

/// The Apple Health measures the Health area shows, besides glucose and blood pressure.
nonisolated enum AppleHealthMetric: String, CaseIterable, Sendable, Identifiable {
    case steps, activeEnergy, restingHeartRate, heartRateVariability, sleep, cardioFitness

    var id: String { rawValue }

    var title: String {
        switch self {
        case .steps: "Steps"
        case .activeEnergy: "Active energy"
        case .restingHeartRate: "Resting heart rate"
        case .heartRateVariability: "Heart rate variability"
        case .sleep: "Sleep"
        case .cardioFitness: "Cardio fitness"
        }
    }

    var symbol: String {
        switch self {
        case .steps: "figure.walk"
        case .activeEnergy: "flame"
        case .restingHeartRate: "heart"
        case .heartRateVariability: "waveform.path.ecg"
        case .sleep: "bed.double"
        case .cardioFitness: "lungs"
        }
    }

    /// The unit the value is held in: steps (count), kcal, bpm, ms, hours, ml/kg/min.
    var unit: String {
        switch self {
        case .steps: "steps"
        case .activeEnergy: "kcal"
        case .restingHeartRate: "bpm"
        case .heartRateVariability: "ms"
        case .sleep: "h"
        case .cardioFitness: "ml/kg/min"
        }
    }
}

/// One day's value of a measure: a total for steps and active energy, an average for heart measures,
/// hours asleep for the night that ended that morning, and the latest value for cardio fitness.
nonisolated struct AppleHealthDailyValue: Equatable, Sendable, Identifiable {
    var day: Date
    var value: Double
    var id: Date { day }
}

/// The most recent value of a measure and when it was recorded.
nonisolated struct AppleHealthLatest: Equatable, Sendable {
    var value: Double
    var date: Date
}

/// Last night's sleep: the union of every asleep interval between 18:00 and 12:00.
nonisolated struct AppleHealthSleepNight: Equatable, Sendable {
    /// The morning the night ended.
    var day: Date
    var asleepHours: Double
    var start: Date
    var end: Date
}

/// A glucose value saved to Apple Health by another app, usually a sensor or meter app.
nonisolated struct AppleHealthGlucoseSample: Equatable, Sendable, Identifiable {
    var date: Date
    var mmolPerL: Double
    var id: Date { date }
}

/// A blood pressure reading saved to Apple Health by another app or monitor.
nonisolated struct AppleHealthBloodPressureSample: Equatable, Sendable, Identifiable {
    var date: Date
    var systolic: Int
    var diastolic: Int
    var id: Date { date }
}

#if DEBUG
/// Made-up Apple Health values for screenshots, shown in memory only.
nonisolated struct AppleHealthDemo: Sendable {
    var stepsToday: Double?
    var daily: [AppleHealthMetric: [AppleHealthDailyValue]]
    var latest: [AppleHealthMetric: AppleHealthLatest]
    var lastNight: AppleHealthSleepNight?
    var glucose: [AppleHealthGlucoseSample]
    var bloodPressure: [AppleHealthBloodPressureSample]
}
#endif
