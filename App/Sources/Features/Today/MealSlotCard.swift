import SwiftData
import SwiftUI

/// One meal slot on the Today screen: what was eaten, what is planned, and a button to add more.
struct MealSlotCard: View {
    var day: Date
    var slot: MealSlot
    var logs: [FoodLog]
    var planned: [PlannedMeal]
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var iconWidth = 24.0

    private var subtotal: Nutrition { logs.map(\.nutrition).displayTotal() }
    private var plannedKcal: Double { planned.map(\.nutrition).displayTotal().kcal }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            header
            TodaySlotEntries(logs: logs, planned: planned)
        }
        .card(padding: Space.m)
        .animation(.snappy, value: logs.count)
        .animation(.snappy, value: planned.count)
    }

    private var header: some View {
        HStack(spacing: Space.xs) {
            // At accessibility sizes the glyph would outgrow its column and touch the text, so the title takes the width.
            if !typeSize.isAccessibilitySize {
                Image(systemName: slot.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.brand)
                    .frame(width: iconWidth)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(slot.title)
                    .font(.headline)
                    .foregroundStyle(.ink)
                if !logs.isEmpty {
                    // Non-breaking spaces keep each number with its unit when the line wraps.
                    Text("\(Format.kcal(subtotal.kcal))\u{00A0}kcal · \(Format.grams(subtotal.protein))\u{00A0}g protein")
                        .font(.metricCaption)
                        .foregroundStyle(.inkSecondary)
                        .contentTransition(.numericText(value: subtotal.kcal))
                } else if !planned.isEmpty {
                    // A slot with only plans keeps a second line, so the header does not jump when its last log goes.
                    Text("\(Format.kcal(plannedKcal))\u{00A0}kcal planned")
                        .font(.metricCaption)
                        .foregroundStyle(.inkSecondary)
                        .contentTransition(.numericText(value: plannedKcal))
                } else {
                    Text(day.isAfterToday ? "Nothing planned yet" : "Nothing logged yet")
                        .font(.subheadline)
                        .foregroundStyle(.inkTertiary)
                }
            }
            Spacer(minLength: Space.xs)
            TodaySlotAddButton(day: day, slot: slot)
        }
    }
}

/// A meal or logged entry as a row: thumbnail, name, and its nutrition line.
struct MealRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var image: MealImage
    var title: String
    var nutrition: Nutrition
    var caption: String?
    /// Planned meals are shown muted; they come to full colour once logged.
    var isPlanned = false
    /// How much was logged ("110 g"), so repeat entries of one food can be told apart.
    var detail: String? = nil

    var body: some View {
        HStack(spacing: Space.s) {
            image
                .frame(width: 58, height: 58)
                .clipShape(.rect(cornerRadius: 15, style: .continuous))
                .saturation(isPlanned ? 0.35 : 1)
                .opacity(isPlanned ? 0.7 : 1)
            VStack(alignment: .leading, spacing: 3) {
                if let caption {
                    Text(caption)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.brand)
                }
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.ink)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .multilineTextAlignment(.leading)
                if let detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.inkSecondary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                }
                if typeSize.isAccessibilitySize {
                    Text("\(Format.kcal(nutrition.kcal))\u{00A0}kcal · \(Format.grams(nutrition.protein))\u{00A0}g protein")
                        .font(.metricCaption)
                        .foregroundStyle(.inkSecondary)
                        .contentTransition(.numericText())
                } else {
                    NutritionLine(nutrition: nutrition)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
