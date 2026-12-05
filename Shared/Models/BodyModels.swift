import Foundation
import SwiftData

/// A body-weight reading. One per day; a second weigh-in on the same day replaces the first.
@Model
final class WeightEntry {
    #Unique<WeightEntry>([\.day])

    var day: Date
    var kg: Double
    var loggedAt: Date
    var note: String

    init(day: Date = Date.now.dayStart, kg: Double, note: String = "") {
        self.day = day.dayStart
        self.kg = kg
        self.loggedAt = .now
        self.note = note
    }
}

/// Small once-a-day records that are not meals or workouts.
@Model
final class DayRecord {
    #Unique<DayRecord>([\.day])

    var day: Date
    var waterMl: Int
    /// Optional self-rated energy, 1 (flat) to 5 (great).
    var energy: Int?
    var sleepHours: Double?
    var note: String

    init(day: Date = Date.now.dayStart) {
        self.day = day.dayStart
        self.waterMl = 0
        self.note = ""
    }
}

nonisolated enum WeightUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case kg, lb, stone

    var id: String { rawValue }
    var title: String {
        switch self {
        case .kg: "Kilograms"
        case .lb: "Pounds"
        case .stone: "Stone & pounds"
        }
    }
}

nonisolated enum AIProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case openAI, anthropic

    var id: String { rawValue }
    var title: String {
        switch self {
        case .openAI: "OpenAI"
        case .anthropic: "Anthropic"
        }
    }
}

/// The user's details and daily targets. There is exactly one.
@Model
final class Profile {
    var name: String
    var heightCm: Double?
    var birthYear: Int?
    /// "male", "female" or empty; only used for the energy estimate.
    var sexRaw: String
    var kcalTarget: Double
    var proteinTarget: Double
    var carbsTarget: Double
    var fatTarget: Double
    var fibreTarget: Double
    var waterTargetMl: Int
    var weeklyWorkoutTarget: Int
    var goalWeightKg: Double?
    var bodyWeightUnitRaw: String
    var aiProviderRaw: String
    var onboardedAt: Date?
    var createdAt: Date

    init() {
        self.name = ""
        self.sexRaw = ""
        self.kcalTarget = 2700
        self.proteinTarget = 160
        self.carbsTarget = 340
        self.fatTarget = 80
        self.fibreTarget = 30
        self.waterTargetMl = 2500
        self.weeklyWorkoutTarget = 3
        self.bodyWeightUnitRaw = WeightUnit.kg.rawValue
        self.aiProviderRaw = AIProvider.openAI.rawValue
        self.createdAt = .now
    }

    var bodyWeightUnit: WeightUnit {
        get { WeightUnit(rawValue: bodyWeightUnitRaw) ?? .kg }
        set { bodyWeightUnitRaw = newValue.rawValue }
    }

    var aiProvider: AIProvider {
        get { AIProvider(rawValue: aiProviderRaw) ?? .openAI }
        set { aiProviderRaw = newValue.rawValue }
    }

    var targets: Nutrition {
        Nutrition(kcal: kcalTarget, protein: proteinTarget, carbs: carbsTarget, fat: fatTarget, fibre: fibreTarget)
    }

    var isOnboarded: Bool { onboardedAt != nil }
}
