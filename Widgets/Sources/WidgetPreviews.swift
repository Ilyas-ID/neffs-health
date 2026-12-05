import SwiftUI
import WidgetKit

#Preview("Today", as: .systemSmall) {
    TodayEnergyWidget()
} timeline: {
    TodayWidgetEntry.sample(at: .now)
}

#Preview("Today and gym", as: .systemMedium) {
    TodayEnergyWidget()
} timeline: {
    TodayWidgetEntry.sample(at: .now)
}

#Preview("Energy gauge", as: .accessoryCircular) {
    TodayEnergyWidget()
} timeline: {
    TodayWidgetEntry.sample(at: .now)
}

#Preview("Energy and protein", as: .accessoryRectangular) {
    TodayEnergyWidget()
} timeline: {
    TodayWidgetEntry.sample(at: .now)
}

#Preview("Inline", as: .accessoryInline) {
    TodayEnergyWidget()
} timeline: {
    TodayWidgetEntry.sample(at: .now)
}

#Preview("Gym week", as: .systemSmall) {
    GymWeekWidget()
} timeline: {
    GymWeekEntry.sample(at: .now)
}

#Preview("Weight", as: .systemSmall) {
    WeightWidget()
} timeline: {
    WeightWidgetEntry.sample(at: .now)
    WeightWidgetEntry(date: .now, unit: .kg, readings: [])
}

#Preview("Water", as: .systemSmall) {
    WaterWidget()
} timeline: {
    WaterWidgetEntry.sample(at: .now)
}
