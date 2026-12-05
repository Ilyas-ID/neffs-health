import Foundation
import SwiftData

extension MealEstimate {
    @MainActor func log(in context: ModelContext, slot: MealSlot, day: Date, photo: Data?) throws {
        let entry = context.quickAdd(title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                     nutrition: totals, slot: slot, day: day,
                                     source: photo == nil ? .textAI : .photoAI, photo: photo)
        entry.note = (["Estimate · \(confidence.rawValue) confidence"] + notes).joined(separator: "\n")
        for (index, component) in items.enumerated() {
            let item = FoodLogItem(name: component.name, grams: component.grams, nutrition: component.nutrition, order: index)
            context.insert(item)
            item.log = entry
        }
        do {
            try context.save()
        } catch {
            // quickAdd saves the parent immediately. Remove it if its item snapshot could not be saved.
            context.delete(entry)
            context.saveQuietly()
            throw error
        }
    }
}
