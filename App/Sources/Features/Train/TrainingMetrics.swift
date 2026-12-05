import Foundation

nonisolated struct TrainingSetValue {
    var kg: Double = 0
    var reps: Int = 0
    var seconds: Int = 0
    var metres: Double = 0
    var warmup = false
    var done = true
}

nonisolated enum TrainingRecord: Equatable {
    case estimatedMax(Double)
    case heaviest(Double)
    case reps(kg: Double, count: Int)
}

nonisolated struct TrainingMetrics {
    let estimatedMax: Double?
    let heaviest: Double?
    let bestSet: (kg: Double, reps: Int)?
    let bestReps: Int?
    let seconds: Int
    let metres: Double
    private let repsByWeight: [Double: Int]

    init(sets: [TrainingSetValue]) {
        let working = sets.filter { $0.done && !$0.warmup }
        let lifts = working.filter { $0.reps > 0 }
        estimatedMax = lifts.compactMap { Strength.estimatedOneRepMax(weightKg: $0.kg, reps: $0.reps) }.max()
        heaviest = lifts.map(\.kg).filter { $0 > 0 }.max()
        bestSet = lifts.filter { $0.kg > 0 }
            .map { (kg: $0.kg, reps: $0.reps) }
            .reduce(nil) { best, set in Self.isBetter(set, than: best) ? set : best }
        bestReps = lifts.map(\.reps).max()
        repsByWeight = Dictionary(grouping: lifts, by: \.kg).mapValues { $0.map(\.reps).max() ?? 0 }
        seconds = working.reduce(0) { $0 + $1.seconds }
        metres = working.reduce(0) { $0 + $1.metres }
    }

    /// Highest estimated one-rep max wins; a tie goes to the heavier weight, then to more reps. Both the
    /// session's best set and the best-ever tile use this, so they can never disagree.
    static func isBetter(_ set: (kg: Double, reps: Int), than best: (kg: Double, reps: Int)?) -> Bool {
        guard let best else { return true }
        let new = Strength.estimatedOneRepMax(weightKg: set.kg, reps: set.reps) ?? 0
        let old = Strength.estimatedOneRepMax(weightKg: best.kg, reps: best.reps) ?? 0
        // Equal estimates can differ in the last bit (100 kg × 3 works out a hair above 110 kg × 1), and real
        // differences are never smaller than about 0.08 kg, so anything closer is a tie.
        if abs(new - old) > 1e-6 { return new > old }
        if set.kg != best.kg { return set.kg > best.kg }
        return set.reps > best.reps
    }

    /// The best set across sessions and the session it came from. On a full tie the earlier entry in the list
    /// keeps the record, as the other record tiles do.
    static func bestSet(across sessions: [(date: Date, metrics: TrainingMetrics)]) -> (date: Date, kg: Double, reps: Int)? {
        sessions.reduce(nil) { best, session in
            guard let set = session.metrics.bestSet,
                  isBetter(set, than: best.map { (kg: $0.kg, reps: $0.reps) }) else { return best }
            return (date: session.date, kg: set.kg, reps: set.reps)
        }
    }

    /// The first observation is a baseline. Ties and first attempts at a new load are not rep records.
    func records(after history: [Self]) -> [TrainingRecord] {
        var records: [TrainingRecord] = []
        if let estimatedMax, let previous = history.compactMap(\.estimatedMax).max(), estimatedMax > previous {
            records.append(.estimatedMax(estimatedMax))
        }
        if let heaviest, let previous = history.compactMap(\.heaviest).max(), heaviest > previous {
            records.append(.heaviest(heaviest))
        }
        for (kg, count) in repsByWeight.sorted(by: { $0.key > $1.key }) {
            if let previous = history.compactMap({ $0.repsByWeight[kg] }).max(), count > previous {
                records.append(.reps(kg: kg, count: count))
            }
        }
        return records
    }
}

nonisolated struct TrainingRestClock: Equatable, Codable {
    private(set) var deadline: Date?
    private(set) var startedAt: Date?
    private(set) var enabled = true
    private var adjustment = 0
    private var baseInterval = 90
    private var interval = 90

    mutating func start(compound: Bool, at now: Date) {
        guard enabled else { return }
        baseInterval = compound ? 150 : 90
        interval = min(3600, max(15, baseInterval + adjustment))
        startedAt = now
        deadline = now.addingTimeInterval(Double(interval))
    }

    func remaining(at now: Date) -> Int {
        guard let deadline else { return 0 }
        return max(0, Int(ceil(deadline.timeIntervalSince(now))))
    }

    mutating func adjust(by seconds: Int, at now: Date) {
        guard let deadline, deadline > now else { return }
        let adjusted = min(3600, max(15, interval + seconds))
        self.deadline = deadline.addingTimeInterval(Double(adjusted - interval))
        interval = adjusted
        adjustment = adjusted - baseInterval
    }

    mutating func expire(at now: Date) -> Bool {
        guard deadline != nil, remaining(at: now) == 0 else { return false }
        skip()
        return true
    }

    mutating func skip() {
        deadline = nil
        startedAt = nil
    }

    mutating func setEnabled(_ value: Bool) {
        enabled = value
        if !value { skip() }
    }
}

nonisolated enum TrainingMetric: String, Identifiable {
    case estimate = "Est. 1RM"
    case weight = "Heaviest"
    case reps = "Reps"
    case time = "Time"
    case distance = "Distance"

    var id: Self { self }

    func value(_ metrics: TrainingMetrics) -> Double? {
        switch self {
        case .estimate: metrics.estimatedMax
        case .weight: metrics.heaviest
        case .reps: metrics.bestReps.map(Double.init)
        case .time: metrics.seconds > 0 ? Double(metrics.seconds) : nil
        case .distance: metrics.metres > 0 ? metrics.metres : nil
        }
    }

}

nonisolated struct TrainingChartPoint: Identifiable {
    let id: UUID
    let date: Date
    let value: Double
    let record: Bool

    /// Input is chronological. A missing measurement does not interrupt the record comparison.
    static func series(_ sessions: [(id: UUID, date: Date, metrics: TrainingMetrics)], for metric: TrainingMetric) -> [Self] {
        var high: Double?
        return sessions.compactMap { session in
            guard let value = metric.value(session.metrics) else { return nil }
            let record = high.map { value > $0 } ?? false
            high = max(high ?? value, value)
            return Self(id: session.id, date: session.date, value: value, record: record)
        }
    }
}
