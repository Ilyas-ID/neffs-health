import Foundation
import SwiftData

nonisolated extension MealSlot {
    func usualTime(on day: Date, calendar: Calendar = .current) -> Date {
        let hour = switch self {
        case .breakfast: 8
        case .lunch: 13
        case .snack: 16
        case .dinner: 19
        }
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
    }
}

nonisolated extension Date {
    /// A day that has not started yet: it can be planned, but there is nothing to log on it.
    var isAfterToday: Bool { dayStart > Date.now.dayStart }
}

enum TodayMealItem: Identifiable {
    case logged(FoodLog), planned(PlannedMeal)

    var id: PersistentIdentifier {
        switch self {
        case .logged(let log): log.persistentModelID
        case .planned(let plan): plan.persistentModelID
        }
    }

    var slot: MealSlot {
        switch self {
        case .logged(let log): log.slot
        case .planned(let plan): plan.slot
        }
    }

    var time: Date {
        switch self {
        case .logged(let log): TodayEvent.clockTime(log.loggedAt, on: log.day)
        case .planned(let plan): plan.slot.usualTime(on: plan.day)
        }
    }

    static func ordered(logs: [FoodLog], plans: [PlannedMeal]) -> [Self] {
        let ids = Set(logs.map(\.persistentModelID))
        let pending = plans.filter { $0.isOpen(given: ids) }
        return (logs.map(Self.logged) + pending.map(Self.planned)).sorted { $0.time < $1.time }
    }
}

enum TodayEvent: Identifiable {
    case meal(TodayMealItem), workout(Workout), weight(WeightEntry), health(TodayHealthItem), empty(MealSlot, Date)

    enum ID: Hashable {
        case record(PersistentIdentifier), slot(MealSlot)
    }

    var id: ID {
        switch self {
        case .meal(let meal): .record(meal.id)
        case .workout(let workout): .record(workout.persistentModelID)
        case .weight(let weight): .record(weight.persistentModelID)
        case .health(let item): .record(item.id)
        case .empty(let slot, _): .slot(slot)
        }
    }

    var time: Date? {
        switch self {
        case .meal(let meal): meal.time
        case .workout(let workout): Self.clockTime(workout.startedAt, on: workout.day)
        case .weight(let reading): Self.clockTime(reading.loggedAt, on: reading.day)
        case .health(let item): Self.clockTime(item.takenAt, on: item.day)
        case .empty(_, let time): time
        }
    }

    /// A backdated entry stores the timestamp of entry. Use its local clock time when ordering that day's rows.
    static func clockTime(_ stamp: Date, on day: Date, calendar: Calendar = .current) -> Date {
        if calendar.isDate(stamp, inSameDayAs: day) { return stamp }
        let clock = calendar.dateComponents([.hour, .minute, .second], from: stamp)
        return calendar.date(bySettingHour: clock.hour ?? 0, minute: clock.minute ?? 0,
                             second: clock.second ?? 0, of: day) ?? day
    }

    /// `health` holds the readings already filtered to what the user has switched on.
    static func ordered(summary: DaySummary, plans: [PlannedMeal], now: Date, health: [TodayHealthItem] = []) -> [Self] {
        let includesPlans = summary.day >= now.dayStart
        let meals = TodayMealItem.ordered(logs: summary.logs, plans: includesPlans ? plans : [])
        var events = meals.map(Self.meal) + summary.workouts.map(Self.workout)
        if let weight = summary.weight { events.append(.weight(weight)) }
        events += health.map(Self.health)
        if includesPlans {
            let occupied = Set(meals.map(\.slot))
            for slot in MealSlot.allCases where !occupied.contains(slot) {
                let time = slot.usualTime(on: summary.day)
                if time >= now { events.append(.empty(slot, time)) }
            }
        }
        // Water is one total for the day with no recorded time, so it is a metric above the rail, not an event on it.
        events.sort { ($0.time ?? .distantFuture) < ($1.time ?? .distantFuture) }
        return events
    }
}

struct TodayTrainingWeek {
    let day: Date
    let start: Date
    let workouts: [Workout]
    let target: Int

    var sessions: Int { workouts.filter { $0.kind.countsAsTraining }.count }
    var todays: [Workout] { workouts.filter { $0.day == day.dayStart } }
    /// The session sets should go into: the one being logged, else the day's bare gym check-in.
    var setsTarget: Workout? { todays.first(where: \.isInProgress) ?? todays.first { $0.kind == .gym && !$0.isDetailed } }
    var preferredSession: Workout? {
        todays.first(where: \.isInProgress) ?? todays.first(where: \.isDetailed) ?? todays.first
    }

    /// The second half of the weekly tally, split out so a tile can put the count in its metric and
    /// this under it, the way the protein and water tiles do.
    /// Past the target, "5 of 3" reads as a mistake, so it names the target instead, as the Train tab does
    /// ("5 sessions · target 3").
    var targetText: String { sessions > target ? "this week\u{00A0}· target \(target)" : "of \(target) this week" }
    /// The week's tally in one short phrase. Every Today layout uses it, so the same week never
    /// reads three different ways.
    var summaryText: String { "\(sessions) \(targetText)" }
}
