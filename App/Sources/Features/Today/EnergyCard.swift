import SwiftUI

/// Energy and macros for the day: a ring for calories, bars for protein, carbs and fat.
struct EnergyCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var eaten: Nutrition
    var targets: Nutrition
    /// On a later day nothing can have been eaten yet, so the card shows the plan against the target.
    var isPlan = false

    // Small text-free ring used at accessibility sizes, where the figure moves beside it.
    @ScaledMetric(relativeTo: .largeTitle) private var compactRingSize = 56.0

    private var reading: EnergyReading { EnergyReading(eaten: eaten.kcal, target: targets.kcal) }

    /// Spoken value for the ring: a plan reads against the target without calling anything "left".
    private var spokenValue: String {
        isPlan
            ? "\(Format.kcal(eaten.kcal)) kilocalories planned of \(Format.kcal(targets.kcal))" + (reading.status == .over ? ", over target" : "")
            : reading.spokenValue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Space.l) {
                    compactEnergy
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
                footerItem(isPlan ? "Planned" : "Eaten", value: "\(Format.kcal(eaten.kcal)) kcal")
                Spacer()
                footerItem("Fibre", value: "\(Format.grams(eaten.fibre)) / \(Format.grams(targets.fibre)) g")
                Spacer()
                footerItem("Target", value: "\(Format.kcal(targets.kcal)) kcal")
            }
        }
        .card()
    }

    private func progressRing(lineWidth: CGFloat) -> some View {
        ProgressRing(progress: reading.ringProgress, color: .brand, lineWidth: lineWidth, overColor: .over)
    }

    /// The figure and its label. On target the exact number is already in the footer, so the ring says so.
    @ViewBuilder
    private func figure(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            if isPlan {
                Text(Format.kcal(eaten.kcal))
                    .font(.metricLarge)
                    .foregroundStyle(reading.status == .over ? Color.over : Color.ink)
                    .contentTransition(.numericText(value: eaten.kcal))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("kcal planned")
                    .font(.footnote)
                    .foregroundStyle(.inkSecondary)
            } else if reading.status == .onTarget {
                Image(systemName: "checkmark")
                    .font(.title.weight(.semibold))
                    .foregroundStyle(.brand)
                    .accessibilityHidden(true)
                Text("On target")
                    .font(.footnote)
                    .foregroundStyle(.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            } else {
                Text(Format.kcal(abs(reading.remaining)))
                    .font(.metricLarge)
                    .foregroundStyle(reading.status == .over ? Color.over : Color.ink)
                    .contentTransition(.numericText(value: reading.remaining))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(reading.status == .over ? "kcal over" : "kcal left")
                    .font(.footnote)
                    .foregroundStyle(.inkSecondary)
            }
        }
        .animation(.smooth, value: reading.status)
    }

    private var ring: some View {
        ZStack {
            progressRing(lineWidth: 13)
            figure(alignment: .center)
                .padding(.horizontal, 22)
        }
        .frame(width: 138, height: 138)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Energy")
        .accessibilityValue(spokenValue)
    }

    /// At accessibility sizes no text fits inside a ring, so a small ring sits beside the figure.
    private var compactEnergy: some View {
        HStack(spacing: Space.m) {
            progressRing(lineWidth: 10)
                .frame(width: compactRingSize, height: compactRingSize)
            figure(alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Energy")
        .accessibilityValue(spokenValue)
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
