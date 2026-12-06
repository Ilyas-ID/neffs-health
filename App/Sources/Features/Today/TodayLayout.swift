import Foundation

nonisolated enum TodayLayout: String, CaseIterable, Identifiable {
    case classic, tiles, timeline, focus

    var id: String { rawValue }

    var title: String { rawValue.capitalized }

    var summary: String {
        switch self {
        case .classic: "Daily totals and meals in a stack of cards."
        case .tiles: "Six compact tiles above expandable meal slots."
        case .timeline: "Meals, training, weigh-ins and health readings in time order."
        case .focus: "Calories and macros first, followed by meal photos."
        }
    }
}
