import SwiftUI

/// Energy and macros for the day: a ring for calories, bars for protein, carbs and fat.
struct EnergyCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var eaten: Nutrition
    var targets: Nutrition

    private var remaining: Double { targets.kcal - eaten.kcal }
    private var isOver: Bool { remaining < 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: Space.l) {
                    ring
                    macros
                }
            } else {
                HStack(spacing: Space.l) {
                    ring
                    macros
                }
            }
            Rectangle().fill(.hairline).frame(height: 1)
            HStack {
                footerItem("Eaten", value: "\(Format.kcal(eaten.kcal)) kcal")
                Spacer()
                footerItem("Fibre", value: "\(Format.grams(eaten.fibre)) / \(Format.grams(targets.fibre)) g")
                Spacer()
                footerItem("Target", value: "\(Format.kcal(targets.kcal)) kcal")
            }
        }
        .card()
    }

    private var ring: some View {
        ZStack {
            ProgressRing(
                progress: targets.kcal > 0 ? eaten.kcal / targets.kcal : 0,
                color: .brand,
                lineWidth: 13,
                overColor: .over
            )
            VStack(spacing: 0) {
                Text(Format.kcal(abs(remaining)))
                    .font(.metricLarge)
                    .foregroundStyle(isOver ? Color.over : Color.ink)
                    .contentTransition(.numericText(value: remaining))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(isOver ? "kcal over" : "kcal left")
                    .font(.footnote)
                    .foregroundStyle(.inkSecondary)
            }
            .padding(.horizontal, 22)
        }
        .frame(width: 138, height: 138)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Energy")
        .accessibilityValue("\(Format.kcal(abs(remaining))) kilocalories \(isOver ? "over" : "left") of \(Format.kcal(targets.kcal))")
    }

    private var macros: some View {
        VStack(spacing: Space.m) {
            MacroProgressRow(macro: .protein, value: eaten.protein, target: targets.protein)
            MacroProgressRow(macro: .carbs, value: eaten.carbs, target: targets.carbs)
            MacroProgressRow(macro: .fat, value: eaten.fat, target: targets.fat)
        }
    }

    private func footerItem(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.inkTertiary)
            Text(value)
                .font(.metricCaption)
                .foregroundStyle(.inkSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}
