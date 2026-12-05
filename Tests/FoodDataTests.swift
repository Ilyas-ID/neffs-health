import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

/// The bundled food data: the curated foods plus the UK composition tables.
@MainActor
struct FoodDataTests {
    // Held for the whole test: models are destroyed when their container is released.
    private let container = AppStore.makeContainer(inMemory: true)

    private func importedFoods() throws -> [Food] {
        let context = container.mainContext
        if try context.fetchCount(FetchDescriptor<Food>()) == 0 {
            SeedImporter.importIfNeeded(into: context, force: true)
        }
        return try context.fetch(FetchDescriptor<Food>())
    }

    @Test func ukTablesImportAlongsideTheCuratedFoods() throws {
        let foods = try importedFoods()
        let uk = foods.filter { $0.slug.hasPrefix("uk-") }
        #expect(uk.count > 2_000)
        #expect(foods.count - uk.count >= 150)
        #expect(Set(foods.map(\.slug)).count == foods.count)
    }

    @Test func noPorkOrAlcoholInTheBundledFoods() throws {
        let banned = ["pork", "bacon", "gammon", "lard", "salami", "chorizo", "pepperoni",
                      "beer", "lager", "wine", "cider", "whisky", "vodka", "brandy", "sherry", "liqueur"]
        for food in try importedFoods() {
            let words = Set(FoodSearch.words(food.name + " " + food.detail))
            for word in banned {
                #expect(!words.contains(word), "\(food.name), \(food.detail) (\(food.slug)) mentions \(word)")
            }
            #expect(!words.contains("ham") || words.contains("turkey") || words.contains("chicken"),
                    "\(food.name), \(food.detail) (\(food.slug)) mentions ham")
        }
    }

    @Test func energyRoughlyMatchesTheMacros() throws {
        var outliers: [String] = []
        for food in try importedFoods() {
            let n = food.per100g
            let estimate = 4 * n.protein + 3.75 * n.carbs + 9 * n.fat + 2 * n.fibre
            guard n.kcal > 40 else { continue }
            if abs(estimate - n.kcal) / n.kcal > 0.25 { outliers.append("\(food.name): \(n.kcal) vs \(Int(estimate))") }
        }
        // The known exceptions are dried seaweeds, herbs, bran and dried beans, where the tables
        // give fibre little or no energy.
        #expect(outliers.count <= 20, "\(outliers)")
    }

    @Test func everyFoodHasAUsablePortion() throws {
        for food in try importedFoods() {
            #expect(food.per100g.kcal >= 0 && food.per100g.kcal <= 900, "\(food.name)")
            #expect(food.portions.allSatisfy { $0.grams > 0 && $0.grams <= 2_000 }, "\(food.name)")
        }
    }

    @Test func searchStaysFastAtFullSize() throws {
        let candidates = try importedFoods().map {
            SearchCandidate(id: $0.slug, kind: .food, name: $0.name, secondary: $0.detail + " " + $0.brand)
        }
        let clock = ContinuousClock()
        var top: [SearchCandidate] = []
        let elapsed = clock.measure {
            for query in ["c", "ch", "chi", "chic", "chick", "chicken"] {
                top = FoodSearch.rank(query: query, in: candidates)
            }
        }
        #expect(top.first?.name.lowercased().hasPrefix("chicken") == true)
        // Six keystrokes over the whole table, well inside a frame each on a phone.
        #expect(elapsed < .milliseconds(600), "\(elapsed)")
    }

    @Test func everydayNamesFindTheRightFood() throws {
        let candidates = try importedFoods().map {
            SearchCandidate(id: $0.slug, kind: .food, name: $0.name, secondary: $0.detail + " " + $0.brand)
        }
        for (query, expected) in [("basmati", "rice"), ("lentils", "lentil"), ("greek yoghurt", "yog"), ("hummus", "hummus"), ("chapati", "chapati")] {
            let first = FoodSearch.rank(query: query, in: candidates).first
            #expect(first?.name.lowercased().contains(expected) == true || first?.secondary.lowercased().contains(expected) == true,
                    "\(query) → \(first?.name ?? "nothing")")
        }
    }
}
