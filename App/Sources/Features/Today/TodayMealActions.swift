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

struct TodaySlotActions: View {
    @Environment(AppRouter.self) private var router
    let day: Date
    let slot: MealSlot

    var body: some View {
        if !day.isAfterToday {
            Button("Search food", systemImage: "magnifyingglass") { router.logFood(slot: slot, day: day) }
            Button("Snap a meal", systemImage: "camera") { router.present(.capture(day: day, slot: slot, mode: .camera)) }
            Button("Describe a meal", systemImage: "text.bubble") { router.present(.capture(day: day, slot: slot, mode: .describe)) }
        }
        Button("Plan a meal", systemImage: "calendar.badge.plus") { router.present(.planMeal(day: day, slot: slot)) }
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
    let log: FoodLog
    /// In a List swipe action the destructive role removes the row before the question is answered,
    /// so the swipe copy is tinted instead.
    var inSwipe = false
    let onDelete: () -> Void

    var body: some View {
        Button("Edit", systemImage: "pencil") { router.present(.editLog(log)) }
        if inSwipe {
            Button("Delete", systemImage: "trash", action: onDelete).tint(.destructive)
        } else {
            Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
        }
    }
}

extension View {
    /// Asks before deleting a log, in the same words as Edit entry, because nothing can bring a log back.
    /// Attach it to the row: a dialog declared inside a context menu or swipe action closes with the menu.
    func confirmsLogDeletion(_ log: FoodLog?, isPresented: Binding<Bool>) -> some View {
        modifier(LogDeletionConfirmation(log: log, isPresented: isPresented))
    }

    /// Long-press Edit and Delete for a logged entry, with the delete question kept on the row.
    func todayLogContextMenu(_ log: FoodLog) -> some View {
        modifier(TodayLogContextMenu(log: log))
    }
}

private struct LogDeletionConfirmation: ViewModifier {
    @Environment(\.modelContext) private var context
    let log: FoodLog?
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        content.confirmationDialog("Delete this entry?", isPresented: $isPresented,
                                   titleVisibility: .visible, presenting: log) { log in
            Button("Delete entry", role: .destructive) {
                // Through deleteLog so a plan that was logged as this entry goes back to planned.
                withAnimation(.snappy) { context.deleteLog(log) }
                Haptics.tap()
            }
        } message: { log in
            Text("It will be removed from \(log.day.logDayPhrase). This cannot be undone.")
        }
    }
}

private struct TodayLogContextMenu: ViewModifier {
    let log: FoodLog
    @State private var confirmsDelete = false

    func body(content: Content) -> some View {
        content
            .contextMenu { TodayLogActions(log: log) { confirmsDelete = true } }
            .confirmsLogDeletion(log, isPresented: $confirmsDelete)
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
    let plan: PlannedMeal

    var body: some View {
        Button("Remove from plan", systemImage: "minus.circle", role: .destructive) {
            context.delete(plan)
            context.saveQuietly()
            Haptics.tap()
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
