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
    /// Set once the coach has answered, so the routine's range does not flash before a target loads.
    @State private var resolved = false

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
                        // Not a Label: inside a list row it gets a fixed icon column, and a wrapped line then
                        // sits under the icon. First-baseline alignment hangs it under "Aim" at every size.
                        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                            Image(systemName: "scope").foregroundStyle(.brand)
                                .accessibilityHidden(true)
                            Text("Aim for \(target.headline)").foregroundStyle(.ink)
                                .multilineTextAlignment(.leading)
                                .contentTransition(.numericText())
                        }
                        .font(.footnote.weight(.medium))
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(.rect)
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
            } else if resolved, let range = routineRange {
                // With no coach target yet (a first session), the routine's range is the only guide.
                Text("Target \(range) reps").font(.footnote).foregroundStyle(.inkSecondary)
            }
        }
        .task(id: QueryKey(entry: entry.persistentModelID, count: entry.sets.count)) {
            target = context.coachTarget(for: entry)
            resolved = true
        }
    }

    /// Formatted from the parsed range, so it always reads "5–8" whichever dash the routine was written with.
    private var routineRange: String? {
        guard entry.exercise?.isCoachable == true, let range = Coach.parseRepRange(entry.repRange) else { return nil }
        return range.lowerBound == range.upperBound ? "\(range.lowerBound)" : "\(range.lowerBound)–\(range.upperBound)"
    }
}
