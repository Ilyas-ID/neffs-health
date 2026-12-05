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

    /// True when a change rounds to nothing at the one decimal the app shows.
    func isUnchanged(_ kg: Double) -> Bool { (value(kg: kg) * 10).rounded() == 0 }

    func offset(_ kg: Double) -> String {
        guard !isUnchanged(kg) else { return magnitude(kg) }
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
        let format = FloatingPointFormatStyle<Double>.number.grouping(.never).precision(.fractionLength(0...1)).locale(locale)
        let value = value(kg: kg)
        guard unit == .stone else { return (value.formatted(format), "") }
        let total = (value * 10).rounded() / 10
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

    /// Keeps typed text to digits and at most one separator with `decimals` digits after it. Weights are
    /// shown to one decimal everywhere, so a second decimal would be saved but never visible, and the
    /// ruler could not land on it.
    static func sanitised(_ text: String, decimals: Int, locale: Locale = .current) -> String {
        let separator = Character(locale.decimalSeparator ?? ".")
        var result = ""
        var seenSeparator = false
        var fraction = 0
        for character in text {
            if character.isNumber, character.isASCII {
                if seenSeparator {
                    guard fraction < decimals else { continue }
                    fraction += 1
                } else if result.filter(\.isNumber).count >= 4 {
                    continue
                }
                result.append(character)
            } else if character == separator || character == "." || character == "," {
                // A whole-number field ends at the separator; otherwise the digits after it would be
                // read as part of the integer.
                if decimals == 0 { break }
                guard !seenSeparator else { continue }
                seenSeparator = true
                result.append(separator)
            }
        }
        return result
    }

    /// Where the cursor sits between two ticks when the value is not exactly on one, in ticks.
    func tickFraction(kg: Double) -> Double {
        let exact = value(kg: kg) / tick
        return exact - exact.rounded()
    }
}
