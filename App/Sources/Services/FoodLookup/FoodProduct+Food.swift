import Foundation
import SwiftData

extension FoodProduct {
    /// A custom food holding this product's per-100 g nutrition, with its serving as a portion and the
    /// category guessed from Open Food Facts' tags.
    func makeFood() -> Food {
        var portions: [FoodPortion] = []
        if let servingGrams {
            portions.append(FoodPortion(label: "1 serving", grams: servingGrams))
        }
        return Food(
            name: name,
            brand: brand,
            category: category,
            per100g: per100g,
            portions: portions,
            barcode: code.isEmpty ? nil : code,
            isCustom: true
        )
    }
}

extension ModelContext {
    /// Barcodes are stored as printed, but the same product shows up as 12 digits (UPC-A) or 13 (EAN-13
    /// with a leading zero), so a lookup tries both forms.
    func food(withBarcode code: String) -> Food? {
        let digits = code.filter(\.isNumber)
        guard !digits.isEmpty else { return nil }
        var forms: Set<String> = [digits]
        if digits.count == 12 { forms.insert("0" + digits) }
        if digits.count == 13, digits.hasPrefix("0") { forms.insert(String(digits.dropFirst())) }
        let all = (try? fetch(FetchDescriptor<Food>())) ?? []
        return all.first { food in food.barcode.map { forms.contains($0) } ?? false }
    }
}
