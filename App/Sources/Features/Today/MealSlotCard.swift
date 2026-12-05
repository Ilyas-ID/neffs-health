import SwiftData
import SwiftUI

/// One meal slot on the Today screen: what was eaten, what is planned, and a button to add more.
struct MealSlotCard: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    var day: Date
    var slot: MealSlot
    var logs: [FoodLog]
    var planned: [PlannedMeal]

    private var subtotal: Nutrition { logs.map(\.nutrition).total() }
    private var isEmpty: Bool { logs.isEmpty && planned.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            header
            ForEach(logs) { log in
                Button {
                    router.present(.editLog(log))
                } label: {
                    MealRow(
                        image: MealImage(log: log),
                        title: log.title,
                        nutrition: log.nutrition
                    )
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Edit", systemImage: "pencil") { router.present(.editLog(log)) }
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        withAnimation(.snappy) { context.delete(log) }
                        context.saveQuietly()
                    }
                }
            }
            ForEach(planned) { plan in
                if let meal = plan.meal {
                    HStack(spacing: Space.s) {
                        Button {
                            router.present(.meal(meal, day: day, slot: slot))
                        } label: {
                            MealRow(
                                image: MealImage(meal: meal),
                                title: meal.name,
                                nutrition: plan.nutrition,
                                caption: "Planned",
                                isPlanned: true
                            )
                        }
                        .buttonStyle(.plain)
                        Button {
                            withAnimation(.smooth) { _ = context.markEaten(plan) }
                            Haptics.success()
                        } label: {
                            Text("Log")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, Space.m)
                                .frame(minHeight: 40)
                                .foregroundStyle(.brand)
                                .background(.brandWash, in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Log \(meal.name)")
                    }
                    .contextMenu {
                        Button("Swap", systemImage: "arrow.triangle.2.circlepath") {
                            context.delete(plan)
                            context.saveQuietly()
                            router.present(.planMeal(day: day, slot: slot))
                        }
                        Button("Remove from plan", systemImage: "minus.circle", role: .destructive) {
                            withAnimation(.snappy) { context.delete(plan) }
                            context.saveQuietly()
                        }
                    }
                }
            }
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
                    Text("Nothing logged yet")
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
            Menu {
                Button("Search food", systemImage: "magnifyingglass") {
                    router.present(.logFood(day: day, slot: slot))
                }
                Button("Snap a meal", systemImage: "camera") {
                    router.present(.capture(day: day, slot: slot, mode: .camera))
                }
                Button("Describe a meal", systemImage: "text.bubble") {
                    router.present(.capture(day: day, slot: slot, mode: .describe))
                }
                Button("Plan a meal", systemImage: "calendar.badge.plus") {
                    router.present(.planMeal(day: day, slot: slot))
                }
            } label: {
                Image(systemName: "plus")
                    .font(.body.weight(.semibold))
                    .frame(width: 40, height: 40)
                    .foregroundStyle(.brand)
                    .background(.brandWash, in: .circle)
            } primaryAction: {
                router.present(.logFood(day: day, slot: slot))
            }
            .accessibilityLabel("Add to \(slot.title)")
        }
    }
}

/// A meal or logged entry as a row: thumbnail, name, and its nutrition line.
struct MealRow: View {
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
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                NutritionLine(nutrition: nutrition)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}
