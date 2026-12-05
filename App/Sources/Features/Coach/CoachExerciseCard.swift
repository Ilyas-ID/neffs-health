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
                    Text(outlook.trend.label)
                        .font(.label)
                        .foregroundStyle(tint(outlook.trend.state))
                        .padding(.horizontal, Space.s).padding(.vertical, Space.xxs)
                        .background(outlook.trend.state == .progressing ? Color.brandWash : Color.sunken, in: .capsule)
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

    private func tint(_ state: Coach.Trend.State) -> Color {
        switch state {
        case .progressing: .brand
        case .dropped: .over
        default: .inkSecondary
        }
    }
}
