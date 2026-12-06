import Foundation

/// Sleep totals from Apple Health's asleep intervals. Pure, so it is tested without a Health store.
///
/// An Apple Watch, the iPhone and a ring or mattress app can all record the same night, so the asleep
/// time is the union of the intervals, never their sum. A night runs from 18:00 the evening before to
/// 12:00 and is filed under the morning it ended; naps between 12:00 and 18:00 belong to no night.
nonisolated enum AppleHealthSleep {
    /// 18:00 the evening before `morning` to 12:00 on it, by the calendar (so a clock change is a
    /// shorter or longer night, not a shifted one).
    static func window(morning: Date, calendar: Calendar) -> DateInterval {
        let day = calendar.startOfDay(for: morning)
        let eveningBefore = calendar.date(byAdding: .day, value: -1, to: day) ?? day.addingTimeInterval(-86_400)
        let start = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: eveningBefore) ?? day.addingTimeInterval(-6 * 3600)
        let end = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day.addingTimeInterval(12 * 3600)
        return DateInterval(start: start, end: max(start, end))
    }

    /// Total time covered by possibly overlapping intervals.
    static func unionDuration(_ intervals: [DateInterval]) -> TimeInterval {
        merged(intervals).reduce(0) { $0 + $1.duration }
    }

    /// Overlapping or touching intervals joined, in order.
    static func merged(_ intervals: [DateInterval]) -> [DateInterval] {
        var result: [DateInterval] = []
        for interval in intervals.sorted(by: { $0.start < $1.start }) {
            if let last = result.last, interval.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                result.append(interval)
            }
        }
        return result
    }

    /// One night per morning that has asleep time, oldest first. Each interval is clipped to the window
    /// of every night it touches.
    static func nights(from asleep: [DateInterval], calendar: Calendar) -> [AppleHealthSleepNight] {
        var byMorning: [Date: [DateInterval]] = [:]
        for interval in asleep where interval.duration > 0 {
            let first = calendar.startOfDay(for: interval.start)
            let last = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: interval.end)) ?? first
            var morning = first
            while morning <= last {
                let window = window(morning: morning, calendar: calendar)
                let start = max(window.start, interval.start), end = min(window.end, interval.end)
                if end > start { byMorning[morning, default: []].append(DateInterval(start: start, end: end)) }
                guard let next = calendar.date(byAdding: .day, value: 1, to: morning) else { break }
                morning = next
            }
        }
        return byMorning.keys.sorted().compactMap { morning in
            let parts = merged(byMorning[morning] ?? [])
            guard let start = parts.first?.start, let end = parts.last?.end else { return nil }
            let seconds = parts.reduce(0) { $0 + $1.duration }
            return AppleHealthSleepNight(day: morning, asleepHours: seconds / 3600, start: start, end: end)
        }
    }
}
