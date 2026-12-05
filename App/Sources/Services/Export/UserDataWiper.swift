import Foundation
import SwiftData

/// Removes everything the user created while keeping the bundled foods, meals, exercises and
/// routines, so the app can start again from onboarding.
enum UserDataWiper {
    static func wipe(_ context: ModelContext) {
        deleteAll(FoodLog.self, in: context)          // cascades to items
        deleteAll(PlannedMeal.self, in: context)
        deleteAll(WeightEntry.self, in: context)
        deleteAll(DayRecord.self, in: context)
        deleteAll(Workout.self, in: context)          // cascades to exercises and sets

        for routine in (try? context.fetch(FetchDescriptor<Routine>(predicate: #Predicate { $0.isCustom }))) ?? [] {
            context.delete(routine)
        }
        for meal in (try? context.fetch(FetchDescriptor<Meal>())) ?? [] {
            if meal.isCustom {
                context.delete(meal)
            } else {
                meal.isFavourite = false
                meal.isArchived = false
                meal.timesLogged = 0
                meal.lastLoggedAt = nil
            }
        }
        for food in (try? context.fetch(FetchDescriptor<Food>())) ?? [] {
            if food.isCustom {
                context.delete(food)
            } else {
                food.isFavourite = false
                food.isArchived = false
                food.lastUsedAt = nil
            }
        }
        for exercise in (try? context.fetch(FetchDescriptor<Exercise>())) ?? [] {
            if exercise.isCustom {
                context.delete(exercise)
            } else {
                exercise.isFavourite = false
                exercise.isArchived = false
            }
        }
        resetProfile(in: context)
        context.saveQuietly()
    }

    /// Resets the profile in place rather than replacing it, so screens still holding it stay valid.
    /// With `onboardedAt` cleared, the app returns to the welcome screen.
    private static func resetProfile(in context: ModelContext) {
        let profile = context.profile()
        let fresh = Profile()
        profile.name = fresh.name
        profile.heightCm = nil
        profile.birthYear = nil
        profile.sexRaw = fresh.sexRaw
        profile.kcalTarget = fresh.kcalTarget
        profile.proteinTarget = fresh.proteinTarget
        profile.carbsTarget = fresh.carbsTarget
        profile.fatTarget = fresh.fatTarget
        profile.fibreTarget = fresh.fibreTarget
        profile.waterTargetMl = fresh.waterTargetMl
        profile.weeklyWorkoutTarget = fresh.weeklyWorkoutTarget
        profile.goalWeightKg = nil
        profile.bodyWeightUnitRaw = fresh.bodyWeightUnitRaw
        profile.onboardedAt = nil
    }

    private static func deleteAll<T: PersistentModel>(_ type: T.Type, in context: ModelContext) {
        for item in (try? context.fetch(FetchDescriptor<T>())) ?? [] { context.delete(item) }
    }
}
