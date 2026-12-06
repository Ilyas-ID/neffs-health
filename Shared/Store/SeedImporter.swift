import Foundation
import SwiftData

/// Loads the bundled foods, meals, exercises and routines into the database.
///
/// Runs on first launch and again whenever `seedVersion` is raised. Built-in records are matched by
/// slug and refreshed in place; anything the user created, favourited or logged is left alone.
enum SeedImporter {
    /// Raise this when the bundled JSON changes so existing installs pick up the new data.
    static let seedVersion = 5
    private static let versionKey = "seedVersion"

    static func importIfNeeded(into context: ModelContext, bundle: Bundle = .main, force: Bool = false) {
        let defaults = AppStore.defaults
        guard force || defaults.integer(forKey: versionKey) < seedVersion else { return }
        do {
            let foods = try importFoods(into: context, bundle: bundle)
            try importMeals(into: context, bundle: bundle, foods: foods)
            let exercises = try importExercises(into: context, bundle: bundle)
            try importRoutines(into: context, bundle: bundle, exercises: exercises)
            try context.save()
            defaults.set(seedVersion, forKey: versionKey)
        } catch {
            print("Seed import failed: \(error)")
        }
    }

    // MARK: - JSON shapes

    private struct SeedFood: Decodable {
        var id: String
        var name: String
        var detail: String?
        /// The restaurant chain, for menu items.
        var brand: String?
        var category: String?
        var per100g: SeedNutrition
        var portions: [FoodPortion]?
        var halal: String?
        /// Bundled foods this one takes the place of, such as a composition-table dish that a typical
        /// dish with portions now covers. They are hidden, never deleted, so past logs keep their food.
        var replaces: [String]?
    }

    private struct SeedNutrition: Decodable {
        var kcal: Double
        var protein: Double
        var carbs: Double
        var fat: Double
        var fibre: Double?
        var sugars: Double?
        var satFat: Double?
        var salt: Double?

        var nutrition: Nutrition {
            Nutrition(kcal: kcal, protein: protein, carbs: carbs, fat: fat, fibre: fibre ?? 0,
                      sugars: sugars ?? 0, satFat: satFat ?? 0, salt: salt ?? 0)
        }
    }

    private struct SeedMeal: Decodable {
        struct Ingredient: Decodable {
            var foodId: String
            var grams: Double
            var note: String?
        }
        var id: String
        var name: String
        var subtitle: String?
        var slots: [String]
        var tags: [String]?
        var cuisine: String?
        var prepMinutes: Int?
        var ingredients: [Ingredient]
        var method: [String]?
    }

    private struct SeedExercise: Decodable {
        var id: String
        var name: String
        var equipment: String?
        var primary: String?
        var secondary: [String]?
        var kind: String?
        var isCompound: Bool?
    }

    private struct SeedRoutine: Decodable {
        struct Item: Decodable {
            var exerciseId: String
            var sets: Int?
            var repRange: String?
        }
        var id: String
        var name: String
        var summary: String?
        var exercises: [Item]
    }

    /// Indexes records by slug. Slugs should be unique, but a store must never crash at launch if two records
    /// ever share one (an interrupted import, or data restored from elsewhere): the first one wins.
    private static func bySlugKeepingFirst<Record: SlugIdentified>(_ records: [Record]) -> [String: Record] {
        Dictionary(records.map { ($0.slug, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private static func load<T: Decodable>(_ name: String, bundle: Bundle) throws -> [T] {
        guard let url = bundle.url(forResource: name, withExtension: "json") else { return [] }
        return try JSONDecoder().decode([T].self, from: Data(contentsOf: url))
    }

    // MARK: - Import

    private static func importFoods(into context: ModelContext, bundle: Bundle) throws -> [String: Food] {
        // The hand-checked everyday foods first, then the wider UK composition tables
        // (McCance and Widdowson's CoFID 2021), the typical takeaway and homemade dishes, and the
        // restaurant chains' published menus; see docs/food-data.md. A missing file loads as empty.
        let curated: [SeedFood] = try load("foods", bundle: bundle)
        let composition: [SeedFood] = try load("foods-uk", bundle: bundle)
        let dishes: [SeedFood] = try load("foods-dishes", bundle: bundle)
        let restaurants: [SeedFood] = try load("foods-restaurants", bundle: bundle)
        let seeds = curated + composition + dishes + restaurants
        var bySlug = bySlugKeepingFirst(try context.fetch(FetchDescriptor<Food>()))
        for seed in seeds {
            let category = FoodCategory(rawValue: seed.category ?? "") ?? .other
            if let food = bySlug[seed.id] {
                guard !food.isCustom else { continue }
                food.name = seed.name
                food.detail = seed.detail ?? ""
                food.brand = seed.brand ?? ""
                food.category = category
                food.per100g = seed.per100g.nutrition
                food.portions = seed.portions ?? []
                food.needsHalalCertified = seed.halal == "needsCertified"
            } else {
                let food = Food(slug: seed.id, name: seed.name, detail: seed.detail ?? "", brand: seed.brand ?? "",
                                category: category, per100g: seed.per100g.nutrition, portions: seed.portions ?? [],
                                needsHalalCertified: seed.halal == "needsCertified", isCustom: false)
                context.insert(food)
                bySlug[seed.id] = food
            }
        }
        // Hidden only once the food that covers it is in place; a favourite stays where the user put it.
        for seed in seeds where bySlug[seed.id] != nil {
            for slug in seed.replaces ?? [] {
                guard let old = bySlug[slug], !old.isCustom, !old.isFavourite else { continue }
                old.isArchived = true
            }
        }
        return bySlug
    }

    private static func importMeals(into context: ModelContext, bundle: Bundle, foods: [String: Food]) throws {
        // meals-recipes.json: home recipes for typical dishes (tools/build_recipe_meals.py), one serving each.
        let seeds: [SeedMeal] = try load("meals", bundle: bundle) + load("meals-recipes", bundle: bundle)
        let existing = bySlugKeepingFirst(try context.fetch(FetchDescriptor<Meal>()))
        for seed in seeds {
            let meal: Meal
            if let found = existing[seed.id] {
                guard !found.isCustom else { continue }
                meal = found
                for ingredient in meal.ingredients { context.delete(ingredient) }
                meal.ingredients = []
            } else {
                meal = Meal(slug: seed.id, name: seed.name, isCustom: false)
                context.insert(meal)
            }
            meal.name = seed.name
            meal.subtitle = seed.subtitle ?? ""
            meal.slots = seed.slots.compactMap(MealSlot.init(rawValue:))
            meal.tags = seed.tags ?? []
            meal.cuisine = seed.cuisine ?? ""
            meal.prepMinutes = seed.prepMinutes ?? 0
            meal.method = seed.method ?? []
            meal.imageName = "meal-\(seed.id)"
            for (index, item) in seed.ingredients.enumerated() {
                guard let food = foods[item.foodId] else { continue }
                let ingredient = MealIngredient(food: food, grams: item.grams, note: item.note ?? "", order: index)
                context.insert(ingredient)
                ingredient.meal = meal
            }
            meal.recalculate()
        }
    }

    private static func importExercises(into context: ModelContext, bundle: Bundle) throws -> [String: Exercise] {
        let seeds: [SeedExercise] = try load("exercises", bundle: bundle)
        var bySlug = bySlugKeepingFirst(try context.fetch(FetchDescriptor<Exercise>()))
        for seed in seeds {
            let primary = MuscleGroup(rawValue: seed.primary ?? "") ?? .fullBody
            let secondary = (seed.secondary ?? []).compactMap(MuscleGroup.init(rawValue:))
            let kind = ExerciseKind(rawValue: seed.kind ?? "") ?? .weightReps
            if let exercise = bySlug[seed.id] {
                guard !exercise.isCustom else { continue }
                exercise.name = seed.name
                exercise.equipment = seed.equipment ?? "other"
                exercise.primaryRaw = primary.rawValue
                exercise.secondaryRaw = secondary.map(\.rawValue)
                exercise.kindRaw = kind.rawValue
                exercise.isCompound = seed.isCompound ?? false
            } else {
                let exercise = Exercise(slug: seed.id, name: seed.name, equipment: seed.equipment ?? "other",
                                        primary: primary, secondary: secondary, kind: kind,
                                        isCompound: seed.isCompound ?? false, isCustom: false)
                context.insert(exercise)
                bySlug[seed.id] = exercise
            }
        }
        return bySlug
    }

    private static func importRoutines(into context: ModelContext, bundle: Bundle, exercises: [String: Exercise]) throws {
        let seeds: [SeedRoutine] = try load("routines", bundle: bundle)
        let existing = bySlugKeepingFirst(try context.fetch(FetchDescriptor<Routine>()))
        for (index, seed) in seeds.enumerated() {
            // Routines are only added once; after that they belong to the user to edit.
            guard existing[seed.id] == nil else { continue }
            let routine = Routine(slug: seed.id, name: seed.name, summary: seed.summary ?? "", order: index, isCustom: false)
            context.insert(routine)
            for (position, item) in seed.exercises.enumerated() {
                guard let exercise = exercises[item.exerciseId] else { continue }
                let entry = RoutineItem(exercise: exercise, sets: item.sets ?? 3, repRange: item.repRange ?? "8-12", order: position)
                context.insert(entry)
                entry.routine = routine
            }
        }
    }
}

/// The bundled records the importer matches by slug.
protocol SlugIdentified { var slug: String { get } }
extension Food: SlugIdentified {}
extension Meal: SlugIdentified {}
extension Exercise: SlugIdentified {}
extension Routine: SlugIdentified {}
