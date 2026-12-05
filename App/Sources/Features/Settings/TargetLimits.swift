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
    var id = UUID()
    var changes: [TargetChange]

    var hasChanges: Bool { changes.contains(where: \.isChange) }

    init(current: Nutrition, suggestion: TargetSuggestion) {
        changes = [
            TargetChange(field: .kcal, old: current.kcal, new: TargetLimits.clamp(suggestion.kcal, for: .kcal)),
            TargetChange(field: .protein, old: current.protein, new: TargetLimits.clamp(suggestion.protein, for: .protein)),
            TargetChange(field: .carbs, old: current.carbs, new: TargetLimits.clamp(suggestion.carbs, for: .carbs)),
            TargetChange(field: .fat, old: current.fat, new: TargetLimits.clamp(suggestion.fat, for: .fat)),
        ]
    }

    func value(for field: TargetLimits.Field) -> Double? { changes.first { $0.field == field }?.new }
}

/// The words around the maintenance estimate in Settings. Built from the shared `EnergyFigures`, so the
/// numbers match Progress exactly.
nonisolated enum MaintenanceCopy {
    static func headline(_ figures: EnergyFigures) -> String {
        "Your data suggests maintenance of \(figures.maintenanceText) a day"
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
        return "Confidence: \(confidenceWord(figures.confidence)). You averaged \(figures.averageIntakeText) on \(figures.loggedDays) well-logged days, and \(movement) over the \(figures.spanDays) days."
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
            return "Your goal is “\(goal.title.lowercased())”, so the target is maintenance plus \(share)% (+\(difference) kcal) as a small surplus, rounded to the nearest 50 kcal. Carbs take up the difference so your macros still add up."
        default:
            return "Your goal is “\(goal.title.lowercased())”, so the target is maintenance minus \(share)% (−\(abs(difference)) kcal), rounded to the nearest 50 kcal. Carbs take up the difference so your macros still add up."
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
