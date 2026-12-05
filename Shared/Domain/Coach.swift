import Foundation

/// The on-device training coach: plain rules over logged sets.
///
/// Everything here is a pure function of value types, so it runs instantly, works offline, can be
/// unit tested, and gives the same answer every time. The optional AI review is handed these
/// results to explain; it never works out numbers of its own.
///
/// Where a threshold comes from published guidance the comment says so. Most are coaching
/// conventions, and the wording shown to the user reflects that: suggestions, not instructions.
nonisolated enum Coach {

    // MARK: - Thresholds

    nonisolated struct Rules: Sendable {
        /// After this long away from a lift, repeat the last numbers before pushing on. Convention.
        var breakDays = 14
        /// After this long away, start lighter. Convention.
        var longBreakDays = 42
        var longBreakReduction = 0.10
        /// A step up bigger than this share of the current weight is a large jump (small dumbbells,
        /// machine stacks), so reps are pushed a little past the range first. Convention.
        var bigStepFraction = 0.10
        var bigStepExtraReps = 2
        /// Load to take off per rep missed below the range (Helms' progression guidance), capped.
        var dropPerMissedRep = 0.04
        var maximumDrop = 0.10
        /// Sessions without progress before a lift is called "may have stalled", and the least time
        /// they must span so three sessions in one week do not count. Convention.
        var stallSessions = 3
        var stallMinSpanDays = 8
        /// Sessions or time without progress before the word "plateau" is used. Convention.
        var plateauSessions = 6
        var plateauMinSpanDays = 28
        /// One rep of misjudged effort moves an estimated max by about 3%, so smaller moves are noise.
        var noise = 0.03
        /// History older than this is ignored when reading a trend.
        var lookbackDays = 112
        var minSessionsForTrend = 3
        /// Weekly hard sets per muscle. Around ten or more is where the volume research finds the
        /// better results; the upper bound is a convention.
        var lowSets = 4.0
        var productiveSets = 10.0
        var highSets = 20.0
        /// A set counts in part towards muscles it trains indirectly. Convention.
        var secondarySetShare = 0.5
        /// Protein intake above which extra protein stops adding to gains (Morton et al. 2018).
        var proteinPerKg = 1.6
        /// Food-logged days out of the last seven needed before saying anything about food.
        var minLoggedDays = 5
        /// Body weight falling faster than this share per week alongside stalled lifts is worth
        /// showing together. Convention.
        var fallingWeightPerWeek = -0.005

        static let standard = Rules()
    }

    // MARK: - Inputs

    /// A completed working set (never a warm-up).
    nonisolated struct WorkingSet: Hashable, Sendable {
        var weightKg: Double
        var reps: Int
    }

    /// One exercise in one session: its completed working sets in the order done.
    nonisolated struct Session: Hashable, Sendable {
        var date: Date
        var sets: [WorkingSet]
    }

    nonisolated enum Equipment: String, Sendable {
        case barbell, dumbbell, machine, cable, kettlebell, bodyweight, other

        init(_ raw: String) { self = Equipment(rawValue: raw.lowercased()) ?? .other }
    }

    /// The facts about an exercise the rules need.
    nonisolated struct Lift: Hashable, Sendable {
        var name: String
        var equipment: Equipment = .other
        /// Body weight is part of the load (pull-ups, dips); logged weight is anything added.
        var usesBodyweight = false
        var isCompound = false
        var isLowerBody = false
        /// The range the routine asks for, when there is one.
        var repRange: ClosedRange<Int>?
        var plannedSets: Int?

        /// Range to work in. Defaults are conventions: heavier and lower for big barbell lifts,
        /// lighter and higher for single-joint work.
        var range: ClosedRange<Int> {
            if let repRange { return repRange }
            if !isCompound { return 10...15 }
            return equipment == .barbell ? 6...10 : 8...12
        }
    }

    /// Reads "6-10", "6–10", "6 to 10" or "8".
    static func parseRepRange(_ text: String?) -> ClosedRange<Int>? {
        guard let text else { return nil }
        let numbers = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.filter { $0 > 0 }
        guard let first = numbers.first else { return nil }
        let last = numbers.count > 1 ? numbers[1] : first
        return min(first, last)...max(first, last)
    }

    // MARK: - Next-session target

    nonisolated struct Target: Hashable, Sendable {
        nonisolated enum Action: String, Sendable, Codable {
            case addWeight, addReps, hold, dropBack, repeatAfterBreak, easeBack
        }

        var action: Action
        /// Suggested weight. Zero means no added load.
        var weightKg: Double
        /// Per-set rep goals when the suggestion is specific; empty when it is "anywhere in range".
        var reps: [Int]
        var range: ClosedRange<Int>
        var sets: Int
        var usesBodyweight: Bool
        var lastWeightKg: Double
        var lastReps: [Int]
        var daysSinceLast: Int
        /// Upper rep goal when a big weight jump means working past the range first.
        var extendedTop: Int?

        var changesWeight: Bool { abs(weightKg - lastWeightKg) > 0.01 }

        /// "62.5 kg × 6–10", "60 kg × 8, 8, 8", "+5 kg × 6–10" or "9, 8, 8 reps".
        var headline: String {
            let repsText = reps.isEmpty ? "\(range.lowerBound)–\(range.upperBound)" : reps.map(String.init).joined(separator: ", ")
            guard weightKg > 0 else { return "\(repsText)\(Format.unitSpace)reps" }
            return "\(Coach.weightText(weightKg, added: usesBodyweight)) ×\(Format.unitSpace)\(repsText)"
        }

        /// What was done last time, e.g. "60 kg × 8, 8, 7".
        var lastTime: String {
            let repsText = lastReps.map(String.init).joined(separator: ", ")
            guard lastWeightKg > 0 else { return "\(repsText)\(Format.unitSpace)reps" }
            return "\(Coach.weightText(lastWeightKg, added: usesBodyweight)) ×\(Format.unitSpace)\(repsText)"
        }

        /// The "because" shown under every suggestion.
        var reason: String {
            let last = Coach.weightText(lastWeightKg, added: usesBodyweight)
            let next = Coach.weightText(weightKg, added: usesBodyweight)
            switch action {
            case .addWeight:
                return "You reached \(lastReps.min() ?? range.upperBound) or more reps on every set at \(last) last time, so \(next) is the next step."
            case .addReps:
                if let extendedTop {
                    return "The next weight up is a big jump from \(last), so keep adding reps towards \(extendedTop) before moving up."
                }
                if lastWeightKg <= 0 {
                    return "Last time you did \(lastTime). One more rep on one set is progress."
                }
                return "Last time you did \(lastTime). Same weight, one more rep."
            case .hold:
                return "The first set fell under \(range.lowerBound) reps last time. Staying at \(last) until every set is in range is the usual approach."
            case .dropBack:
                return "The first set has been under \(range.lowerBound) reps two sessions running. Dropping to \(next) lets you build back up in range."
            case .repeatAfterBreak:
                return "It has been \(daysSinceLast) days since you last did this, so repeating last time’s numbers is a sensible start."
            case .easeBack:
                return "It has been about \(max(1, daysSinceLast / 7)) weeks since you last did this. Starting a little lighter and building back is the usual approach."
            }
        }
    }

    /// The suggestion for the next time this lift is trained, from what was logged before `date`.
    /// Nil when the lift has never been logged.
    static func nextTarget(for lift: Lift, history: [Session], on date: Date = .now, rules: Rules = .standard) -> Target? {
        let past = sessions(history, before: date)
        guard let last = past.last else { return nil }
        let range = lift.range
        let (weight, lastReps) = workingSets(of: last)
        guard !lastReps.isEmpty else { return nil }
        let gap = days(from: last.date, to: date)
        let step = increment(for: lift, at: weight, history: past)
        let setCount = max(lift.plannedSets ?? lastReps.count, 1)

        func target(_ action: Target.Action, weight newWeight: Double, reps: [Int] = [], extendedTop: Int? = nil) -> Target {
            Target(action: action, weightKg: newWeight, reps: reps, range: range, sets: setCount,
                   usesBodyweight: lift.usesBodyweight, lastWeightKg: weight, lastReps: lastReps,
                   daysSinceLast: gap, extendedTop: extendedTop)
        }

        if gap >= rules.longBreakDays, weight > 0 {
            let lighter = max(roundedDown(weight * (1 - rules.longBreakReduction), step: step), 0)
            if lighter > 0, lighter < weight { return target(.easeBack, weight: lighter) }
        }
        if gap >= rules.breakDays {
            return target(.repeatAfterBreak, weight: weight, reps: lastReps)
        }

        // No load to add (press-ups, unweighted pull-ups): progress is reps.
        guard weight > 0 else {
            return target(.addReps, weight: 0, reps: addingOneRep(to: lastReps, cap: nil))
        }

        let top = range.upperBound
        if lastReps.allSatisfy({ $0 >= top }) {
            let isBigStep = step / weight > rules.bigStepFraction
            let extendedTop = top + rules.bigStepExtraReps
            if !isBigStep || lastReps.allSatisfy({ $0 >= extendedTop }) {
                return target(.addWeight, weight: weight + step)
            }
            return target(.addReps, weight: weight, reps: addingOneRep(to: lastReps, cap: extendedTop), extendedTop: extendedTop)
        }

        if let first = lastReps.first, first < range.lowerBound {
            let previous = past.dropLast().last
            let repeatedMiss = previous.map { session -> Bool in
                let (previousWeight, previousReps) = workingSets(of: session)
                return abs(previousWeight - weight) < 0.01
                    && (previousReps.first ?? range.lowerBound) < range.lowerBound
                    && days(from: session.date, to: last.date) < rules.breakDays
            } ?? false
            if repeatedMiss {
                let missed = range.lowerBound - first
                let fraction = min(Double(missed) * rules.dropPerMissedRep, rules.maximumDrop)
                // Always at least one loadable step, otherwise rounding can leave the weight unchanged.
                let lighter = min(roundedNearest(weight * (1 - fraction), step: step), weight - step)
                if lighter > 0 { return target(.dropBack, weight: lighter) }
            }
            return target(.hold, weight: weight, reps: lastReps.map { max($0, range.lowerBound) })
        }

        return target(.addReps, weight: weight, reps: addingOneRep(to: lastReps, cap: top))
    }

    /// The smallest sensible step up for this lift. Uses the gaps between weights the user has
    /// actually logged when there are any (their gym's dumbbells and stacks), otherwise a default
    /// for the equipment. Defaults are conventions.
    static func increment(for lift: Lift, at weight: Double, history: [Session] = []) -> Double {
        let fallback: Double
        switch lift.equipment {
        case .barbell: fallback = lift.isLowerBody && lift.isCompound && weight >= 100 ? 5 : 2.5
        case .dumbbell: fallback = weight <= 10 ? 1 : 2
        case .machine: fallback = 5
        case .cable: fallback = 2.5
        case .kettlebell: fallback = 4
        case .bodyweight, .other: fallback = 2.5
        }
        let weights = Set(history.flatMap(\.sets).map(\.weightKg).filter { $0 > 0 }).sorted()
        let gaps = zip(weights, weights.dropFirst()).map { $1 - $0 }.filter { $0 >= 0.5 }
        if let learned = gaps.min(), learned <= fallback * 2 { return learned }
        return fallback
    }

    // MARK: - Trend

    nonisolated struct Trend: Hashable, Sendable {
        nonisolated enum State: String, Sendable, Codable {
            case new, returning, progressing, steady, possiblyStalled, plateau, dropped
        }

        var state: State
        /// Sessions the reading is based on.
        var sessions: Int
        /// Sessions since the last one that beat everything before it.
        var sessionsSinceProgress: Int
        /// Change in the strength index across those sessions, as a fraction (0.06 = up 6%).
        var change: Double?
        var spanDays: Int

        var needsAttention: Bool { state == .possiblyStalled || state == .plateau || state == .dropped }

        var label: String {
            switch state {
            case .new: "Getting started"
            case .returning: "Back after a break"
            case .progressing: "Progressing"
            case .steady: "Steady"
            case .possiblyStalled: "May have stalled"
            case .plateau: "Plateau"
            case .dropped: "Dipped"
            }
        }

        var detail: String {
            let weeks = max(1, Int((Double(spanDays) / 7).rounded()))
            let over = "over \(weeks) week\(weeks == 1 ? "" : "s")"
            switch state {
            case .new:
                return "A few more sessions are needed before there is a trend to read."
            case .returning:
                return "Give it a few sessions to settle before reading anything into the numbers."
            case .progressing:
                if let change, change >= 0.01 { return "Up about \(Coach.percentText(change)) \(over)." }
                return "You beat your previous best within the last two sessions."
            case .steady:
                return "Holding level \(over). Small moves either way are normal."
            case .possiblyStalled:
                return "No new best in the last \(sessionsSinceProgress) sessions. That can be ordinary variation, so treat it as a note, not an alarm."
            case .plateau:
                return "No new best in \(sessionsSinceProgress) sessions. Sleep, food and missed sessions are worth checking before changing the plan."
            case .dropped:
                return "The last two sessions were noticeably below your recent best. One-off dips are common; a run of them can point to fatigue."
            }
        }
    }

    /// How a lift has been moving. Breaks longer than `breakDays` restart the clock, so a holiday
    /// is never read as a plateau.
    static func trend(for lift: Lift, history: [Session], on date: Date = .now, bodyWeightKg: Double? = nil, rules: Rules = .standard) -> Trend {
        let cutoff = date.addingTimeInterval(-Double(rules.lookbackDays) * 86_400)
        let recent = sessions(history, before: date).filter { $0.date >= cutoff }
        guard let latest = recent.last else {
            return Trend(state: .new, sessions: 0, sessionsSinceProgress: 0, change: nil, spanDays: 0)
        }

        // Only the run of sessions since the last long gap is read.
        var start = 0
        for index in recent.indices.dropFirst() where days(from: recent[index - 1].date, to: recent[index].date) >= rules.breakDays {
            start = index
        }
        let hadBreak = start > 0 || days(from: latest.date, to: date) >= rules.breakDays
        let run = Array(recent[start...])
        let span = days(from: run[0].date, to: latest.date)

        guard run.count >= rules.minSessionsForTrend, days(from: latest.date, to: date) < rules.breakDays else {
            return Trend(state: hadBreak ? .returning : .new, sessions: run.count, sessionsSinceProgress: 0, change: nil, spanDays: span)
        }

        let scores = run.map { strengthIndex(of: $0, lift: lift, bodyWeightKg: bodyWeightKg) }
        var lastProgress = 0
        for index in run.indices.dropFirst() where isProgress(run[index], score: scores[index], over: Array(run[..<index]), scores: Array(scores[..<index])) {
            lastProgress = index
        }
        let sinceProgress = run.count - 1 - lastProgress
        let stallSpan = days(from: run[lastProgress].date, to: latest.date)
        let change: Double? = scores[0] > 0 ? ((scores.suffix(3).max() ?? scores[0]) - scores[0]) / scores[0] : nil

        let state: Trend.State
        let priorBest = scores.dropLast(2).suffix(3).max() ?? 0
        if run.count >= 3, priorBest > 0, scores.suffix(2).allSatisfy({ $0 <= priorBest * (1 - rules.noise) }) {
            state = .dropped
        } else if sinceProgress >= rules.plateauSessions || (sinceProgress >= rules.stallSessions && stallSpan >= rules.plateauMinSpanDays) {
            state = .plateau
        } else if sinceProgress >= rules.stallSessions, stallSpan >= rules.stallMinSpanDays {
            state = .possiblyStalled
        } else if sinceProgress <= 1 {
            state = .progressing
        } else {
            state = .steady
        }
        return Trend(state: state, sessions: run.count, sessionsSinceProgress: sinceProgress, change: change, spanDays: span)
    }

    /// A single number per session that rises with either more weight or more reps. It is the same
    /// Epley estimate the exercise chart shows (`Strength.estimatedOneRepMax`), so the two always
    /// agree. For bodyweight lifts body weight is part of the load so that five reps with added
    /// weight can be compared with ten without.
    static func strengthIndex(of session: Session, lift: Lift, bodyWeightKg: Double? = nil) -> Double {
        let base = lift.usesBodyweight ? (bodyWeightKg ?? 75) : 0
        return session.sets.map { set in
            Strength.estimatedOneRepMax(weightKg: base + set.weightKg, reps: set.reps)
                ?? Double(min(set.reps, Strength.maximumEstimateReps))
        }.max() ?? 0
    }

    /// Progress is any of: a higher index than every earlier session, a heavier working weight than
    /// before, or more total reps at a working weight already used.
    private static func isProgress(_ session: Session, score: Double, over earlier: [Session], scores: [Double]) -> Bool {
        guard let best = scores.max() else { return true }
        if score > best + 0.0001 { return true }
        let (weight, reps) = workingSets(of: session)
        let earlierWork = earlier.map { workingSets(of: $0) }
        if weight > (earlierWork.map(\.weight).max() ?? 0) + 0.01 { return true }
        let sameWeight = earlierWork.filter { abs($0.weight - weight) < 0.01 }
        if let bestTotal = sameWeight.map({ $0.reps.reduce(0, +) }).max() {
            return reps.reduce(0, +) > bestTotal
        }
        return false
    }

    // MARK: - Weekly volume

    nonisolated enum VolumeBand: String, Sendable, Codable {
        case none, low, building, productive, high

        var label: String {
            switch self {
            case .none: "Not trained"
            case .low: "Low"
            case .building: "Maintaining"
            case .productive: "In the productive range"
            case .high: "High"
            }
        }
    }

    nonisolated struct MuscleLoad: Hashable, Sendable, Identifiable {
        var muscle: MuscleGroup
        /// Hard sets this week, counting indirect work in part.
        var sets: Double
        var band: VolumeBand
        var id: String { muscle.rawValue }
    }

    /// Muscles shown in the weekly volume view, in a stable order.
    static let trackedMuscles: [MuscleGroup] = [.chest, .back, .shoulders, .biceps, .triceps, .quads, .hamstrings, .glutes, .calves, .core]

    /// Hard sets per muscle for a week of training. `work` is one entry per exercise performed:
    /// its muscles and how many working sets were completed.
    static func weeklySets(_ work: [(primary: MuscleGroup, secondary: [MuscleGroup], sets: Int)], rules: Rules = .standard) -> [MuscleLoad] {
        var totals: [MuscleGroup: Double] = [:]
        for entry in work {
            totals[entry.primary, default: 0] += Double(entry.sets)
            for muscle in entry.secondary where muscle != entry.primary {
                totals[muscle, default: 0] += Double(entry.sets) * rules.secondarySetShare
            }
        }
        return trackedMuscles.map { muscle in
            let sets = totals[muscle] ?? 0
            return MuscleLoad(muscle: muscle, sets: sets, band: band(forSets: sets, rules: rules))
        }
    }

    static func band(forSets sets: Double, rules: Rules = .standard) -> VolumeBand {
        switch sets {
        case ..<0.5: .none
        case ..<rules.lowSets: .low
        case ..<rules.productiveSets: .building
        case ...rules.highSets: .productive
        default: .high
        }
    }

    // MARK: - Weekly notes

    nonisolated struct LiftStatus: Hashable, Sendable {
        var name: String
        var isCompound: Bool
        var trend: Trend
        /// The first set of the latest session this week fell under the rep range.
        var underRangeThisWeek = false
    }

    nonisolated struct WeekInput: Sendable {
        var sessionsDone: Int
        var sessionsPlanned: Int
        var muscles: [MuscleLoad] = []
        var lifts: [LiftStatus] = []
        /// Trend body-weight change per week as a fraction of body weight (-0.005 = down 0.5% a week).
        var weightChangePerWeek: Double?
        /// Average daily protein over the last seven days, per kg of body weight.
        var proteinPerKg: Double?
        /// Days with food logged out of the last seven.
        var foodDaysLogged = 0
    }

    nonisolated struct Note: Hashable, Sendable, Identifiable {
        nonisolated enum Kind: String, Sendable, Codable {
            case lighterWeek, energy, protein, dropped, stalled, lowVolume, highVolume, progress, consistency
        }
        nonisolated enum Tone: String, Sendable, Codable { case positive, neutral, attention }

        var kind: Kind
        var tone: Tone
        var title: String
        /// One short, complete sentence for the Coach card on the Train tab; `detail` has the full advice.
        var summary: String
        var detail: String
        var id: String { kind.rawValue + title }
    }

    /// Things worth a look this week, most important first. Each is a pattern in the user's own
    /// numbers with a possible reading of it, never a diagnosis.
    static func notes(for week: WeekInput, rules: Rules = .standard) -> [Note] {
        var notes: [Note] = []
        let stalled = week.lifts.filter { $0.trend.state == .possiblyStalled || $0.trend.state == .plateau }
        let dropped = week.lifts.filter { $0.trend.state == .dropped }
        let progressing = week.lifts.filter { $0.trend.state == .progressing }
        let underRange = week.lifts.filter(\.underRangeThisWeek)

        // A lighter week is only raised when more than one sign of accumulated fatigue lines up.
        let fatigueSigns = [dropped.filter(\.isCompound).count >= 2, underRange.count >= 2, stalled.count >= 3].filter { $0 }.count
        if fatigueSigns >= 2 {
            notes.append(Note(kind: .lighterWeek, tone: .attention, title: "A lighter week is an option",
                              summary: "Several lifts have slipped or stalled together.",
                              detail: "Several lifts have slipped or stalled together. One option is a week with about a third to half fewer sets at the same weights, then carry on."))
        }

        let foodIsLogged = week.foodDaysLogged >= rules.minLoggedDays
        if stalled.count + dropped.count >= 2, let rate = week.weightChangePerWeek, rate <= rules.fallingWeightPerWeek {
            notes.append(Note(kind: .energy, tone: .attention, title: "Lifts flat while weight falls",
                              summary: "Your weight trend is down about \(percentText(-rate)) a week.",
                              detail: "Your weight trend is down about \(percentText(-rate)) a week while \(brief((stalled + dropped).map { inSentence($0.name) }, shown: 3)) \(stalled.count + dropped.count == 1 ? "has" : "have") not moved. Eating less than you use is one possible reason."))
        }
        if foodIsLogged, let protein = week.proteinPerKg, protein < rules.proteinPerKg {
            notes.append(Note(kind: .protein, tone: .attention, title: "Protein is on the low side",
                              summary: "The last week averaged about \(protein.formatted(.number.precision(.fractionLength(1))))\(Format.unitSpace)g per kg.",
                              detail: "The last week averaged about \(protein.formatted(.number.precision(.fractionLength(1))))\(Format.unitSpace)g per kg of body weight. Research suggests muscle gain levels off at around \(rules.proteinPerKg.formatted(.number.precision(.fractionLength(1))))\(Format.unitSpace)g per kg, so there may be room here."))
        }

        if !dropped.isEmpty {
            notes.append(Note(kind: .dropped, tone: .attention, title: headline(dropped.map(\.name), noun: "lift", one: "dipped", many: "dipped"),
                              summary: "The last two sessions were below your recent best.",
                              detail: named(dropped.map(\.name), shown: 2) + "The last two sessions were below your recent best. A single off week is common; sleep, food and a busy week are the usual suspects."))
        }
        if !stalled.isEmpty {
            notes.append(Note(kind: .stalled, tone: .neutral, title: headline(stalled.map(\.name), noun: "lift", one: "may have stalled", many: "may have stalled"),
                              summary: "No new best in the last few sessions.",
                              detail: named(stalled.map(\.name), shown: 2) + "No new best in the last few sessions. Options people use: keep at it for another week or two, add a set, or switch the rep range for a while."))
        }

        let trained = week.muscles.filter { $0.band != .none }
        let low = trained.filter { $0.band == .low }
        if week.sessionsDone >= 2, !low.isEmpty {
            notes.append(Note(kind: .lowVolume, tone: .neutral, title: "Light week for \(brief(low.map { $0.muscle.title.lowercased() }, shown: 3))",
                              summary: "Under \(Int(rules.lowSets)) hard sets this week.",
                              detail: "Under \(Int(rules.lowSets)) hard sets this week. Around \(Int(rules.productiveSets)) or more a week is where growth tends to be better, though a few sets are enough to maintain."))
        }
        let high = week.muscles.filter { $0.band == .high }
        if !high.isEmpty {
            notes.append(Note(kind: .highVolume, tone: .neutral, title: "A lot of sets for \(brief(high.map { $0.muscle.title.lowercased() }, shown: 3))",
                              summary: "More than \(Int(rules.highSets)) hard sets this week.",
                              detail: "More than \(Int(rules.highSets)) hard sets this week. That is fine if you are recovering well; the evidence for doing more than this is thin."))
        }

        if !progressing.isEmpty {
            let names = progressing.map(\.name)
            let detail = names.count == 1 ? "You set a new best in the last two sessions."
                : names.count == 2 ? "New bests on each within the last two sessions."
                : "New bests within the last two sessions on \(brief(names.map(inSentence), shown: 3))."
            notes.append(Note(kind: .progress, tone: .positive, title: headline(names, noun: "lift", one: "is moving up", many: "are moving up"),
                              summary: detail, detail: detail))
        }
        if week.sessionsPlanned > 0, week.sessionsDone >= week.sessionsPlanned {
            notes.append(Note(kind: .consistency, tone: .positive, title: "Weekly target met",
                              summary: "\(week.sessionsDone) session\(week.sessionsDone == 1 ? "" : "s") against a target of \(week.sessionsPlanned).",
                              detail: "\(week.sessionsDone) session\(week.sessionsDone == 1 ? "" : "s") this week against a target of \(week.sessionsPlanned). Turning up is most of it."))
        }
        return notes
    }

    // MARK: - Helpers

    /// Sessions with at least one usable set, oldest first, strictly before `date`.
    private static func sessions(_ history: [Session], before date: Date) -> [Session] {
        history
            .map { Session(date: $0.date, sets: $0.sets.filter { $0.reps > 0 && $0.weightKg >= 0 }) }
            .filter { !$0.sets.isEmpty && $0.date < date }
            .sorted { $0.date < $1.date }
    }

    /// The weight most sets were done at (the heavier one on a tie) and the reps at that weight.
    static func workingSets(of session: Session) -> (weight: Double, reps: [Int]) {
        let grouped = Dictionary(grouping: session.sets, by: \.weightKg)
        guard let weight = grouped.max(by: { ($0.value.count, $0.key) < ($1.value.count, $1.key) })?.key else { return (0, []) }
        return (weight, session.sets.filter { $0.weightKg == weight }.map(\.reps))
    }

    /// Raises the weakest set by one rep, leaving sets already at the cap alone.
    private static func addingOneRep(to reps: [Int], cap: Int?) -> [Int] {
        var goal = reps
        let candidates = goal.indices.filter { cap == nil || goal[$0] < cap! }
        guard let weakest = candidates.min(by: { goal[$0] < goal[$1] }) else { return goal }
        goal[weakest] += 1
        return goal
    }

    private static func days(from start: Date, to end: Date) -> Int {
        Calendar.current.dateComponents([.day], from: start.dayStart, to: end.dayStart).day ?? 0
    }

    private static func roundedNearest(_ kg: Double, step: Double) -> Double {
        step > 0 ? (kg / step).rounded() * step : kg
    }

    private static func roundedDown(_ kg: Double, step: Double) -> Double {
        step > 0 ? (kg / step).rounded(.down) * step : kg
    }

    static func weightText(_ kg: Double, added: Bool = false) -> String {
        "\(added ? "+" : "")\(kg.formatted(.number.precision(.fractionLength(0...2))))\u{00A0}kg"
    }

    static func percentText(_ fraction: Double) -> String {
        let percent = fraction * 100
        return "\(percent.formatted(.number.precision(.fractionLength(abs(percent) < 10 ? 0...1 : 0...0))))%"
    }

    /// Names at most `shown` items and counts the rest: "Squat, bench press, row and 4 more".
    static func brief(_ items: [String], shown: Int) -> String {
        guard items.count > shown + 1 else { return list(items) }
        return items.prefix(shown).joined(separator: ", ") + " and \(items.count - shown) more"
    }

    /// Lift names are stored capitalised for titles and rows. Inside a sentence they read as ordinary
    /// words ("bench press"), except names led by a proper noun or a letter code ("Romanian deadlift",
    /// "T-bar row", "EZ-bar curl"), which keep their capitals. Custom exercises are user-typed, so the
    /// proper-noun list is a best effort.
    private static let properNameLeads: Set<String> = ["Arnold", "Bulgarian", "Copenhagen", "Jefferson", "JM", "Nordic", "Pallof", "Pendlay", "Romanian", "Russian", "Smith", "Turkish", "Zercher", "Zottman", "Larsen"]

    static func inSentence(_ name: String) -> String {
        guard let first = name.first, first.isUppercase else { return name }
        let word = name.prefix(while: \.isLetter)
        // A single capital ("T-bar") or a run of capitals ("EZ", "RDL") is a code, not a word.
        guard word.count > 1, word.dropFirst().allSatisfy(\.isLowercase), !properNameLeads.contains(String(word)) else { return name }
        return first.lowercased() + name.dropFirst()
    }

    /// Names that open a sentence: the first keeps its capital, the rest read mid-sentence.
    static func opening(_ names: [String]) -> [String] {
        Array(names.prefix(1)) + names.dropFirst().map(inSentence)
    }

    /// A note title that names one or two lifts and counts any more: "Bench press may have
    /// stalled", "Squat and row are moving up", "5 lifts are moving up".
    static func headline(_ names: [String], noun: String, one: String, many: String) -> String {
        let names = opening(names)
        switch names.count {
        case 1: return "\(names[0]) \(one)"
        case 2: return "\(list(names)) \(many)"
        default: return "\(names.count) \(noun)s \(many)"
        }
    }

    /// When a title only counts lifts, the detail starts by naming them.
    static func named(_ names: [String], shown: Int) -> String {
        names.count > 2 ? "\(brief(opening(names), shown: shown)). " : ""
    }

    /// "Bench press", "Bench press and squat", "Bench press, squat and row".
    static func list(_ items: [String]) -> String {
        switch items.count {
        case 0: ""
        case 1: items[0]
        case 2: "\(items[0]) and \(items[1])"
        default: items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
        }
    }
}
