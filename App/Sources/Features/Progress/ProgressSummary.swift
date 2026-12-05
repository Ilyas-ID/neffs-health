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

    /// The change in trend weight the overview quotes. It is the same 30-day figure the Body screen
    /// shows, so the two cannot disagree; with under 30 days of history it says how many days it covers.
    static func overviewWeightChange(trend: [WeightTrend.Point], end: Date) -> (kg: Double, days: Int)? {
        if let change = change(trend, over: 30) { return (change, 30) }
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
        var clauses: [String] = []
        if let energy {
            var text = "averaged \(energy.averageIntakeText)"
            if let protein = wellLoggedProtein(foods: foods, end: end, kcalTarget: kcalTarget) {
                text += " and \(Format.grams(protein)) g of protein"
            }
            clauses.append(text + " across \(energy.loggedDays) well-logged days")
        } else if food.days.count >= 2 {
            clauses.append("averaged \(Format.kcal(food.average.kcal)) kcal and \(Format.grams(food.average.protein)) g of protein across \(food.days.count) logged days")
        } else if let only = food.days.first {
            clauses.append("logged \(Format.kcal(only.total.kcal)) kcal and \(Format.grams(only.total.protein)) g of protein on one day")
        }
        if count >= 4 {
            let frequency = (Double(count) / 4).formatted(.number.precision(.fractionLength(0...1)))
            clauses.append("logged an average of \(frequency) training \(count == 4 ? "session" : "sessions") a week")
        } else if count > 0 {
            clauses.append("logged \(count) training \(count == 1 ? "session" : "sessions")")
        }
        var sentences: [String] = []
        if !clauses.isEmpty { sentences.append("Over the last four weeks you \(clauses.joined(separator: " and ")).") }
        if let result = overviewWeightChange(trend: trend, end: end) {
            let weight = WeightScale(unit: unit)
            if abs(weight.value(kg: result.kg)) < 0.05 {
                sentences.append("Your trend weight held steady over \(result.days) days.")
            } else {
                sentences.append("Your trend weight \(result.kg > 0 ? "rose" : "fell") \(weight.magnitude(result.kg)) over \(result.days) days.")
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
}
