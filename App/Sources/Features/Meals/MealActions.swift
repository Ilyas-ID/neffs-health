import Foundation
import SwiftData

/// Meal-library and plan actions used by the Meals screens. They live here rather than in the views
/// so the rules (what a copy keeps, when a delete becomes an archive) can be tested.
extension ModelContext {
    /// Every meal that has not been archived.
    func activeMeals() -> [Meal] {
        let descriptor = FetchDescriptor<Meal>(predicate: #Predicate { !$0.isArchived })
        return (try? fetch(descriptor)) ?? []
    }

    // MARK: - Library

    /// Makes an editable copy of a meal with its own identity. The original is not touched, so a
    /// bundled meal stays as it shipped.
    @discardableResult
    func customCopy(of meal: Meal, named name: String? = nil) -> Meal {
        // A new slug matters: slugs are unique, and reusing one would overwrite the original.
        let copy = Meal(
            name: name ?? meal.name,
            subtitle: meal.subtitle,
            slots: meal.slots,
            tags: meal.tags,
            cuisine: meal.cuisine,
            prepMinutes: meal.prepMinutes,
            method: meal.method,
            imageName: meal.imageName,
            isCustom: true
        )
        copy.photo = meal.photo
        insert(copy)
        for ingredient in meal.sortedIngredients {
            guard let food = ingredient.food else { continue }
            let item = MealIngredient(food: food, grams: ingredient.grams, note: ingredient.note, order: ingredient.order)
            insert(item)
            item.meal = copy
        }
        copy.recalculate()
        saveQuietly()
        return copy
    }

    /// Removes a meal from the library. A meal that has been logged or planned is archived instead,
    /// so the history that points at it stays intact; one that was never used is deleted outright.
    /// - Returns: `true` when the meal was archived rather than deleted.
    @discardableResult
    func removeMeal(_ meal: Meal) -> Bool {
        let id = meal.persistentModelID
        let plans = plans(of: meal)
        let wasLogged = meal.timesLogged > 0
            || ((try? fetch(FetchDescriptor<FoodLog>())) ?? []).contains { $0.meal?.persistentModelID == id }
        // Plans that were never eaten are not history; a removed meal should not linger in them.
        for plan in plans where isUneaten(plan) { delete(plan) }
        let archive = wasLogged || !plans.isEmpty
        if archive {
            meal.isArchived = true
            meal.isFavourite = false
        } else {
            delete(meal)
        }
        saveQuietly()
        return archive
    }

    // MARK: - Plan

    /// Swaps the meal in a planned entry, keeping its day, slot and servings.
    func replace(_ planned: PlannedMeal, with meal: Meal) {
        planned.meal = meal
        saveQuietly()
    }

    /// Marks a planned meal as eaten. A planned entry can be left pointing at a log that has since
    /// been deleted or moved to another day; that link is cleared first so the tap still logs.
    @discardableResult
    func logPlanned(_ planned: PlannedMeal) -> FoodLog? {
        if let stale = planned.log {
            let current = foodLogs(on: planned.day).contains { $0.persistentModelID == stale.persistentModelID }
            if current { return stale }
            planned.log = nil
        }
        return markEaten(planned)
    }

    /// Every planned entry that uses a meal, eaten or not.
    func plans(of meal: Meal) -> [PlannedMeal] {
        let id = meal.persistentModelID
        return ((try? fetch(FetchDescriptor<PlannedMeal>())) ?? []).filter { $0.meal?.persistentModelID == id }
    }

    /// How many planned entries removing a meal would clear: the ones not yet eaten. The delete
    /// question uses it so the plan never loses meals without warning.
    func uneatenPlanCount(of meal: Meal) -> Int {
        plans(of: meal).count { isUneaten($0) }
    }

    /// Removes everything planned for a day that has not been eaten. A plan whose log was moved to
    /// another day counts as not eaten, matching what the plan screen shows.
    func clearPlan(on day: Date) {
        for planned in plannedMeals(on: day.dayStart) where isUneaten(planned) {
            delete(planned)
        }
        saveQuietly()
    }

    /// True when a plan has no log, or its log moved to another day or was deleted. Compares
    /// persistent IDs only: PlannedMeal.log has no inverse, so it can point at a deleted entry
    /// whose fields must not be read.
    func isUneaten(_ planned: PlannedMeal) -> Bool {
        guard let log = planned.log else { return true }
        return !foodLogs(on: planned.day).contains { $0.persistentModelID == log.persistentModelID }
    }

    /// Plans the same meals for another day: everything planned for `day`, plus meals that were
    /// logged straight from the library without being planned. Meals already planned for the same
    /// slot on the target day are skipped, so copying twice does not double the day.
    /// - Returns: how many meals were added.
    @discardableResult
    func copyPlan(from day: Date, to target: Date) -> Int {
        let planned = plannedMeals(on: day)
        var entries: [(meal: Meal, slot: MealSlot, servings: Double)] = planned.compactMap { plan in
            plan.meal.map { ($0, plan.slot, plan.servings) }
        }
        let plannedLogs = Set(planned.compactMap { $0.log?.persistentModelID })
        for log in foodLogs(on: day) where !plannedLogs.contains(log.persistentModelID) {
            if let meal = log.meal { entries.append((meal, log.slot, log.servings)) }
        }
        entries.sort { MealLibrary.slotOrder($0.slot) < MealLibrary.slotOrder($1.slot) }

        var existing = plannedMeals(on: target).compactMap { plan in
            plan.meal.map { PlanKey(meal: $0.persistentModelID, slot: plan.slot) }
        }
        var added = 0
        for entry in entries where !entry.meal.isArchived {
            let key = PlanKey(meal: entry.meal.persistentModelID, slot: entry.slot)
            guard !existing.contains(key) else { continue }
            plan(meal: entry.meal, slot: entry.slot, day: target, servings: entry.servings)
            existing.append(key)
            added += 1
        }
        return added
    }

    /// Fills the empty slots of a day with meals chosen to land near the targets. Slots that already
    /// hold something, planned or eaten, are left alone.
    /// - Returns: how many meals were added.
    @discardableResult
    func suggestPlan(for day: Date) -> Int {
        var generator = SystemRandomNumberGenerator()
        return suggestPlan(for: day, using: &generator)
    }

    @discardableResult
    func suggestPlan<Generator: RandomNumberGenerator>(for day: Date, using generator: inout Generator) -> Int {
        let day = day.dayStart
        let logs = foodLogs(on: day)
        let loggedIDs = Set(logs.map(\.persistentModelID))
        // Eaten plans are already counted through their log entries.
        let open = plannedMeals(on: day).filter { plan in
            plan.log.map { !loggedIDs.contains($0.persistentModelID) } ?? true
        }
        let filled = Set(logs.map(\.slot)).union(open.map(\.slot))
        let emptySlots = MealSlot.allCases.filter { !filled.contains($0) }
        guard !emptySlots.isEmpty else { return 0 }

        let current = (logs.map(\.nutrition) + open.map(\.nutrition)).total()
        let targets = profile().targets
        let planner = MealPlanner(targetKcal: targets.kcal, targetProtein: targets.protein)

        // How close each meal already is to this day, looking at what was eaten and what is planned
        // on the days either side.
        let window = planner.freshDays
        var nearest: [PersistentIdentifier: Int] = [:]
        func note(_ meal: Meal?, on other: Date) {
            guard let meal else { return }
            let distance = abs(Calendar.current.dateComponents([.day], from: day, to: other.dayStart).day ?? window)
            nearest[meal.persistentModelID] = min(nearest[meal.persistentModelID] ?? distance, distance)
        }
        for log in foodLogs(from: day.addingDays(-window), through: day.addingDays(window)) { note(log.meal, on: log.day) }
        let lower = day.addingDays(-window), upper = day.addingDays(window)
        let nearbyPlans = (try? fetch(FetchDescriptor<PlannedMeal>(
            predicate: #Predicate { $0.day >= lower && $0.day <= upper }
        ))) ?? []
        for plan in nearbyPlans { note(plan.meal, on: plan.day) }

        let meals = activeMeals()
        let candidates = meals.map { meal in
            MealPlanner.Candidate(
                id: meal.slug,
                slots: meal.slots,
                kcal: meal.kcal,
                protein: meal.protein,
                isFavourite: meal.isFavourite,
                daysSinceEaten: nearest[meal.persistentModelID]
            )
        }
        let picks = planner.suggest(
            emptySlots: emptySlots,
            plannedKcal: current.kcal,
            plannedProtein: current.protein,
            candidates: candidates,
            using: &generator
        )
        let bySlug = Dictionary(meals.map { ($0.slug, $0) }, uniquingKeysWith: { first, _ in first })
        var added = 0
        for pick in picks {
            guard let meal = bySlug[pick.mealID] else { continue }
            plan(meal: meal, slot: pick.slot, day: day, servings: pick.servings)
            added += 1
        }
        return added
    }
}

private struct PlanKey: Equatable {
    var meal: PersistentIdentifier
    var slot: MealSlot
}
