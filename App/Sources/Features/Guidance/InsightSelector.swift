import Foundation

/// What recent data says, boiled down to the few numbers that decide which note is useful today.
nonisolated struct InsightSignals: Equatable, Sendable {
    /// Days with food logged among the last seven days before the one being viewed.
    var loggedDays = 0
    /// Of those, how many had protein below 90 percent of target.
    var lowProteinDays = 0
    /// Of those, how many had fibre below 70 percent of target.
    var lowFibreDays = 0
    /// Weigh-ins in the last 14 days.
    var recentWeighIns = 0
    var sessionsThisWeek = 0
    var weeklyTarget = 3
    /// Days left in the week, including the one being viewed.
    var daysLeftInWeek = 7
}

/// Picks one evidence note for a day. Pure and deterministic: the same day and data always give the
/// same note, so it does not change while the user is looking at it.
nonisolated enum InsightSelector {
    static func select(from allInsights: [GuidanceInsight], day: Date, signals: InsightSignals,
                       calendar: Calendar = .current,
                       glucoseEnabled: Bool = false) -> GuidanceInsight? {
        // Blood glucose notes never rotate onto Today unless the user switched the log on.
        let insights = GuidanceStore.visible(allInsights, glucoseEnabled: glucoseEnabled)
        guard !insights.isEmpty else { return nil }
        let ordinal = dayOrdinal(day, calendar: calendar)

        func pick(topic: String) -> GuidanceInsight? {
            let matches = insights.filter { $0.topic == topic }
            return matches.isEmpty ? nil : matches[ordinal % matches.count]
        }

        if signals.loggedDays >= 3, signals.lowProteinDays >= 3, let note = pick(topic: "protein") { return note }
        if signals.loggedDays >= 3, signals.lowFibreDays >= 3, let note = pick(topic: "fibre") { return note }
        if signals.recentWeighIns < 4, let note = pick(topic: "weight") { return note }
        let sessionsNeeded = signals.weeklyTarget - signals.sessionsThisWeek
        if sessionsNeeded > 0, sessionsNeeded >= signals.daysLeftInWeek - 1, let note = pick(topic: "training") { return note }
        return insights[ordinal % insights.count]
    }

    /// Whole days since a fixed reference date, in the given calendar.
    static func dayOrdinal(_ day: Date, calendar: Calendar = .current) -> Int {
        let start = calendar.startOfDay(for: day)
        let reference = Date(timeIntervalSinceReferenceDate: 0)
        return max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: reference), to: start).day ?? 0)
    }
}
