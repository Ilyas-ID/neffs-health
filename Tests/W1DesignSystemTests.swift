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

    private func height<V: View>(of view: V, at size: DynamicTypeSize, width: CGFloat) -> CGFloat {
        let host = UIHostingController(rootView: view.environment(\.dynamicTypeSize, size))
        return host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height
    }

    @Test func macroTripletUsesRowsWhenAnEqualColumnCannotShowItsLabel() {
        let nutrition = Nutrition(kcal: 615, protein: 35, carbs: 52, fat: 21, fibre: 6)
        let large = height(of: MacroTriplet(nutrition: nutrition), at: .large, width: 313)
        let ax1 = height(of: MacroTriplet(nutrition: nutrition), at: .accessibility1, width: 313)
        #expect(ax1 > 2.5 * large)
    }

    @Test func nutritionLineWrapsInsteadOfTruncating() {
        let nutrition = Nutrition(kcal: 1615, protein: 34.5, carbs: 52, fat: 21, fibre: 6)
        let large = height(of: NutritionLine(nutrition: nutrition), at: .large, width: 175)
        let xxl = height(of: NutritionLine(nutrition: nutrition), at: .xxLarge, width: 175)
        #expect(xxl > large)
    }
}
