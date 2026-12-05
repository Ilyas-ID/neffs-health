import SwiftUI
import Testing
@testable import NeffsHealth

@MainActor
struct W1DesignSystemTests {
    /// The shared nutrition views must lay out at every text size without crashing, including the
    /// accessibility sizes that switch them to their wrapping and stacked layouts.
    @Test func nutritionViewsRenderAtEverySize() {
        let nutrition = Nutrition(kcal: 615, protein: 34.5, carbs: 52, fat: 21, fibre: 6)
        for size in [DynamicTypeSize.large, .xxLarge, .accessibility3, .accessibility5] {
            let view = VStack {
                NutritionLine(nutrition: nutrition, showsAllMacros: true)
                MacroTriplet(nutrition: nutrition)
            }
            .environment(\.dynamicTypeSize, size)
            .frame(width: 180)
            let renderer = ImageRenderer(content: view)
            #expect(renderer.uiImage != nil)
        }
    }
}
