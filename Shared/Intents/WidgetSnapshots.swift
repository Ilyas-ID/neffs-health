import Foundation

nonisolated struct WidgetSession: Sendable {
    let day: Date
    let kind: WorkoutKind
    let isDetailed: Bool

    @MainActor init(_ workout: Workout) {
        self.init(day: workout.day, kind: workout.kind, isDetailed: workout.isDetailed)
    }

    init(day: Date, kind: WorkoutKind, isDetailed: Bool = false) {
        self.day = day
        self.kind = kind
        self.isDetailed = isDetailed
    }
}

nonisolated enum GymCheckInState: Sendable {
    case available, checkedIn, recorded

    init(on day: Date, sessions: [WidgetSession]) {
        let gym = sessions.filter { $0.day == day.dayStart && $0.kind == .gym }
        switch gym.count {
        case 0: self = .available
        case 1 where gym[0].isDetailed == false: self = .checkedIn
        default: self = .recorded
        }
    }

    var isLogged: Bool { self != .available }
}

nonisolated struct TodayWidgetEntry: Sendable {
    let date: Date
    let eaten: Nutrition
    let targets: Nutrition
    let gym: GymCheckInState

    /// The same rule the app uses, so the widget never says "over" while the app says on target.
    var energy: EnergyReading { EnergyReading(eaten: eaten.kcal, target: targets.kcal) }
    var kcalBalance: Double { (targets.kcal - eaten.kcal).rounded() }
    var kcalAmount: String { energy.amount }
    var kcalLabel: String { energy.label }
    var energyFraction: Double { energy.fraction }

    func gramsLeft(_ macro: Macro) -> Double {
        max(0, macro.value(in: targets) - macro.value(in: eaten))
    }

    var proteinAmount: String { Format.grams(gramsLeft(.protein)) }
}

nonisolated struct GymWeekEntry: Sendable {
    struct Day: Identifiable, Sendable {
        let date: Date
        let trained: Bool
        var id: Date { date }
    }

    let date: Date
    let days: [Day]
    let sessionCount: Int
    let target: Int
    let gym: GymCheckInState

    init(date: Date, week: [Date], sessions: [WidgetSession], target: Int) {
        let training = sessions.filter { week.contains($0.day) && $0.kind.countsAsTraining }
        self.date = date
        self.days = week.map { date in Day(date: date, trained: training.contains { $0.day == date }) }
        self.sessionCount = training.count
        self.target = target
        self.gym = GymCheckInState(on: date, sessions: training)
    }
}

nonisolated struct WeightWidgetEntry: Sendable {
    let date: Date
    let unit: WeightUnit
    let points: [WeightTrend.Point]
    let weeklyRateKg: Double?

    init(date: Date, unit: WeightUnit, readings: [(day: Date, kg: Double)]) {
        let trend = WeightTrend.points(from: readings.filter { $0.day <= date && $0.kg.isFinite && $0.kg > 0 })
        self.date = date
        self.unit = unit
        self.weeklyRateKg = WeightTrend.weeklyRate(trend)
        // Smooth the full history before cropping the line, so older readings still inform the trend.
        self.points = Array(trend.suffix(30))
    }

    var latestWeightText: String? {
        guard let kg = points.last?.trend else { return nil }
        guard unit == .stone else { return Format.bodyWeight(kg: kg, unit: unit) }
        // Round before splitting into stone, so a reading near the boundary carries to the next stone.
        guard let pounds = Int(exactly: (kg * 2.20462).rounded()) else { return nil }
        return "\(pounds / 14) st \(pounds % 14) lb"
    }

    var rateDescription: String? {
        guard let weeklyRateKg else { return nil }
        // Small changes in the stone-and-pounds system are normally expressed in pounds.
        let amount = weeklyRateKg * (unit == .kg ? 1 : 2.20462)
        guard abs(amount) >= 0.05 else { return "Holding steady" }
        let magnitude = abs(amount).formatted(.number.precision(.fractionLength(1)))
        return "\(amount > 0 ? "Up" : "Down") \(magnitude) \(unit == .kg ? "kg" : "lb") a week"
    }
}

nonisolated struct WaterWidgetEntry: Sendable {
    let date: Date
    let millilitres: Int
    let target: Int
    var fraction: Double { target > 0 ? Double(millilitres) / Double(target) : 0 }
}

nonisolated enum WidgetRefresh {
    static func afterMidnight(from date: Date, calendar: Calendar = .current) -> Date {
        let midnight = calendar.dateInterval(of: .day, for: date)!.end
        return midnight.addingTimeInterval(1)
    }
}
