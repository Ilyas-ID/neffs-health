import SwiftData
import SwiftUI

struct CoachExerciseCard: View {
    @Environment(\.modelContext) private var context
    let exercise: Exercise

    var body: some View {
        if let outlook = context.coachOutlook(for: exercise), !outlook.sessions.isEmpty {
            VStack(alignment: .leading, spacing: Space.m) {
                SectionHeader("Coach")
                VStack(alignment: .leading, spacing: Space.xs) {
                    TrendBadge(trend: outlook.trend)
                    Text(outlook.trend.detail).font(.subheadline).foregroundStyle(.inkSecondary)
                }
                if let target = outlook.target {
                    Divider()
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("Next time").font(.label).foregroundStyle(.inkSecondary)
                        Text(target.headline).font(.metricSmall).contentTransition(.numericText())
                        Text(target.reason).font(.footnote).foregroundStyle(.inkSecondary)
                    }
                }
            }
            .card()
        }
    }
}
