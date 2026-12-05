import Foundation

/// The user's reminder choices. Pure data so the schedule it produces can be tested without
/// touching notifications.
nonisolated struct ReminderPlan: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable {
        var isOn: Bool
        /// Minutes after midnight, so it survives time zone and DST changes.
        var minutes: Int

        var hour: Int { minutes / 60 }
        var minute: Int { minutes % 60 }

        /// A date today at this time, for driving a `DatePicker`.
        var date: Date {
            get { Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now }
            set {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        }
    }

    var weighIn = Entry(isOn: false, minutes: 8 * 60)
    var meals = Entry(isOn: false, minutes: 20 * 60)
    var training = Entry(isOn: false, minutes: 17 * 60 + 30)
    /// Calendar weekday numbers, 1 = Sunday ... 7 = Saturday. Monday, Wednesday and Friday to start.
    var trainingWeekdays: Set<Int> = [2, 4, 6]

    var anyOn: Bool { weighIn.isOn || meals.isOn || (training.isOn && !trainingWeekdays.isEmpty) }

    /// One repeating notification to schedule.
    struct Request: Equatable, Sendable {
        var id: String
        var title: String
        var body: String
        var weekday: Int?
        var hour: Int
        var minute: Int
    }

    static let identifierPrefix = "health.neffs.reminder."

    /// The notifications this plan asks for: at most one a day for each switched-on reminder.
    var requests: [Request] {
        var result: [Request] = []
        if weighIn.isOn {
            result.append(Request(id: Self.identifierPrefix + "weigh-in", title: "Morning weigh-in",
                                  body: "A quick weigh-in keeps your trend honest.",
                                  weekday: nil, hour: weighIn.hour, minute: weighIn.minute))
        }
        if meals.isOn {
            result.append(Request(id: Self.identifierPrefix + "meals", title: "Log your meals",
                                  body: "Take a minute to add what you ate today.",
                                  weekday: nil, hour: meals.hour, minute: meals.minute))
        }
        if training.isOn {
            for weekday in trainingWeekdays.sorted() {
                result.append(Request(id: Self.identifierPrefix + "training.\(weekday)", title: "Training day",
                                      body: "Today is one of your training days.",
                                      weekday: weekday, hour: training.hour, minute: training.minute))
            }
        }
        return result
    }

    private static let key = "reminderPlan"

    @MainActor static func load() -> ReminderPlan {
        guard let data = AppStore.defaults.data(forKey: key),
              let plan = try? JSONDecoder().decode(ReminderPlan.self, from: data) else { return ReminderPlan() }
        return plan
    }

    @MainActor func save() {
        if let data = try? JSONEncoder().encode(self) {
            AppStore.defaults.set(data, forKey: Self.key)
        }
    }

    @MainActor static func clear() {
        AppStore.defaults.removeObject(forKey: key)
    }
}

extension Calendar {
    /// "Mon", "Wed" for a calendar weekday number, in the user's locale.
    nonisolated func shortWeekdayName(_ weekday: Int) -> String {
        let symbols = shortWeekdaySymbols
        return symbols[max(0, min(symbols.count - 1, weekday - 1))]
    }
}
