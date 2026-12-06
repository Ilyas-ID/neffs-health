import Foundation

// The words and shapes behind the Health section, kept apart from SwiftUI, SwiftData and Apple Health
// so every sentence can be tested. Readings are described against the range the user set or against a
// cited NHS or NICE line, never with a verdict of their own.

/// A glucose reading reduced to what the summaries need.
nonisolated struct GlucosePoint: Equatable, Sendable {
    var date: Date
    var mmolPerL: Double
    var context: GlucoseContext
}

/// Average glucose for one kind of reading over the last 7 and 30 days.
nonisolated struct GlucoseContextAverage: Equatable, Sendable, Identifiable {
    var context: GlucoseContext
    var week: Double?
    var weekCount: Int
    var month: Double?
    var monthCount: Int
    var id: GlucoseContext { context }
}

/// One blood pressure reading for the chart and lists, whether typed in here or read from Apple Health.
nonisolated struct BloodPressurePoint: Equatable, Sendable, Identifiable {
    var date: Date
    var systolic: Int
    var diastolic: Int
    var pulse: Int?
    /// Set for readings saved to Apple Health by another app or monitor; they cannot be edited here.
    var fromAppleHealth: Bool
    /// The reading's own id for typed-in readings, so a row can find the model to edit.
    var readingID: UUID?

    var id: String { readingID?.uuidString ?? "apple-health-\(date.timeIntervalSinceReferenceDate)-\(systolic)-\(diastolic)" }
}

/// What the Health section has to say in its opening sentence. Every field is optional: the takeaway
/// uses the most useful two that exist.
nonisolated struct HealthTakeawayFacts: Equatable, Sendable {
    var bloodPressureAverage: BloodPressureAverage?
    var latestBloodPressure: BloodPressurePoint?
    /// Glucose readings taken today, when the glucose log is on.
    var glucoseToday: [Double] = []
    var glucoseRange: GlucoseRange?
    var sleepLastNightHours: Double?
    var restingHeartRate: RangePosition?
    var latestWaistCm: Double?
    var latestWaistDate: Date?
    var latestHbA1c: Double?
    var latestHbA1cDate: Date?
    var energyRatings: [Int] = []
}

/// How the last week of an Apple Health measure compares with the user's own usual range.
nonisolated struct UsualComparison: Equatable, Sendable {
    /// The 10th to 90th percentile of daily values over the 30 days before the last week.
    var range: ClosedRange<Double>
    /// The average of the last 7 days the comparison is based on.
    var basis: Double
    var position: RangePosition

    var phrase: String {
        switch position {
        case .below: "Below your usual range"
        case .within: "Within your usual range"
        case .above: "Above your usual range"
        }
    }
}

/// A waist-to-height ratio with the NICE wording that may go next to it.
nonisolated struct WaistToHeightInfo: Equatable, Sendable {
    var ratio: Double
    var band: WaistToHeightBand?
    /// "0.50 to 0.59", the NICE limits of the band, or nil without a band.
    var bandLimits: String?
    /// "88 cm ÷ 180 cm = 0.49".
    var formula: String
    /// Why there is no band, when there is none.
    var note: String?
}

/// A point of the Apple Health sensor line on the week or month chart.
nonisolated struct SensorLinePoint: Equatable, Sendable, Identifiable {
    var date: Date
    var value: Double
    /// Points in one segment are joined; a new segment starts after a gap.
    var segment: Int
    var id: Date { date }
}

/// One line of the time-in-range figures.
nonisolated struct TimeInRangeRow: Equatable, Sendable, Identifiable {
    var label: String
    var percent: Int
    /// The consensus figure, as information: "More than 70%".
    var consensus: String
    var isInRange: Bool
    var id: String { label }
}

nonisolated enum HealthSummary {
    static let emptyTakeaway = "Connect Apple Health or add a reading to see your health here."
    static let disclaimer = "General information, not medical advice. If you\u{2019}re worried about a reading, talk to your GP or diabetes team."
    static let glucoseSignpost = "If you\u{2019}re worried about your readings, talk to your GP or diabetes team."

    // MARK: Takeaway

    /// The section's opening sentences: at most two, from what exists, in order of usefulness.
    static func takeaway(_ facts: HealthTakeawayFacts, today: Date, calendar: Calendar = .current) -> String {
        var sentences: [String] = []
        if let average = facts.bloodPressureAverage {
            sentences.append("Your 7-day blood pressure average is \(Format.bloodPressure(systolic: average.systolic, diastolic: average.diastolic)).")
        } else if let latest = facts.latestBloodPressure,
                  latest.date >= today.dayStart.addingDays(-29) {
            sentences.append("Your latest blood pressure was \(Format.bloodPressure(systolic: latest.systolic, diastolic: latest.diastolic)) \(dayPhrase(latest.date, today: today, calendar: calendar)).")
        }
        if !facts.glucoseToday.isEmpty {
            let count = facts.glucoseToday.count
            if let range = facts.glucoseRange {
                let counted = HealthMetrics.readingsInRange(facts.glucoseToday, range: range)
                sentences.append("\(counted.inRange) of \(counted.total) glucose \(count == 1 ? "reading" : "readings") today \(counted.total == 1 ? "was" : "were") in your range.")
            } else {
                sentences.append("You\u{2019}ve logged \(count) glucose \(count == 1 ? "reading" : "readings") today.")
            }
        }
        if let sleep = facts.sleepLastNightHours, sleep > 0 {
            sentences.append("You slept \(Format.sleep(hours: sleep)) last night.")
        }
        if let position = facts.restingHeartRate {
            let words = switch position {
            case .below: "below"
            case .within: "within"
            case .above: "above"
            }
            sentences.append("Your resting heart rate is \(words) your usual range.")
        }
        if let waist = facts.latestWaistCm, let date = facts.latestWaistDate {
            sentences.append("Your latest waist measurement was \(Format.centimetres(waist)) \(dayPhrase(date, today: today, calendar: calendar)).")
        }
        if let hba1c = facts.latestHbA1c, let date = facts.latestHbA1cDate {
            sentences.append("Your latest HbA1c result was \(Format.hba1c(hba1c)) \(dayPhrase(date, today: today, calendar: calendar)).")
        }
        if !facts.energyRatings.isEmpty {
            let count = facts.energyRatings.count
            sentences.append("You rated your energy on \(count) of the last 7 days.")
        }
        guard !sentences.isEmpty else { return emptyTakeaway }
        return sentences.prefix(2).joined(separator: " ")
    }

    /// "today", "yesterday" or "on 3 Dec", for use inside a sentence.
    static func dayPhrase(_ date: Date, today: Date, calendar: Calendar = .current) -> String {
        let day = calendar.startOfDay(for: date), start = calendar.startOfDay(for: today)
        if day == start { return "today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: start), day == yesterday { return "yesterday" }
        return "on \(date.progressDay(relativeTo: today))"
    }

    /// "Today", "Yesterday" or "Thu 3 Dec", for headers and the day stepper.
    static func dayTitle(_ date: Date, today: Date, calendar: Calendar = .current) -> String {
        let day = calendar.startOfDay(for: date), start = calendar.startOfDay(for: today)
        if day == start { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: start), day == yesterday { return "Yesterday" }
        return Format.shortDate(date)
    }

    /// When a value from Apple Health was recorded: "25 min ago", "3 h ago", "Today 07:10",
    /// "Yesterday 22:40" or "3 Dec". Apple Health data can arrive late, so it always carries its time.
    /// `spoken` spells the units out for VoiceOver, which reads "h" and "min" letter by letter.
    static func appleHealthTime(_ date: Date, now: Date, calendar: Calendar = .current, spoken: Bool = false) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return "Just now" }
        if seconds < 3_600 {
            let minutes = Int(seconds / 60)
            return spoken ? "\(minutes) \(minutes == 1 ? "minute" : "minutes") ago" : "\(minutes)\(Format.unitSpace)min ago"
        }
        if seconds < 6 * 3_600 {
            let hours = Int(seconds / 3_600)
            return spoken ? "\(hours) \(hours == 1 ? "hour" : "hours") ago" : "\(hours)\(Format.unitSpace)h ago"
        }
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return "Today \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday \(time)"
        }
        return date.progressDay(relativeTo: now)
    }

    // MARK: Glucose

    /// The sentence above the day chart: "4 of 5 readings in your range." when a range is set.
    static func glucoseDaySentence(_ values: [Double], range: GlucoseRange?, day: Date, today: Date,
                                   sensorSamples: Int, calendar: Calendar = .current) -> String {
        let phrase = dayPhrase(day, today: today, calendar: calendar)
        guard !values.isEmpty else {
            return sensorSamples > 0
                ? "No meter readings \(phrase). The line shows sensor data from Apple Health."
                : "No readings \(phrase)."
        }
        if let range {
            let counted = HealthMetrics.readingsInRange(values, range: range)
            return "\(counted.inRange) of \(counted.total) \(counted.total == 1 ? "reading" : "readings") in your range."
        }
        return "\(values.count) \(values.count == 1 ? "reading" : "readings") \(phrase)."
    }

    /// The sentence above the week or month scatter.
    static func glucosePeriodSentence(_ values: [Double], range: GlucoseRange?, days: Int) -> String {
        guard !values.isEmpty else { return "No readings in the last \(days) days." }
        if let range {
            let counted = HealthMetrics.readingsInRange(values, range: range)
            return "\(counted.inRange) of \(counted.total) readings in the last \(days) days were in your range."
        }
        return "\(values.count) \(values.count == 1 ? "reading" : "readings") in the last \(days) days."
    }

    /// Average glucose for each kind of reading over the 7 and 30 days ending today. Kinds with no
    /// reading in 30 days are left out; the order follows the day (waking first).
    static func glucoseAverages(_ readings: [GlucosePoint], endingOn today: Date,
                                calendar: Calendar = .current) -> [GlucoseContextAverage] {
        let start = calendar.startOfDay(for: today)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start),
              let weekStart = calendar.date(byAdding: .day, value: -6, to: start),
              let monthStart = calendar.date(byAdding: .day, value: -29, to: start) else { return [] }
        return GlucoseContext.allCases.compactMap { context in
            let month = readings.filter { $0.context == context && $0.date >= monthStart && $0.date < end }
            guard !month.isEmpty else { return nil }
            let week = month.filter { $0.date >= weekStart }
            func mean(_ points: [GlucosePoint]) -> Double? {
                points.isEmpty ? nil : HealthMetrics.roundedGlucose(points.map(\.mmolPerL).reduce(0, +) / Double(points.count))
            }
            return GlucoseContextAverage(context: context, week: mean(week), weekCount: week.count,
                                         month: mean(month), monthCount: month.count)
        }
    }

    /// The glucose y-axis: a fixed floor of 2 and a top of at least 14 mmol/L, with round levels.
    static func glucoseScale(maximum: Double) -> (top: Double, levels: [Double]) {
        let floor = 2.0
        guard maximum > 14 else { return (14, [2, 6, 10, 14]) }
        let step = maximum <= 22 ? 4.0 : 8.0
        let top = floor + step * ((maximum - floor) / step).rounded(.up)
        return (top, stride(from: floor, through: top, by: step).map { $0 })
    }

    /// Whether Apple Health sensor data is dense enough for the consensus time-in-range figures:
    /// 14 days with at least 70% of 15-minute slots holding a reading.
    static func sensorQualifies(_ times: [Date], now: Date) -> Bool {
        HealthMetrics.sensorCoverage(times, days: HealthReference.sensorMinimumDays, endingAt: now).qualifies
    }

    /// The five consensus bands, highest first, each with its share and the consensus figure.
    static func timeInRangeRows(_ result: TimeInRange) -> [TimeInRangeRow] {
        func percent(_ fraction: Double) -> Int { Int((fraction * 100).rounded()) }
        func value(_ number: Double) -> String { Format.glucoseValue(number) }
        let low = HealthReference.sensorRangeLow, high = HealthReference.sensorRangeHigh
        let veryLow = HealthReference.sensorVeryLowBelow, veryHigh = HealthReference.sensorVeryHighAbove
        return [
            TimeInRangeRow(label: "Above \(value(veryHigh))", percent: percent(result.veryHigh),
                           consensus: "Less than \(Int(HealthReference.timeVeryHighTargetPercent))%", isInRange: false),
            TimeInRangeRow(label: "\(value(high + 0.1)) to \(value(veryHigh))", percent: percent(result.high),
                           consensus: "Less than \(Int(HealthReference.timeAboveTargetPercent))% above \(value(high)), counting time above \(value(veryHigh))",
                           isInRange: false),
            TimeInRangeRow(label: "\(value(low)) to \(value(high))", percent: percent(result.inRange),
                           consensus: "More than \(Int(HealthReference.timeInRangeTargetPercent))%", isInRange: true),
            TimeInRangeRow(label: "\(value(veryLow)) to \(value(low - 0.1))", percent: percent(result.low),
                           consensus: "Less than \(Int(HealthReference.timeBelowTargetPercent))% below \(value(low)), counting time below \(value(veryLow))",
                           isInRange: false),
            TimeInRangeRow(label: "Below \(value(veryLow))", percent: percent(result.veryLow),
                           consensus: "Less than \(Int(HealthReference.timeVeryLowTargetPercent))%", isInRange: false),
        ]
    }

    /// The sensor line for the week or month chart. Over a month each hour is one point, the hour's
    /// average, so the line stays readable. A new segment starts after more than an hour without data,
    /// so the line never bridges a gap.
    static func sensorLine(_ samples: [(date: Date, mmolPerL: Double)], hourly: Bool) -> [SensorLinePoint] {
        var points: [(date: Date, value: Double)]
        if hourly {
            let byHour = Dictionary(grouping: samples) {
                Date(timeIntervalSinceReferenceDate: ($0.date.timeIntervalSinceReferenceDate / 3_600).rounded(.down) * 3_600)
            }
            points = byHour.map { hour, samples in
                (hour.addingTimeInterval(1_800), samples.map(\.mmolPerL).reduce(0, +) / Double(samples.count))
            }
        } else {
            points = samples.map { ($0.date, $0.mmolPerL) }
        }
        points.sort { $0.date < $1.date }
        var segment = 0
        var previous: Date?
        return points.map { point in
            if let previous, point.date.timeIntervalSince(previous) > 3_600 { segment += 1 }
            previous = point.date
            return SensorLinePoint(date: point.date, value: point.value, segment: segment)
        }
    }

    // MARK: Blood pressure

    /// Typed-in readings and readings from Apple Health in one list, oldest first, for the days from
    /// `start` through `end`.
    static func bloodPressurePoints(manual: [BloodPressurePoint], appleHealth: [BloodPressurePoint],
                                    from start: Date, through end: Date, calendar: Calendar = .current) -> [BloodPressurePoint] {
        let lower = calendar.startOfDay(for: start)
        guard let upper = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end)) else { return [] }
        return (manual + appleHealth.map { var point = $0; point.fromAppleHealth = true; return point })
            .filter { $0.date >= lower && $0.date < upper }
            .sorted { $0.date < $1.date }
    }

    /// The blood pressure y-axis: round levels 20 mmHg apart that hold every reading and both NHS lines.
    static func bloodPressureScale(_ points: [BloodPressurePoint]) -> (low: Double, high: Double, levels: [Double]) {
        let lowest = Double(min(points.map(\.diastolic).min() ?? HealthReference.homeHighDiastolic, HealthReference.homeHighDiastolic))
        let highest = Double(max(points.map(\.systolic).max() ?? HealthReference.homeHighSystolic, HealthReference.homeHighSystolic))
        var step = 20.0
        var low = ((lowest - 5) / step).rounded(.down) * step
        var high = ((highest + 5) / step).rounded(.up) * step
        if (high - low) / step > 5 {
            step = 40
            low = ((lowest - 5) / step).rounded(.down) * step
            high = ((highest + 5) / step).rounded(.up) * step
        }
        low = max(0, low)
        return (low, high, stride(from: low, through: high, by: step).map { $0 })
    }

    /// The NHS information line for a 7-day average at or above 135/85 or below 90/60. Nil otherwise,
    /// and nil without an average: single readings are never judged.
    static func bloodPressureNote(_ average: BloodPressureAverage?) -> String? {
        guard let average else { return nil }
        if HealthMetrics.isAtOrAboveHomeHigh(systolic: average.systolic, diastolic: average.diastolic) {
            return "The NHS uses 135/85 or higher on home readings as high blood pressure. Talk to your GP or pharmacist about your readings."
        }
        if HealthMetrics.isBelowLow(systolic: average.systolic, diastolic: average.diastolic) {
            return "The NHS describes blood pressure below 90/60 as low. If you\u{2019}re worried about your readings, talk to your GP or pharmacist."
        }
        return nil
    }

    /// The sentence above the blood pressure chart. With a 7-day average the card already states it in its
    /// own block, so the sentence describes the chart instead of repeating the average.
    /// On screen the line above the chart already explains when an average appears, so only the audio
    /// graph summary (`explainsAverage`) repeats it.
    static func bloodPressureSentence(_ points: [BloodPressurePoint], average: BloodPressureAverage?, days: Int,
                                      explainsAverage: Bool = false) -> String {
        guard !points.isEmpty else { return "No readings in the last \(days) days." }
        let count = "\(points.count) \(points.count == 1 ? "reading" : "readings") in the last \(days) days."
        if average != nil || !explainsAverage { return count }
        return "\(count) A 7-day average needs readings on \(HealthReference.averageMinimumDays) of the last 7 days."
    }

    // MARK: Apple Health measures

    /// Steps and active energy are daily totals, so today's figure is only part of a day.
    static func isCumulative(_ metric: AppleHealthMetric) -> Bool {
        metric == .steps || metric == .activeEnergy
    }

    /// Days of the last week needed before it is compared with the usual range.
    static let comparisonMinimumDays = 3

    /// Compares the average of the last 7 days with the 10th to 90th percentile of the 30 days before
    /// them, once 14 of those days have data. The week is kept out of its own band: otherwise a week
    /// that really had moved would set the edge of the band and still read as within it. A percentile
    /// band puts one day in five outside by construction, so single days are never compared. Totals
    /// leave today out, because a part-day would always look low.
    static func usualComparison(_ daily: [(day: Date, value: Double)], cumulative: Bool, today: Date,
                                calendar: Calendar = .current) -> UsualComparison? {
        let todayStart = calendar.startOfDay(for: today)
        let lastDay = cumulative ? (calendar.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart) : todayStart
        guard let weekStart = calendar.date(byAdding: .day, value: -6, to: lastDay),
              let bandEnd = calendar.date(byAdding: .day, value: -1, to: weekStart),
              let bandStart = calendar.date(byAdding: .day, value: -(HealthReference.usualRangeWindowDays - 1), to: bandEnd)
        else { return nil }
        func values(from start: Date, through end: Date) -> [Double] {
            daily.filter {
                let day = calendar.startOfDay(for: $0.day)
                return day >= start && day <= end
            }.map(\.value)
        }
        guard let range = HealthMetrics.usualRange(values(from: bandStart, through: bandEnd)) else { return nil }
        let week = values(from: weekStart, through: lastDay)
        guard week.count >= comparisonMinimumDays else { return nil }
        let basis = week.reduce(0, +) / Double(week.count)
        let position: RangePosition = basis < range.lowerBound ? .below : basis > range.upperBound ? .above : .within
        return UsualComparison(range: range, basis: basis, position: position)
    }

    /// A value and its unit as shown on a card: ("8,412", "steps"), ("7 h 10 min", "").
    static func metricValue(_ metric: AppleHealthMetric, _ value: Double) -> (number: String, unit: String) {
        switch metric {
        case .steps: (Format.steps(value), "steps")
        case .activeEnergy: (Format.kcal(value), "kcal")
        case .restingHeartRate: ("\(Int(value.rounded()))", "bpm")
        case .heartRateVariability: ("\(Int(value.rounded()))", "ms")
        case .sleep: (Format.sleep(hours: value), "")
        case .cardioFitness: (value.formatted(.number.precision(.fractionLength(1))), "ml/kg/min")
        }
    }

    /// The value as number and unit parts, for a concatenated Text. Sleep has two: ("7", "h"), ("10", "min").
    static func metricParts(_ metric: AppleHealthMetric, _ value: Double) -> [(number: String, unit: String)] {
        guard metric == .sleep else { let parts = metricValue(metric, value); return [(parts.number, parts.unit)] }
        let minutes = Int((value * 60).rounded())
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? [("\(h)", "h")] : [("\(h)", "h"), ("\(m)", "min")]
    }

    /// The comparison line on a card. Totals show today so far as the big number but compare the last 7
    /// days, so the line says which: "Last 7 days: within your usual range".
    static func comparisonLine(_ metric: AppleHealthMetric, _ comparison: UsualComparison) -> String {
        guard isCumulative(metric) else { return comparison.phrase }
        return "Last 7 days: \(comparison.phrase.prefix(1).lowercased())\(comparison.phrase.dropFirst())"
    }

    /// The axis for the waist chart: at least 4 cm tall and centred on the data, so a 1 cm change does not
    /// run corner to corner and points never sit on the edge.
    static func waistAxisRange(_ values: [Double]) -> (low: Double, high: Double) {
        let low = values.min() ?? 0, high = values.max() ?? 1
        let padding = max(1, (4 - (high - low)) / 2)
        return (low - padding, high + padding)
    }

    /// The value in one string: "8,412 steps", "7 h 10 min", "58 bpm".
    static func metricText(_ metric: AppleHealthMetric, _ value: Double) -> String {
        let parts = metricValue(metric, value)
        return parts.unit.isEmpty ? parts.number : "\(parts.number)\(Format.unitSpace)\(parts.unit)"
    }

    /// Units spelt out for VoiceOver, which reads "ml/kg/min" letter by letter.
    static func spokenMetricText(_ metric: AppleHealthMetric, _ value: Double) -> String {
        let number = metricValue(metric, value).number
        return switch metric {
        case .steps: "\(number) steps"
        case .activeEnergy: "\(number) kilocalories"
        case .restingHeartRate: "\(number) beats per minute"
        case .heartRateVariability: "\(number) milliseconds"
        case .sleep: spokenSleep(hours: value)
        case .cardioFitness: "\(number) millilitres of oxygen per kilogram per minute"
        }
    }

    /// "7 hours 10 minutes".
    static func spokenSleep(hours: Double) -> String {
        let minutes = Int((hours * 60).rounded())
        let h = minutes / 60, m = minutes % 60
        let hoursText = "\(h) \(h == 1 ? "hour" : "hours")"
        return m == 0 ? hoursText : "\(hoursText) \(m) \(m == 1 ? "minute" : "minutes")"
    }

    /// The sentence above a measure's detail chart.
    static func metricSentence(_ metric: AppleHealthMetric, values: [Double], days: Int) -> String {
        guard !values.isEmpty else { return "No \(metric.title.lowercased()) from Apple Health in the last \(days) days." }
        let average = values.reduce(0, +) / Double(values.count)
        let text = metricText(metric, average)
        return switch metric {
        case .steps: "You averaged \(text) a day over the last \(days) days."
        case .activeEnergy: "You averaged \(text) of active energy a day over the last \(days) days."
        case .sleep: "You slept \(text) a night on average over the last \(days) days."
        default: "Your \(metric.title.lowercased()) averaged \(text) over the last \(days) days."
        }
    }

    /// The figures behind a comparison: "7-day average 58 bpm. Your usual range is 55 to 61 bpm."
    static func usualDetail(_ metric: AppleHealthMetric, _ comparison: UsualComparison) -> String {
        let low = metricText(metric, comparison.range.lowerBound), high = metricText(metric, comparison.range.upperBound)
        return "7-day average \(metricText(metric, comparison.basis)). Your usual range is \(low) to \(high)."
    }

    /// "About this measure": what it is and the published figure it can be read against, with the source.
    static func aboutMeasure(_ metric: AppleHealthMetric) -> (text: String, source: String) {
        switch metric {
        case .steps:
            ("Steps counted by your iPhone or Apple Watch. A large study found that for adults under 60 the benefit of more steps levels off at about 8,000 to 10,000 a day.",
             "Paluch and others, The Lancet Public Health, 2022")
        case .activeEnergy:
            ("An estimate of the energy you use moving about and exercising, on top of what your body uses at rest. The UK Chief Medical Officers recommend 150 minutes of moderate activity a week and strength work on 2 days.",
             "UK Chief Medical Officers\u{2019} Physical Activity Guidelines, 2019")
        case .sleep:
            ("Time asleep, as recorded by your Apple Watch or another sleep app. The NHS says most adults need 7 to 9 hours a night.",
             "NHS Every Mind Matters, Sleep")
        case .restingHeartRate:
            ("Your heart rate while you are still, measured by your Apple Watch through the day. The British Heart Foundation gives 60 to 100 beats a minute as the usual resting range for adults, and it is often lower in people who exercise a lot.",
             "British Heart Foundation")
        case .heartRateVariability:
            ("The variation in time between heartbeats, measured by Apple Watch in milliseconds (SDNN). It differs widely between people, so it means most when compared with your own usual range.",
             "Shaffer and Ginsberg, Frontiers in Public Health, 2017")
        case .cardioFitness:
            ("Apple Watch\u{2019}s estimate of your VO2 max, the most oxygen your body can use during hard exercise, from outdoor walks, runs and hikes.",
             "Apple Support, Track your cardio fitness levels")
        }
    }

    // MARK: Waist

    /// The ratio, the NICE band when it applies, and the working. No band below 0.40 (NICE has none) or
    /// at a BMI of 35 or more (NICE says the bands do not apply).
    static func waistToHeight(waistCm: Double, heightCm: Double, weightKg: Double?) -> WaistToHeightInfo? {
        guard let ratio = HealthMetrics.waistToHeight(waistCm: waistCm, heightCm: heightCm) else { return nil }
        let bmi = weightKg.map { $0 / pow(heightCm / 100, 2) }
        let formula = "\(Format.centimetres(waistCm)) ÷ \(Format.centimetres(heightCm)) = \(Format.ratio(ratio))"
        if let bmi, bmi >= HealthReference.waistToHeightValidBelowBMI {
            return WaistToHeightInfo(ratio: ratio, band: nil, bandLimits: nil, formula: formula,
                                     note: "NICE\u{2019}s waist-to-height bands are not meant for a BMI of 35 or more, so no band is shown.")
        }
        if (ratio * 100).rounded() / 100 < 0.40 {
            return WaistToHeightInfo(ratio: ratio, band: nil, bandLimits: nil, formula: formula,
                                     note: "NICE\u{2019}s bands start at 0.40.")
        }
        guard let band = HealthMetrics.waistToHeightBand(ratio: ratio, bmi: bmi) else {
            return WaistToHeightInfo(ratio: ratio, band: nil, bandLimits: nil, formula: formula, note: nil)
        }
        let limits = switch band {
        case .healthy: "0.40 to 0.49"
        case .increased: "0.50 to 0.59"
        case .high: "0.60 or more"
        }
        return WaistToHeightInfo(ratio: ratio, band: band, bandLimits: limits, formula: formula, note: nil)
    }

    /// The sentence above the waist chart: "88.5 cm, down 1 cm since Sat 7 Nov." Plain direction words,
    /// no judgement. Measurements oldest first.
    static func waistSentence(_ measurements: [(date: Date, cm: Double)]) -> String {
        guard let first = measurements.first, let last = measurements.last else { return "" }
        guard measurements.count > 1 else { return "\(Format.centimetres(last.cm)) on \(Format.shortDate(last.date))." }
        let change = ((last.cm - first.cm) * 10).rounded() / 10
        let since = Format.shortDate(first.date)
        if change == 0 { return "\(Format.centimetres(last.cm)), the same as on \(since)." }
        return "\(Format.centimetres(last.cm)), \(change < 0 ? "down" : "up") \(Format.centimetres(abs(change))) since \(since)."
    }

    // MARK: HbA1c

    /// The NHS band for a lab result, as information attributed to the NHS, never about the person.
    static func hba1cNote(_ mmolPerMol: Double) -> String {
        let value = mmolPerMol.rounded()
        if value >= HealthReference.hba1cDiabetesFrom {
            return "The NHS uses \(Format.hba1c(HealthReference.hba1cDiabetesFrom)) or more as the diabetes range. Your GP or diabetes team can explain what a result means for you."
        }
        if value >= HealthReference.hba1cRaisedFrom {
            return "The NHS calls 42 to \(Format.hba1c(HealthReference.hba1cDiabetesFrom - 1)) prediabetes, a higher risk of type 2 diabetes. Your GP can explain what a result means for you."
        }
        return "The NHS prediabetes range starts at \(Format.hba1c(HealthReference.hba1cRaisedFrom)), so this result is below it."
    }

    // MARK: Energy and sleep

    /// "You rated your energy on 24 of the last 30 days, 3.6 out of 5 on average."
    static func energySentence(_ ratings: [Int], days: Int) -> String {
        guard !ratings.isEmpty else { return "No energy ratings in the last \(days) days." }
        let average = Double(ratings.reduce(0, +)) / Double(ratings.count)
        return "You rated your energy on \(ratings.count) of the last \(days) days, \(average.formatted(.number.precision(.fractionLength(1)))) out of 5 on average."
    }

    /// "Sleep you typed in averaged 7 h 5 min over 12 nights."
    static func manualSleepSentence(_ hours: [Double]) -> String? {
        guard !hours.isEmpty else { return nil }
        let average = hours.reduce(0, +) / Double(hours.count)
        return "The sleep you added averaged \(Format.sleep(hours: average)) over \(hours.count) \(hours.count == 1 ? "night" : "nights")."
    }
}
