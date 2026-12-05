import Foundation
import ImageIO
import SwiftData
import UIKit
import UniformTypeIdentifiers

/// A meal being created or edited. The editor works on this value and only touches the database
/// when it is saved, so cancelling never leaves a half-made meal behind and never needs undoing.
struct MealDraft: Equatable {
    struct Ingredient: Identifiable, Equatable {
        let id = UUID()
        var food: Food
        var grams: Double
        var note = ""

        var nutrition: Nutrition { food.nutrition(forGrams: grams) }
    }

    struct Step: Identifiable, Equatable {
        let id = UUID()
        var text = ""
    }

    var name = ""
    var subtitle = ""
    var slots: [MealSlot] = [.lunch]
    var prepMinutes = 0
    var photo: Data?
    var ingredients: [Ingredient] = []
    var steps: [Step] = []
    // Carried through from the meal a draft was made from. `keptTags` drops the tags an edit may have
    // made untrue when it is saved.
    var imageName: String?
    var tags: [String] = []
    var cuisine = ""
    /// The foods in the meal the draft was made from, used to judge which tags still hold.
    private(set) var sourceFoodSlugs: Set<String> = []

    init() {}

    /// A draft holding everything in an existing meal, either to edit that meal or to save as a
    /// custom copy of it.
    init(meal: Meal) {
        name = meal.name
        subtitle = meal.subtitle
        slots = meal.slots.isEmpty ? [.lunch] : meal.slots
        prepMinutes = meal.prepMinutes
        photo = meal.photo
        ingredients = meal.sortedIngredients.compactMap { ingredient in
            ingredient.food.map { Ingredient(food: $0, grams: ingredient.grams, note: ingredient.note) }
        }
        steps = meal.method.map { Step(text: $0) }
        imageName = meal.imageName
        tags = meal.tags
        cuisine = meal.cuisine
        sourceFoodSlugs = Set(ingredients.map(\.food.slug))
    }

    /// Stored tags that still hold after the edit. High protein and quick are never stored, because
    /// they are worked out when shown. Tags that depend on the ingredients are dropped when the
    /// ingredients change in a way that could make them untrue: a missing chip is harmless, a wrong
    /// "Vegetarian" is not.
    var keptTags: [String] {
        let foods = Set(ingredients.map(\.food.slug))
        let nothingAdded = foods.isSubset(of: sourceFoodSlugs)
        let sameFoods = foods == sourceFoodSlugs
        return tags.filter { tag in
            if MealLibrary.derivedTags.contains(tag) { return false }
            switch tag {
            case "vegetarian", "vegan": return nothingAdded
            case "fish", "highFibre": return sameFoods
            default: return true
            }
        }
    }

    /// Totals for one serving.
    var nutrition: Nutrition { ingredients.map(\.nutrition).total() }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var canSave: Bool { !trimmedName.isEmpty && !ingredients.isEmpty }

    /// Adds or removes a slot, never leaving the meal with none.
    mutating func toggle(_ slot: MealSlot) {
        if slots.contains(slot) {
            guard slots.count > 1 else { return }
            slots.removeAll { $0 == slot }
        } else {
            // The slot the meal was first given stays its usual one; added slots follow it.
            slots.append(slot)
        }
    }

    /// Writes the draft to the database: into `existing` when editing, otherwise as a new custom meal.
    @discardableResult
    func save(in context: ModelContext, updating existing: Meal? = nil) -> Meal {
        let meal: Meal
        if let existing {
            meal = existing
            for ingredient in meal.ingredients { context.delete(ingredient) }
            meal.ingredients = []
        } else {
            meal = Meal(name: trimmedName, isCustom: true)
            context.insert(meal)
        }
        meal.name = trimmedName
        meal.subtitle = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        meal.slots = slots.isEmpty ? [.lunch] : slots
        meal.prepMinutes = prepMinutes
        meal.photo = photo
        meal.imageName = imageName
        meal.tags = keptTags
        meal.cuisine = cuisine
        meal.method = steps
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for (index, ingredient) in ingredients.enumerated() {
            // An online food is unsaved until a meal uses it.
            if ingredient.food.modelContext == nil { context.insert(ingredient.food) }
            let item = MealIngredient(food: ingredient.food, grams: max(0, ingredient.grams),
                                      note: ingredient.note, order: index)
            context.insert(item)
            item.meal = meal
        }
        meal.recalculate()
        context.saveQuietly()
        return meal
    }
}

/// Prepares a chosen photo for storing with a meal.
nonisolated extension MealPhoto {
    /// A JPEG no larger than `maxPixel` on its longest side, upright whatever the original's
    /// orientation flag said. Returns `nil` when the data is not an image.
    static func downscaledJPEG(from data: Data, maxPixel: Int = 1600, quality: Double = 0.82) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // ImageIO decodes straight to the target size, so a 48-megapixel photo never has to be held
        // in memory at full size.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
