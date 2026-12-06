import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

/// Builds 1 and 2 shipped schema version 1, and the live container stops the app if a store will not open,
/// so every schema change must keep a version 1 store opening with all of its records.
@MainActor
@Suite struct MigrationTests {
    private func temporaryStore() throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "migration-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "NeffsHealth.store")
    }

    @Test func aVersionOneStoreOpensWithTheCurrentSchemaAndKeepsItsData() throws {
        let url = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let day = Date.now.dayStart

        // Written with exactly the version 1 schema, as an installed build 2 would have written it.
        do {
            let schema = Schema(versionedSchema: SchemaV1.self)
            let shipped = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
            let context = ModelContext(shipped)
            _ = context.recordWeight(kg: 80.4, day: day, note: "morning")
            _ = context.quickAdd(title: "Porridge", nutrition: Nutrition(kcal: 420, protein: 24, carbs: 60, fat: 9),
                                 slot: .breakfast, day: day)
            _ = context.checkIn(.gym, day: day, minutes: 55)
            _ = context.addWater(750, day: day)
            try context.save()
        }

        let current = try AppStore.openContainer(at: url)
        let context = ModelContext(current)
        let weights = try context.fetch(FetchDescriptor<WeightEntry>())
        #expect(weights.map(\.kg) == [80.4])
        #expect(weights.first?.note == "morning")
        #expect(try context.fetch(FetchDescriptor<FoodLog>()).map(\.nutrition.kcal) == [420])
        #expect(try context.fetch(FetchDescriptor<Workout>()).map(\.kind) == [.gym])
        #expect(try context.fetch(FetchDescriptor<DayRecord>()).map(\.waterMl) == [750])
    }

    /// Opens a copy of a real store saved from an installed build, when one is supplied, for example
    /// `TEST_RUNNER_NEFFS_OLD_STORE=/path/NeffsHealth.store TEST_RUNNER_NEFFS_OLD_STORE_COUNTS=141,21,37`
    /// (food logs, workouts, weigh-ins). Skipped otherwise, so the suite never depends on a local file.
    @Test func aStoreSavedFromAnInstalledBuildStillOpens() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let source = environment["NEFFS_OLD_STORE"].map(URL.init(fileURLWithPath:)),
              FileManager.default.fileExists(atPath: source.path) else { return }
        let url = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        // The write-ahead log holds recent changes, so it travels with the store.
        for suffix in ["", "-wal", "-shm"] {
            let file = URL(fileURLWithPath: source.path + suffix)
            if FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.copyItem(at: file, to: URL(fileURLWithPath: url.path + suffix))
            }
        }
        let context = ModelContext(try AppStore.openContainer(at: url))
        let counts = [try context.fetchCount(FetchDescriptor<FoodLog>()),
                      try context.fetchCount(FetchDescriptor<Workout>()),
                      try context.fetchCount(FetchDescriptor<WeightEntry>())]
        if let expected = environment["NEFFS_OLD_STORE_COUNTS"]?.split(separator: ",").compactMap({ Int($0) }) {
            #expect(counts == expected)
        } else {
            #expect(counts.allSatisfy { $0 > 0 })
        }
    }
}
