import SwiftUI
import Testing
@testable import NeffsHealth

/// Round-two design-system fixes: gram rounding, shared date formats, and the over-target colour.
struct W2DesignSystemTests {
    @Test func gramsDropsADecimalThatRoundsAway() {
        #expect(Format.grams(2.98) == "3")
        #expect(Format.grams(3.01) == "3")
        #expect(Format.grams(9.96) == "10")
        #expect(Format.grams(0.04) == "0")
        #expect(Format.grams(0) == "0")
    }

    @Test func gramsKeepsUKLabelRounding() {
        #expect(Format.grams(9.5) == "9.5")
        #expect(Format.grams(3.7) == "3.7")
        #expect(Format.grams(0.1) == "0.1")
        #expect(Format.grams(34) == "34")
        #expect(Format.grams(12.4) == "12")
        // Half rounds away from zero, as value.rounded() always did.
        #expect(Format.grams(12.5) == "13")
    }

    @Test func dateYearAppearsOnlyOutsideTheCurrentYear() {
        let calendar = Calendar.current
        let thisYear = calendar.component(.year, from: .now)
        let now = calendar.date(from: DateComponents(year: thisYear, month: 3, day: 14))!
        let old = calendar.date(from: DateComponents(year: 2020, month: 3, day: 14))!
        #expect(!Format.longDate(now).contains(String(thisYear)))
        #expect(!Format.shortDate(now).contains(String(thisYear)))
        #expect(Format.longDate(old).contains("2020"))
        #expect(Format.shortDate(old).contains("2020"))
        #expect(!Format.shortDate(old, yearIfNeeded: false).contains("2020"))
    }

    /// Hue in degrees from 0xRRGGBB.
    private func hue(_ hex: UInt32) -> Double {
        let r = Double((hex >> 16) & 0xFF) / 255, g = Double((hex >> 8) & 0xFF) / 255, b = Double(hex & 0xFF) / 255
        let hi = max(r, g, b), lo = min(r, g, b), d = hi - lo
        guard d > 0 else { return 0 }
        let h: Double
        if hi == r { h = (g - b) / d + (g < b ? 6 : 0) } else if hi == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
        return h * 60
    }

    @Test(arguments: AppTheme.allCases)
    func overTargetIsNotTheProteinHue(theme: AppTheme) {
        let t = theme.tokens
        for (over, protein) in [(t.over.light, t.protein.light), (t.over.dark, t.protein.dark)] {
            let gap = abs(hue(over) - hue(protein))
            #expect(min(gap, 360 - gap) >= 20, "\(theme.rawValue) over vs protein hue")
        }
    }

    @MainActor
    @Test func macroTripletWrapsInsteadOfClippingAtAX5() {
        let n = Nutrition(kcal: 615, protein: 34.5, carbs: 52, fat: 21, fibre: 6)
        let host = UIHostingController(rootView: MacroTriplet(nutrition: n).environment(\.dynamicTypeSize, .accessibility5))
        let narrow = host.sizeThatFits(in: CGSize(width: 60, height: CGFloat.greatestFiniteMagnitude))
        let wide = host.sizeThatFits(in: CGSize(width: 313, height: CGFloat.greatestFiniteMagnitude))
        #expect(narrow.width <= 60.5)
        #expect(narrow.height > wide.height)
    }

    @MainActor
    @Test func chipMeetsTheMinimumTouchHeight() {
        let host = UIHostingController(rootView: Chip("Banana", isSelected: false) {})
        #expect(host.sizeThatFits(in: CGSize(width: 400, height: CGFloat.greatestFiniteMagnitude)).height >= 44)
    }
}
