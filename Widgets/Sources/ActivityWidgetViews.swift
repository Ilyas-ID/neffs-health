import Charts
import SwiftUI
import WidgetKit

struct GymCheckInButton: View {
    let state: GymCheckInState

    var body: some View {
        if state == .recorded {
            // Only Train can edit a detailed workout or distinguish multiple gym sessions.
            Link(destination: URL(string: "neffs://train")!) {
                Label("Gym logged", systemImage: "checkmark.circle.fill")
                    .modifier(WidgetButtonLabel())
            }
            .accessibilityLabel("Gym logged. View training")
        } else {
            Button(intent: ToggleGymCheckInIntent()) {
                Label(state.isLogged ? "Gym done" : "Log gym",
                      systemImage: state.isLogged ? "checkmark.circle.fill" : "plus.circle")
                    .modifier(WidgetButtonLabel())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(state.isLogged ? "Undo today’s gym check-in" : "Log gym for today")
        }
    }
}

private struct WidgetButtonLabel: ViewModifier {
    @Environment(\.widgetRenderingMode) private var mode

    func body(content: Content) -> some View {
        content
            .font(.label)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .padding(.horizontal, Space.xs)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.xxs)
            .foregroundStyle(mode == .fullColor ? Color.brand : .primary)
            .widgetAccentable()
            .background {
                if mode == .fullColor { Capsule().fill(Color.brandWash) }
                else { Capsule().strokeBorder(.secondary, lineWidth: 1) }
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
    }
}

struct GymWeekView: View {
    @Environment(\.widgetRenderingMode) private var mode
    let entry: GymWeekEntry

    var body: some View {
        // "5 of 3" reads as an error once the target is passed, so a met week shows the count on its own.
        let met = entry.target > 0 && entry.sessionCount >= entry.target
        VStack(alignment: .leading, spacing: 0) {
            Text(met ? (entry.sessionCount == 1 ? "1 session" : "\(entry.sessionCount) sessions")
                     : "\(entry.sessionCount) of \(entry.target)")
                .font(.metric)
                .foregroundStyle(mode == .fullColor ? Color.ink : .primary)
                .contentTransition(.numericText())
            Text(met ? "this week · target met" : "this week")
                .font(.label)
                .foregroundStyle(mode == .fullColor ? Color.inkSecondary : .secondary)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                ForEach(entry.days) { day in
                    VStack(spacing: Space.xxs) {
                        Text(day.date.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption2)
                            .underline(day.date == entry.date.dayStart)
                        if day.trained {
                            Circle().fill(mode == .fullColor ? Color.brand : .primary)
                                .frame(width: 8, height: 8)
                                .widgetAccentable()
                        } else {
                            Circle().strokeBorder(mode == .fullColor ? Color.inkTertiary : .secondary, lineWidth: 1)
                                .frame(width: 8, height: 8)
                        }
                    }
                    .foregroundStyle(mode == .fullColor ? Color.inkSecondary : .secondary)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide)))
                    .accessibilityValue(day.trained ? "Trained" : "No training")
                }
            }
            Spacer(minLength: 0)
            GymCheckInButton(state: entry.gym)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.55)
    }
}

struct WeightWidgetView: View {
    @Environment(\.widgetRenderingMode) private var mode
    let entry: WeightWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text("Trend weight")
                .font(.label)
                .foregroundStyle(mode == .fullColor ? Color.inkSecondary : .secondary)
            if let weight = entry.latestWeightText {
                Text(weight)
                    .font(.metric)
                    .contentTransition(.numericText())
                sparkline
                Text(entry.rateDescription ?? "Keep logging for a weekly rate")
                    .font(.caption)
                    .foregroundStyle(mode == .fullColor ? Color.inkSecondary : .secondary)
                    .lineLimit(2)
                    .contentTransition(.numericText())
            } else {
                Spacer(minLength: 0)
                Image(systemName: "scalemass")
                    .foregroundStyle(mode == .fullColor ? Color.brand : .primary)
                    .widgetAccentable()
                    .accessibilityHidden(true)
                Text("Log your first weigh-in")
                    .font(.headline)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(mode == .fullColor ? Color.ink : .primary)
        .lineLimit(1)
        .minimumScaleFactor(0.55)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens weight entry")
        .privacySensitive()
    }

    private var sparkline: some View {
        let values = entry.points.map(\.trend)
        let low = (values.min() ?? 0) - 0.15
        let high = (values.max() ?? 0) + 0.15
        return Chart(entry.points, id: \.day) { point in
            if entry.points.count == 1 {
                PointMark(x: .value("Day", point.day), y: .value("Trend", point.trend))
            } else {
                LineMark(x: .value("Day", point.day), y: .value("Trend", point.trend))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
        .chartYScale(domain: low...high)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .foregroundStyle(mode == .fullColor ? Color.brand : .primary)
        .widgetAccentable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Weight trend")
        .accessibilityValue(chartSummary)
    }

    private var chartSummary: String {
        guard let first = entry.points.first, let latest = entry.latestWeightText else { return "" }
        if entry.points.count == 1 { return "One weigh-in, \(latest)" }
        return "From \(Format.bodyWeight(kg: first.trend, unit: entry.unit)) to \(latest) across \(entry.points.count) weigh-ins"
    }
}

struct WaterWidgetView: View {
    @Environment(\.widgetRenderingMode) private var mode
    let entry: WaterWidgetEntry

    var body: some View {
        let water = Format.water(ml: entry.millilitres, target: entry.target)
        return VStack(alignment: .leading, spacing: 0) {
            Text("Water")
                .font(.label)
                .foregroundStyle(mode == .fullColor ? Color.inkSecondary : .secondary)
            Spacer(minLength: 0)
            Text(water.amount)
                .font(.metric)
                .contentTransition(.numericText())
                .foregroundStyle(mode == .fullColor ? Color.ink : .primary)
            Text("of \(water.target)")
                .font(.caption)
                .contentTransition(.numericText())
                .foregroundStyle(mode == .fullColor ? Color.inkSecondary : .secondary)
            ProgressBar(progress: entry.fraction, color: .water, height: 4)
                .widgetAccentable()
                .accessibilityLabel("Water target")
                .padding(.top, Space.xxs)
            Spacer(minLength: 0)
            Button(intent: AddWaterIntent()) {
                Label("250 ml", systemImage: "plus")
                    .modifier(WidgetButtonLabel())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add 250 millilitres of water")
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}
