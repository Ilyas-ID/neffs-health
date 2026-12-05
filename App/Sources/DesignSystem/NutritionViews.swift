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
        HStack(spacing: 6) {
            Text("\(Format.kcal(nutrition.kcal)) kcal")
                .foregroundStyle(.ink)
            dot
            Text("\(Format.grams(nutrition.protein)) g protein")
                .foregroundStyle(Color.protein)
            if showsAllMacros {
                dot
                Text("\(Format.grams(nutrition.carbs)) g carbs")
                dot
                Text("\(Format.grams(nutrition.fat)) g fat")
            }
        }
        .font(.metricCaption)
        .foregroundStyle(.inkSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .accessibilityElement(children: .combine)
    }

    private var dot: some View {
        Text("·").foregroundStyle(.inkTertiary)
    }
}

/// Three macro amounts side by side with coloured markers, for meal detail and summaries.
struct MacroTriplet: View {
    var nutrition: Nutrition
    var includesFibre = true

    private var macros: [Macro] { includesFibre ? Macro.allCases : [.protein, .carbs, .fat] }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(macros) { macro in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Circle().fill(macro.color).frame(width: 7, height: 7)
                        Text(macro.title)
                            .font(.caption)
                            .foregroundStyle(.inkSecondary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(Format.grams(macro.value(in: nutrition)))
                            .font(.metric)
                            .foregroundStyle(.ink)
                            .contentTransition(.numericText(value: macro.value(in: nutrition)))
                        Text("g")
                            .font(.footnote)
                            .foregroundStyle(.inkTertiary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(macro.title)
                .accessibilityValue("\(Format.grams(macro.value(in: nutrition))) grams")
            }
        }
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
