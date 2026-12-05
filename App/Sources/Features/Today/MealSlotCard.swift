import SwiftData
import SwiftUI

/// One meal slot on the Today screen: what was eaten, what is planned, and a button to add more.
struct MealSlotCard: View {
    var day: Date
    var slot: MealSlot
    var logs: [FoodLog]
    var planned: [PlannedMeal]
    @Environment(\.dynamicTypeSize) private var typeSize

    /// What the slot adds up to. On a later day that is the plan, since nothing can be eaten yet.
    private var subtotal: Nutrition {
        (day.isAfterToday ? logs.map(\.nutrition) + planned.map(\.nutrition) : logs.map(\.nutrition)).total()
    }
    private var entryCount: Int { day.isAfterToday ? logs.count + planned.count : logs.count }
    private var isEmpty: Bool { logs.isEmpty && planned.isEmpty }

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
            // Decorative: the title names the slot. At accessibility sizes the glyph outgrows its
            // column and runs into the subtitle, and the width is better spent on the text.
            if !typeSize.isAccessibilitySize {
                Image(systemName: slot.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.brand)
                    .frame(width: 24)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(slot.title)
                    .font(.headline)
                    .foregroundStyle(.ink)
                if isEmpty {
                    Text(day.isAfterToday ? "Nothing planned yet" : "Nothing logged yet")
                        .font(.subheadline)
                        .foregroundStyle(.inkTertiary)
                } else if entryCount > 1 {
                    // A single entry already shows its own nutrition below; only sum when there is something to add up.
                    Text("\(Format.kcal(subtotal.kcal))\u{00A0}kcal\u{00A0}· \(Format.grams(subtotal.protein))\u{00A0}g protein")
                        .font(.metricCaption)
                        .foregroundStyle(.inkSecondary)
                        .contentTransition(.numericText(value: subtotal.kcal))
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

    var body: some View {
        HStack(spacing: Space.s) {
            image
                .frame(width: 58, height: 58)
                .clipShape(.rect(cornerRadius: Radius.thumbnail, style: .continuous))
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
                if typeSize.isAccessibilitySize {
                    Text("\(Format.kcal(nutrition.kcal))\u{00A0}kcal\u{00A0}· \(Format.grams(nutrition.protein))\u{00A0}g protein")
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
