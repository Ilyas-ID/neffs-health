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
    /// Where the item comes from, which orders equal matches: hand-picked foods and the user's own come
    /// first, then the typical dishes, then the UK composition tables, then restaurant chains' menus.
    var library: FoodLibrary = .everyday
    /// The food's qualifier ("raw, meat only"). Fewer words means a plainer food.
    var qualifier: String = ""
    /// The restaurant chain, for a chain's menu item.
    var brand: String = ""

    /// Hand-picked foods, the user's own foods and meals, as opposed to the bulk tables.
    var isCurated: Bool { library == .everyday }

    init(id: String, kind: Kind, name: String, secondary: String = "", isFavourite: Bool = false,
         lastUsed: Date? = nil, useCount: Int = 0, isArchived: Bool = false, library: FoodLibrary = .everyday,
         qualifier: String = "", brand: String = "") {
        self.id = id; self.kind = kind; self.name = name; self.secondary = secondary
        self.isFavourite = isFavourite; self.lastUsed = lastUsed; self.useCount = useCount
        self.isArchived = isArchived; self.library = library; self.qualifier = qualifier; self.brand = brand
    }

    /// The older form, kept for callers that only know curated or not.
    init(id: String, kind: Kind, name: String, secondary: String = "", isFavourite: Bool = false,
         lastUsed: Date? = nil, useCount: Int = 0, isArchived: Bool = false, isCurated: Bool, qualifier: String = "") {
        self.init(id: id, kind: kind, name: name, secondary: secondary, isFavourite: isFavourite, lastUsed: lastUsed,
                  useCount: useCount, isArchived: isArchived, library: isCurated ? .everyday : .composition,
                  qualifier: qualifier)
    }
}

/// The bundled food collections, told apart by slug prefix. Order matters: earlier wins a tie.
nonisolated enum FoodLibrary: Int, Comparable, Sendable {
    /// The hand-checked everyday foods and anything the user made or saved.
    case everyday
    /// Typical takeaway and homemade dishes ("dish-").
    case dishes
    /// McCance and Widdowson's composition tables ("uk-").
    case composition
    /// Home recipes for the typical dishes ("recipe-" meals). They come after the dish they explain and the
    /// plain foods, so "pad thai" logs the dish first and "chips" the chips.
    case recipes
    /// Restaurant chains' published menus ("rest-").
    case restaurants

    static func < (lhs: FoodLibrary, rhs: FoodLibrary) -> Bool { lhs.rawValue < rhs.rawValue }

    init(slug: String) {
        if slug.hasPrefix("uk-") { self = .composition }
        else if slug.hasPrefix("dish-") { self = .dishes }
        else if slug.hasPrefix("rest-") { self = .restaurants }
        else if slug.hasPrefix("recipe-") { self = .recipes }
        else { self = .everyday }
    }
}

nonisolated enum FoodSearch {
    /// How well the query matches. The tier is the primary sort key; boosts only reorder within it.
    /// `wordStem` is a whole-word match on the plural or singular form ("lentils" finds "Lentil curry").
    enum Tier: Int, Comparable, Sendable {
        case secondaryContains = 1, secondaryWord, nameAndSecondary, contains, wordStem, wordPrefix, prefix, exact

        static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Lower-cased words with accents removed and punctuation dropped.
    static func words(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    /// Singular forms a plural word could stand for: "eggs" egg, "tomatoes" tomato, "berries" berry,
    /// "cookies" cookie. English is irregular, so several guesses are offered; they are only compared
    /// with whole words, so a wrong guess such as "tomatoe" simply matches nothing.
    static func singulars(of word: String) -> [String] {
        guard word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") else { return [] }
        var forms = [String(word.dropLast())]
        if word.hasSuffix("es") { forms.append(String(word.dropLast(2))) }
        if word.hasSuffix("ies") { forms.append(String(word.dropLast(3)) + "y") }
        return forms
    }

    /// The query word starts the name word ("chick" finds chicken), or one is the plural of the other
    /// ("lentils" finds lentil, "cherry" finds cherries). Plurals compare whole words only, so "peas"
    /// does not start matching "peanut".
    static func wordMatches(_ queryWord: String, _ nameWord: String) -> Bool {
        if nameWord.hasPrefix(queryWord) { return true }
        // Cheap guards first: this runs for every word of every food on each keystroke.
        guard queryWord.first == nameWord.first, queryWord.hasSuffix("s") || nameWord.hasSuffix("s") else { return false }
        return singulars(of: queryWord).contains(nameWord) || singulars(of: nameWord).contains(queryWord)
    }

    /// Other words people type for a word in a food's name: the US spelling and the everyday South Asian
    /// name. Applied to the food's words rather than the query, so "yogu" already finds "Greek yoghurt"
    /// while it is being typed.
    static let aliases: [String: String] = [
        "yoghurt": "yogurt", "yoghurts": "yogurts",
        "chickpea": "chana", "chickpeas": "chana",
        // Caffè Nero is written "cafe nero" as often as not.
        "caffe": "cafe",
    ]
    /// A "drink" after one of these is a plant milk, so "Oat drink" also reads "oat milk" (UK labels must
    /// call them drinks). Coconut is left out because "Coconut milk" is its own food.
    static let plantMilks: Set<String> = ["oat", "oats", "soy", "soya", "almond", "rice", "cashew", "hazelnut", "hemp"]

    /// The food's words as written and, when any has an alias, as people also say them.
    static func forms(of words: [String]) -> [[String]] {
        var spoken = words
        for i in words.indices {
            if let alias = aliases[words[i]] {
                spoken[i] = alias
            } else if words[i] == "drink", i > 0, plantMilks.contains(words[i - 1]) {
                spoken[i] = "milk"
            }
        }
        return spoken == words ? [words] : [words, spoken]
    }

    /// Nicknames people type for a chain, as the words of the chain's name on its menu items.
    static let chainNicknames: [String: [String]] = [
        "maccies": ["mcdonald"], "maccys": ["mcdonald"], "maccas": ["mcdonald"], "mcds": ["mcdonald"],
        "bk": ["burger", "king"], "gdk": ["german", "doner", "kebab"], "wagas": ["wagamama"],
        "timmies": ["tim", "hortons"],
    ]

    static func expandingNicknames(_ words: [String]) -> [String] {
        words.flatMap { chainNicknames[$0] ?? [$0] }
    }

    static func tier(query: String, name: String, secondary: String = "") -> Tier? {
        let q = expandingNicknames(words(query))
        guard !q.isEmpty else { return nil }
        let n = words(name)
        let all = n + words(secondary)
        // A compound typed as two words: "oat cakes" for "Oatcakes", "whole meal" for "Wholemeal".
        let queries = [q] + q.indices.dropLast().map { i in
            Array(q[..<i]) + [q[i] + q[i + 1]] + Array(q[(i + 2)...])
        }
        // Matching inside a word helps a single typed word ("meal" finds "Wholemeal") but lets
        // "oat milk" find "Goat's milk", so it is used only when one word was typed.
        let insideWords = q.count == 1
        return forms(of: all).flatMap { form in
            queries.compactMap { match($0, name: Array(form.prefix(n.count)), all: form, insideWords: insideWords) }
        }.max()
    }

    private static func match(_ q: [String], name n: [String], all: [String], insideWords: Bool) -> Tier? {
        let phrase = q.joined(separator: " ")
        let namePhrase = n.joined(separator: " ")
        if namePhrase == phrase { return .exact }
        if namePhrase.hasPrefix(phrase) { return .prefix }
        // Every query word starts some word of the name, e.g. "breast chick" finds "Chicken breast".
        if q.allSatisfy({ word in n.contains { $0.hasPrefix(word) } }) { return .wordPrefix }
        // Plural and singular find the same foods, ranked just below literal word matches so nothing the
        // user typed exactly is pushed down the list (results are cut at 40).
        if q.allSatisfy({ word in n.contains { wordMatches(word, $0) } }) { return .wordStem }
        if insideWords, namePhrase.contains(phrase) { return .contains }
        if q.allSatisfy({ word in all.contains { wordMatches(word, $0) } }) {
            // Part of the query names the thing itself ("Milk" with "semi-skimmed"), which beats a match
            // found only in the description ("Tea, with semi-skimmed milk").
            let namesIt = q.contains { word in n.contains { wordMatches(word, $0) } }
            return namesIt ? .nameAndSecondary : .secondaryWord
        }
        if insideWords, all.joined(separator: " ").contains(phrase) { return .secondaryContains }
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
    /// True when some run of the query's words spells the chain's name, ignoring spaces and apostrophes:
    /// "nandos", "nando's", "Nando" and "five guys" all name their chains; "pretzel" does not name Pret.
    static func names(_ query: String, brand: String) -> Bool {
        let spellings = forms(of: words(brand)).map { $0.joined() }.filter { !$0.isEmpty }
        let q = expandingNicknames(words(query))
        for b in spellings {
            for start in q.indices {
                var run = ""
                for word in q[start...] {
                    run += word
                    if run == b || run + "s" == b || (run.count >= 4 && b.hasPrefix(run)) { return true }
                    if run.count >= b.count { break }
                }
            }
        }
        return false
    }

    static func rank(query: String, in candidates: [SearchCandidate], now: Date = .now) -> [SearchCandidate] {
        struct Scored { var candidate: SearchCandidate; var tier: Tier; var boost: Double; var plainness: Int }
        let scored: [Scored] = candidates.compactMap { candidate in
            guard !candidate.isArchived,
                  var tier = tier(query: query, name: candidate.name, secondary: candidate.secondary) else { return nil }
            // The bulk UK tables hold a dish for almost every everyday word ("Chicken, stir-fried with peppers"
            // is an exact match for "chicken"). The hand-checked foods and the user's own come first whenever
            // the words match, so a UK entry never outranks them on the name match alone.
            if !candidate.isCurated { tier = min(tier, .wordPrefix) }
            // A chain's menu is for when the chain is named ("kfc wings", "nandos"): otherwise its items come
            // after everything else, so "banana" never leads with a restaurant's banana dessert. Something
            // the user has logged or starred keeps its place.
            if candidate.library == .restaurants, !candidate.brand.isEmpty, !names(query, brand: candidate.brand),
               !candidate.isFavourite, candidate.lastUsed == nil, candidate.useCount == 0 {
                tier = .secondaryContains
            }
            // Only matches pay for this, which keeps the work off the thousands of rows that don't match.
            return Scored(candidate: candidate, tier: tier, boost: boost(for: candidate, now: now),
                          plainness: words(candidate.qualifier).count)
        }
        // A single everyday word ("chicken") wants plain foods before dishes, even dishes the user logs often.
        let generic = words(query).count == 1
        return scored.sorted { a, b in
            if a.tier != b.tier { return a.tier > b.tier }
            if generic, a.candidate.kind != b.candidate.kind { return a.candidate.kind == .food }
            if a.boost != b.boost { return a.boost > b.boost }
            // Among equal matches the curated everyday foods come before the bulk tables, and a chain's menu
            // item only leads when nothing plainer matches as well...
            if a.candidate.library != b.candidate.library { return a.candidate.library < b.candidate.library }
            // A plain food before a prepared meal: "Chicken breast" before "Chicken & rice bowl".
            if a.candidate.kind != b.candidate.kind { return a.candidate.kind == .food }
            if a.candidate.name.count != b.candidate.name.count { return a.candidate.name.count < b.candidate.name.count }
            // ...and the plain version before a dish: "raw, meat only" before "stir-fried with peppers...".
            if a.plainness != b.plainness { return a.plainness < b.plainness }
            let byName = a.candidate.name.localizedCaseInsensitiveCompare(b.candidate.name)
            if byName != .orderedSame { return byName == .orderedAscending }
            let byQualifier = a.candidate.qualifier.localizedCaseInsensitiveCompare(b.candidate.qualifier)
            if byQualifier != .orderedSame { return byQualifier == .orderedAscending }
            // Identical text still needs a fixed order, or rows swap places between keystrokes.
            return a.candidate.id < b.candidate.id
        }.map(\.candidate)
    }
}

extension Food {
    /// The ranker's view of a food. The log sheet and the picker both build candidates here, so the
    /// "curated" check does not depend on how each screen forms its ids.
    func searchCandidate(id: String) -> SearchCandidate {
        SearchCandidate(id: id, kind: .food, name: name, secondary: detail + " " + brand,
                        isFavourite: isFavourite, lastUsed: lastUsedAt,
                        library: isCustom ? .everyday : FoodLibrary(slug: slug), qualifier: detail, brand: brand)
    }

    /// The hand-checked foods and the user's own, which browsing lists; the bulk tables, dishes and
    /// chain menus are reached by searching.
    var isEveryday: Bool { isCustom || FoodLibrary(slug: slug) == .everyday }
}

extension FoodSearch {
    /// The best food matches for a query, for screens that search meals but should still reach foods.
    @MainActor static func foods(matching query: String, in foods: [Food], limit: Int) -> [Food] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let bySlug = Dictionary(foods.map { ($0.slug, $0) }, uniquingKeysWith: { first, _ in first })
        return rank(query: trimmed, in: foods.map { $0.searchCandidate(id: $0.slug) })
            .prefix(limit)
            .compactMap { bySlug[$0.id] }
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
            return MealFormat.servings(log.servings)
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
    /// The library's copy of an online product if it was saved before, otherwise a fresh unsaved food.
    /// Pure lookup: nothing is inserted until the food is logged or favourited.
    func libraryFood(for product: FoodProduct) -> Food {
        food(withBarcode: product.code) ?? product.makeFood()
    }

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
        self.category = product.category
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

    /// What gets stored: the label values, with energy worked out from the macros when it was left empty
    /// (the same rule as Quick add), so a food with only macros never logs as 0 kcal.
    var savedPer100g: Nutrition {
        var n = per100g
        if n.kcal <= 0 { n.kcal = n.kcalFromMacros }
        return n
    }

    /// A food needs some energy, or it would quietly log as 0 kcal.
    var hasEnergy: Bool { savedPer100g.kcal > 0 }

    var canSave: Bool { canSave(typedEnergy: false) }

    /// A typed 0 for energy is an answer (black coffee, diet drinks), so it saves even with no macros.
    func canSave(typedEnergy: Bool) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (hasEnergy || typedEnergy)
    }

    /// The portion typed into the add row, when it has both a label and a positive weight. Save keeps
    /// it as well as the + button, so a portion typed without tapping + is not lost.
    static func pendingPortion(label: String, grams: Double?) -> FoodPortion? {
        let label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty, let grams, grams > 0 else { return nil }
        return FoodPortion(label: label, grams: grams)
    }
}

/// Catches a mistyped barcode before a network lookup. UPC-E prints 8 digits, but its check digit
/// belongs to the 12-digit UPC-A it stands for, so an 8-digit code is accepted under either rule.
nonisolated enum BarcodeNumber {
    enum Problem: Equatable { case length, checkDigit }
    static let lengths: Set<Int> = [8, 12, 13, 14]

    static func problem(_ code: String) -> Problem? {
        let d = code.compactMap(\.wholeNumberValue)
        guard d.count == code.count, lengths.contains(d.count) else { return .length }
        if checkDigitIsValid(d) { return nil }
        if let upcA = upcA(fromUPCE: d), checkDigitIsValid(upcA) { return nil }
        return .checkDigit
    }

    static func checkDigitIsValid(_ d: [Int]) -> Bool {
        guard let check = d.last else { return false }
        let sum = d.dropLast().reversed().enumerated()
            .reduce(0) { $0 + $1.element * ($1.offset.isMultiple(of: 2) ? 3 : 1) }
        return (10 - sum % 10) % 10 == check
    }

    static func upcA(fromUPCE d: [Int]) -> [Int]? {
        guard d.count == 8, d[0] == 0 || d[0] == 1 else { return nil }
        let m = Array(d[1...6])
        let body: [Int] = switch m[5] {
        case 0...2: [m[0], m[1], m[5], 0, 0, 0, 0, m[2], m[3], m[4]]
        case 3:     [m[0], m[1], m[2], 0, 0, 0, 0, 0, m[3], m[4]]
        case 4:     [m[0], m[1], m[2], m[3], 0, 0, 0, 0, 0, m[4]]
        default:    [m[0], m[1], m[2], m[3], m[4], 0, 0, 0, 0, m[5]]
        }
        return [d[0]] + body + [d[7]]
    }
}

nonisolated extension String {
    /// Search text is usually typed in lower case ("flaxjack"). When it seeds a new name, give it the
    /// sentence case the rest of the library uses ("Flaxjack"). Only the first letter changes, so names
    /// the user cased on purpose ("McVitie's") keep the rest of their casing.
    var asSuggestedName: String {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first, first.isLowercase else { return trimmed }
        return String(first).uppercased(with: .current) + trimmed.dropFirst()
    }
}

/// The one rule for when a typed gram amount is committed to a logged item: only a positive number.
/// An empty or zero field means the user is still typing, so the stored amount stays as it was.
nonisolated enum ItemAmountRule {
    static func committed(_ typed: Double?) -> Double? {
        guard let typed, typed > 0 else { return nil }
        return typed
    }
}
