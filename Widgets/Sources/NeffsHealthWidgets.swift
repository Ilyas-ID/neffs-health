import SwiftData
import SwiftUI
import WidgetKit

@main
struct NeffsHealthWidgets: WidgetBundle {
    var body: some Widget {
        TodayEnergyWidget()
    }
}

struct TodayEntry: TimelineEntry {
    var date: Date
    var eaten: Nutrition
    var targets: Nutrition
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: .now, eaten: Nutrition(kcal: 1480, protein: 96), targets: Nutrition(kcal: 2700, protein: 160))
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (TodayEntry) -> Void) {
        Task { @MainActor in completion(Self.load()) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<TodayEntry>) -> Void) {
        Task { @MainActor in
            let next = Calendar.current.startOfDay(for: .now).addingDays(1)
            completion(Timeline(entries: [Self.load()], policy: .after(next)))
        }
    }

    @MainActor
    private static func load() -> TodayEntry {
        let summary = AppStore.shared.mainContext.summary(for: .now)
        return TodayEntry(date: .now, eaten: summary.eaten, targets: summary.targets)
    }
}

/// Placeholder widget: calories left today. The full widget set replaces this.
struct TodayEnergyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayEnergy", provider: TodayProvider()) { entry in
            ZStack {
                ProgressRing(progress: entry.targets.kcal > 0 ? entry.eaten.kcal / entry.targets.kcal : 0, lineWidth: 10)
                VStack(spacing: 0) {
                    Text(Format.kcal(max(0, entry.targets.kcal - entry.eaten.kcal)))
                        .font(.metric)
                        .foregroundStyle(.ink)
                    Text("kcal left")
                        .font(.caption2)
                        .foregroundStyle(.inkSecondary)
                }
            }
            .containerBackground(Color.surface, for: .widget)
        }
        .configurationDisplayName("Today")
        .description("Calories left today.")
        .supportedFamilies([.systemSmall])
    }
}
