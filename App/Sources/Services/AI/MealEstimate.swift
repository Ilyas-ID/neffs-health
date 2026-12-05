import Foundation

nonisolated struct MealEstimate: Codable, Sendable {
    enum Confidence: String, Codable, Sendable { case low, medium, high }

    struct Item: Codable, Identifiable, Sendable {
        // Stable row identity is local to the editor and never part of either provider's schema.
        private(set) var id = UUID()
        var name: String
        var grams: Double
        var kcal: Double
        var protein: Double
        var carbs: Double
        var fat: Double
        var fibre: Double

        enum CodingKeys: String, CodingKey {
            case name, grams, kcal, protein, carbs, fat, fibre
        }

        var nutrition: Nutrition {
            Nutrition(kcal: kcal, protein: protein, carbs: carbs, fat: fat, fibre: fibre)
        }

        var isValid: Bool {
            !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                grams.isFinite && grams > 0 &&
                [kcal, protein, carbs, fat, fibre].allSatisfy { $0.isFinite && $0 >= 0 }
        }

        mutating func setGrams(_ newGrams: Double) {
            guard grams > 0, newGrams.isFinite, newGrams > 0 else { return }
            let values = nutrition.scaled(by: newGrams / grams)
            guard [values.kcal, values.protein, values.carbs, values.fat, values.fibre].allSatisfy(\.isFinite) else { return }
            grams = newGrams
            kcal = values.kcal
            protein = values.protein
            carbs = values.carbs
            fat = values.fat
            fibre = values.fibre
        }
    }

    var title: String
    var items: [Item]
    var confidence: Confidence
    var notes: [String]

    var totals: Nutrition { items.map(\.nutrition).total() }

    func validated() throws -> Self {
        let total = totals
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              items.allSatisfy(\.isValid),
              [total.kcal, total.protein, total.carbs, total.fat, total.fibre].allSatisfy(\.isFinite),
              !items.isEmpty || notes.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        else { throw MealEstimateError.unreadableResponse }
        return self
    }
}

nonisolated struct MealEstimateRequest: Sendable {
    var jpeg: Data?
    var description: String?
    var slot: MealSlot
    var previous: MealEstimate?
    var correction: String?

    func inputText() throws -> String {
        var lines = ["Meal slot: \(slot.title)."]
        if let description { lines.append("Meal description: \(description)") }
        if let previous, let correction {
            let data = try JSONEncoder().encode(previous)
            lines.append("Current edited estimate: \(String(decoding: data, as: UTF8.self))")
            lines.append("Requested correction: \(correction)")
        }
        return lines.joined(separator: "\n")
    }
}

nonisolated protocol MealEstimating: Sendable {
    func estimate(_ request: MealEstimateRequest) async throws -> MealEstimate
}

nonisolated enum MealEstimateError: Error, LocalizedError, Equatable {
    case noKey, invalidKey, rateLimited, network, timeout, unreadableResponse
    case unavailable, modelUnavailable, keychain, invalidPhoto

    var errorDescription: String? {
        switch self {
        case .noKey: "Add your API key in meal estimation settings."
        case .invalidKey: "The provider declined this key. Check its permissions or replace it in settings."
        case .rateLimited: "Your account has reached a limit. Check your API credit or try again later."
        case .network: "Couldn’t reach the provider. Check your internet connection and try again."
        case .timeout: "The estimate took too long. Try again when you’re ready."
        case .unreadableResponse: "The provider couldn’t return a usable estimate. Try again or describe the meal another way."
        case .unavailable: "The provider is temporarily unavailable. Try again in a moment."
        case .modelUnavailable: "This model is unavailable. Check the model name and your account access in settings."
        case .keychain: "Couldn’t access your key. Unlock your iPhone and try again."
        case .invalidPhoto: "This photo couldn’t be opened. Try choosing it again or use another photo."
        }
    }
}

nonisolated enum EstimateSchema {
    static let name = "meal_estimate"

    static let instructions = """
        Estimate meals for a UK user who eats halal. Use British English and a short dish title.
        Identify each distinct component. Estimate its cooked weight in grams from visible cues,
        the description and typical UK portions. Use standard food composition data to estimate kcal,
        protein, available carbohydrate (excluding fibre), fat and fibre for the whole item.
        All nutrients are in grams except energy in kcal. Include cooking fats and sauces you can
        reasonably infer and mention those assumptions in short notes. Report confidence honestly.
        Give your best estimate even when uncertain. If the image is not food, return no items
        and a short note explaining why. When refining, change only what the correction implies.
        """

    static var json: [String: Any] {
        var fields: [String: Any] = ["name": ["type": "string"]]
        for key in ["grams", "kcal", "protein", "carbs", "fat", "fibre"] {
            fields[key] = ["type": "number"]
        }
        return object([
            "title": ["type": "string"],
            "items": ["type": "array", "items": object(fields)],
            "confidence": ["type": "string", "enum": ["low", "medium", "high"]],
            "notes": ["type": "array", "items": ["type": "string"]]
        ])
    }

    private static func object(_ fields: [String: Any]) -> [String: Any] {
        ["type": "object", "properties": fields, "required": fields.keys.sorted(), "additionalProperties": false]
    }
}
