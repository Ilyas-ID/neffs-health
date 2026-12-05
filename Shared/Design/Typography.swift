import SwiftUI

/// Type roles. Everything is San Francisco: the standard face for text and titles, the rounded face
/// for numbers. All of them follow Dynamic Type.
extension Font {
    /// Display moments outside a navigation bar (onboarding, summaries).
    static let display = Font.system(.largeTitle, weight: .bold)
    /// The title of a detail view or a prominent card, such as a meal name.
    static let heroTitle = Font.system(.title2, weight: .bold)
    /// Section and card titles.
    static let sectionTitle = Font.system(.title3, weight: .semibold)
    /// Small labels above values.
    static let label = Font.system(.footnote, weight: .medium)
    /// Numbers: large, medium and inline sizes.
    static let metricLarge = Font.system(.largeTitle, design: .rounded, weight: .semibold)
    static let metric = Font.system(.title2, design: .rounded, weight: .semibold)
    static let metricSmall = Font.system(.headline, design: .rounded, weight: .semibold)
    static let metricCaption = Font.system(.subheadline, design: .rounded, weight: .medium)
}

/// Spacing and corner radii used across the app.
nonisolated enum Space {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 12
    static let m: CGFloat = 16
    static let l: CGFloat = 20
    static let xl: CGFloat = 28
    static let xxl: CGFloat = 40
    /// Horizontal inset of screen content.
    static let screen: CGFloat = 20
}

nonisolated enum Radius {
    static let card: CGFloat = 26
    static let tile: CGFloat = 18
    static let small: CGFloat = 12
}

nonisolated enum Format {
    /// "1,840" — whole kcal with a thousands separator.
    static func kcal(_ value: Double) -> String {
        value.rounded().formatted(.number.precision(.fractionLength(0)))
    }

    /// "42" or "4.5" — grams, dropping the decimal once values are large enough not to need it.
    static func grams(_ value: Double) -> String {
        if abs(value) >= 10 || value.rounded() == value {
            return value.rounded().formatted(.number.precision(.fractionLength(0)))
        }
        return value.formatted(.number.precision(.fractionLength(1)))
    }

    /// "82.4" — body weight or lifted weight in kg, one decimal only when needed.
    static func kg(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }

    /// Body weight in the user's unit, e.g. "82.4 kg", "181.7 lb", "12 st 13 lb".
    static func bodyWeight(kg: Double, unit: WeightUnit) -> String {
        switch unit {
        case .kg:
            return "\(kg.formatted(.number.precision(.fractionLength(1)))) kg"
        case .lb:
            return "\((kg * 2.20462).formatted(.number.precision(.fractionLength(1)))) lb"
        case .stone:
            let pounds = kg * 2.20462
            let stone = Int(pounds / 14)
            let remainder = pounds - Double(stone * 14)
            return "\(stone) st \(remainder.formatted(.number.precision(.fractionLength(0)))) lb"
        }
    }

    /// "1.25 L" or "750 ml".
    static func water(ml: Int) -> String {
        ml >= 1000 ? "\((Double(ml) / 1000).formatted(.number.precision(.fractionLength(0...2)))) L" : "\(ml) ml"
    }
}
