import Foundation
import SwiftData

/// User-level actions shared by the app, widgets and App Intents, so each behaves the same wherever
/// it is triggered.
extension ModelContext {
    /// Logs one eating of a meal, with an ingredient-level breakdown that can be edited afterwards.
    @discardableResult
    func log(meal: Meal, slot: MealSlot, day: Date = .now, servings: Double = 1) -> FoodLog {
        let entry = FoodLog(
            day: day,
            slot: slot,
            title: meal.name,
            nutrition: meal.nutrition.scaled(by: servings),
            servings: servings,
            source: .meal,
            imageName: meal.imageName,
            photo: meal.photo,
            meal: meal
        )
        insert(entry)
        for ingredient in meal.sortedIngredients {
            let grams = ingredient.grams * servings
            let item = FoodLogItem(
                name: ingredient.name,
                grams: grams,
                nutrition: ingredient.food?.nutrition(forGrams: grams) ?? .zero,
                food: ingredient.food,
                order: ingredient.order
            )
            insert(item)
            item.log = entry
        }
        meal.timesLogged += 1
        meal.lastLoggedAt = .now
        saveQuietly()
        return entry
    }

    /// Logs an amount of a single food.
    @discardableResult
    func log(food: Food, grams: Double, slot: MealSlot, day: Date = .now, source: LogSource = .food) -> FoodLog {
        let nutrition = food.nutrition(forGrams: grams)
        let entry = FoodLog(day: day, slot: slot, title: food.name, nutrition: nutrition, source: source)
        insert(entry)
        let item = FoodLogItem(name: food.name, grams: grams, nutrition: nutrition, food: food)
        insert(item)
        item.log = entry
        food.lastUsedAt = .now
        saveQuietly()
        return entry
    }

    /// Logs calories and macros directly, with no food behind them.
    @discardableResult
    func quickAdd(title: String, nutrition: Nutrition, slot: MealSlot, day: Date = .now,
                  source: LogSource = .quickAdd, photo: Data? = nil) -> FoodLog {
        let entry = FoodLog(day: day, slot: slot, title: title.isEmpty ? "Quick add" : title,
                            nutrition: nutrition, source: source, photo: photo)
        insert(entry)
        saveQuietly()
        return entry
    }

    /// Marks a planned meal as eaten by logging it. Does nothing if it already was.
    @discardableResult
    func markEaten(_ planned: PlannedMeal) -> FoodLog? {
        guard planned.log == nil, let meal = planned.meal else { return planned.log }
        let entry = log(meal: meal, slot: planned.slot, day: planned.day, servings: planned.servings)
        planned.log = entry
        saveQuietly()
        return entry
    }

    /// Undoes `markEaten`, removing the log entry it created.
    func unmarkEaten(_ planned: PlannedMeal) {
        guard let entry = planned.log else { return }
        planned.log = nil
        delete(entry)
        saveQuietly()
    }

    /// Deletes a log entry. A planned meal that was marked eaten through it goes back to planned:
    /// `PlannedMeal.log` has no inverse, so SwiftData would otherwise leave the plan pointing at the
    /// deleted entry and count it as eaten for good.
    func deleteLog(_ entry: FoodLog) {
        let id = entry.persistentModelID
        // Look across all days, not entry.day: the entry may have been moved off its plan's day.
        let plans = ((try? fetch(FetchDescriptor<PlannedMeal>())) ?? []).filter { $0.log?.persistentModelID == id }
        for plan in plans { plan.log = nil }
        delete(entry)
        saveQuietly()
    }

    @discardableResult
    func plan(meal: Meal, slot: MealSlot, day: Date, servings: Double = 1) -> PlannedMeal {
        let planned = PlannedMeal(day: day, slot: slot, meal: meal, servings: servings,
                                  order: plannedMeals(on: day).count)
        insert(planned)
        saveQuietly()
        return planned
    }

    /// Records a weigh-in, replacing any earlier reading for the same day.
    @discardableResult
    func recordWeight(kg: Double, day: Date = .now, note: String = "") -> WeightEntry {
        if let existing = weightEntry(on: day) {
            existing.kg = kg
            existing.loggedAt = .now
            if !note.isEmpty { existing.note = note }
            saveQuietly()
            return existing
        }
        let entry = WeightEntry(day: day, kg: kg, note: note)
        insert(entry)
        saveQuietly()
        return entry
    }

    /// The one-tap check-in: a session of the given kind with no detail.
    @discardableResult
    func checkIn(_ kind: WorkoutKind = .gym, day: Date = .now, minutes: Int? = nil) -> Workout {
        let start = day.isToday ? Date.now : (Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day)
        let workout = Workout(day: day, kind: kind, startedAt: start)
        workout.durationMinutes = minutes
        workout.endedAt = start
        insert(workout)
        saveQuietly()
        return workout
    }

    /// Toggles the bare gym check-in for a day: adds one if there is no gym session, removes it if the
    /// only gym session is an empty check-in. Sessions with logged exercises are never removed.
    /// - Returns: whether the day now counts as a gym day.
    @discardableResult
    func toggleGymCheckIn(on day: Date = .now) -> Bool {
        let gymSessions = workouts(on: day).filter { $0.kind == .gym }
        if gymSessions.isEmpty {
            checkIn(.gym, day: day)
            return true
        }
        if let bare = gymSessions.first(where: { !$0.isDetailed }), gymSessions.count == 1 {
            delete(bare)
            saveQuietly()
            return false
        }
        return true
    }

    /// Adds water for a day and returns the new total in millilitres.
    @discardableResult
    func addWater(_ ml: Int, day: Date = .now) -> Int {
        guard let record = dayRecord(on: day, createIfMissing: true) else { return 0 }
        record.waterMl = max(0, record.waterMl + ml)
        saveQuietly()
        return record.waterMl
    }

    /// Starts a detailed session, optionally from a routine, pre-filling sets from last time.
    @discardableResult
    func startWorkout(from routine: Routine? = nil, kind: WorkoutKind = .gym, day: Date = .now) -> Workout {
        let workout = Workout(day: day, kind: kind, title: routine?.name ?? "")
        workout.routineSlug = routine?.slug
        insert(workout)
        if let routine {
            for item in routine.sortedItems {
                guard let exercise = item.exercise else { continue }
                addExercise(exercise, to: workout, plannedSets: item.sets, repRange: item.repRange)
            }
        }
        saveQuietly()
        return workout
    }

    /// Adds an exercise to a session with sets pre-filled from the previous performance.
    @discardableResult
    func addExercise(_ exercise: Exercise, to workout: Workout, plannedSets: Int = 3, repRange: String? = nil) -> WorkoutExercise {
        let entry = WorkoutExercise(exercise: exercise, order: workout.exercises.count)
        entry.repRange = repRange
        insert(entry)
        entry.workout = workout
        let previous = previousPerformance(of: exercise, before: workout.startedAt)?
            .sortedSets.filter { $0.isDone && !$0.isWarmup } ?? []
        let count = max(plannedSets, 1)
        for index in 0..<count {
            let reference = index < previous.count ? previous[index] : previous.last
            let set = WorkoutSet(order: index, weightKg: reference?.weightKg ?? 0, reps: reference?.reps ?? 0)
            // Last time's hold wins; a first go starts from the routine's target, if it has one.
            set.seconds = reference?.seconds ?? (exercise.kind == .timed ? RoutineItem.holdSeconds(in: repRange) : nil)
            set.distanceMetres = reference?.distanceMetres
            insert(set)
            set.workoutExercise = entry
        }
        return entry
    }

    func finish(_ workout: Workout) {
        // Drop sets that were never done so history only holds real work.
        for exercise in workout.exercises {
            for set in exercise.sets where !set.isDone { delete(set) }
        }
        for exercise in workout.exercises where !exercise.sets.contains(where: \.isDone) { delete(exercise) }
        workout.endedAt = .now
        saveQuietly()
    }
}

extension PlannedMeal {
    /// Whether this plan still waits to be logged, given the entries that exist for its day. The link
    /// to its entry has no inverse, so it can outlive the entry (deleted elsewhere, or moved to
    /// another day). Screens that decide "pending" use this instead of `!isEaten`.
    func isOpen(given logIDs: Set<PersistentIdentifier>) -> Bool {
        guard meal != nil else { return false }
        guard let log else { return true }
        return !logIDs.contains(log.persistentModelID)
    }
}
