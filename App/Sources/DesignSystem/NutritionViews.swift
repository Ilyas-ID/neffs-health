import SwiftUI

/// A macro with its amount, target and a slim bar: "Protein  112 / 160 g".
struct MacroProgressRow: View {
    var macro: Macro
    var value: Double
    var target: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(macro.title)
                    .font(.label)
                    .foregroundStyle(.inkSecondary)
                Spacer(minLength: 4)
                Text(Format.grams(value))
                    .font(.metricSmall)
                    .foregroundStyle(.ink)
                    .contentTransition(.numericText(value: value))
                Text("/ \(Format.grams(target)) g")
                    .font(.footnote)
                    .foregroundStyle(.inkTertiary)
            }
            ProgressBar(progress: target > 0 ? value / target : 0, color: macro.color)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(macro.title)
        .accessibilityValue("\(Format.grams(value)) of \(Format.grams(target)) grams")
    }
}

/// The compact nutrition line used on meal cards and log rows: "640 kcal · 48 g protein".
struct NutritionLine: View {
    var nutrition: Nutrition
    var showsAllMacros = false

    var body: some View {
        // One line while every part fits at full size. Otherwise (large text, narrow grid cards,
        // rows beside a thumbnail) the parts flow as a paragraph and wrap between amounts, so a
        // value is never cut to "66…".
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.xxs) {
                Text(verbatim: "\(Format.kcal(nutrition.kcal)) kcal")
                    .foregroundStyle(.ink)
                dot
                Text(verbatim: "\(Format.grams(nutrition.protein)) g protein")
                    .foregroundStyle(Color.protein)
                if showsAllMacros {
                    dot
                    Text(verbatim: "\(Format.grams(nutrition.carbs)) g carbs")
                    dot
                    Text(verbatim: "\(Format.grams(nutrition.fat)) g fat")
                }
            }
            .lineLimit(1)
            wrappingLine
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.metricCaption)
        .foregroundStyle(.inkSecondary)
        .accessibilityElement(children: .combine)
    }

    private var dot: some View {
        Text(verbatim: "·").foregroundStyle(.inkTertiary)
    }

    /// A non-breaking space keeps each number with its unit, and each separator stays at the end
    /// of the line before it, so no line starts with a dot. Built by interpolation, not `Text + Text`.
    private var wrappingLine: Text {
        let kcal = Text(verbatim: "\(Format.kcal(nutrition.kcal))\u{00A0}kcal").foregroundStyle(.ink)
        let protein = Text(verbatim: "\(Format.grams(nutrition.protein))\u{00A0}g protein").foregroundStyle(Color.protein)
        let separator = Text(verbatim: "\u{00A0}·").foregroundStyle(.inkTertiary)
        guard showsAllMacros else { return Text("\(kcal)\(separator) \(protein)") }
        let carbs = Text(verbatim: "\(Format.grams(nutrition.carbs))\u{00A0}g carbs")
        let fat = Text(verbatim: "\(Format.grams(nutrition.fat))\u{00A0}g fat")
        return Text("\(kcal)\(separator) \(protein)\(separator) \(carbs)\(separator) \(fat)")
    }
}

/// Macro amounts for meal detail and summaries. Protein, carbs and fat carry the swatch MacroSplitBar
/// uses; fibre is a plain figure. Side by side when every
/// label and number fits on one line; otherwise one macro per row, so a label or a number never
/// breaks mid-word at large text sizes.
struct MacroTriplet: View {
    var nutrition: Nutrition
    var includesFibre = true

    private var macros: [Macro] { includesFibre ? Macro.allCases : [.protein, .carbs, .fat] }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            EqualWidthColumns(spacing: Space.xs) {
                ForEach(macros) { macro in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        label(macro)
                        amount(macro)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(macro.title)
                    .accessibilityValue("\(Format.grams(macro.value(in: nutrition))) grams")
                }
            }
            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(macros) { macro in
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        label(macro)
                        Spacer(minLength: Space.xs)
                        amount(macro)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(macro.title)
                    .accessibilityValue("\(Format.grams(macro.value(in: nutrition))) grams")
                }
            }
            // Last resort for very narrow cards at the largest sizes: label above amount, and both may wrap
            // rather than clip.
            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(macros) { macro in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        label(macro, wraps: true)
                        amount(macro, wraps: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(macro.title)
                    .accessibilityValue("\(Format.grams(macro.value(in: nutrition))) grams")
                }
            }
        }
    }

    @ScaledMetric(relativeTo: .caption) private var dotSize: CGFloat = 7

    private func label(_ macro: Macro, wraps: Bool = false) -> some View {
        HStack(spacing: Space.xxs) {
            // Only the macros MacroSplitBar draws get a swatch, so the markers read as its legend.
            // Fibre keeps the slot, invisible, so every title lines up in the stacked layouts.
            Circle().fill(macro.color).frame(width: dotSize, height: dotSize)
                .opacity(macro == .fibre ? 0 : 1)
            Text(macro.title)
                .font(.caption)
                .foregroundStyle(.inkSecondary)
                .lineLimit(wraps ? nil : 1)
        }
    }

    // Number and unit are measured at full width, so a value such as 3.7 never wraps at the point.
    private func amount(_ macro: Macro, wraps: Bool = false) -> some View {
        let value = macro.value(in: nutrition)
        return HStack(alignment: .firstTextBaseline, spacing: Space.xxs / 2) {
            Text(Format.grams(value))
                .font(.metric)
                .foregroundStyle(.ink)
                .contentTransition(.numericText(value: value))
            Text("g")
                .font(.footnote)
                .foregroundStyle(.inkTertiary)
        }
        .lineLimit(wraps ? nil : 1)
        .fixedSize(horizontal: !wraps, vertical: true)
    }
}

/// A thin bar split by where the energy comes from: protein, carbs, fat.
struct MacroSplitBar: View {
    var nutrition: Nutrition
    var height: CGFloat = 8

    var body: some View {
        let shares = nutrition.macroShares
        GeometryReader { proxy in
            HStack(spacing: 2) {
                segment(.protein, share: shares.protein, width: proxy.size.width)
                segment(.carbs, share: shares.carbs, width: proxy.size.width)
                segment(.fat, share: shares.fat, width: proxy.size.width)
            }
        }
        .frame(height: height)
        .clipShape(.capsule)
        .background(.sunken, in: .capsule)
        .accessibilityHidden(true)
    }

    private func segment(_ color: Color, share: Double, width: CGFloat) -> some View {
        Rectangle()
            .fill(color)
            .frame(width: max(0, (width - 4) * share))
    }
}

/// Equal-width columns whose ideal width is the widest column times the count, so ViewThatFits
/// offers the columns only when every column can show its label and amount in full. An HStack
/// reports the sum of its columns' ideal widths but then splits the space equally, which cut
/// "Protein" to "Prot…" at AX1.
private struct EqualWidthColumns: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let count = CGFloat(subviews.count)
        let gaps = spacing * (count - 1)
        let ideal = (subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0) * count + gaps
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? ideal
        let column = max(0, (width - gaps) / count)
        let height = subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let count = CGFloat(subviews.count)
        let column = max(0, (bounds.width - spacing * (count - 1)) / count)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + CGFloat(index) * (column + spacing), y: bounds.minY),
                          anchor: .topLeading, proposal: ProposedViewSize(width: column, height: nil))
        }
    }
}
