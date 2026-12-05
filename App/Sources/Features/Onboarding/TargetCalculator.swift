import Foundation

nonisolated enum BiologicalSex: String, CaseIterable, Identifiable, Sendable {
    case male, female
    var id: String { rawValue }
    var title: String { self == .male ? "Male" : "Female" }
}

nonisolated enum ActivityLevel: String, CaseIterable, Identifiable, Sendable {
    case seated, onFeet, veryActive

    var id: String { rawValue }

    var title: String {
        switch self {
        case .seated: "Mostly seated"
        case .onFeet: "On my feet a fair amount"
        case .veryActive: "Very active"
        }
    }

    var detail: String {
        switch self {
        case .seated: "Desk or study, not much walking"
        case .onFeet: "Teaching, retail or plenty of walking"
        case .veryActive: "Physical work, or on the move all day"
        }
    }

    /// Everyday movement before any training is added.
    var baseFactor: Double {
        switch self {
        case .seated: 1.2
        case .onFeet: 1.3
        case .veryActive: 1.4
        }
    }
}

nonisolated enum TrainingGoal: String, CaseIterable, Identifiable, Sendable {
    case buildLean, maintain, loseSlowly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .buildLean: "Build muscle, stay lean"
        case .maintain: "Maintain"
        case .loseSlowly: "Lose fat slowly"
        }
    }

    var detail: String {
        switch self {
        case .buildLean: "A small surplus, so most of the gain is muscle"
        case .maintain: "Eat to hold your weight steady"
        case .loseSlowly: "A modest deficit you can keep up"
        }
    }

    /// Change to energy intake relative to maintenance.
    var adjustment: Double {
        switch self {
        case .buildLean: 0.075
        case .maintain: 0
        case .loseSlowly: -0.15
        }
    }
}

/// The `defaults` block of guidance.json: where targets start when body details are skipped.
nonisolated struct TargetDefaults: Codable, Equatable, Sendable {
    var kcal: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var fibreG: Double
    var waterMl: Int
    var weeklyGymSessions: Int
}

nonisolated struct TargetInputs: Equatable, Sendable {
    var heightCm: Double?
    var weightKg: Double?
    var birthYear: Int?
    var sex: BiologicalSex?
    var sessionsPerWeek: Int = 3
    var activity: ActivityLevel = .onFeet
    var goal: TrainingGoal = .buildLean
    var currentYear: Int = Calendar.current.component(.year, from: .now)

    /// Height and weight are needed for the formula, and only plausible ones are trusted; age and sex
    /// fall back to sensible assumptions.
    var canCalculate: Bool {
        guard let heightCm, let weightKg else { return false }
        return ProfileLimits.heightCm.contains(heightCm) && ProfileLimits.weightKg.contains(weightKg)
    }
}

/// The body details the energy formula can trust. Onboarding, Settings and the calculator all check
/// against these, so a value one screen accepts is never refused by another.
nonisolated enum ProfileLimits {
    static let heightCm: ClosedRange<Double> = 100...250
    static let weightKg: ClosedRange<Double> = 30...300

    static func thisYear(_ date: Date = .now) -> Int { Calendar.current.component(.year, from: date) }

    static func birthYears(currentYear: Int = thisYear()) -> ClosedRange<Int> {
        1920...(currentYear - 10)
    }

    static var heightProblem: String {
        "Height should be between \(Int(heightCm.lowerBound)) and \(Int(heightCm.upperBound)) cm."
    }
    static var weightProblem: String {
        "Weight should be between \(Int(weightKg.lowerBound)) and \(Int(weightKg.upperBound)) kg."
    }

    static func birthYearProblem(currentYear: Int = thisYear()) -> String {
        let years = birthYears(currentYear: currentYear)
        return "Birth year should be between \(years.lowerBound) and \(years.upperBound)."
    }

    /// The message for a height that is set but out of range, or nil when it is fine or empty.
    static func problem(height: Double?) -> String? {
        guard let height, !heightCm.contains(height) else { return nil }
        return heightProblem
    }

    static func problem(weight: Double?) -> String? {
        guard let weight, !weightKg.contains(weight) else { return nil }
        return weightProblem
    }

    static func problem(birthYear: Int?, currentYear: Int = thisYear()) -> String? {
        guard let birthYear, !birthYears(currentYear: currentYear).contains(birthYear) else { return nil }
        return birthYearProblem(currentYear: currentYear)
    }
}

nonisolated struct TargetSuggestion: Equatable, Sendable {
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fibre: Double
    var waterMl: Int
    /// Resting energy, when it was calculated rather than taken from the defaults.
    var restingKcal: Double?
    var maintenanceKcal: Double?
    var assumedAge: Bool
    var usedDefaults: Bool { restingKcal == nil }
}

/// Starting targets from body details. These are estimates; the app refines maintenance from real
/// data later (see `maintenanceEstimate`).
nonisolated enum TargetCalculator {
    static let fallbackAge = 30

    /// Mifflin-St Jeor resting energy. With no sex given, the mean of the two equations.
    static func restingEnergy(weightKg: Double, heightCm: Double, age: Int, sex: BiologicalSex?) -> Double {
        let common = 10 * weightKg + 6.25 * heightCm - 5 * Double(age)
        switch sex {
        case .male: return common + 5
        case .female: return common - 161
        case nil: return common + (5 - 161) / 2
        }
    }

    /// Everyday activity plus a little for each training session in the week.
    static func activityFactor(level: ActivityLevel, sessionsPerWeek: Int) -> Double {
        min(1.9, level.baseFactor + 0.04 * Double(max(0, min(sessionsPerWeek, 7))))
    }

    static func roundKcal(_ value: Double) -> Double { (value / 50).rounded() * 50 }
    static func roundGrams(_ value: Double) -> Double { (value / 5).rounded() * 5 }

    static func suggest(_ inputs: TargetInputs, defaults: TargetDefaults) -> TargetSuggestion {
        guard inputs.canCalculate, let weight = inputs.weightKg, let height = inputs.heightCm else {
            return TargetSuggestion(kcal: defaults.kcal, protein: defaults.proteinG, carbs: defaults.carbsG,
                                    fat: defaults.fatG, fibre: defaults.fibreG, waterMl: defaults.waterMl,
                                    restingKcal: nil, maintenanceKcal: nil, assumedAge: false)
        }
        var age = fallbackAge
        var assumedAge = true
        if let year = inputs.birthYear, ProfileLimits.birthYears(currentYear: inputs.currentYear).contains(year) {
            age = max(10, inputs.currentYear - year)
            assumedAge = false
        }
        let resting = restingEnergy(weightKg: weight, heightCm: height, age: age, sex: inputs.sex)
        let maintenance = resting * activityFactor(level: inputs.activity, sessionsPerWeek: inputs.sessionsPerWeek)
        let kcal = roundKcal(maintenance * (1 + inputs.goal.adjustment))
        let macros = macros(kcal: kcal, weightKg: weight, goal: inputs.goal)
        return TargetSuggestion(kcal: kcal, protein: macros.protein, carbs: macros.carbs, fat: macros.fat,
                                fibre: defaults.fibreG, waterMl: defaults.waterMl,
                                restingKcal: resting, maintenanceKcal: maintenance, assumedAge: assumedAge)
    }

    /// Protein and fat from body weight, carbohydrate from whatever energy is left.
    static func macros(kcal: Double, weightKg: Double, goal: TrainingGoal) -> (protein: Double, carbs: Double, fat: Double) {
        let proteinPerKg = goal == .loseSlowly ? 2.2 : 2.0
        let protein = roundGrams(min(max(weightKg * proteinPerKg, weightKg * 1.6), weightKg * 2.2))

        // Fat aims for 1 g/kg but gives way (never below 0.6 g/kg) when carbohydrate would get too thin.
        let minFat = weightKg * 0.6
        var fat = weightKg * 1.0
        let carbFloorKcal = weightKg * 2.0 * 4
        let roomForFat = (kcal - protein * 4 - carbFloorKcal) / 9
        if roomForFat < fat { fat = max(minFat, roomForFat) }
        fat = max(roundGrams(fat), (minFat / 5).rounded(.up) * 5)

        let carbs = roundGrams(max(0, (kcal - protein * 4 - fat * 9) / 4))
        return (protein, carbs, fat)
    }

    /// Carbohydrate that makes protein, carbs and fat add up to `kcal`, rounded to 5 g.
    static func remainderCarbs(kcal: Double, protein: Double, fat: Double) -> Double {
        roundGrams((kcal - protein * 4 - fat * 9) / 4)
    }

    /// Target energy for a given maintenance figure and goal, rounded for display.
    static func kcal(forMaintenance maintenance: Double, goal: TrainingGoal) -> Double {
        roundKcal(maintenance * (1 + goal.adjustment))
    }
}

nonisolated extension TargetSuggestion {
    /// Carbs take whatever energy protein and fat leave, the same rule `macros` uses, so nudging energy,
    /// protein or fat keeps the four numbers adding up.
    mutating func rebalanceCarbs(within range: ClosedRange<Double>) {
        let remainder = TargetCalculator.remainderCarbs(kcal: kcal, protein: protein, fat: fat)
        carbs = min(max(remainder, range.lowerBound), range.upperBound)
    }
}

/// Activity level and goal have no field on `Profile`, so they live in the shared preferences.
enum TargetPreferences {
    private static let activityKey = "targetActivityLevel"
    private static let goalKey = "targetGoal"

    static var activity: ActivityLevel {
        get { ActivityLevel(rawValue: AppStore.defaults.string(forKey: activityKey) ?? "") ?? .onFeet }
        set { AppStore.defaults.set(newValue.rawValue, forKey: activityKey) }
    }

    static var goal: TrainingGoal {
        get { TrainingGoal(rawValue: AppStore.defaults.string(forKey: goalKey) ?? "") ?? .buildLean }
        set { AppStore.defaults.set(newValue.rawValue, forKey: goalKey) }
    }

    static func clear() {
        AppStore.defaults.removeObject(forKey: activityKey)
        AppStore.defaults.removeObject(forKey: goalKey)
    }
}
