import SwiftUI
import WidgetKit

@main
struct NeffsHealthWidgets: WidgetBundle {
    var body: some Widget {
        TodayEnergyWidget()
        GymWeekWidget()
        WeightWidget()
        WaterWidget()
        GymDoneControl()
        MealCaptureControl()
        GlucoseLogControl()
    }
}

struct TodayEnergyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayEnergy", provider: HealthTimeline<TodayWidgetEntry>()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(Color.surface, for: .widget)
                .widgetURL(URL(string: "neffs://today"))
        }
        .configurationDisplayName("Today")
        .description("See your calories and protein left today.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct GymWeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GymWeek", provider: HealthTimeline<GymWeekEntry>()) { entry in
            GymWeekView(entry: entry)
                .containerBackground(Color.surface, for: .widget)
                .widgetURL(URL(string: "neffs://train"))
        }
        .configurationDisplayName("Gym week")
        .description("See your week of training and log today’s gym session.")
        .supportedFamilies([.systemSmall])
    }
}

struct WeightWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WeightTrend", provider: HealthTimeline<WeightWidgetEntry>()) { entry in
            WeightWidgetView(entry: entry)
                .containerBackground(Color.surface, for: .widget)
                .widgetURL(URL(string: "neffs://weight"))
        }
        .configurationDisplayName("Weight")
        .description("See your trend and tap to record a weigh-in.")
        .supportedFamilies([.systemSmall])
    }
}

struct WaterWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Water", provider: HealthTimeline<WaterWidgetEntry>()) { entry in
            WaterWidgetView(entry: entry)
                .containerBackground(Color.surface, for: .widget)
                .widgetURL(URL(string: "neffs://today"))
        }
        .configurationDisplayName("Water")
        .description("See today’s water and add a glass.")
        .supportedFamilies([.systemSmall])
    }
}
