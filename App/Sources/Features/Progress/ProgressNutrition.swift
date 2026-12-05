import Foundation

nonisolated struct ProgressFood {
    var day: Date
    var nutrition: Nutrition
    var mealKey: String? = nil
}

nonisolated struct NutritionPeriod: Identifiable {
    var date: Date
    var total: Nutrition
    var loggedDays: Int
    var id: Date { date }
    var average: Nutrition { total.scaled(by: 1 / Double(loggedDays)) }
}

nonisolated struct NutritionHistory {
    let days: [NutritionPeriod]
    let mostEaten: [(key: String, count: Int)]
    let average: Nutrition
    let energyDaysOnTarget: Int
    let proteinDaysOnTarget: Int

    init(foods: [ProgressFood], range: ClosedRange<Date>, targets: Nutrition) {
        var totals: [Date: Nutrition] = [:]
        var counts: [String: Int] = [:]
        for food in foods where range.contains(food.day.dayStart) {
            totals[food.day.dayStart, default: .zero] += food.nutrition
            if let key = food.mealKey { counts[key, default: 0] += 1 }
        }
        days = totals.map { NutritionPeriod(date: $0.key, total: $0.value, loggedDays: 1) }
            .sorted { $0.date < $1.date }
        average = totals.isEmpty ? .zero : totals.values.total().scaled(by: 1 / Double(totals.count))
        energyDaysOnTarget = totals.values.count {
            targets.kcal > 0 && $0.kcal >= targets.kcal * 0.9 && $0.kcal <= targets.kcal * 1.1
        }
        proteinDaysOnTarget = totals.values.count { targets.protein > 0 && $0.protein >= targets.protein * 0.9 }
        mostEaten = counts.map { (key: $0.key, count: $0.value) }.sorted {
            $0.count == $1.count ? $0.key < $1.key : $0.count > $1.count
        }
    }

    func weeks(calendar: Calendar = .current) -> [NutritionPeriod] {
        Dictionary(grouping: days) { ProgressDates.week(of: $0.date, calendar: calendar) }
            .map { NutritionPeriod(date: $0.key, total: $0.value.map(\.total).total(), loggedDays: $0.value.count) }
            .sorted { $0.date < $1.date }
    }
}

nonisolated enum ProgressDates {
    static func week(of day: Date, calendar: Calendar = .current) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: day)?.start ?? calendar.startOfDay(for: day)
    }

    static func range(days: Int, ending end: Date) -> ClosedRange<Date> {
        end.dayStart.addingDays(1 - days)...end.dayStart
    }

    /// The last `days` full days, ending yesterday. Today is still being logged, so averages and hit
    /// rates leave it out until it ends. Every Progress intake readout takes its window from here.
    static func completedRange(days: Int, before today: Date) -> ClosedRange<Date> {
        range(days: days, ending: today.dayStart.addingDays(-1))
    }
}
