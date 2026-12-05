import Foundation

/// Energy and nutrient amounts for a food, a meal, or a whole day.
/// Energy in kcal, everything else in grams.
nonisolated struct Nutrition: Codable, Hashable, Sendable {
    var kcal: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0
    var fibre: Double = 0
    var sugars: Double = 0
    var satFat: Double = 0
    var salt: Double = 0

    static let zero = Nutrition()

    static func + (lhs: Nutrition, rhs: Nutrition) -> Nutrition {
        Nutrition(
            kcal: lhs.kcal + rhs.kcal,
            protein: lhs.protein + rhs.protein,
            carbs: lhs.carbs + rhs.carbs,
            fat: lhs.fat + rhs.fat,
            fibre: lhs.fibre + rhs.fibre,
            sugars: lhs.sugars + rhs.sugars,
            satFat: lhs.satFat + rhs.satFat,
            salt: lhs.salt + rhs.salt
        )
    }

    static func += (lhs: inout Nutrition, rhs: Nutrition) { lhs = lhs + rhs }

    func scaled(by factor: Double) -> Nutrition {
        Nutrition(
            kcal: kcal * factor,
            protein: protein * factor,
            carbs: carbs * factor,
            fat: fat * factor,
            fibre: fibre * factor,
            sugars: sugars * factor,
            satFat: satFat * factor,
            salt: salt * factor
        )
    }

    /// Energy implied by the macros (Atwater factors), used to sanity-check entries.
    var kcalFromMacros: Double { protein * 4 + carbs * 4 + fat * 9 + fibre * 2 }

    /// Share of energy from each macro, 0...1. Zero when there is no energy.
    var macroShares: (protein: Double, carbs: Double, fat: Double) {
        let p = protein * 4, c = carbs * 4, f = fat * 9
        let total = p + c + f
        guard total > 0 else { return (0, 0, 0) }
        return (p / total, c / total, f / total)
    }
}

extension Sequence where Element == Nutrition {
    nonisolated func total() -> Nutrition { reduce(.zero, +) }
}

nonisolated enum MealSlot: String, Codable, CaseIterable, Identifiable, Sendable {
    case breakfast, lunch, dinner, snack

    var id: String { rawValue }

    var title: String {
        switch self {
        case .breakfast: "Breakfast"
        case .lunch: "Lunch"
        case .dinner: "Dinner"
        case .snack: "Snacks"
        }
    }

    var symbol: String {
        switch self {
        case .breakfast: "sunrise"
        case .lunch: "sun.max"
        case .dinner: "moon.stars"
        case .snack: "leaf"
        }
    }

    /// The slot that best fits a time of day, for quick logging.
    static func suggested(at date: Date = .now, calendar: Calendar = .current) -> MealSlot {
        switch calendar.component(.hour, from: date) {
        case 4..<11: .breakfast
        case 11..<15: .lunch
        case 17..<22: .dinner
        default: .snack
        }
    }
}

nonisolated enum FoodCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case protein, grain, veg, fruit, dairy, legume, fat, nutSeed, sauce, drink, snack, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .protein: "Meat, fish & eggs"
        case .grain: "Grains & bread"
        case .veg: "Vegetables"
        case .fruit: "Fruit"
        case .dairy: "Dairy"
        case .legume: "Beans & pulses"
        case .fat: "Oils & fats"
        case .nutSeed: "Nuts & seeds"
        case .sauce: "Sauces & bases"
        case .drink: "Drinks"
        case .snack: "Snacks"
        case .other: "Other"
        }
    }
}

nonisolated struct FoodPortion: Codable, Hashable, Sendable {
    var label: String
    var grams: Double
}

nonisolated extension Date {
    /// Midnight at the start of this date's day in the current calendar.
    var dayStart: Date { Calendar.current.startOfDay(for: self) }

    func addingDays(_ days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: self) ?? self
    }

    var isToday: Bool { Calendar.current.isDateInToday(self) }
}
