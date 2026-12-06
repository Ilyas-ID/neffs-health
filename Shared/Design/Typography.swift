import SwiftUI

/// Type roles. Every role takes its face from the chosen typeface (`AppTypeface`) and follows
/// Dynamic Type. With the system face, text is San Francisco and numbers are its rounded design.
nonisolated extension Font {
    /// Display moments outside a navigation bar (onboarding, summaries).
    static var display: Font { AppearanceStore.typeface.font(.largeTitle, weight: .bold) }
    /// The title of a detail view or a prominent card, such as a meal name.
    static var heroTitle: Font { AppearanceStore.typeface.font(.title2, weight: .bold) }
    /// Section and card titles.
    static var sectionTitle: Font { AppearanceStore.typeface.font(.title3, weight: .semibold) }
    /// Small labels above values.
    static var label: Font { AppearanceStore.typeface.font(.footnote, weight: .medium) }
    /// Numbers: large, medium and inline sizes.
    static var metricLarge: Font { AppearanceStore.typeface.font(.largeTitle, weight: .semibold, numeric: true) }
    static var metric: Font { AppearanceStore.typeface.font(.title2, weight: .semibold, numeric: true) }
    static var metricSmall: Font { AppearanceStore.typeface.font(.headline, weight: .semibold, numeric: true) }
    static var metricCaption: Font { AppearanceStore.typeface.font(.subheadline, weight: .medium, numeric: true) }
}

/// The system text styles, redeclared here so that `.font(.body)` and the rest follow the chosen
/// typeface everywhere in the app without each call site knowing about it. Inside this module
/// these take precedence over SwiftUI's own members of the same name.
nonisolated extension Font {
    static var largeTitle: Font { AppearanceStore.typeface.font(.largeTitle) }
    static var title: Font { AppearanceStore.typeface.font(.title) }
    static var title2: Font { AppearanceStore.typeface.font(.title2) }
    static var title3: Font { AppearanceStore.typeface.font(.title3) }
    static var headline: Font { AppearanceStore.typeface.font(.headline) }
    static var subheadline: Font { AppearanceStore.typeface.font(.subheadline) }
    static var body: Font { AppearanceStore.typeface.font(.body) }
    static var callout: Font { AppearanceStore.typeface.font(.callout) }
    static var footnote: Font { AppearanceStore.typeface.font(.footnote) }
    static var caption: Font { AppearanceStore.typeface.font(.caption) }
    static var caption2: Font { AppearanceStore.typeface.font(.caption2) }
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
    /// Horizontal inset of screen content. Matches the system layout margin that places the large
    /// navigation title and toolbar items on iPhone, so content shares the title's leading edge.
    static let screen: CGFloat = 16
}

nonisolated enum Radius {
    static let card: CGFloat = 26
    static let tile: CGFloat = 18
    static let small: CGFloat = 12
    /// The 58 pt meal thumbnail and its symbol placeholder, in every list.
    static let thumbnail: CGFloat = 15
}

nonisolated enum Format {
    /// "1,840" — whole kcal with a thousands separator.
    static func kcal(_ value: Double) -> String {
        value.rounded().formatted(.number.precision(.fractionLength(0)))
    }

    /// "42" or "4.5" — grams the way UK labels round them: whole from 10 g, at most one decimal
    /// below. The decimal is dropped when it rounds to zero, so 2.98 reads "3", not "3.0".
    static func grams(_ value: Double) -> String {
        let decimals = abs(value) >= 10 ? 0 : 1
        return value.formatted(.number.precision(.fractionLength(0...decimals)).rounded(rule: .toNearestOrAwayFromZero))
    }

    /// "Fri 13 Nov" — rows, captions and records. The year is added only outside the current year,
    /// unless the context already shows it (for example under a month header).
    static func shortDate(_ date: Date, yearIfNeeded: Bool = true) -> String {
        let style: Date.FormatStyle = .dateTime.weekday(.abbreviated).day().month(.abbreviated)
        return date.formatted(yearIfNeeded && !isCurrentYear(date) ? style.year() : style)
    }

    /// "Friday 13 November" — headers and summaries. Outside the current year the year is added and
    /// the locale decides the punctuation, so it is never hand-built.
    static func longDate(_ date: Date) -> String {
        let style: Date.FormatStyle = .dateTime.weekday(.wide).day().month(.wide)
        return date.formatted(isCurrentYear(date) ? style : style.year())
    }

    private static func isCurrentYear(_ date: Date) -> Bool {
        Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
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
            // Round to whole pounds first so 13.6 lb carries into the next stone, never "14 lb".
            let pounds = Int((kg * 2.20462).rounded())
            return "\(pounds / 14) st \(pounds % 14) lb"
        }
    }

    /// "1.25 L" or "750 ml".
    static func water(ml: Int) -> String {
        ml >= 1000 ? "\((Double(ml) / 1000).formatted(.number.precision(.fractionLength(0...2))))\(unitSpace)L" : "\(ml)\(unitSpace)ml"
    }

    /// An amount and its target in one unit, chosen from the target: "0.75 L" with "2.5 L", or
    /// "750 ml" with "800 ml", so the two can be compared at a glance.
    static func water(ml: Int, target: Int) -> (amount: String, target: String) {
        let litres = target >= 1000
        func text(_ value: Int) -> String {
            litres
                ? "\((Double(value) / 1000).formatted(.number.precision(.fractionLength(0...2))))\(unitSpace)L"
                : "\(value)\(unitSpace)ml"
        }
        return (text(ml), text(target))
    }

    // MARK: Health

    /// "5.4" — glucose in mmol/L, always one decimal, as meters show it.
    static func glucoseValue(_ mmolPerL: Double) -> String {
        mmolPerL.formatted(.number.precision(.fractionLength(1)))
    }

    /// "5.4 mmol/L".
    static func glucose(_ mmolPerL: Double) -> String { "\(glucoseValue(mmolPerL))\(unitSpace)mmol/L" }

    /// "124/79 mmHg".
    static func bloodPressure(systolic: Int, diastolic: Int) -> String { "\(systolic)/\(diastolic)\(unitSpace)mmHg" }

    /// "62 bpm".
    static func heartRate(_ bpm: Double) -> String { "\(Int(bpm.rounded()))\(unitSpace)bpm" }

    /// "48 mmol/mol".
    static func hba1c(_ mmolPerMol: Double) -> String { "\(Int(mmolPerMol.rounded()))\(unitSpace)mmol/mol" }

    /// "6.5%" — HbA1c in the older percentage units, one decimal.
    static func hba1cPercent(_ mmolPerMol: Double) -> String {
        "\(HealthReference.hba1cPercent(fromMmolPerMol: mmolPerMol).formatted(.number.precision(.fractionLength(1))))%"
    }

    /// "6 units", "6.5 units", "1 unit".
    static func insulin(_ units: Double) -> String {
        let number = units.formatted(.number.precision(.fractionLength(0...1)))
        return "\(number)\(unitSpace)\(units == 1 ? "unit" : "units")"
    }

    /// "88 cm" or "88.5 cm".
    static func centimetres(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...1))))\(unitSpace)cm"
    }

    /// "0.49" — a waist-to-height ratio, two decimals as NICE quotes it.
    static func ratio(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(2))) }

    /// "7 h 10 min" or "6 h".
    static func sleep(hours: Double) -> String {
        let minutes = Int((hours * 60).rounded())
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h)\(unitSpace)h" : "\(h)\(unitSpace)h \(m)\(unitSpace)min"
    }

    /// "8,412" steps.
    static func steps(_ value: Double) -> String { value.rounded().formatted(.number.precision(.fractionLength(0))) }
}
