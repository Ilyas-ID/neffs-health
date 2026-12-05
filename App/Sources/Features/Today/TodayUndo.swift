import SwiftData
import SwiftUI

/// The last quick change made from Today (water added, an entry removed), kept just long enough to
/// offer Undo. One toast at a time: a newer change replaces the older one.
@Observable
final class TodayToasts {
    struct Toast: Identifiable {
        let id = UUID()
        let symbol: String
        let message: String
        fileprivate let undo: () -> Void
    }

    private(set) var toast: Toast?

    /// Water added from the quick menu. Undo takes back exactly that amount on that day.
    func waterAdded(_ amount: Int, total: Int, target: Int, day: Date, in context: ModelContext) {
        let pair = Format.water(ml: total, target: target)
        let message = "Added \(Format.water(ml: amount)) \u{00B7} \(pair.amount) of \(pair.target)"
        show(Toast(symbol: "drop.fill", message: message) {
            _ = context.addWater(-amount, day: day)
        })
        AccessibilityNotification.Announcement("\(message). Undo available.").post()
    }

    /// A detailed session waiting for the user to confirm its removal: it holds sets that cannot be rebuilt
    /// from a toast, so it is asked about first, as on the Train tab.
    var workoutToConfirm: Workout?

    /// Removes a food entry and offers Undo, which puts back a copy with the same details and items, and
    /// points any plan it was logged from at the copy again.
    func removed(_ log: FoodLog, in context: ModelContext) {
        let title = log.title
        let plans = ((try? context.fetch(FetchDescriptor<PlannedMeal>())) ?? [])
            .filter { $0.log?.persistentModelID == log.persistentModelID }
        let copy = FoodLog(day: log.day, slot: log.slot, title: log.title, nutrition: log.nutrition, servings: log.servings,
                           source: log.source, note: log.note, imageName: log.imageName, photo: log.photo, meal: log.meal)
        copy.id = log.id
        copy.loggedAt = log.loggedAt
        let items = log.items.sorted { $0.order < $1.order }.map {
            (name: $0.name, grams: $0.grams, nutrition: $0.nutrition, food: $0.food, order: $0.order)
        }
        withAnimation(.snappy) { context.deleteLog(log) }
        offerUndo(title) {
            context.insert(copy)
            for item in items {
                let restored = FoodLogItem(name: item.name, grams: item.grams, nutrition: item.nutrition, food: item.food, order: item.order)
                context.insert(restored)
                restored.log = copy
            }
            for plan in plans where plan.log == nil { plan.log = copy }
            context.saveQuietly()
        }
    }

    /// Removes a planned meal and offers Undo.
    func removed(_ plan: PlannedMeal, in context: ModelContext) {
        guard let meal = plan.meal else {
            context.delete(plan)
            context.saveQuietly()
            return
        }
        let restored = PlannedMeal(day: plan.day, slot: plan.slot, meal: meal, servings: plan.servings, order: plan.order)
        restored.log = plan.log
        withAnimation(.snappy) { context.delete(plan) }
        context.saveQuietly()
        offerUndo(meal.name) {
            context.insert(restored)
            context.saveQuietly()
        }
    }

    /// Removes a workout. A bare check-in offers Undo; a session with logged sets asks first.
    func removed(_ workout: Workout, in context: ModelContext) {
        guard !workout.isDetailed else {
            workoutToConfirm = workout
            return
        }
        let copy = Workout(day: workout.day, kind: workout.kind, title: workout.title, startedAt: workout.startedAt)
        copy.id = workout.id
        copy.endedAt = workout.endedAt
        copy.durationMinutes = workout.durationMinutes
        copy.effort = workout.effort
        copy.note = workout.note
        copy.routineSlug = workout.routineSlug
        let title = workout.displayTitle
        withAnimation(.snappy) { context.delete(workout) }
        context.saveQuietly()
        offerUndo(title) {
            context.insert(copy)
            context.saveQuietly()
        }
    }

    /// Deletes a detailed session the user has confirmed.
    func confirmRemoval(of workout: Workout, in context: ModelContext) {
        // A session with ticked sets may still have a "Rest over" alert waiting.
        RestAlert.cancel(workoutID: workout.id)
        withAnimation(.snappy) { context.delete(workout) }
        context.saveQuietly()
        Haptics.tap()
        workoutToConfirm = nil
    }

    private func offerUndo(_ title: String, restore: @escaping () -> Void) {
        Haptics.tap()
        let message = "Removed \(title)"
        show(Toast(symbol: "trash", message: message, undo: restore))
        AccessibilityNotification.Announcement("\(message). Undo available.").post()
    }

    func undo() {
        guard let toast else { return }
        withAnimation(.snappy) {
            toast.undo()
            self.toast = nil
        }
        Haptics.tap()
    }

    func dismiss() {
        guard toast != nil else { return }
        withAnimation(.snappy) { toast = nil }
    }

    private func show(_ toast: Toast) {
        withAnimation(.snappy) { self.toast = toast }
    }
}

/// The confirmation capsule: what just happened, with an Undo.
struct TodayToastView: View {
    let toast: TodayToasts.Toast
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: toast.symbol).foregroundStyle(.inkSecondary)
            Text(toast.message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.ink)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.xs)
            Button("Undo", action: onUndo)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.brand)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.xxs)
        .background(.surface, in: .capsule)
        .overlay { Capsule().strokeBorder(.hairline, lineWidth: 1) }
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Undo", onUndo)
    }
}
