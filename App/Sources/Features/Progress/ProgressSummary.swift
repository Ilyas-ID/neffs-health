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
        let monthlyPercent = weeklyRate * (365.25 / 12 / 7) / kg * 100
        let relation = monthlyPercent < 0.25 ? "below" : monthlyPercent <= 0.5 ? "within" : "above"
        return "Your recent rate is \(relation) the range often used for lean gain, about 0.25–0.5% of body weight per month."
    }

    static func overview(foods: [ProgressFood], sessions: [TrainingSession], trend: [WeightTrend.Point],
                         end: Date, unit: WeightUnit, maintenance: Double?) -> String {
        let range = ProgressDates.range(days: 28, ending: end)
        let food = NutritionHistory(foods: foods, range: range, targets: .zero)
        let count = sessions.count { range.contains($0.day.dayStart) && $0.kind.countsAsTraining }
        let points = trend.filter { range.contains($0.day) }
        var clauses: [String] = []
        if food.days.count >= 2 {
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
        if let first = points.first, let last = points.last, first.day.addingDays(7) <= last.day {
            let delta = last.trend - first.trend
            let weight = WeightScale(unit: unit)
            if abs(weight.value(kg: delta)) < 0.05 {
                sentences.append("Your trend weight held steady across your readings.")
            } else {
                let amount = weight.magnitude(delta)
                sentences.append("Your trend weight \(delta > 0 ? "rose" : "fell") \(amount) across your readings.")
            }
        } else if sentences.isEmpty, let point = points.last {
            sentences.append("Your latest weigh-in was \(WeightScale(unit: unit).formatted(point.weight)).")
        }
        if let maintenance {
            sentences.append("Your data suggests maintenance of about \(Format.kcal(maintenance)) kcal a day.")
        } else if sentences.count < 2 {
            sentences.append("Log a few more days to see your trends together.")
        }
        return sentences.joined(separator: " ")
    }
}
