import SwiftUI
import UIKit

/// The app's colours. Each token takes its light and dark value from the chosen theme
/// (`AppTheme`), so screens name a role, never a hex value.
extension Color {
    /// The page background behind everything.
    static let canvas = Color { $0.canvas }
    /// Raised content such as cards and sheets.
    static let surface = Color { $0.surface }
    /// Recessed areas: progress tracks, input wells, image placeholders.
    static let sunken = Color { $0.sunken }
    static let ink = Color { $0.ink }
    static let inkSecondary = Color { $0.inkSecondary }
    static let inkTertiary = Color { $0.inkTertiary }
    static let hairline = Color { $0.ink }.opacity(0.09)

    /// The brand and interactive colour.
    static let brand = Color { $0.brand }
    /// Text and symbols placed on top of `brand`.
    static let onBrand = Color { $0.onBrand }
    /// A soft wash of the brand colour for selected or highlighted backgrounds.
    static let brandWash = Color { $0.brandWash }

    static let protein = Color { $0.protein }
    static let carbs = Color { $0.carbs }
    static let fat = Color { $0.fat }
    static let fibre = Color { $0.fibre }
    static let water = Color { $0.water }
    /// Used when a value has gone past its target.
    static let over = Color { $0.over }
    /// Delete, remove and discard actions in swipe actions and menus: the same system red that
    /// `role: .destructive` draws for titles, alerts and dialogs. Those buttons set it explicitly
    /// because the app-wide brand tint would otherwise colour them like a confirm action.
    static let destructive = Color(uiColor: .systemRed)

    // The dynamic provider is called by the renderer off the main thread, and again whenever the
    // appearance changes, so neither it nor anything it calls may be main-actor isolated.
    nonisolated init(_ tone: @escaping @Sendable (ThemeTokens) -> Tone) {
        self.init(uiColor: UIColor { @Sendable traits in
            let tone = tone(AppearanceStore.theme.tokens)
            return UIColor(hex: traits.userInterfaceStyle == .dark ? tone.dark : tone.light)
        })
    }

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
    static var destructive: Color { Color.destructive }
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
