import Foundation

/// Plain, Codable copies of everything the user has recorded. The exporter encodes these rather than
/// the SwiftData models so the file format is explicit and testable.
nonisolated struct ExportDocument: Codable, Equatable, Sendable {
    var format = "neffs-health-export"
    var version = 1
    var exportedAt: Date
    var appVersion: String
    var profile: ProfileRecord
    var weights: [WeightRecord]
    var foodLogs: [FoodLogRecord]
    var plannedMeals: [PlannedMealRecord]
    var customFoods: [FoodRecord]
    var customMeals: [MealRecord]
    var workouts: [WorkoutRecord]
    var dayRecords: [DayRecordRecord]

    struct ProfileRecord: Codable, Equatable, Sendable {
        var name: String
        var heightCm: Double?
        var birthYear: Int?
        var sex: String
        var weightUnit: String
        var kcalTarget: Double
        var proteinTarget: Double
        var carbsTarget: Double
        var fatTarget: Double
        var fibreTarget: Double
        var waterTargetMl: Int
        var weeklyWorkoutTarget: Int
        var goalWeightKg: Double?
        var onboardedAt: Date?
    }

    struct WeightRecord: Codable, Equatable, Sendable {
        var day: Date
        var kg: Double
        var loggedAt: Date
        var note: String
    }

    struct NutritionRecord: Codable, Equatable, Sendable {
        var kcal: Double
        var protein: Double
        var carbs: Double
        var fat: Double
        var fibre: Double
        var sugars: Double
        var satFat: Double
        var salt: Double

        init(_ nutrition: Nutrition) {
            kcal = nutrition.kcal; protein = nutrition.protein; carbs = nutrition.carbs; fat = nutrition.fat
            fibre = nutrition.fibre; sugars = nutrition.sugars; satFat = nutrition.satFat; salt = nutrition.salt
        }
    }

    struct FoodLogRecord: Codable, Equatable, Sendable {
        var id: UUID
        var day: Date
        var loggedAt: Date
        var slot: String
        var title: String
        var servings: Double
        var source: String
        var note: String
        var mealSlug: String?
        var nutrition: NutritionRecord
        var items: [Item]

        struct Item: Codable, Equatable, Sendable {
            var name: String
            var grams: Double
            var foodSlug: String?
            var nutrition: NutritionRecord
        }
    }

    struct PlannedMealRecord: Codable, Equatable, Sendable {
        var day: Date
        var slot: String
        var mealSlug: String?
        var servings: Double
        var eaten: Bool
    }

    struct FoodRecord: Codable, Equatable, Sendable {
        var slug: String
        var name: String
        var detail: String
        var brand: String
        var category: String
        var per100g: NutritionRecord
        var portions: [FoodPortion]
    }

    struct MealRecord: Codable, Equatable, Sendable {
        var slug: String
        var name: String
        var subtitle: String
        var slots: [String]
        var tags: [String]
        var prepMinutes: Int
        var method: [String]
        var nutritionPerServing: NutritionRecord
        var ingredients: [Ingredient]

        struct Ingredient: Codable, Equatable, Sendable {
            var foodSlug: String?
            var name: String
            var grams: Double
        }
    }

    struct WorkoutRecord: Codable, Equatable, Sendable {
        var id: UUID
        var day: Date
        var startedAt: Date
        var endedAt: Date?
        var kind: String
        var title: String
        var durationMinutes: Int?
        var effort: Int?
        var note: String
        var exercises: [Exercise]

        struct Exercise: Codable, Equatable, Sendable {
            var name: String
            var exerciseSlug: String?
            var note: String
            var sets: [SetRecord]
        }

        struct SetRecord: Codable, Equatable, Sendable {
            var weightKg: Double
            var reps: Int
            var isWarmup: Bool
            var isDone: Bool
            var seconds: Int?
            var distanceMetres: Double?
            var completedAt: Date?
        }
    }

    struct DayRecordRecord: Codable, Equatable, Sendable {
        var day: Date
        var waterMl: Int
        var energy: Int?
        var sleepHours: Double?
        var note: String
    }
}

/// Turns an export document into JSON bytes: ISO-8601 dates, stable key order, readable layout.
nonisolated enum ExportEncoder {
    static func encode(_ document: ExportDocument) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(document)
    }

    static func decode(_ data: Data) throws -> ExportDocument {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(ExportDocument.self, from: data)
    }

    /// "neffs-health-2026-12-05.json"
    static func fileName(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "neffs-health-%04d-%02d-%02d.json", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
