import SwiftData
import SwiftUI

/// One meal slot on the Today screen: what was eaten, what is planned, and a button to add more.
struct MealSlotCard: View {
    var day: Date
    var slot: MealSlot
    var logs: [FoodLog]
    var planned: [PlannedMeal]

    private var subtotal: Nutrition { logs.map(\.nutrition).total() }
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
            Image(systemName: slot.symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.brand)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(slot.title)
                    .font(.headline)
                    .foregroundStyle(.ink)
                if isEmpty {
                    Text(day.isAfterToday ? "Nothing planned yet" : "Nothing logged yet")
                        .font(.subheadline)
                        .foregroundStyle(.inkTertiary)
                } else if !logs.isEmpty {
                    Text("\(Format.kcal(subtotal.kcal)) kcal · \(Format.grams(subtotal.protein)) g protein")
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
                if typeSize.isAccessibilitySize {
                    Text("\(Format.kcal(nutrition.kcal)) kcal · \(Format.grams(nutrition.protein)) g protein")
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
