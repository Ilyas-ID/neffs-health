import Foundation
import Observation
import SwiftData

/// Where the log sheet can go next.
enum LogRoute: Hashable {
    case food(Food, source: LogSource, grams: Double?)
    case meal(Meal, servings: Double)
    case quickAdd(QuickAddDraft?)
    case barcode
    case newFood(FoodDraft)
}

/// What has been added since the sheet opened: drives the summary bar and the Undo toast.
@Observable
final class LogSession {
    struct Entry: Identifiable {
        let id = UUID()
        let log: FoodLog
        let planned: PlannedMeal?
        let kcal: Double
        /// What to put back when this entry is undone, so recents and rankings are not polluted.
        let undo: UndoState
    }

    /// The bookkeeping fields that logging changes on the thing that was logged.
    struct UndoState {
        var mealTimesLogged: Int?
        var mealLastLoggedAt: Date??
        var foodLastUsedAt: Date??
        var meal: Meal?
        var food: Food?
    }

    struct Toast: Identifiable, Equatable {
        let id: UUID
        let message: String
    }

    private(set) var entries: [Entry] = []
    private(set) var toast: Toast?

    var itemCount: Int { entries.count }
    var kcal: Double { entries.reduce(0) { $0 + $1.kcal } }

    func record(_ log: FoodLog, message: String, planned: PlannedMeal? = nil, undo: UndoState = UndoState()) {
        let entry = Entry(log: log, planned: planned, kcal: log.kcal, undo: undo)
        entries.append(entry)
        toast = Toast(id: entry.id, message: message)
    }

    func dismissToast() { toast = nil }

    /// Removes the entry the toast is about and puts back what logging touched.
    func undoLast(in context: ModelContext) {
        guard let toast, let index = entries.firstIndex(where: { $0.id == toast.id }) else { return }
        let entry = entries.remove(at: index)
        self.toast = nil
        if let planned = entry.planned {
            context.unmarkEaten(planned)
        } else {
            context.delete(entry.log)
        }
        if let meal = entry.undo.meal {
            if let count = entry.undo.mealTimesLogged { meal.timesLogged = count }
            if let last = entry.undo.mealLastLoggedAt { meal.lastLoggedAt = last }
        }
        if let food = entry.undo.food, let last = entry.undo.foodLastUsedAt { food.lastUsedAt = last }
        context.saveQuietly()
    }
}
