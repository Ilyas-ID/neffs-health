import Foundation

nonisolated enum ProgressSummary {
    /// Interpolate between neighbouring trend points, never extrapolate beyond a person's history.
    static func change(_ points: [WeightTrend.Point], over days: Int) -> Double? {
        guard let end = points.last else { return nil }
        let date = end.day.addingDays(-days)
        guard let left = points.last(where: { $0.day <= date }) else { return nil }
        if left.day == date { return end.trend - left.trend }
        guard let right = points.first(where: { $0.day > date }) else { return nil }
        let calendar = Calendar.current
        let gap = calendar.dateComponents([.day], from: left.day, to: right.day).day ?? 0
        guard (1...7).contains(gap) else { return nil }
        let elapsed = calendar.dateComponents([.day], from: left.day, to: date).day ?? 0
        let baseline = left.trend + (right.trend - left.trend) * Double(elapsed) / Double(gap)
        return end.trend - baseline
    }

    static func gainPace(weeklyRate: Double, kg: Double) -> String {
        // Weekly units, to match the "/ week" rate shown above it and the evidence note.
        let weeklyPercent = weeklyRate / kg * 100
        let relation = weeklyPercent < 0.1 ? "below" : weeklyPercent <= 0.25 ? "within" : "above"
        return "Your recent rate is \(relation) the range often used for lean gain, about 0.1–0.25% of body weight a week."
    }

    /// Average protein on the days the maintenance estimate counts as well logged: the four weeks up to
    /// yesterday, skipping days with less than half the energy target logged. Keeping the same days as
    /// the energy figure stops the overview quoting two different day counts.
    static func wellLoggedProtein(foods: [ProgressFood], end: Date, kcalTarget: Double) -> Double? {
        let window = ProgressDates.completedRange(days: 28, before: end)
        var totals: [Date: Nutrition] = [:]
        for food in foods where window.contains(food.day.dayStart) {
            totals[food.day.dayStart, default: .zero] += food.nutrition
        }
        let floor = EnergyFigures.wellLoggedFloor(kcalTarget: kcalTarget)
        let days = totals.values.filter { $0.kcal >= floor }
        guard !days.isEmpty else { return nil }
        return days.map(\.protein).reduce(0, +) / Double(days.count)
    }

    /// The change in trend weight over the overview's four-week window, used when there is no
    /// maintenance estimate. With under four weeks of history it says how many days it covers.
    static func overviewWeightChange(trend: [WeightTrend.Point], end: Date) -> (kg: Double, days: Int)? {
        // Only while the latest weigh-in is recent: the 28 days are counted back from it, not from `end`.
        if let latest = trend.last, latest.day >= end.addingDays(-7), let change = change(trend, over: 28) { return (change, 28) }
        let points = trend.filter { ProgressDates.range(days: 28, ending: end).contains($0.day) }
        guard let first = points.first, let last = points.last,
              let span = Calendar.current.dateComponents([.day], from: first.day, to: last.day).day, span >= 7 else { return nil }
        return (last.trend - first.trend, span)
    }

    static func overview(foods: [ProgressFood], sessions: [TrainingSession], trend: [WeightTrend.Point],
                         end: Date, unit: WeightUnit, energy: EnergyFigures?, kcalTarget: Double = 0) -> String {
        let range = ProgressDates.range(days: 28, ending: end)
        // Food matches the maintenance estimate: full days up to yesterday, never today's partial log.
        let food = NutritionHistory(foods: foods, range: ProgressDates.completedRange(days: 28, before: end), targets: .zero)
        let count = sessions.count { range.contains($0.day.dayStart) && $0.kind.countsAsTraining }
        let points = trend.filter { range.contains($0.day) }
        // One short sentence per fact. Only the first names the four-week window; the rest share it.
        var facts: [String] = []
        if let energy {
            let protein = wellLoggedProtein(foods: foods, end: end, kcalTarget: kcalTarget)
                .map { " and \(Format.grams($0)) g of protein" } ?? ""
            facts.append("averaged \(energy.averageIntakeText)\(protein) a day on \(energy.loggedDays) well-logged days")
        } else if food.days.count >= 2 {
            facts.append("averaged \(Format.kcal(food.average.kcal)) kcal and \(Format.grams(food.average.protein)) g of protein a day on \(food.days.count) logged days")
        } else if let only = food.days.first {
            facts.append("logged \(Format.kcal(only.total.kcal)) kcal and \(Format.grams(only.total.protein)) g of protein on one day")
        }
        if count >= 4 {
            let frequency = (Double(count) / 4).formatted(.number.precision(.fractionLength(0...1)))
            facts.append(count == 4 ? "trained once a week" : "trained \(frequency) times a week")
        } else if count > 0 {
            facts.append(count == 1 ? "trained once" : "trained \(count) times")
        }
        var sentences = facts.enumerated().map { index, fact in
            (index == 0 ? "In the last four weeks you " : "You ") + fact + "."
        }
        // With an estimate, quote its own trend change: the same days as the intake average, and the
        // figure the maintenance card shows, so the overview and Body cannot disagree.
        let change = energy.map { (kg: $0.trendChangeKg, days: $0.coveredDays) } ?? overviewWeightChange(trend: trend, end: end)
        if let change {
            let weight = WeightScale(unit: unit)
            // The suffix is dropped only when the change covers the full four weeks: 28 covered days,
            // or the 28-day fallback. A shorter span says how many days it covers.
            let window = change.days >= 28 && !sentences.isEmpty ? "" : " over \(change.days) days"
            if abs(weight.value(kg: change.kg)) < 0.05 {
                sentences.append("Your trend weight held steady\(window).")
            } else {
                sentences.append("Your trend weight \(change.kg > 0 ? "rose" : "fell") \(weight.magnitude(change.kg))\(window).")
            }
        } else if sentences.isEmpty, let point = points.last {
            sentences.append("Your latest weigh-in was \(WeightScale(unit: unit).formatted(point.weight)).")
        }
        if let energy {
            sentences.append("Your data suggests maintenance of \(energy.maintenanceText) a day.")
        } else if sentences.count < 2 {
            sentences.append("Log a few more days to see your trends together.")
        }
        return sentences.joined(separator: " ")
    }

    /// Says in words why `change(_:over:)` has no figure. Either the history is shorter than the period,
    /// or the weigh-ins either side of its start are more than a week apart, so a baseline would be a guess.
    static func missingChangeText(_ points: [WeightTrend.Point], over days: Int) -> String {
        guard let first = points.first, let last = points.last,
              first.day <= last.day.addingDays(-days) else { return "Not enough history" }
        return "Gap in weigh-ins"
    }
}

nonisolated extension Date {
    /// One date style for Progress: "5 Dec" in the current year, "5 Dec 2025" for earlier years,
    /// matching the chart axis, which never shows the year for short ranges.
    func progressDay(relativeTo now: Date = .now) -> String {
        let sameYear = Calendar.current.isDate(self, equalTo: now, toGranularity: .year)
        let style: Date.FormatStyle = sameYear ? .dateTime.day().month(.abbreviated) : .dateTime.day().month(.abbreviated).year()
        return formatted(style)
    }
}
