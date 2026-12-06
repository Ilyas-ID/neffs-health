import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

// MARK: - Search ranking (log-food#8, #9, #10)

@Suite struct W1SearchTests {
    private func candidate(_ name: String, secondary: String = "", lastUsed: Date? = nil, count: Int = 0) -> SearchCandidate {
        SearchCandidate(id: name, kind: .food, name: name, secondary: secondary, lastUsed: lastUsed, useCount: count)
    }

    @Test func multiWordQueriesMatchAtWordStarts() {
        let pool = [candidate("Goat's milk", secondary: "pasteurised"), candidate("Oat drink", secondary: "unsweetened"),
                    candidate("Porridge", secondary: "oats made with semi-skimmed milk")]
        #expect(FoodSearch.rank(query: "oat milk", in: pool).map(\.name) == ["Oat drink", "Porridge"])
        #expect(FoodSearch.rank(query: "oat m", in: pool).first?.name == "Oat drink")
    }

    @Test func singleWordsStillMatchInsideAWord() {
        #expect(FoodSearch.rank(query: "meal", in: [candidate("Wholemeal bread")]).map(\.name) == ["Wholemeal bread"])
    }

    @Test func commonAliasesFindTheBritishName() {
        let pool = [candidate("Greek yoghurt, 0% fat"), candidate("Chickpeas", secondary: "tinned, drained"),
                    candidate("Soya drink"), candidate("Coconut milk")]
        #expect(FoodSearch.rank(query: "yogu", in: pool).map(\.name) == ["Greek yoghurt, 0% fat"])
        #expect(FoodSearch.rank(query: "greek yogurt", in: pool).first?.name == "Greek yoghurt, 0% fat")
        #expect(FoodSearch.rank(query: "chana", in: pool).map(\.name) == ["Chickpeas"])
        #expect(FoodSearch.rank(query: "soy milk", in: pool).map(\.name) == ["Soya drink"])
        #expect(FoodSearch.rank(query: "coconut milk", in: pool).map(\.name) == ["Coconut milk"])
    }

    @Test func compoundsTypedAsTwoWordsStillMatch() {
        let pool = [candidate("Oatcakes"), candidate("Wholemeal bread"), candidate("Banana oat pancakes")]
        #expect(FoodSearch.rank(query: "oat cakes", in: pool).map(\.name) == ["Oatcakes"])
        #expect(FoodSearch.rank(query: "whole meal bread", in: pool).map(\.name) == ["Wholemeal bread"])
    }

    @Test func pluralAndSingularFindTheSameFoods() {
        let pool = [candidate("Lentil curry"), candidate("Lentils"), candidate("Cherries"), candidate("Tomato"),
                    candidate("Peanut butter"), candidate("Cookie")]
        #expect(FoodSearch.rank(query: "lentils", in: pool).map(\.name) == ["Lentils", "Lentil curry"])
        #expect(FoodSearch.rank(query: "cherry", in: pool).map(\.name) == ["Cherries"])
        #expect(FoodSearch.rank(query: "tomatoes", in: pool).map(\.name) == ["Tomato"])
        #expect(FoodSearch.rank(query: "cookies", in: pool).map(\.name) == ["Cookie"])
        #expect(FoodSearch.rank(query: "peas", in: pool).isEmpty)
    }

    @Test func pluralMatchesRankBelowLiteralOnesAndBoostWithinTheirTier() {
        let now = Date()
        let pool = [candidate("Lentil soup"), candidate("Lentil dal with rice", lastUsed: now, count: 3),
                    candidate("Red lentils"), candidate("Lentils")]
        #expect(FoodSearch.rank(query: "lentils", in: pool, now: now).map(\.name)
                == ["Lentils", "Red lentils", "Lentil dal with rice", "Lentil soup"])
    }

    @Test func plainAndCuratedFoodsLeadWithinATierInAFixedOrder() {
        func uk(_ id: String, _ name: String, _ detail: String) -> SearchCandidate {
            SearchCandidate(id: id, kind: .food, name: name, secondary: detail, isCurated: false, qualifier: detail)
        }
        let pool = [
            uk("uk-c", "Chicken", "stir-fried with peppers in black bean sauce, homemade"),
            uk("uk-b", "Chicken", "whole, raw, meat and skin"),
            uk("uk-a", "Chicken", "raw, meat only"),
            uk("uk-d", "Chicken breast", "grilled without skin"),
            SearchCandidate(id: "chicken-breast-raw", kind: .food, name: "Chicken breast", secondary: "skinless, raw", qualifier: "skinless, raw"),
        ]
        let ids = FoodSearch.rank(query: "chicken", in: pool).map(\.id)
        // Lead decision (w2-log): a hand-checked food comes before UK-table entries even when the UK name is an
        // exact match, so the curated "Chicken breast" now leads; among the UK entries the plain cut still
        // comes before the dishes.
        #expect(ids == ["chicken-breast-raw", "uk-a", "uk-b", "uk-c", "uk-d"])
        #expect(FoodSearch.rank(query: "chicken", in: Array(pool.reversed())).map(\.id) == ids)
    }
}

// MARK: - Display and drafts (log-food#3, #5, #11)

@Suite struct W1DisplayTests {
    @Test func weightIsShownOnce() {
        #expect(FoodPortion(label: "100 g", grams: 100).displayTitle == "100 g")
        #expect(FoodPortion(label: "1 pot (125 g)", grams: 125).displayTitle == "1 pot · 125 g")
        #expect(FoodPortion(label: "1 large bowl (45 g)", grams: 45).displayTitle == "1 large bowl · 45 g")
        #expect(FoodPortion(label: "1 serving", grams: 30).displayTitle == "1 serving · 30 g")
        #expect(FoodPortion(label: "1 glass (200 ml)", grams: 208).displayTitle == "1 glass (200 ml) · 208 g")
        #expect(FoodPortion(label: "1 slice (36 g)", grams: 36.4).displayTitle == "1 slice · 36 g")
    }

    @Test func pendingPortionNeedsLabelAndWeight() {
        #expect(FoodDraft.pendingPortion(label: "  1 bar ", grams: 40) == FoodPortion(label: "1 bar", grams: 40))
        #expect(FoodDraft.pendingPortion(label: "", grams: 40) == nil)
        #expect(FoodDraft.pendingPortion(label: "1 bar", grams: nil) == nil)
        #expect(FoodDraft.pendingPortion(label: "1 bar", grams: 0) == nil)
    }
}

@MainActor
@Suite struct W1LogDataTests {
    private let container = AppStore.makeContainer(inMemory: true)

    @Test func mealServingsKeepTheirFraction() {
        let context = container.mainContext
        let meal = Meal(name: "Stew", slots: [.dinner])
        context.insert(meal)
        let big = context.log(meal: meal, slot: .dinner, day: .now, servings: 14.5)
        let one = context.log(meal: meal, slot: .dinner, day: .now, servings: 1)
        #expect(RecentLogs.amountDescription(of: big) == "14.5 servings")
        #expect(RecentLogs.amountDescription(of: one) == "1 serving")
    }

    @Test func anOnlineProductIsNotInTheLibraryUntilItIsLogged() throws {
        let context = container.mainContext
        let product = FoodProduct(code: "7350", name: "Oat drink", brand: "Oatly", per100g: Nutrition(kcal: 46, protein: 1, carbs: 6.7, fat: 1.5),
                                  isComplete: true, servingGrams: nil, servingLabel: nil)
        // The sheet's lookup must not write: two lookups leave the library empty.
        let made = context.libraryFood(for: product)
        _ = context.libraryFood(for: product)
        #expect(made.modelContext == nil)
        #expect(try context.fetchCount(FetchDescriptor<Food>()) == 0)
        context.insert(made)
        context.log(food: made, grams: 200, slot: .snack, day: .now)
        #expect(try context.fetchCount(FetchDescriptor<Food>()) == 1)
        // Once logged, the same product resolves to the saved copy rather than a duplicate.
        #expect(context.libraryFood(for: product).persistentModelID == made.persistentModelID)
        #expect(try context.fetchCount(FetchDescriptor<Food>()) == 1)
    }

    @Test func aTypedAmountIsOnlyCommittedWhenPositive() {
        #expect(ItemAmountRule.committed(nil) == nil)
        #expect(ItemAmountRule.committed(0) == nil)
        #expect(ItemAmountRule.committed(-5) == nil)
        #expect(ItemAmountRule.committed(0.5) == 0.5)
        #expect(ItemAmountRule.committed(110) == 110)
    }

    @Test func aFoodRouteKeepsItsIdentityWhenTheFoodIsSaved() throws {
        let context = container.mainContext
        let food = Food(name: "Oat drink", per100g: Nutrition(kcal: 46, protein: 1, carbs: 6.7, fat: 1.5))
        let before = LogRoute.food(food, source: .food, grams: nil)
        context.insert(food)
        try context.save()
        let after = LogRoute.food(food, source: .food, grams: nil)
        #expect(before == after)
        #expect(before.hashValue == after.hashValue)
    }
}

// MARK: - Bundled data (log-food#10, #12)

@MainActor
@Suite struct W1FoodDataTests {
    private let container = AppStore.makeContainer(inMemory: true)

    private func importedFoods() throws -> [Food] {
        let context = container.mainContext
        if try context.fetchCount(FetchDescriptor<Food>()) == 0 {
            SeedImporter.importIfNeeded(into: context, force: true)
        }
        return try context.fetch(FetchDescriptor<Food>())
    }

    @Test func oneTapPortionsAreBelievable() throws {
        let foods = try importedFoods()
        for food in foods {
            // A chain item logs what the chain sells (a sharing platter, a large pizza); a takeaway dish
            // logs a whole kebab or curry. Everything else stays under 800 kcal a tap.
            let limit: Double = food.slug.hasPrefix("rest-") ? 3000 : food.slug.hasPrefix("dish-") ? 1000 : 800
            #expect(food.per100g.kcal * food.defaultGrams / 100 <= limit, "\(food.fullName) logs \(food.defaultGrams) g with one tap")
        }
        for food in foods where food.name == "Porridge" {
            #expect(food.defaultGrams >= 200, "\(food.fullName)")
        }
        let soft: Set<String> = ["Cottage cheese", "Ricotta", "Mascarpone", "Soft cheese", "Cauliflower cheese"]
        for food in foods where soft.contains(food.name) {
            #expect(!food.portions.contains { $0.label.contains("slice") }, "\(food.fullName)")
        }
    }

    @Test func searchTitlesAreDistinctAndPlainFoodsLead() throws {
        let foods = try importedFoods()
        let byID = Dictionary(foods.map { ($0.slug, $0) }, uniquingKeysWith: { a, _ in a })
        let candidates = foods.map { $0.searchCandidate(id: $0.slug) }
        for query in ["chicken", "salmon", "porridge"] {
            let top = FoodSearch.rank(query: query, in: candidates).prefix(12).compactMap { byID[$0.id] }
            #expect(Set(top.map(\.fullName)).count == top.count, "\(query): duplicate titles")
            #expect(FoodSearch.rank(query: query, in: candidates).map(\.id) == FoodSearch.rank(query: query, in: candidates.reversed()).map(\.id))
        }
        let chicken = FoodSearch.rank(query: "chicken", in: candidates).first.flatMap { byID[$0.id] }
        #expect(chicken?.detail.contains("with") == false)
    }

    @Test func everydayWordsFindTheRightFood() throws {
        let candidates = try importedFoods().map { $0.searchCandidate(id: $0.slug) }
        for (query, expected) in [("oat milk", "oat drink"), ("yogurt", "yoghurt"), ("chana", "chickpea"), ("lentils", "lentil")] {
            let first = FoodSearch.rank(query: query, in: candidates).first
            #expect(first?.name.lowercased().contains(expected) == true || first?.secondary.lowercased().contains(expected) == true,
                    "\(query) -> \(first?.name ?? "nothing")")
        }
    }
}
