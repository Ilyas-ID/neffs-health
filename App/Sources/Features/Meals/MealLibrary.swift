import Foundation
import SwiftData

/// The filters offered above the meal library.
nonisolated enum MealFilter: String, CaseIterable, Identifiable, Sendable {
    case all, breakfast, lunch, dinner, snacks, classics, highProtein, quick, vegetarian, fish, mealPrep, favourites, mine

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .breakfast: "Breakfast"
        case .lunch: "Lunch"
        case .dinner: "Dinner"
        case .snacks: "Snacks"
        case .classics: "Classics"
        case .highProtein: "High protein"
        case .quick: "Quick"
        case .vegetarian: "Vegetarian"
        case .fish: "Fish"
        case .mealPrep: "Meal prep"
        case .favourites: "Favourites"
        case .mine: "My meals"
        }
    }

    var symbol: String? {
        switch self {
        case .favourites: "heart"
        case .quick: "clock"
        default: nil
        }
    }

    private var slot: MealSlot? {
        switch self {
        case .breakfast: .breakfast
        case .lunch: .lunch
        case .dinner: .dinner
        case .snacks: .snack
        default: nil
        }
    }

    @MainActor
    func includes(_ meal: Meal) -> Bool {
        if let slot { return meal.slots.contains(slot) }
        switch self {
        case .highProtein: return MealLibrary.isHighProtein(meal.nutrition)
        case .quick: return MealLibrary.isQuick(prepMinutes: meal.prepMinutes)
        case .vegetarian: return meal.tags.contains("vegetarian") || meal.tags.contains("vegan")
        case .fish: return meal.tags.contains("fish")
        case .mealPrep: return meal.tags.contains("mealPrep")
        // Takeaway and family favourites made at home: curries, kebabs, pizza, puddings.
        case .classics: return meal.tags.contains("classic")
        case .favourites: return meal.isFavourite
        case .mine: return meal.isCustom
        default: return true
        }
    }
}

/// Filtering, searching and ordering of the meal library.
enum MealLibrary {
    /// Nearly every bundled meal carries the "highProtein" tag, so the filter is decided from the
    /// numbers instead: a large absolute amount, or a meal where protein supplies over a quarter of
    /// the energy (which is how a snack qualifies).
    nonisolated static func isHighProtein(_ nutrition: Nutrition) -> Bool {
        if nutrition.protein >= 45 { return true }
        guard nutrition.kcal > 0, nutrition.protein >= 15 else { return false }
        return nutrition.protein * 4 / nutrition.kcal >= 0.27
    }

    /// Tags worked out from a meal's numbers each time they are needed, so an edit can never leave
    /// them stale. They are never stored by the editor.
    nonisolated static let derivedTags: Set<String> = ["highProtein", "quick"]

    /// Quick means ready in a quarter of an hour; an unknown time (0) never counts.
    nonisolated static func isQuick(prepMinutes: Int) -> Bool { (1...15).contains(prepMinutes) }

    /// The tags to show and search on: "High protein" when the numbers earn it, the stored tags that
    /// are not worked out from numbers, then "Quick" when the prep time earns it. Never repeats a tag,
    /// and agrees with the library filters because it uses the same rules.
    nonisolated static func displayTags(stored: [String], nutrition: Nutrition, prepMinutes: Int) -> [String] {
        var result: [String] = isHighProtein(nutrition) ? ["highProtein"] : []
        for tag in stored where !derivedTags.contains(tag) && !result.contains(tag) { result.append(tag) }
        if isQuick(prepMinutes: prepMinutes) { result.append("quick") }
        return result
    }

    /// The meals to show: never archived ones, narrowed by the filter and the search text, with
    /// favourites first and then in the order of the day. When `pinned` is given it decides which
    /// meals lead instead of the live favourite flag, so a screen can keep its order steady while the
    /// user favourites from it.
    static func meals(from all: [Meal], filter: MealFilter = .all, query: String = "",
                      pinned: Set<PersistentIdentifier>? = nil) -> [Meal] {
        let leads: (Meal) -> Bool = { pinned?.contains($0.persistentModelID) ?? $0.isFavourite }
        return all.filter { meal in
            !meal.isArchived && filter.includes(meal)
                && matches(haystack: searchText(for: meal), query: query)
        }
        .sorted { order($0, $1, leads: leads) }
    }

    static func precedes(_ lhs: Meal, _ rhs: Meal) -> Bool {
        order(lhs, rhs, leads: \.isFavourite)
    }

    private static func order(_ lhs: Meal, _ rhs: Meal, leads: (Meal) -> Bool) -> Bool {
        let l = leads(lhs), r = leads(rhs)
        if l != r { return l }
        // The home recipes have no photographs yet, so the photographed library leads and they follow.
        if lhs.isHomeRecipe != rhs.isHomeRecipe { return !lhs.isHomeRecipe }
        let left = slotOrder(lhs.primarySlot), right = slotOrder(rhs.primarySlot)
        if left != right { return left < right }
        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }

    nonisolated static func slotOrder(_ slot: MealSlot) -> Int {
        MealSlot.allCases.firstIndex(of: slot) ?? 0
    }

    /// Everything a search can match on: name, description, tags (as stored and as shown), cuisine
    /// and the names of the ingredients.
    static func searchText(for meal: Meal) -> String {
        var parts = [meal.name, meal.subtitle, meal.cuisine]
        parts += meal.displayTags
        parts += meal.displayTags.map(MealTag.title)
        parts += meal.slots.map(\.title)
        parts += meal.ingredients.map(\.name)
        return parts.joined(separator: " ")
    }

    /// The one quiet line under a meal's ingredients when some of them need halal certification.
    /// Meat is named as "meat"; anything else that needs checking (whey, some cheeses and sauces) is
    /// named, because "halal-certified meat" would be wrong on a plate of pancakes.
    nonisolated static func halalNote(forFoodsNamed names: [String]) -> String? {
        guard !names.isEmpty else { return nil }
        let meatWords = ["chicken", "beef", "lamb", "turkey", "mutton", "steak", "mince", "duck", "veal", "goat"]
        var hasMeat = false
        var others: [String] = []
        for name in names {
            let lowercased = name.lowercased()
            if meatWords.contains(where: lowercased.contains) {
                hasMeat = true
            } else if !others.contains(lowercased) {
                others.append(lowercased)
            }
        }
        let items = (hasMeat ? ["meat"] : []) + others
        return "Use halal-certified \(items.formatted(.list(type: .and)))"
    }

    /// True when every word of the query appears somewhere in the text, ignoring case and accents.
    nonisolated static func matches(haystack: String, query: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        return words.allSatisfy {
            haystack.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }
}

extension Meal {
    /// The tags to show: see `MealLibrary.displayTags`.
    var displayTags: [String] {
        MealLibrary.displayTags(stored: tags, nutrition: nutrition, prepMinutes: prepMinutes)
    }
}

/// Display names for the tags stored on meals.
nonisolated enum MealTag {
    static func title(for tag: String) -> String {
        switch tag {
        case "highProtein": return "High protein"
        case "highFibre": return "High fibre"
        case "vegetarian": return "Vegetarian"
        case "vegan": return "Vegan"
        case "quick": return "Quick"
        case "mealPrep": return "Meal prep"
        case "fish": return "Fish"
        case "onTheGo": return "On the go"
        case "lowEffort": return "Low effort"
        case "postWorkout": return "Post-workout"
        case "classic": return "Classic"
        default:
            // "batchCook" reads as "Batch cook" for tags added after this list was written.
            var words = ""
            for character in tag {
                if character.isUppercase, !words.isEmpty { words.append(" ") }
                words.append(contentsOf: character.lowercased())
            }
            return words.prefix(1).uppercased() + words.dropFirst()
        }
    }
}

nonisolated extension MealSlot {
    /// The slot to offer when logging a meal that suits `slots`: its usual one, unless the time of
    /// day points at another slot the meal also suits (a lunch-or-dinner meal opened in the evening).
    static func preferred(among slots: [MealSlot], at date: Date = .now, calendar: Calendar = .current) -> MealSlot {
        let byTime = suggested(at: date, calendar: calendar)
        if slots.contains(byTime) { return byTime }
        return slots.first ?? byTime
    }

    /// "breakfast", "lunch", "dinner", "a snack" — for use inside a sentence or a button.
    var phrase: String {
        switch self {
        case .breakfast: "breakfast"
        case .lunch: "lunch"
        case .dinner: "dinner"
        case .snack: "a snack"
        }
    }
}

nonisolated extension Date {
    /// "Today", "Tomorrow", then the weekday alone: one line per day in a plan menu.
    var planMenuTitle: String {
        let phrase = planPhrase
        return phrase.prefix(1).uppercased() + phrase.dropFirst()
    }

    /// "Today", "Tomorrow", "Yesterday", or "Thursday 10 December".
    var planTitle: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) { return "Today" }
        if calendar.isDateInTomorrow(self) { return "Tomorrow" }
        if calendar.isDateInYesterday(self) { return "Yesterday" }
        return formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    /// "today", "tomorrow", "yesterday" or "Thursday" — for use inside a sentence.
    var planPhrase: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) { return "today" }
        if calendar.isDateInTomorrow(self) { return "tomorrow" }
        if calendar.isDateInYesterday(self) { return "yesterday" }
        let days = calendar.dateComponents([.day], from: Date.now.dayStart, to: dayStart).day ?? 0
        if (2...6).contains(days) { return formatted(.dateTime.weekday(.wide)) }
        return formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}

nonisolated enum MealFormat {
    /// "1 serving", "1.5 servings".
    static func servings(_ value: Double) -> String {
        "\(number(value)) \(value == 1 ? "serving" : "servings")"
    }

    /// "1", "1.5".
    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }
}

extension Meal {
    /// One of the bundled home recipes behind the typical dishes (`meals-recipes.json`).
    var isHomeRecipe: Bool { slug.hasPrefix("recipe-") }
}
