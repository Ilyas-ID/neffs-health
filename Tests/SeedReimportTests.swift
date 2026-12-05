import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

/// Raising `SeedImporter.seedVersion` re-imports the bundled data over a store the user has been using for months.
@MainActor
struct SeedReimportTests {
    // Held for the whole test: models are destroyed when their container is released.
    private let container = AppStore.makeContainer(inMemory: true)

    @Test func reimportKeepsWhatTheUserMadeAndSurvivesADuplicatedSlug() throws {
        let context = container.mainContext
        SeedImporter.importIfNeeded(into: context, force: true)

        let builtIn = try #require(try context.fetch(FetchDescriptor<Food>()).first { !$0.isCustom })
        builtIn.isFavourite = true
        let oats = Nutrition(kcal: 150, protein: 6, carbs: 22, fat: 4)
        context.insert(Food(name: "Overnight oats", per100g: oats))
        context.insert(Food(name: "Overnight oats", per100g: oats))
        let meal = Meal(name: "My chicken wrap")
        context.insert(meal)
        let exercise = Exercise(name: "Landmine press")
        context.insert(exercise)
        // A second record carrying a built-in slug, as an interrupted import could leave behind.
        context.insert(Food(slug: builtIn.slug, name: builtIn.name, per100g: builtIn.per100g, isCustom: false))
        try context.save()
        let foodCount = try context.fetchCount(FetchDescriptor<Food>())
        let mealCount = try context.fetchCount(FetchDescriptor<Meal>())
        let exerciseCount = try context.fetchCount(FetchDescriptor<Exercise>())

        SeedImporter.importIfNeeded(into: context, force: true)

        #expect(try context.fetchCount(FetchDescriptor<Food>()) == foodCount)
        #expect(try context.fetchCount(FetchDescriptor<Meal>()) == mealCount)
        #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == exerciseCount)
        let foods = try context.fetch(FetchDescriptor<Food>())
        #expect(foods.count { $0.name == "Overnight oats" && $0.isCustom } == 2)
        #expect(builtIn.isFavourite)
        #expect(meal.name == "My chicken wrap" && meal.isCustom)
        #expect(exercise.name == "Landmine press" && exercise.isCustom)
    }
}
