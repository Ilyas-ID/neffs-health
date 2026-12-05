import Foundation

nonisolated struct WeightScale {
    static let maximumKg = 1000.0
    let unit: WeightUnit
    var tick: Double { unit == .kg ? 0.1 : 0.2 }
    var axisUnit: String { unit == .kg ? "kg" : "lb" }

    func value(kg: Double) -> Double { unit == .kg ? kg : kg * 2.20462 }
    func kilograms(_ value: Double) -> Double { unit == .kg ? value : value / 2.20462 }

    func formatted(_ kg: Double) -> String {
        if unit == .stone {
            let pounds = value(kg: kg)
            // Carry a rounded 14 lb into the next stone (the shared formatter rounds only the remainder).
            if pounds.truncatingRemainder(dividingBy: 14).rounded() == 14 {
                return "\(Int(pounds.rounded()) / 14) st 0 lb"
            }
        }
        return Format.bodyWeight(kg: kg, unit: unit)
    }

    func magnitude(_ kg: Double) -> String {
        // A fractional pound is meaningful for a small change in a stone-and-pounds reading.
        let smallChangeInStone = unit == .stone && abs(value(kg: kg)) < 14
        return smallChangeInStone ? Format.bodyWeight(kg: abs(kg), unit: .lb) : formatted(abs(kg))
    }

    func offset(_ kg: Double) -> String {
        guard (value(kg: kg) * 10).rounded() != 0 else { return magnitude(kg) }
        return (kg < 0 ? "−" : "+") + magnitude(kg)
    }

    func entryLabel(kg: Double) -> String {
        guard unit == .stone else { return Format.bodyWeight(kg: kg, unit: unit) }
        // The shared display rounds stone readings to whole pounds. Every ruler tick needs to be visible.
        let tenths = (value(kg: kg) * 10).rounded()
        let stones = Int(tenths / 140)
        let remainder = (tenths - Double(stones) * 140) / 10
        return "\(stones) st \(Format.bodyWeight(kg: kilograms(remainder), unit: .lb))"
    }

    func fields(kg: Double, locale: Locale) -> (main: String, pounds: String) {
        let format = FloatingPointFormatStyle<Double>.number.grouping(.never).precision(.fractionLength(0...2)).locale(locale)
        let value = value(kg: kg)
        guard unit == .stone else { return (value.formatted(format), "") }
        let total = (value * 100).rounded() / 100
        let stone = floor(total / 14)
        return (stone.formatted(format), (total - stone * 14).formatted(format))
    }

    func stepped(kg: Double, ticks: Int) -> Double {
        let index = (value(kg: kg) / tick).rounded() + Double(ticks)
        return min(Self.maximumKg, kilograms(max(1, index) * tick))
    }

    /// For stone entry the two fields are stone and remaining pounds. The ruler always moves in pounds.
    func typedKg(main: String, pounds: String = "", locale: Locale = .current) -> Double? {
        func number(_ text: String) -> Double? {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalised = trimmed.replacingOccurrences(of: locale.decimalSeparator ?? ".", with: ".")
            guard !normalised.isEmpty, normalised.allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }
            return Double(normalised)
        }
        guard let amount = number(main) else { return nil }
        var total = amount
        if unit == .stone {
            guard amount.rounded() == amount, let remainder = number(pounds.isEmpty ? "0" : pounds), remainder < 14 else { return nil }
            total = amount * 14 + remainder
        }
        let kg = kilograms(total)
        return kg > 0 && kg <= Self.maximumKg ? kg : nil
    }
}
