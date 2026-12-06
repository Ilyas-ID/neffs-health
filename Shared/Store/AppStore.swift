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

/// Build 3 adds the health readings. No older model changes, so a version 1 store gains empty tables.
enum SchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        SchemaV1.models + [
            GlucoseReading.self, InsulinDose.self, BloodPressureReading.self,
            BodyMeasurement.self, LabResult.self,
        ]
    }
}

/// The schema new stores are created with. Builds 1 and 2 shipped version 1, so every later version
/// must reach this one from `SchemaV1` through `AppMigrationPlan`.
typealias SchemaLatest = SchemaV2

enum AppMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self] }
    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)]
    }
}

/// The app's single on-device database, shared with the widget extension through the App Group.
enum AppStore {
    static let appGroupID = "group.health.neffs.app"

    /// The live container. Created once per process.
    static let shared: ModelContainer = makeContainer()

    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        do {
            return try openContainer(at: inMemory ? nil : storeURL)
        } catch {
            fatalError("Could not open the Neffs Health database: \(error)")
        }
    }

    /// Opens the database at `url`, migrating an older store to `SchemaLatest`, or an in-memory one when
    /// `url` is nil. It throws instead of stopping the app, so tests can prove an older store still opens.
    static func openContainer(at url: URL?) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaLatest.self)
        // Health data stays on this device: the store is never synced to iCloud.
        let configuration = url.map { ModelConfiguration(schema: schema, url: $0, cloudKitDatabase: .none) }
            ?? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, migrationPlan: AppMigrationPlan.self, configurations: [configuration])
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

    /// Preferences shared between the app and its widgets. One instance for the whole process, so
    /// `@AppStorage(…, store: AppStore.defaults)` views see writes made through `HealthPreferences`.
    static let defaults: UserDefaults = UserDefaults(suiteName: appGroupID) ?? .standard
}
