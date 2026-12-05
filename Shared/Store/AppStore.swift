import Foundation
import SwiftData

enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            Food.self, Meal.self, MealIngredient.self,
            FoodLog.self, FoodLogItem.self, PlannedMeal.self,
            WeightEntry.self, DayRecord.self, Profile.self,
            Exercise.self, Routine.self, RoutineItem.self,
            Workout.self, WorkoutExercise.self, WorkoutSet.self,
        ]
    }
}

enum AppMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

/// The app's single on-device database, shared with the widget extension through the App Group.
enum AppStore {
    static let appGroupID = "group.health.neffs.app"

    /// The live container. Created once per process.
    static let shared: ModelContainer = makeContainer()

    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV1.self)
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            configuration = ModelConfiguration(schema: schema, url: storeURL)
        }
        do {
            return try ModelContainer(for: schema, migrationPlan: AppMigrationPlan.self, configurations: [configuration])
        } catch {
            fatalError("Could not open the Neffs Health database: \(error)")
        }
    }

    /// The database lives in the App Group so widgets can read it. If the group is unavailable
    /// (for example an unsigned build), it falls back to the app's own Application Support folder.
    private static var storeURL: URL {
        let fileManager = FileManager.default
        let folder: URL
        if let group = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            folder = group.appending(path: "Library/Application Support", directoryHint: .isDirectory)
        } else {
            folder = URL.applicationSupportDirectory
        }
        try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "NeffsHealth.store")
    }

    /// Preferences shared between the app and its widgets.
    static var defaults: UserDefaults { UserDefaults(suiteName: appGroupID) ?? .standard }
}
