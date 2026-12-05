import SwiftUI
import UIKit

/// The app's colours. Warm paper neutrals with a deep evergreen brand colour and a small set of
/// muted, earthy data colours. Every colour has a light and a dark value.
extension Color {
    /// The page background behind everything.
    static let canvas = Color(light: 0xF5F2EC, dark: 0x0D0F0D)
    /// Raised content such as cards and sheets.
    static let surface = Color(light: 0xFFFEFB, dark: 0x181B18)
    /// Recessed areas: progress tracks, input wells, image placeholders.
    static let sunken = Color(light: 0xEBE7DF, dark: 0x232723)
    static let ink = Color(light: 0x17201A, dark: 0xEEF0EA)
    static let inkSecondary = Color(light: 0x5A645C, dark: 0xA6AEA6)
    static let inkTertiary = Color(light: 0x878F88, dark: 0x747C74)
    static let hairline = Color(light: 0x17201A, dark: 0xEEF0EA).opacity(0.09)

    /// The brand and interactive colour.
    static let brand = Color(light: 0x1E5E43, dark: 0x7FD1A6)
    /// Text and symbols placed on top of `brand`.
    static let onBrand = Color(light: 0xF7F4EC, dark: 0x0C1A13)
    /// A soft wash of the brand colour for selected or highlighted backgrounds.
    static let brandWash = Color(light: 0xDCE9E0, dark: 0x1C2E25)

    static let protein = Color(light: 0xBF5A3C, dark: 0xE8906F)
    static let carbs = Color(light: 0xC98E22, dark: 0xE8BD5C)
    static let fat = Color(light: 0x4F7F9E, dark: 0x86B4D1)
    static let fibre = Color(light: 0x6E9160, dark: 0x9DBF8E)
    static let water = Color(light: 0x3E9DBB, dark: 0x6FC3DD)
    /// Used when a value has gone past its target.
    static let over = Color(light: 0xA5432B, dark: 0xF0876A)

    // The dynamic provider is called by the renderer off the main thread, so neither it nor
    // anything it calls may be main-actor isolated.
    nonisolated init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { @Sendable traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    nonisolated convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension ShapeStyle where Self == Color {
    static var canvas: Color { Color.canvas }
    static var surface: Color { Color.surface }
    static var sunken: Color { Color.sunken }
    static var ink: Color { Color.ink }
    static var inkSecondary: Color { Color.inkSecondary }
    static var inkTertiary: Color { Color.inkTertiary }
    static var hairline: Color { Color.hairline }
    static var brand: Color { Color.brand }
    static var onBrand: Color { Color.onBrand }
    static var brandWash: Color { Color.brandWash }
}

/// The macros shown throughout the app, with their colour and label.
nonisolated enum Macro: String, CaseIterable, Identifiable, Sendable {
    case protein, carbs, fat, fibre

    var id: String { rawValue }

    var title: String {
        switch self {
        case .protein: "Protein"
        case .carbs: "Carbs"
        case .fat: "Fat"
        case .fibre: "Fibre"
        }
    }

    @MainActor var color: Color {
        switch self {
        case .protein: .protein
        case .carbs: .carbs
        case .fat: .fat
        case .fibre: .fibre
        }
    }

    func value(in nutrition: Nutrition) -> Double {
        switch self {
        case .protein: nutrition.protein
        case .carbs: nutrition.carbs
        case .fat: nutrition.fat
        case .fibre: nutrition.fibre
        }
    }
}
