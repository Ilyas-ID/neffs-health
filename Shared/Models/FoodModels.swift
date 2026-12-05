import Foundation
import SwiftData

/// A single food or ingredient with nutrition per 100 g.
@Model
final class Food {
    #Unique<Food>([\.slug])

    var slug: String
    var name: String
    /// Short qualifier such as "skinless, raw" or "cooked".
    var detail: String
    var brand: String
    var categoryRaw: String
    var kcal100: Double
    var protein100: Double
    var carbs100: Double
    var fat100: Double
    var fibre100: Double
    var sugars100: Double
    var satFat100: Double
    var salt100: Double
    var portions: [FoodPortion]
    /// True for meat and other foods that need halal certification to be suitable.
    var needsHalalCertified: Bool
    var barcode: String?
    var isCustom: Bool
    var isFavourite: Bool
    var isArchived: Bool
    var createdAt: Date
    var lastUsedAt: Date?

    init(
        slug: String = UUID().uuidString,
        name: String,
        detail: String = "",
        brand: String = "",
        category: FoodCategory = .other,
        per100g: Nutrition,
        portions: [FoodPortion] = [],
        needsHalalCertified: Bool = false,
        barcode: String? = nil,
        isCustom: Bool = true
    ) {
        self.slug = slug
        self.name = name
        self.detail = detail
        self.brand = brand
        self.categoryRaw = category.rawValue
        self.kcal100 = per100g.kcal
        self.protein100 = per100g.protein
        self.carbs100 = per100g.carbs
        self.fat100 = per100g.fat
        self.fibre100 = per100g.fibre
        self.sugars100 = per100g.sugars
        self.satFat100 = per100g.satFat
        self.salt100 = per100g.salt
        self.portions = portions
        self.needsHalalCertified = needsHalalCertified
        self.barcode = barcode
        self.isCustom = isCustom
        self.isFavourite = false
        self.isArchived = false
        self.createdAt = .now
    }

    var category: FoodCategory {
        get { FoodCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }

    var per100g: Nutrition {
        get {
            Nutrition(kcal: kcal100, protein: protein100, carbs: carbs100, fat: fat100,
                      fibre: fibre100, sugars: sugars100, satFat: satFat100, salt: salt100)
        }
        set {
            kcal100 = newValue.kcal; protein100 = newValue.protein; carbs100 = newValue.carbs
            fat100 = newValue.fat; fibre100 = newValue.fibre; sugars100 = newValue.sugars
            satFat100 = newValue.satFat; salt100 = newValue.salt
        }
    }

    func nutrition(forGrams grams: Double) -> Nutrition { per100g.scaled(by: grams / 100) }

    /// Name with its qualifier, e.g. "Chicken breast, skinless, raw".
    var fullName: String { detail.isEmpty ? name : "\(name), \(detail)" }
}

/// A meal idea or recipe: a named set of ingredients for one serving.
@Model
final class Meal {
    #Unique<Meal>([\.slug])

    var slug: String
    var name: String
    var subtitle: String
    /// Raw `MealSlot` values this meal suits; the first is its usual slot.
    var slotsRaw: [String]
    var tags: [String]
    var cuisine: String
    var prepMinutes: Int
    @Relationship(deleteRule: .cascade, inverse: \MealIngredient.meal)
    var ingredients: [MealIngredient]
    var method: [String]
    /// Name of a bundled image in the asset catalogue, when there is one.
    var imageName: String?
    /// A photo the user took or chose for their own meal.
    @Attribute(.externalStorage) var photo: Data?
    var isCustom: Bool
    var isFavourite: Bool
    var isArchived: Bool
    // Totals for one serving, kept in step with the ingredients by `recalculate()`.
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fibre: Double
    var sugars: Double
    var satFat: Double
    var salt: Double
    var createdAt: Date
    var lastLoggedAt: Date?
    var timesLogged: Int

    init(
        slug: String = UUID().uuidString,
        name: String,
        subtitle: String = "",
        slots: [MealSlot] = [.lunch],
        tags: [String] = [],
        cuisine: String = "",
        prepMinutes: Int = 0,
        method: [String] = [],
        imageName: String? = nil,
        isCustom: Bool = true
    ) {
        self.slug = slug
        self.name = name
        self.subtitle = subtitle
        self.slotsRaw = slots.map(\.rawValue)
        self.tags = tags
        self.cuisine = cuisine
        self.prepMinutes = prepMinutes
        self.ingredients = []
        self.method = method
        self.imageName = imageName
        self.isCustom = isCustom
        self.isFavourite = false
        self.isArchived = false
        self.kcal = 0; self.protein = 0; self.carbs = 0; self.fat = 0
        self.fibre = 0; self.sugars = 0; self.satFat = 0; self.salt = 0
        self.createdAt = .now
        self.timesLogged = 0
    }

    var slots: [MealSlot] {
        get { slotsRaw.compactMap(MealSlot.init(rawValue:)) }
        set { slotsRaw = newValue.map(\.rawValue) }
    }

    var primarySlot: MealSlot { slots.first ?? .lunch }

    var nutrition: Nutrition {
        get {
            Nutrition(kcal: kcal, protein: protein, carbs: carbs, fat: fat,
                      fibre: fibre, sugars: sugars, satFat: satFat, salt: salt)
        }
        set {
            kcal = newValue.kcal; protein = newValue.protein; carbs = newValue.carbs
            fat = newValue.fat; fibre = newValue.fibre; sugars = newValue.sugars
            satFat = newValue.satFat; salt = newValue.salt
        }
    }

    var sortedIngredients: [MealIngredient] { ingredients.sorted { $0.order < $1.order } }

    var needsHalalCertified: Bool { ingredients.contains { $0.food?.needsHalalCertified == true } }

    /// Recomputes the per-serving totals from the ingredients. Call after editing them.
    func recalculate() {
        nutrition = ingredients.map(\.nutrition).total()
    }
}

@Model
final class MealIngredient {
    var meal: Meal?
    var food: Food?
    var grams: Double
    var note: String
    var order: Int

    init(food: Food, grams: Double, note: String = "", order: Int = 0) {
        self.food = food
        self.grams = grams
        self.note = note
        self.order = order
    }

    var nutrition: Nutrition { food?.nutrition(forGrams: grams) ?? .zero }
    var name: String { food?.name ?? "Ingredient" }
}

/// Where a logged entry came from.
nonisolated enum LogSource: String, Codable, Sendable {
    case meal, food, quickAdd, photoAI, textAI, barcode
}

/// Something that was actually eaten on a given day. Nutrition is stored as a snapshot so that
/// later edits to a meal or food never rewrite history.
@Model
final class FoodLog {
    #Index<FoodLog>([\.day])

    var id: UUID
    /// Start of the day the entry counts towards.
    var day: Date
    var loggedAt: Date
    var slotRaw: String
    var title: String
    var servings: Double
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fibre: Double
    var sugars: Double
    var satFat: Double
    var salt: Double
    var sourceRaw: String
    var note: String
    /// Bundled image of the meal this was logged from, kept for display.
    var imageName: String?
    @Attribute(.externalStorage) var photo: Data?
    var meal: Meal?
    @Relationship(deleteRule: .cascade, inverse: \FoodLogItem.log)
    var items: [FoodLogItem]

    init(
        day: Date = Date.now.dayStart,
        slot: MealSlot,
        title: String,
        nutrition: Nutrition,
        servings: Double = 1,
        source: LogSource,
        note: String = "",
        imageName: String? = nil,
        photo: Data? = nil,
        meal: Meal? = nil
    ) {
        self.id = UUID()
        self.day = day.dayStart
        self.loggedAt = .now
        self.slotRaw = slot.rawValue
        self.title = title
        self.servings = servings
        self.kcal = nutrition.kcal
        self.protein = nutrition.protein
        self.carbs = nutrition.carbs
        self.fat = nutrition.fat
        self.fibre = nutrition.fibre
        self.sugars = nutrition.sugars
        self.satFat = nutrition.satFat
        self.salt = nutrition.salt
        self.sourceRaw = source.rawValue
        self.note = note
        self.imageName = imageName
        self.photo = photo
        self.meal = meal
        self.items = []
    }

    var slot: MealSlot {
        get { MealSlot(rawValue: slotRaw) ?? .snack }
        set { slotRaw = newValue.rawValue }
    }

    var source: LogSource { LogSource(rawValue: sourceRaw) ?? .quickAdd }

    var nutrition: Nutrition {
        get {
            Nutrition(kcal: kcal, protein: protein, carbs: carbs, fat: fat,
                      fibre: fibre, sugars: sugars, satFat: satFat, salt: salt)
        }
        set {
            kcal = newValue.kcal; protein = newValue.protein; carbs = newValue.carbs
            fat = newValue.fat; fibre = newValue.fibre; sugars = newValue.sugars
            satFat = newValue.satFat; salt = newValue.salt
        }
    }

    var sortedItems: [FoodLogItem] { items.sorted { $0.order < $1.order } }

    /// Recomputes the entry total from its items. Call after editing items.
    func recalculateFromItems() {
        guard !items.isEmpty else { return }
        nutrition = items.map(\.nutrition).total()
    }
}

/// One component of a logged entry, e.g. the rice in a chicken and rice bowl.
@Model
final class FoodLogItem {
    var log: FoodLog?
    var food: Food?
    var name: String
    var grams: Double
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fibre: Double
    var sugars: Double
    var satFat: Double
    var salt: Double
    var order: Int

    init(name: String, grams: Double, nutrition: Nutrition, food: Food? = nil, order: Int = 0) {
        self.name = name
        self.grams = grams
        self.kcal = nutrition.kcal
        self.protein = nutrition.protein
        self.carbs = nutrition.carbs
        self.fat = nutrition.fat
        self.fibre = nutrition.fibre
        self.sugars = nutrition.sugars
        self.satFat = nutrition.satFat
        self.salt = nutrition.salt
        self.food = food
        self.order = order
    }

    var nutrition: Nutrition {
        get {
            Nutrition(kcal: kcal, protein: protein, carbs: carbs, fat: fat,
                      fibre: fibre, sugars: sugars, satFat: satFat, salt: salt)
        }
        set {
            kcal = newValue.kcal; protein = newValue.protein; carbs = newValue.carbs
            fat = newValue.fat; fibre = newValue.fibre; sugars = newValue.sugars
            satFat = newValue.satFat; salt = newValue.salt
        }
    }

    /// Changes the amount, scaling the nutrition with it.
    func setGrams(_ newGrams: Double) {
        guard grams > 0, newGrams >= 0 else { return }
        nutrition = nutrition.scaled(by: newGrams / grams)
        grams = newGrams
    }
}

/// A meal pencilled in for a day and slot. Marking it eaten creates a `FoodLog`.
@Model
final class PlannedMeal {
    #Index<PlannedMeal>([\.day])

    var day: Date
    var slotRaw: String
    var meal: Meal?
    var servings: Double
    var order: Int
    /// The log entry created when this was marked as eaten.
    var log: FoodLog?

    init(day: Date, slot: MealSlot, meal: Meal, servings: Double = 1, order: Int = 0) {
        self.day = day.dayStart
        self.slotRaw = slot.rawValue
        self.meal = meal
        self.servings = servings
        self.order = order
    }

    var slot: MealSlot {
        get { MealSlot(rawValue: slotRaw) ?? .snack }
        set { slotRaw = newValue.rawValue }
    }

    var isEaten: Bool { log != nil }
    var nutrition: Nutrition { (meal?.nutrition ?? .zero).scaled(by: servings) }
}
