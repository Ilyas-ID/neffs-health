import SwiftData
import WidgetKit

nonisolated protocol HealthWidgetEntry: TimelineEntry, Sendable {
    @MainActor static func read(from context: ModelContext, at date: Date) -> Self
    nonisolated static func sample(at date: Date) -> Self
}

nonisolated struct HealthTimeline<Entry: HealthWidgetEntry>: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry.sample(at: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (Entry) -> Void) {
        if context.isPreview {
            completion(Entry.sample(at: .now))
        } else {
            Task { @MainActor in completion(Entry.read(from: AppStore.shared.mainContext, at: .now)) }
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<Entry>) -> Void) {
        Task { @MainActor in
            let date = Date.now
            let entry = Entry.read(from: AppStore.shared.mainContext, at: date)
            completion(Timeline(entries: [entry], policy: .after(WidgetRefresh.afterMidnight(from: date))))
        }
    }
}

private extension ModelContext {
    // A gallery or timeline read can precede first launch. Only the app should insert the profile.
    var widgetProfile: Profile {
        (try? fetch(FetchDescriptor<Profile>()).first) ?? Profile()
    }
}

extension TodayWidgetEntry: HealthWidgetEntry {
    @MainActor static func read(from context: ModelContext, at date: Date) -> Self {
        Self(date: date, eaten: context.foodLogs(on: date).map(\.nutrition).displayTotal(),
             targets: context.widgetProfile.targets,
             gym: GymCheckInState(on: date, sessions: context.workouts(on: date).map(WidgetSession.init)))
    }

    nonisolated static func sample(at date: Date) -> Self {
        Self(date: date, eaten: Nutrition(kcal: 1335, protein: 94, carbs: 158, fat: 37),
             targets: Nutrition(kcal: 2700, protein: 160, carbs: 340, fat: 80), gym: .available)
    }
}

extension GymWeekEntry: HealthWidgetEntry {
    @MainActor static func read(from context: ModelContext, at date: Date) -> Self {
        let week = context.weekDays(containing: date)
        let sessions = context.workouts(from: week[0], through: week[6]).map(WidgetSession.init)
        return Self(date: date, week: week, sessions: sessions, target: context.widgetProfile.weeklyWorkoutTarget)
    }

    nonisolated static func sample(at date: Date) -> Self {
        let start = Calendar.current.dateInterval(of: .weekOfYear, for: date)!.start
        let week = (0..<7).map { start.addingDays($0) }
        return Self(date: week[4], week: week,
                    sessions: [WidgetSession(day: week[0], kind: .gym), WidgetSession(day: week[2], kind: .boxing)],
                    target: 3)
    }
}

extension WeightWidgetEntry: HealthWidgetEntry {
    @MainActor static func read(from context: ModelContext, at date: Date) -> Self {
        Self(date: date, unit: context.widgetProfile.bodyWeightUnit,
             readings: context.weightEntries().map { (day: $0.day, kg: $0.kg) })
    }

    nonisolated static func sample(at date: Date) -> Self {
        let readings = (0..<21).map { index in
            (day: date.dayStart.addingDays(index - 20), kg: 75 + Double(index) * 0.04 + sin(Double(index)) * 0.3)
        }
        return Self(date: date, unit: .kg, readings: readings)
    }
}

extension WaterWidgetEntry: HealthWidgetEntry {
    @MainActor static func read(from context: ModelContext, at date: Date) -> Self {
        Self(date: date, millilitres: context.dayRecord(on: date)?.waterMl ?? 0,
             target: context.widgetProfile.waterTargetMl)
    }

    nonisolated static func sample(at date: Date) -> Self {
        Self(date: date, millilitres: 1250, target: 2500)
    }
}
