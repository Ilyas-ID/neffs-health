import SwiftData
import SwiftUI

extension Coach.Target {
    /// Completed working sets still occupy their place in the rep sequence.
    func pendingChanges(in entry: WorkoutExercise) -> [(set: WorkoutSet, reps: Int)] {
        entry.sortedSets.filter { !$0.isWarmup }.enumerated().compactMap { index, set in
            let goal = reps.indices.contains(index) ? reps[index] : set.reps
            guard !set.isDone, set.weightKg != weightKg || set.reps != goal else { return nil }
            return (set, goal)
        }
    }

    func apply(to entry: WorkoutExercise, in context: ModelContext) {
        for (set, goal) in pendingChanges(in: entry) {
            set.weightKg = weightKg
            set.reps = goal
        }
        context.saveQuietly()
    }
}

struct CoachTargetLine: View {
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: WorkoutExercise
    @State private var target: Coach.Target?
    @State private var expanded = false

    private struct QueryKey: Equatable {
        var entry: PersistentIdentifier
        var count: Int
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            if let target {
                HStack(spacing: Space.xs) {
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy) { expanded.toggle() }
                    } label: {
                        Label {
                            Text("Aim for \(target.headline)").foregroundStyle(.ink)
                                .contentTransition(.numericText())
                        } icon: { Image(systemName: "scope").foregroundStyle(.brand) }
                        .font(.footnote.weight(.medium))
                        .frame(minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(expanded ? "Hide the reason" : "Show the reason")
                    Spacer(minLength: 0)
                    if !target.pendingChanges(in: entry).isEmpty {
                        Button {
                            withAnimation(reduceMotion ? nil : .snappy) { target.apply(to: entry, in: context) }
                            Haptics.tap()
                        } label: {
                            Text("Use").font(.footnote.weight(.semibold)).frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Use target for unfinished working sets")
                    }
                }
                if expanded { Text(target.reason).font(.footnote).foregroundStyle(.inkSecondary) }
            }
        }
        .task(id: QueryKey(entry: entry.persistentModelID, count: entry.sets.count)) {
            target = context.coachTarget(for: entry)
        }
    }
}
