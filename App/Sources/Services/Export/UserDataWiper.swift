import Foundation
import SwiftData

/// Removes everything the user created while keeping the bundled foods, meals, exercises and
/// routines, so the app can start again from onboarding.
enum UserDataWiper {
    /// The health readings, each removed whole. A test checks this list against the schema, so a model
    /// added later cannot be forgotten.
    static let healthModels: [any PersistentModel.Type] = [
        GlucoseReading.self, InsulinDose.self, BloodPressureReading.self, BodyMeasurement.self, LabResult.self,
    ]

    static func wipe(_ context: ModelContext) {
        deleteAll(FoodLog.self, in: context)          // cascades to items
        deleteAll(PlannedMeal.self, in: context)
        deleteAll(WeightEntry.self, in: context)
        deleteAll(DayRecord.self, in: context)
        deleteAll(Workout.self, in: context)          // cascades to exercises and sets
        for type in healthModels { deleteAll(type, in: context) }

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
                // A bundled food is hidden only when a newer bundled food replaces it, so it stays hidden.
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
        profile.aiProviderRaw = fresh.aiProviderRaw
        profile.onboardedAt = nil
    }

    private static func deleteAll(_ type: any PersistentModel.Type, in context: ModelContext) {
        func run<T: PersistentModel>(_: T.Type) {
            for item in (try? context.fetch(FetchDescriptor<T>())) ?? [] { context.delete(item) }
        }
        run(type)
    }

}

/// Removes what the AI features keep outside SwiftData: the saved API keys, the model choices and the
/// saved coach reviews, which quote the user's own logs. "Delete all my data" calls this, because a key
/// left behind could still spend the user's API credit.
enum AIDataCleaner {
    /// Returns false when a key could not be removed from the Keychain, so the caller can say so.
    @discardableResult
    static func removeAll(defaults: UserDefaults = AppStore.defaults,
                          removeKey: (AIProvider) throws -> Void = { try KeychainStore.remove($0) }) -> Bool {
        var removedKeys = true
        for provider in AIProvider.allCases {
            do { try removeKey(provider) } catch { removedKeys = false }
            defaults.removeObject(forKey: provider.modelPreference)
        }
        // Saved Coach questions and weekly reviews (every "coach." key) are personal data too.
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("coach.") {
            defaults.removeObject(forKey: key)
        }
        return removedKeys
    }
}
