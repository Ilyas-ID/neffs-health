import Foundation
import Observation
import SwiftData

/// Where the log sheet can go next.
///
/// Equality and hashing use object identity for models: a SwiftData model's hash changes when it is
/// first saved, and online results are pushed unsaved then saved from the heart button, which would
/// otherwise change the route's identity while it is on the NavigationStack.
enum LogRoute: Hashable {
    case food(Food, source: LogSource, grams: Double?)
    case meal(Meal, servings: Double)
    case quickAdd(QuickAddDraft?)
    case barcode
    case newFood(FoodDraft)

    static func == (a: LogRoute, b: LogRoute) -> Bool {
        switch (a, b) {
        case let (.food(f1, s1, g1), .food(f2, s2, g2)): f1 === f2 && s1 == s2 && g1 == g2
        case let (.meal(m1, s1), .meal(m2, s2)): m1 === m2 && s1 == s2
        case let (.quickAdd(d1), .quickAdd(d2)): d1 == d2
        case (.barcode, .barcode): true
        case let (.newFood(d1), .newFood(d2)): d1 == d2
        default: false
        }
    }

    func hash(into h: inout Hasher) {
        switch self {
        case let .food(f, s, g): h.combine(0); h.combine(ObjectIdentifier(f)); h.combine(s); h.combine(g)
        case let .meal(m, s): h.combine(1); h.combine(ObjectIdentifier(m)); h.combine(s)
        case let .quickAdd(d): h.combine(2); h.combine(d)
        case .barcode: h.combine(3)
        case let .newFood(d): h.combine(4); h.combine(d)
        }
    }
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

    /// The slots this session's entries went into, in day order, so the summary still says where things
    /// went after the slot is switched.
    var slots: [MealSlot] {
        let used = Set(entries.map(\.log.slot))
        return MealSlot.allCases.filter(used.contains)
    }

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
            // Through deleteLog so a plan that was logged as this entry goes back to planned.
            context.deleteLog(entry.log)
        }
        if let meal = entry.undo.meal {
            if let count = entry.undo.mealTimesLogged { meal.timesLogged = count }
            if let last = entry.undo.mealLastLoggedAt { meal.lastLoggedAt = last }
        }
        if let food = entry.undo.food, let last = entry.undo.foodLastUsedAt { food.lastUsedAt = last }
        context.saveQuietly()
    }
}
