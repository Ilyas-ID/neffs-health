import Foundation

/// Plain, Codable copies of everything the user has recorded. The exporter encodes these rather than
/// the SwiftData models so the file format is explicit and testable.
nonisolated struct ExportDocument: Codable, Equatable, Sendable {
    var format = "neffs-health-export"
    /// Version 2 adds the health readings. A version 1 file has none of those arrays and still loads.
    var version = 2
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
    /// Readings the user typed in, each with its unit. Apple Health data is never copied here: the
    /// Health app has its own export.
    var glucoseReadings: [GlucoseRecord] = []
    var insulinDoses: [InsulinRecord] = []
    var bloodPressureReadings: [BloodPressureRecord] = []
    var bodyMeasurements: [BodyMeasurementRecord] = []
    var labResults: [LabResultRecord] = []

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

    struct GlucoseRecord: Codable, Equatable, Sendable {
        var id: UUID
        var takenAt: Date
        var loggedAt: Date
        var mmolPerL: Double
        var unit = "mmol/L"
        var context: String
        var note: String
    }

    struct InsulinRecord: Codable, Equatable, Sendable {
        var id: UUID
        var takenAt: Date
        var loggedAt: Date
        var units: Double
        /// "rapid" or "long".
        var kind: String
        var name: String
        var note: String
    }

    struct BloodPressureRecord: Codable, Equatable, Sendable {
        var id: UUID
        var takenAt: Date
        var loggedAt: Date
        var systolic: Int
        var diastolic: Int
        var unit = "mmHg"
        var pulse: Int?
        var note: String
    }

    struct BodyMeasurementRecord: Codable, Equatable, Sendable {
        var id: UUID
        var takenAt: Date
        var loggedAt: Date
        var kind: String
        var value: Double
        var unit: String
        var note: String
    }

    struct LabResultRecord: Codable, Equatable, Sendable {
        var id: UUID
        /// The date of the test.
        var takenAt: Date
        var loggedAt: Date
        var kind: String
        var value: Double
        var unit: String
        var note: String
    }
}

nonisolated extension ExportDocument {
    private enum CodingKeys: String, CodingKey {
        case format, version, exportedAt, appVersion, profile, weights, foodLogs, plannedMeals, customFoods
        case customMeals, workouts, dayRecords, glucoseReadings, insulinDoses, bloodPressureReadings
        case bodyMeasurements, labResults
    }

    /// Synthesised decoding ignores default values, so every array added after version 1 is read with
    /// `decodeIfPresent`. A file from build 1 or 2 then loads with the health arrays empty.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        format = try values.decode(String.self, forKey: .format)
        version = try values.decode(Int.self, forKey: .version)
        exportedAt = try values.decode(Date.self, forKey: .exportedAt)
        appVersion = try values.decode(String.self, forKey: .appVersion)
        profile = try values.decode(ProfileRecord.self, forKey: .profile)
        weights = try values.decode([WeightRecord].self, forKey: .weights)
        foodLogs = try values.decode([FoodLogRecord].self, forKey: .foodLogs)
        plannedMeals = try values.decode([PlannedMealRecord].self, forKey: .plannedMeals)
        customFoods = try values.decode([FoodRecord].self, forKey: .customFoods)
        customMeals = try values.decode([MealRecord].self, forKey: .customMeals)
        workouts = try values.decode([WorkoutRecord].self, forKey: .workouts)
        dayRecords = try values.decode([DayRecordRecord].self, forKey: .dayRecords)
        glucoseReadings = try values.decodeIfPresent([GlucoseRecord].self, forKey: .glucoseReadings) ?? []
        insulinDoses = try values.decodeIfPresent([InsulinRecord].self, forKey: .insulinDoses) ?? []
        bloodPressureReadings = try values.decodeIfPresent([BloodPressureRecord].self, forKey: .bloodPressureReadings) ?? []
        bodyMeasurements = try values.decodeIfPresent([BodyMeasurementRecord].self, forKey: .bodyMeasurements) ?? []
        labResults = try values.decodeIfPresent([LabResultRecord].self, forKey: .labResults) ?? []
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
