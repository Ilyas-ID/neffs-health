import SwiftData
import SwiftUI

struct TodayMealsHeader: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Meals").font(.sectionTitle).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.s)
            Button {
                router.tab = .meals
            } label: {
                Text("Plan")
                    .font(.subheadline.weight(.medium))
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(.rect)
            }
            .padding(.vertical, -Space.xs)
            .accessibilityLabel("Plan meals")
        }
    }
}

/// The ways to log food, in one order wherever they are offered. `slot` is nil for the navigation bar's
/// Add menu, which picks the meal from the time of day at the moment of the tap.
struct TodayCaptureActions: View {
    @Environment(AppRouter.self) private var router
    let day: Date
    var slot: MealSlot?

    var body: some View {
        Button("Snap a meal", systemImage: "camera") { capture(.camera) }
        Button("Choose a photo", systemImage: "photo") { capture(.library) }
        Button("Describe a meal", systemImage: "text.bubble") { capture(.describe) }
        Button("Search food", systemImage: "magnifyingglass") { router.logFood(slot: slot, day: day) }
    }

    private func capture(_ mode: CaptureMode) {
        router.present(.capture(day: day, slot: slot ?? .suggested(), mode: mode))
    }
}

struct TodaySlotActions: View {
    @Environment(AppRouter.self) private var router
    let day: Date
    let slot: MealSlot

    private var planButton: some View {
        Button("Plan a meal", systemImage: "calendar.badge.plus") { router.present(.planMeal(day: day, slot: slot)) }
    }

    var body: some View {
        if day.isAfterToday {
            // A day that has not started can only be planned.
            planButton
        } else {
            TodayCaptureActions(day: day, slot: slot)
            Section { planButton }
        }
    }
}

struct TodaySlotAddButton: View {
    @Environment(AppRouter.self) private var router
    let day: Date
    let slot: MealSlot

    var body: some View {
        Menu {
            TodaySlotActions(day: day, slot: slot)
        } label: {
            Image(systemName: "plus")
                .font(.body.weight(.semibold))
                .frame(width: 40, height: 40)
                .foregroundStyle(.brand)
                .background(.brandWash, in: .circle)
                .frame(minWidth: 44, minHeight: 44)
        } primaryAction: {
            // A day that has not started can only be planned.
            if day.isAfterToday { router.present(.planMeal(day: day, slot: slot)) } else { router.logFood(slot: slot, day: day) }
        }
        .accessibilityLabel(day.isAfterToday ? "Plan \(slot.title.lowercased())" : "Add to \(slot.title)")
    }
}

struct TodaySlotEntries: View {
    let logs: [FoodLog]
    let planned: [PlannedMeal]

    var body: some View {
        ForEach(logs) { log in
            TodayLoggedRow(log: log)
                .todayLogContextMenu(log)
        }
        ForEach(planned) { plan in
            TodayPlannedRow(plan: plan)
                .contextMenu { TodayPlanActions(plan: plan) }
        }
    }
}

struct TodayLoggedRow: View {
    @Environment(AppRouter.self) private var router
    let log: FoodLog
    var caption: String?

    var body: some View {
        Button { router.present(.editLog(log)) } label: {
            MealRow(image: MealImage(log: log), title: log.title, nutrition: log.nutrition, caption: caption, detail: amount)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Edit this entry")
    }

    /// How much, worded as on the log sheet. A plain one-serving meal says nothing, and an untitled
    /// quick add would only repeat its title.
    private var amount: String? {
        if log.source == .meal, log.servings == 1 { return nil }
        let text = RecentLogs.amountDescription(of: log)
        return text == log.title ? nil : text
    }
}

struct TodayLogActions: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(TodayToasts.self) private var toasts
    let log: FoodLog

    var body: some View {
        Button("Edit", systemImage: "pencil") { router.present(.editLog(log)) }
        Button("Delete", systemImage: "trash", role: .destructive) {
            // Through deleteLog so a plan that was logged as this entry goes back to planned.
            toasts.removed(log, in: context)
        }
        .tint(.destructive)
    }
}

extension View {
    /// Long-press Edit and Delete for a logged entry. Delete acts at once and Today offers Undo.
    func todayLogContextMenu(_ log: FoodLog) -> some View {
        contextMenu { TodayLogActions(log: log) }
    }
}

struct TodayPlannedRow: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    let plan: PlannedMeal
    var caption = "Planned"

    var body: some View {
        if let meal = plan.meal {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
                : AnyLayout(HStackLayout(spacing: Space.s))
            layout {
                Button { router.present(.plannedMeal(plan)) } label: {
                    MealRow(image: MealImage(meal: meal), title: meal.name, nutrition: plan.nutrition,
                            caption: caption, isPlanned: true)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the meal and its plan")
                TodayLogPlanButton(plan: plan)
            }
        }
    }
}

struct TodayLogPlanButton: View {
    @Environment(\.modelContext) private var context
    let plan: PlannedMeal

    var body: some View {
        // You cannot mark a meal eaten before its day.
        if !plan.day.isAfterToday {
            Button {
                withAnimation(.smooth) { _ = context.logPlanned(plan) }
                Haptics.success()
            } label: {
                Text("Log")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, Space.m)
                    .frame(minHeight: 40)
                    .foregroundStyle(.brand)
                    .background(.brandWash, in: .capsule)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Log \(plan.meal?.name ?? "planned meal")")
        }
    }
}

struct TodayRemovePlanButton: View {
    @Environment(\.modelContext) private var context
    @Environment(TodayToasts.self) private var toasts
    let plan: PlannedMeal

    var body: some View {
        Button("Remove from plan", systemImage: "minus.circle", role: .destructive) {
            toasts.removed(plan, in: context)
        }
        .tint(.destructive)
    }
}

struct TodayPlanActions: View {
    @Environment(AppRouter.self) private var router
    let plan: PlannedMeal

    var body: some View {
        // The same picker as the Meals tab: right for the slot, best fits first, nutrition on every row.
        Button("Swap", systemImage: "arrow.triangle.2.circlepath") { router.present(.swapMeal(plan)) }
        TodayRemovePlanButton(plan: plan)
    }
}
