import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@MainActor
@Suite struct RecipeMealsTests {
    private let container = AppStore.makeContainer(inMemory: true)

    private struct SeedRecipe: Decodable {
        struct Ingredient: Decodable { var foodId: String }
        var id: String
        var ingredients: [Ingredient]
    }

    private func meals() throws -> [Meal] {
        let context = container.mainContext
        if try context.fetchCount(FetchDescriptor<Meal>()) == 0 {
            SeedImporter.importIfNeeded(into: context, force: true)
        }
        return try context.fetch(FetchDescriptor<Meal>())
    }

    @Test func homeRecipesLoadWithEveryIngredient() throws {
        let url = try #require(Bundle.main.url(forResource: "meals-recipes", withExtension: "json"))
        let seeds = try JSONDecoder().decode([SeedRecipe].self, from: Data(contentsOf: url))
        #expect(seeds.count > 80)
        let bySlug = Dictionary(try meals().map { ($0.slug, $0) }, uniquingKeysWith: { first, _ in first })
        for seed in seeds {
            let meal = try #require(bySlug[seed.id], "\(seed.id)")
            #expect(meal.ingredients.count == seed.ingredients.count, "\(meal.name) lost an ingredient")
            #expect(meal.method.first?.hasPrefix("Serves") == true, "\(meal.name)")
            #expect(meal.method.count >= 4, "\(meal.name)")
            #expect(meal.tags.contains("classic"))
            #expect((100...1200).contains(meal.nutrition.kcal), "\(meal.name): \(meal.nutrition.kcal) kcal a serving")
        }
    }

    @Test func classicsFilterShowsTheHomeVersions() throws {
        let all = try meals()
        let classics = all.filter { MealFilter.classics.includes($0) }
        let names = Set(classics.map(\.name))
        for name in ["Butter chicken", "Chicken tikka masala", "Tiramisu", "Margherita pizza", "Lamb kofta"] {
            #expect(names.contains(name), "\(name)")
        }
        // The original library is not swept into it.
        #expect(!names.contains("Porridge with yoghurt & berries"))
        #expect(MealTag.title(for: "classic") == "Classic")
    }

    @Test func recipesStayHalal() throws {
        let banned = ["pork", "bacon", "ham", "lard", "wine", "beer", "rum", "brandy", "marsala", "liqueur"]
        for meal in try meals() where meal.slug.hasPrefix("recipe-") {
            let text = ([meal.name, meal.subtitle] + meal.method + meal.ingredients.map(\.note)).joined(separator: " ")
                .replacingOccurrences(of: #"\b(no|without)\s+\w+"#, with: "", options: [.regularExpression, .caseInsensitive])
            let words = Set(FoodSearch.words(text))
            for word in banned { #expect(!words.contains(word), "\(meal.name) mentions \(word)") }
        }
    }
}
