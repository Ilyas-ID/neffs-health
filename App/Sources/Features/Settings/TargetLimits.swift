import Foundation

/// Sane ranges for the daily targets, and the plain-English preview of a recalculation.
nonisolated enum TargetLimits {
    enum Field: Hashable, CaseIterable, Sendable {
        case kcal, protein, carbs, fat, fibre, water

        var title: String {
            switch self {
            case .kcal: "Calories"
            case .protein: "Protein"
            case .carbs: "Carbs"
            case .fat: "Fat"
            case .fibre: "Fibre"
            case .water: "Water"
            }
        }

        var unit: String {
            switch self {
            case .kcal: "kcal"
            case .water: "ml"
            default: "g"
            }
        }

        var range: ClosedRange<Int> {
            switch self {
            case .kcal: 1_200...6_000
            case .protein: 40...400
            case .carbs: 50...900
            case .fat: 20...300
            case .fibre: 10...80
            case .water: 500...6_000
            }
        }

        /// The same range for steppers and sliders, which work in `Double`.
        var doubleRange: ClosedRange<Double> { Double(range.lowerBound)...Double(range.upperBound) }
    }

    /// Energy the macro targets imply (4/4/9). Fibre is left out on purpose, unlike
    /// `Nutrition.kcalFromMacros`: 30 g of fibre alone would be 5% of a 1,200 kcal target.
    static func macroKcal(protein: Double, carbs: Double, fat: Double) -> Double { protein * 4 + carbs * 4 + fat * 9 }

    /// More than 5% apart means Today's ring and macro bars cannot both be met.
    static func macrosDisagree(kcal: Double, protein: Double, carbs: Double, fat: Double) -> Bool {
        guard kcal > 0 else { return false }
        return abs(macroKcal(protein: protein, carbs: carbs, fat: fat) - kcal) / kcal > 0.05
    }

    /// Carbs that make the macros add up to `kcal`, or nil when that falls outside the carbs range.
    static func balancedCarbs(kcal: Double, protein: Double, fat: Double) -> Double? {
        let carbs = TargetCalculator.remainderCarbs(kcal: kcal, protein: protein, fat: fat)
        return Field.carbs.doubleRange.contains(carbs) ? carbs : nil
    }

    static func clamp(_ value: Int, for field: Field) -> Int {
        min(max(value, field.range.lowerBound), field.range.upperBound)
    }

    static func clamp(_ value: Double, for field: Field) -> Double {
        Double(clamp(Int(value.rounded()), for: field))
    }

    /// What to tell the user when a typed value was moved into range.
    static func notice(for field: Field, applied: Int) -> String {
        let low = field.range.lowerBound.formatted(), high = field.range.upperBound.formatted()
        return "\(field.title) can be \(low) to \(high) \(field.unit), so it was set to \(applied.formatted()) \(field.unit)."
    }

    /// Strips everything but digits and caps the length, so a paste cannot overflow an Int.
    static func digits(_ text: String) -> String {
        String(text.filter(\.isNumber).prefix(6))
    }
}

/// One line of the recalculation preview: a target, what it is now and what it would become.
nonisolated struct TargetChange: Identifiable, Equatable, Sendable {
    var field: TargetLimits.Field
    var old: Double
    var new: Double

    var id: TargetLimits.Field { field }
    var isChange: Bool { old.rounded() != new.rounded() }

    /// "2,700 → 2,600 kcal", or "2,700 kcal, no change".
    var valueText: String {
        let unit = field.unit
        guard isChange else { return "\(Format.kcal(old)) \(unit), no change" }
        return "\(Format.kcal(old)) → \(Format.kcal(new)) \(unit)"
    }

    var spokenText: String {
        guard isChange else { return "\(field.title), \(Format.kcal(old)) \(field.unit), no change" }
        return "\(field.title), from \(Format.kcal(old)) to \(Format.kcal(new)) \(field.unit)"
    }
}

nonisolated struct TargetRecalculation: Identifiable, Equatable, Sendable {
    /// Where the suggested calories came from.
    enum Basis: Equatable, Sendable {
        case details
        case loggedData(maintenanceKcal: Double)
    }

    var id = UUID()
    var changes: [TargetChange]
    var basis: Basis

    var hasChanges: Bool { changes.contains(where: \.isChange) }

    init(current: Nutrition, suggestion: TargetSuggestion, basis: Basis = .details) {
        let kcal = TargetLimits.clamp(suggestion.kcal, for: .kcal)
        let protein = TargetLimits.clamp(suggestion.protein, for: .protein)
        let fat = TargetLimits.clamp(suggestion.fat, for: .fat)
        var carbs = suggestion.carbs
        // The calculator's carbs fill the energy left after protein and fat. If a clamp moved any of
        // those, work carbs out again from the clamped figures so the preview still adds up.
        if kcal != suggestion.kcal || protein != suggestion.protein || fat != suggestion.fat {
            carbs = TargetCalculator.remainderCarbs(kcal: kcal, protein: protein, fat: fat)
        }
        self.basis = basis
        changes = [
            TargetChange(field: .kcal, old: current.kcal, new: kcal),
            TargetChange(field: .protein, old: current.protein, new: protein),
            TargetChange(field: .carbs, old: current.carbs, new: TargetLimits.clamp(carbs, for: .carbs)),
            TargetChange(field: .fat, old: current.fat, new: fat),
        ]
    }

    func value(for field: TargetLimits.Field) -> Double? { changes.first { $0.field == field }?.new }

    /// The words under the preview, so the copy sits next to the data it describes.
    var footer: String {
        switch (basis, hasChanges) {
        case (.details, true):
            "Worked out from your height, latest weight, activity, sessions and goal. Fibre and water stay as they are. Nothing changes until you tap Apply."
        case (.details, false):
            "Your targets already match what your details suggest."
        case (.loggedData(let maintenance), true):
            "Calories start from the maintenance your logged meals and weight suggest (about \(MaintenanceCopy.tight("\(Format.kcal(maintenance)) kcal"))), adjusted for your goal. Protein and fat come from your latest weight. Fibre and water stay as they are. Nothing changes until you tap Apply."
        case (.loggedData, false):
            "Your targets already match what your logged data suggests."
        }
    }
}

nonisolated extension TargetSuggestion {
    /// Clamped into the ranges Settings enforces, so what onboarding shows is what it saves.
    var clampedToLimits: TargetSuggestion {
        var copy = self
        copy.kcal = TargetLimits.clamp(kcal, for: .kcal)
        copy.protein = TargetLimits.clamp(protein, for: .protein)
        copy.carbs = TargetLimits.clamp(carbs, for: .carbs)
        copy.fat = TargetLimits.clamp(fat, for: .fat)
        copy.fibre = TargetLimits.clamp(fibre, for: .fibre)
        copy.waterMl = Int(TargetLimits.clamp(Double(waterMl), for: .water))
        return copy
    }

    /// Uses the maintenance figure from logged data, the same maths as the card's "Set target" button,
    /// so the two never disagree. Protein and fat still come from body weight.
    func rebased(on figures: EnergyFigures, weightKg: Double, goal: TrainingGoal) -> TargetSuggestion {
        var copy = self
        copy.kcal = MaintenanceCopy.suggestedTarget(figures, goal: goal)
        let macros = TargetCalculator.macros(kcal: copy.kcal, weightKg: weightKg, goal: goal)
        copy.protein = macros.protein
        copy.carbs = macros.carbs
        copy.fat = macros.fat
        copy.maintenanceKcal = figures.maintenanceKcal
        return copy
    }
}

/// The words around the maintenance estimate in Settings. Built from the shared `EnergyFigures`, so the
/// numbers match Progress exactly.
nonisolated enum MaintenanceCopy {
    /// Joins a number to its unit with a no-break space, so at large text sizes "2,600" never ends one
    /// line with "kcal" starting the next.
    static func tight(_ text: String) -> String {
        text.replacing(/\ (kcal|kg|lb|st|g|cm|ml|L)\b/) { "\u{00A0}\($0.1)" }
    }

    static func headline(_ figures: EnergyFigures) -> String {
        tight("Your data suggests maintenance of \(figures.maintenanceText) a day")
    }

    static func confidenceWord(_ confidence: EnergyBalance.Confidence) -> String {
        switch confidence {
        case .low: "low"
        case .fair: "fair"
        case .good: "good"
        }
    }

    static func explanation(_ figures: EnergyFigures, unit: WeightUnit) -> String {
        let change = figures.trendChangeKg
        let scale = WeightScale(unit: unit)
        let movement: String
        if abs(scale.value(kg: change)) < 0.05 {
            movement = "your weight trend stayed steady"
        } else {
            movement = "your weight trend \(change > 0 ? "rose" : "fell") by about \(scale.magnitude(change))"
        }
        return tight("Confidence: \(confidenceWord(figures.confidence)). You averaged \(figures.averageIntakeText) on \(figures.loggedDays) well-logged days, and \(movement) over the \(figures.spanDays) days.")
    }

    /// Target energy for the goal, worked from the rounded maintenance figure the user can see.
    static func suggestedTarget(_ figures: EnergyFigures, goal: TrainingGoal) -> Double {
        TargetCalculator.kcal(forMaintenance: figures.maintenanceKcal, goal: goal)
    }

    /// Why the suggested target differs from the maintenance figure shown beside it.
    static func targetNote(_ figures: EnergyFigures, goal: TrainingGoal) -> String {
        let target = suggestedTarget(figures, goal: goal)
        let difference = Int((target - figures.maintenanceKcal).rounded())
        let share = (abs(goal.adjustment) * 100).formatted(.number.precision(.fractionLength(0...1)))
        switch goal.adjustment {
        case 0:
            return "Your goal is to maintain, so the target is the maintenance figure."
        case let adjustment where adjustment > 0:
            return tight("Your goal is “\(goal.title.lowercased())”, so the target is maintenance plus \(share)% (+\(difference) kcal) as a small surplus, rounded to the nearest \(Int(EnergyFigures.maintenanceStep)) kcal. Carbs take up the difference so your macros still add up.")
        default:
            return tight("Your goal is “\(goal.title.lowercased())”, so the target is maintenance minus \(share)% (−\(abs(difference)) kcal), rounded to the nearest \(Int(EnergyFigures.maintenanceStep)) kcal. Carbs take up the difference so your macros still add up.")
        }
    }
}

extension ActivityLevel {
    /// A value short enough to sit beside its label in a Settings row without wrapping.
    var pickerTitle: String {
        switch self {
        case .seated: "Mostly seated"
        case .onFeet: "On my feet"
        case .veryActive: "Very active"
        }
    }
}
