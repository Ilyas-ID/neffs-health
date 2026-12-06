import Foundation

nonisolated extension Format {
    /// U+00A0. Joins a figure to its unit so a line never breaks between them ("47.5 kg", "10 pm").
    static let unitSpace = "\u{00A0}"

    private static let looseUnit = try! NSRegularExpression(
        pattern: #"([0-9]) (kg|g|mg|micrograms?|kcal|ml|mmol/L|mmol/mol|mmHg|bpm|units?|cm|L|am|pm|minutes?|hours?|reps)\b"#)

    /// Swaps the plain space between a figure and its unit for `unitSpace`, for copy that comes from
    /// data files and so cannot be written with the non-breaking space by hand.
    static func keepingUnitsTogether(_ text: String) -> String {
        looseUnit.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                           withTemplate: "$1" + unitSpace + "$2")
    }
}
