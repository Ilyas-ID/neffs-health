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

/// Where a day's energy stands against its target. One rule for the sentence, ring, tiles, timeline,
/// focus hero, plan summary and widget, so they never disagree. Logged energy is an estimate, so a
/// small miss either side reads as on target rather than as a warning.
nonisolated enum EnergyStatus: Equatable, Sendable {
    case left, onTarget, over

    /// Kilocalories either side of the target that still count as on target.
    static let tolerance: Double = 50

    init(eaten: Double, target: Double) {
        // With no target there is nothing to be on. Rounding matches Format.kcal, so a value shown
        // as "50" is never called over.
        guard target > 0 else { self = .left; return }
        let remaining = (target - eaten).rounded()
        if remaining < -Self.tolerance { self = .over }
        else if remaining > Self.tolerance { self = .left }
        else { self = .onTarget }
    }
}

/// The energy figures every readout shows, derived once from `EnergyStatus` so the number, its label
/// and the ring agree wherever they appear.
nonisolated struct EnergyReading: Equatable, Sendable {
    let eaten: Double
    let target: Double

    var status: EnergyStatus { EnergyStatus(eaten: eaten, target: target) }
    var remaining: Double { target - eaten }
    var fraction: Double { target > 0 ? eaten / target : 0 }

    /// A few kcal over closes the ring in the brand colour instead of drawing a warning lap.
    var ringProgress: Double { status == .onTarget ? min(fraction, 1) : fraction }

    /// The big figure: kcal left or over, or what was eaten when the day is on target.
    var amount: String {
        status == .onTarget ? Format.kcal(eaten) : Format.kcal(abs(remaining))
    }

    /// The label under `amount`.
    var label: String {
        switch status {
        case .left: "kcal left"
        case .onTarget: "kcal, on target"
        case .over: "kcal over"
        }
    }

    /// Spoken form for rings and gauges.
    var spokenValue: String {
        switch status {
        case .onTarget: "On target, \(Format.kcal(eaten)) of \(Format.kcal(target)) kilocalories"
        case .over: "\(Format.kcal(-remaining)) kilocalories over \(Format.kcal(target))"
        case .left: "\(Format.kcal(abs(remaining))) kilocalories left of \(Format.kcal(target))"
        }
    }
}

extension Nutrition {
    /// The amounts as rows show them: whole kcal, grams at the precision `Format.grams` uses.
    /// Totals are built from these so a day always equals the sum of its slots, and a slot the sum of its rows.
    nonisolated var displayRounded: Nutrition {
        func grams(_ v: Double) -> Double { abs(v) >= 10 ? v.rounded() : (v * 10).rounded() / 10 }
        return Nutrition(kcal: kcal.rounded(), protein: grams(protein), carbs: grams(carbs), fat: grams(fat),
                         fibre: grams(fibre), sugars: sugars, satFat: satFat, salt: salt)
    }
}

extension Sequence where Element == Nutrition {
    nonisolated func total() -> Nutrition { reduce(.zero, +) }

    /// Sum of the displayed (rounded) amounts, for any total shown next to its parts.
    nonisolated func displayTotal() -> Nutrition { map(\.displayRounded).reduce(.zero, +) }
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
        case .snack: "popcorn"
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

    /// The tile symbol when a food's name gives nothing more specific. SF Symbols has no meat, egg, bread
    /// or soup glyph, so a mixed group such as meat, fish and eggs gets the neutral fork and knife
    /// rather than a glyph that is wrong for most of its foods. No symbol is shared with a meal slot.
    var symbol: String {
        switch self {
        case .protein: "fork.knife"
        case .grain: "basket"
        case .veg: "carrot"
        case .fruit: "leaf"
        case .dairy: "mug"
        case .legume: "circle.grid.2x2"
        case .fat: "drop"
        case .nutSeed: "bag"
        case .sauce: "frying.pan"
        case .drink: "cup.and.saucer"
        case .snack: "birthday.cake"
        case .other: "fork.knife"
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

nonisolated extension FoodCategory {
    /// One food's tile symbol: a specific glyph when its name says what it is (fish, soup, crisps),
    /// otherwise the category's. Whole words only, so "Cod" matches and "Coddled" does not.
    static func tileSymbol(name: String, category: FoodCategory) -> String {
        let words = name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .split { !$0.isLetter }.map(String.init)
        // Plurals ("Prawns", "Sardines") match their singular.
        let stems = Set(words + words.filter { $0.hasSuffix("s") }.map { String($0.dropLast()) })
        switch category {
        case .protein, .other:
            if !stems.isDisjoint(with: seafood) || stems.contains(where: { $0.contains("fish") }) { return "fish" }
        case .sauce:
            if !stems.isDisjoint(with: soups) { return "cup.and.heat.waves" }
        case .snack:
            if !stems.isDisjoint(with: savourySnacks) { return "popcorn" }
        default:
            break
        }
        return category.symbol
    }

    private static let seafood: Set<String> = [
        "anchovies", "anchovy", "bass", "bloater", "bream", "calamari", "carp", "caviar", "caviare", "clam",
        "cockle", "cod", "coley", "crab", "crayfish", "dab", "dory", "eel", "flounder", "haddock", "hake",
        "halibut", "herring", "hilsa", "hoki", "kipper", "langoustine", "ling", "lobster", "mackerel",
        "mullet", "mussel", "octopus", "oyster", "pangasius", "pilchard", "plaice", "pollock", "pomfret",
        "prawn", "roe", "rohu", "salmon", "sardine", "scallop", "scampi", "seafood", "shrimp", "skate",
        "snapper", "sole", "sprat", "squid", "sushi", "taramasalata", "tilapia", "trout", "tuna", "turbot",
        "whelk", "whitebait", "whiting", "winkle",
    ]
    private static let soups: Set<String> = ["soup", "broth", "gazpacho", "chowder", "bisque", "consomme"]
    private static let savourySnacks: Set<String> = ["crisps", "popcorn", "pretzel", "tortilla"]
}

extension Food {
    /// The tile symbol for this food: its name when that says more than the category does.
    var tileSymbol: String { FoodCategory.tileSymbol(name: name, category: category) }
}
