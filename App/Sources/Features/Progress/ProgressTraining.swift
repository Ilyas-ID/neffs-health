import Foundation

nonisolated struct SessionLift {
    var exerciseID: String
    var bestKg: Double?
}

nonisolated struct TrainingSession {
    var id: UUID
    var day: Date
    var start: Date
    var kind: WorkoutKind
    /// Completed working sets, warm-ups left out.
    var sets: Int = 0
    var lifts: [SessionLift] = []
}

nonisolated struct TrainingWeek: Identifiable {
    var date: Date
    var count: Int
    var sets: Int
    var id: Date { date }
}

nonisolated struct ExerciseSeries: Identifiable {
    struct Point: Identifiable {
        var id: UUID
        var date: Date
        var kg: Double
    }

    var id: String
    var lastSession: Date
    var points: [Point] = []

    var change: Double? {
        guard points.count >= 2, let first = points.first, let last = points.last else { return nil }
        return last.kg - first.kg
    }
}

nonisolated struct TrainingHistory {
    var weeks: [TrainingWeek]
    var days: [Date: Set<WorkoutKind>]
    var streak: Int
    var strength: [ExerciseSeries]

    init(sessions: [TrainingSession], through end: Date, target: Int, calendar: Calendar = .current) {
        let endDay = calendar.startOfDay(for: end)
        let lastWeek = ProgressDates.week(of: endDay, calendar: calendar)
        let recorded = sessions.filter { calendar.startOfDay(for: $0.day) <= endDay }
        let byWeek = Dictionary(grouping: recorded) { ProgressDates.week(of: $0.day, calendar: calendar) }
        let counts = byWeek.mapValues { $0.count { $0.kind.countsAsTraining } }
        weeks = (-11...0).compactMap { offset in
            guard let date = calendar.date(byAdding: .weekOfYear, value: offset, to: lastWeek) else { return nil }
            let sets = byWeek[date, default: []].reduce(0) { $0 + $1.sets }
            return TrainingWeek(date: date, count: counts[date, default: 0], sets: sets)
        }
        days = Dictionary(grouping: recorded) { calendar.startOfDay(for: $0.day) }
            .mapValues { Set($0.map(\.kind)) }

        // The current week can extend a run as soon as the target is met. It cannot break a run midweek.
        var cursor = lastWeek
        var run = 0
        if target > 0 {
            if counts[cursor, default: 0] < target {
                cursor = calendar.date(byAdding: .day, value: -7, to: cursor) ?? cursor
            }
            while counts[cursor, default: 0] >= target {
                run += 1
                guard let earlier = calendar.date(byAdding: .day, value: -7, to: cursor) else { break }
                cursor = earlier
            }
        }
        streak = run

        var series: [String: ExerciseSeries] = [:]
        for session in recorded.sorted(by: { ($0.day, $0.start, $0.id.uuidString) < ($1.day, $1.start, $1.id.uuidString) }) {
            // Backdated workouts may carry the time they were entered. Plot them on their logged day.
            let time = calendar.dateComponents([.hour, .minute, .second], from: session.start)
            let date = calendar.isDate(session.start, inSameDayAs: session.day) ? session.start :
                calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0,
                              second: time.second ?? 0, of: session.day) ?? session.day
            // Keep one point when the same lift appears twice in one workout.
            for (key, lifts) in Dictionary(grouping: session.lifts, by: \.exerciseID) {
                var exercise = series[key] ?? ExerciseSeries(id: key, lastSession: date)
                exercise.lastSession = date
                if let best = lifts.compactMap(\.bestKg).max() {
                    exercise.points.append(.init(id: session.id, date: date, kg: best))
                }
                series[key] = exercise
            }
        }
        strength = series.values.sorted {
            $0.lastSession == $1.lastSession ? $0.id < $1.id : $0.lastSession > $1.lastSession
        }
    }
}
