import Foundation
import Testing
@testable import NeffsHealth

/// Every theme has to stay readable in both appearances.
struct ThemeTests {
    private func luminance(_ hex: UInt32) -> Double {
        func channel(_ value: UInt32) -> Double {
            let c = Double(value & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(hex >> 16) + 0.7152 * channel(hex >> 8) + 0.0722 * channel(hex)
    }

    private func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    @Test(arguments: AppTheme.allCases)
    func textAndControlsMeetContrast(theme: AppTheme) {
        let t = theme.tokens
        for dark in [false, true] {
            func hex(_ tone: Tone) -> UInt32 { dark ? tone.dark : tone.light }
            let mode = "\(theme.rawValue) \(dark ? "dark" : "light")"
            #expect(contrast(hex(t.ink), hex(t.canvas)) >= 12, "ink on canvas, \(mode)")
            #expect(contrast(hex(t.inkSecondary), hex(t.surface)) >= 4.5, "secondary on surface, \(mode)")
            #expect(contrast(hex(t.inkSecondary), hex(t.canvas)) >= 4.5, "secondary on canvas, \(mode)")
            #expect(contrast(hex(t.inkTertiary), hex(t.surface)) >= 4.5, "tertiary on surface, \(mode)")
            #expect(contrast(hex(t.inkTertiary), hex(t.canvas)) >= 4.5, "tertiary on canvas, \(mode)")
            #expect(contrast(hex(t.brand), hex(t.canvas)) >= 4.5, "brand on canvas, \(mode)")
            #expect(contrast(hex(t.brand), hex(t.surface)) >= 4.5, "brand on surface, \(mode)")
            #expect(contrast(hex(t.brand), hex(t.brandWash)) >= 4.5, "brand on its wash, \(mode)")
            #expect(contrast(hex(t.onBrand), hex(t.brand)) >= 4.5, "text on brand, \(mode)")
            #expect(contrast(hex(t.over), hex(t.surface)) >= 4.5, "over on surface, \(mode)")
            #expect(contrast(hex(t.over), hex(t.canvas)) >= 4.5, "over on canvas, \(mode)")
            for data in [t.protein, t.carbs, t.fat, t.fibre, t.water, t.over] {
                #expect(contrast(hex(data), hex(t.surface)) >= 2.4, "data colour on surface, \(mode)")
            }
        }
    }

    @Test func everyBundledTypefaceHasItsFourWeights() {
        for face in AppTypeface.allCases {
            guard let stem = face.stem else { continue }
            for weight in ["Regular", "Medium", "SemiBold", "Bold"] {
                #expect(Bundle.main.url(forResource: "\(stem)-\(weight)", withExtension: "ttf") != nil, "\(stem)-\(weight)")
            }
        }
    }
}
