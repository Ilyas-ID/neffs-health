import Foundation
import SwiftData

// MARK: - Search ranking

/// What the ranker needs to know about a meal or food, as plain values so it can be tested.
nonisolated struct SearchCandidate: Hashable, Sendable {
    enum Kind: Sendable { case meal, food }

    var id: String
    var kind: Kind
    var name: String
    /// Extra searchable text such as a brand, a qualifier or a subtitle.
    var secondary: String = ""
    var isFavourite = false
    var lastUsed: Date? = nil
    var useCount = 0
    var isArchived = false
}

nonisolated enum FoodSearch {
    /// How well the query matches. The tier is the primary sort key; boosts only reorder within it.
    enum Tier: Int, Comparable, Sendable {
        case secondaryContains = 1, secondaryWord, contains, wordPrefix, prefix, exact

        static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Lower-cased words with accents removed and punctuation dropped.
    static func words(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    static func tier(query: String, name: String, secondary: String = "") -> Tier? {
        let q = words(query)
        guard !q.isEmpty else { return nil }
        let n = words(name)
        let phrase = q.joined(separator: " ")
        let namePhrase = n.joined(separator: " ")

        if namePhrase == phrase { return .exact }
        if namePhrase.hasPrefix(phrase) { return .prefix }
        // Every query word starts some word of the name, e.g. "breast chick" finds "Chicken breast".
        if q.allSatisfy({ word in n.contains { $0.hasPrefix(word) } }) { return .wordPrefix }
        if namePhrase.contains(phrase) || q.allSatisfy({ namePhrase.contains($0) }) { return .contains }

        let all = words(name + " " + secondary)
        if q.allSatisfy({ word in all.contains { $0.hasPrefix(word) } }) { return .secondaryWord }
        let allPhrase = all.joined(separator: " ")
        if q.allSatisfy({ allPhrase.contains($0) }) { return .secondaryContains }
        return nil
    }

    /// A small, bounded nudge for things the user likes or eats often. At most 1.0.
    static func boost(for candidate: SearchCandidate, now: Date) -> Double {
        var value = 0.0
        if candidate.isFavourite { value += 0.4 }
        if let used = candidate.lastUsed {
            let days = max(0, now.timeIntervalSince(used) / 86_400)
            value += 0.4 * max(0, 1 - days / 60)
        }
        value += 0.2 * min(Double(candidate.useCount), 10) / 10
        return value
    }

    /// Matches only, best first. Archived items are left out.
    static func rank(query: String, in candidates: [SearchCandidate], now: Date = .now) -> [SearchCandidate] {
        struct Scored { var candidate: SearchCandidate; var tier: Tier; var boost: Double }
        let scored: [Scored] = candidates.compactMap { candidate in
            guard !candidate.isArchived,
                  let tier = tier(query: query, name: candidate.name, secondary: candidate.secondary) else { return nil }
            return Scored(candidate: candidate, tier: tier, boost: boost(for: candidate, now: now))
        }
        return scored.sorted { a, b in
            if a.tier != b.tier { return a.tier > b.tier }
            if a.boost != b.boost { return a.boost > b.boost }
            if a.candidate.name.count != b.candidate.name.count { return a.candidate.name.count < b.candidate.name.count }
            return a.candidate.name.localizedCaseInsensitiveCompare(b.candidate.name) == .orderedAscending
        }.map(\.candidate)
    }
}

// MARK: - Recents

enum RecentLogs {
    /// Distinct things logged recently, newest first. "The same thing" is the same title from the
    /// same source, so lunch on Monday and Tuesday collapse into one row.
    static func distinct(_ logs: [FoodLog], limit: Int = 12) -> [FoodLog] {
        var seen = Set<String>()
        var result: [FoodLog] = []
        for log in logs.sorted(by: { $0.loggedAt > $1.loggedAt }) {
            let key = log.title.lowercased() + "|" + log.sourceRaw
            guard seen.insert(key).inserted else { continue }
            result.append(log)
            if result.count == limit { break }
        }
        return result
    }

    /// "150 g", "1.5 servings", "3 items" or the way it was entered.
    static func amountDescription(of log: FoodLog) -> String {
        if log.source == .meal, log.meal != nil {
            return "\(Format.grams(log.servings)) \(log.servings == 1 ? "serving" : "servings")"
        }
        let items = log.sortedItems
        if items.count == 1, let only = items.first { return "\(Format.grams(only.grams)) g" }
        if items.count > 1 { return "\(items.count) items" }
        switch log.source {
        case .photoAI, .textAI: return "Estimate"
        default: return "Quick add"
        }
    }
}

extension ModelContext {
    /// Logs again what an earlier entry was: the live meal or food when it still exists, otherwise a
    /// copy of the stored snapshot, so history never depends on the library staying the same.
    @discardableResult
    func relog(_ old: FoodLog, slot: MealSlot, day: Date) -> FoodLog {
        if old.source == .meal, let meal = old.meal {
            return log(meal: meal, slot: slot, day: day, servings: old.servings)
        }
        let items = old.sortedItems
        if items.count == 1, let item = items.first, let food = item.food, old.source == .food || old.source == .barcode {
            return log(food: food, grams: item.grams, slot: slot, day: day, source: old.source)
        }
        let copy = FoodLog(day: day, slot: slot, title: old.title, nutrition: old.nutrition, servings: old.servings,
                           source: old.source, imageName: old.imageName, photo: old.photo, meal: old.meal)
        insert(copy)
        for item in items {
            let clone = FoodLogItem(name: item.name, grams: item.grams, nutrition: item.nutrition, food: item.food, order: item.order)
            insert(clone)
            clone.log = copy
        }
        saveQuietly()
        return copy
    }
}

// MARK: - Quick add

nonisolated struct QuickAddDraft: Hashable, Sendable {
    var name = ""
    var kcal: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?

    init(name: String = "", kcal: Double? = nil, protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil) {
        self.name = name; self.kcal = kcal; self.protein = protein; self.carbs = carbs; self.fat = fat
    }

    init(nutrition: Nutrition, name: String) {
        self.init(name: name, kcal: nutrition.kcal.rounded(), protein: nutrition.protein.rounded(),
                  carbs: nutrition.carbs.rounded(), fat: nutrition.fat.rounded())
    }

    /// Energy from the macros alone, using the same factors as the rest of the app.
    var kcalFromMacros: Double { (protein ?? 0) * 4 + (carbs ?? 0) * 4 + (fat ?? 0) * 9 }

    /// The kcal that will be saved: the typed value, else worked out from the macros.
    var resolvedKcal: Double {
        if let kcal, kcal > 0 { return kcal }
        return kcalFromMacros
    }

    /// Nil until there is some energy to log.
    var nutrition: Nutrition? {
        let kcal = resolvedKcal
        guard kcal > 0 else { return nil }
        return Nutrition(kcal: kcal, protein: protein ?? 0, carbs: carbs ?? 0, fat: fat ?? 0)
    }
}

// MARK: - Food draft

/// The fields of a food while it is being created or edited. Not saved until the user says so.
nonisolated struct FoodDraft: Hashable, Sendable {
    var name = ""
    var brand = ""
    var category: FoodCategory = .other
    var per100g = Nutrition.zero
    var portions: [FoodPortion] = []
    var needsHalalCertified = false
    var barcode: String?

    init(name: String = "", barcode: String? = nil) {
        self.name = name
        self.barcode = barcode
    }

    init(product: FoodProduct) {
        self.name = product.name == "Unnamed product" ? "" : product.name
        self.brand = product.brand
        self.per100g = product.per100g
        self.barcode = product.code.isEmpty ? nil : product.code
        if let grams = product.servingGrams {
            portions = [FoodPortion(label: "1 serving", grams: grams)]
        }
    }

    /// How far the entered energy is from what the macros imply, as a share of the larger of the two.
    /// Nil when there is not enough to compare.
    var energyMismatch: Double? {
        let implied = per100g.kcalFromMacros
        let entered = per100g.kcal
        let larger = max(implied, entered)
        guard larger > 20, implied > 0, entered > 0 else { return nil }
        return abs(implied - entered) / larger
    }

    var showsEnergyHint: Bool { (energyMismatch ?? 0) > 0.15 }

    var canSave: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
