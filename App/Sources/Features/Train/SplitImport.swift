import Foundation
import SwiftData

/// A workout split read from text: training days, each with exercises, sets and reps.
nonisolated struct ParsedSplit: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        /// The exercise name as written.
        var name: String
        var sets: Int
        /// Canonical reps ("8" or "8–12"), or empty for timed work, AMRAP or no target.
        var repRange: String
        /// Seconds per set when the line gave a time ("3 x 45s").
        var seconds: Int?
    }

    struct Day: Equatable, Sendable {
        var name: String
        /// What followed the day's name, e.g. "chest, shoulders, triceps".
        var detail: String
        var entries: [Entry]
    }

    var name: String
    var days: [Day]

    var exerciseCount: Int { days.reduce(0) { $0 + $1.entries.count } }
}

/// Reads and writes workout splits as plain text, so a split can come from Claude, a coach's message, a note
/// or a spreadsheet, and the user's routines can go back out the same way.
///
/// The text it writes, and the text it reads most reliably:
///
///     Split: Push pull legs
///     Day: Push
///     Bench press 4 x 6-8
///     Plank 3 x 45s
///
/// It also reads the loose ways splits are usually written: "Day 1 – Push (chest/tris)", "Monday: Upper",
/// "## Pull", bullets and numbering, "4x8", "4 × 8–10", "3 sets of 12", "3 sets x 10 reps", "3 x AMRAP",
/// "3 x 30 sec", and JSON ({"name", "days": [{"name", "exercises": [{"name", "sets", "reps"}]}]}).
nonisolated enum SplitText {
    static func parse(_ raw: String, knownNames: Set<String> = []) -> ParsedSplit {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("["), let split = parseJSON(trimmed) { return split }

        var name = ""
        var days: [ParsedSplit.Day] = []
        var pending: ParsedSplit.Day?

        func close() {
            if let day = pending, !day.entries.isEmpty { days.append(day) }
            // A heading with nothing under it before the first day is the split's title ("Upper / Lower (4 days)").
            else if let day = pending, days.isEmpty, name.isEmpty, !day.name.hasPrefix("Day ") { name = day.name }
            pending = nil
        }

        for rawLine in trimmed.components(separatedBy: .newlines) {
            let line = clean(rawLine)
            guard !line.isEmpty else { continue }
            if let value = labelled(line, ["split", "programme", "program", "plan", "name"]) {
                if days.isEmpty && (pending?.entries.isEmpty ?? true) { name = value }
                continue
            }
            if isNote(line) { continue }
            if let entry = entry(from: line) {
                if pending == nil { pending = .init(name: "", detail: "", entries: []) }
                pending?.entries.append(entry)
                continue
            }
            // A line with no sets or reps is a heading, unless it names an exercise the library knows and the
            // day is already under way ("Pull-ups" on a list where some lines leave out the sets).
            if let current = pending, !current.entries.isEmpty || !current.name.isEmpty,
               knownNames.contains(ExerciseMatcher.key(line)) {
                pending?.entries.append(.init(name: line, sets: 3, repRange: "", seconds: nil))
                continue
            }
            let heading = dayHeading(line, index: days.count + 1)
            if days.isEmpty, pending == nil, name.isEmpty, rawLine.trimmingCharacters(in: .whitespaces).hasPrefix("# ") {
                name = heading.name
                continue
            }
            close()
            pending = .init(name: heading.name, detail: heading.detail, entries: [])
        }
        close()
        for index in days.indices where days[index].name.isEmpty {
            days[index].name = days.count == 1 && !name.isEmpty ? name : "Day \(index + 1)"
        }
        return ParsedSplit(name: name, days: days)
    }

    /// The user's routines in the format `parse` reads.
    @MainActor static func export(_ routines: [Routine], name: String = "My routines") -> String {
        var lines = ["Split: \(name)"]
        for routine in routines {
            lines.append("")
            lines.append("Day: \(routine.name)")
            for item in routine.sortedItems {
                guard let exercise = item.exercise else { continue }
                if exercise.kind == .timed, let hold = RoutineItem.holdSeconds(in: item.repRange) {
                    lines.append("\(exercise.name) \(item.sets) x \(hold)s")
                    continue
                }
                let reps = (TrainFormat.repRange(from: item.repRange) ?? item.repRange)
                    .replacingOccurrences(of: "\u{2013}", with: "-")
                lines.append(reps.isEmpty ? "\(exercise.name) \(item.sets) sets" : "\(exercise.name) \(item.sets) x \(reps)")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// What to ask Claude (or any assistant) for so the answer pastes straight in.
    static let assistantInstructions = """
    Write my workout split for the Neffs Health app in exactly this plain-text format, with no other text:

    Split: <name of the split>
    Day: <name of the first training day>
    <exercise name> <sets> x <reps or rep range>
    <exercise name> <sets> x <reps or rep range>
    Day: <name of the next training day>
    ...

    Use common gym names such as Bench press, Back squat, Romanian deadlift, Lat pulldown, Lateral raise. For holds or timed work write the seconds, for example "Plank 3 x 45s". Leave out rest days, warm-ups and notes.
    """

    // MARK: Lines

    /// Strips bullets, numbering, markdown and fancy punctuation.
    static func clean(_ line: String) -> String {
        var text = line
            .replacingOccurrences(of: "\u{00D7}", with: "x")
            .replacingOccurrences(of: "\u{2715}", with: "x")
            .replacingOccurrences(of: "\u{2013}", with: "-")
            .replacingOccurrences(of: "\u{2014}", with: "-")
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespaces)
        text = text.replacingOccurrences(of: #"^(#+|[-•·>]+|\d{1,2}[.)](?!\d))\s*"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespaces)
    }

    private static func labelled(_ line: String, _ labels: [String]) -> String? {
        for label in labels {
            if let range = line.range(of: #"^\#(label)\s*:\s*"#, options: [.regularExpression, .caseInsensitive]) {
                let value = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                return value.isEmpty ? nil : value
            }
        }
        return nil
    }

    private static func isNote(_ line: String) -> Bool {
        let lower = line.lowercased()
        return ["note", "notes", "rest", "rest:", "warm-up", "warm up", "warmup", "cool down", "tempo", "rpe"].contains { lower.hasPrefix($0 + ":") }
            || lower.hasPrefix("rest between") || lower.hasPrefix("rest ") && lower.contains("min")
            || lower == "rest" || lower == "rest day" || lower.hasPrefix("rest day")
    }

    /// The day's name without "Day 1", weekday or separators; anything in brackets becomes the detail.
    static func dayHeading(_ line: String, index: Int) -> (name: String, detail: String) {
        var text = line
        if let value = labelled(text, ["day \\d+", "day", "workout \\d+", "workout", "session \\d+", "session"]) { text = value }
        let weekdays = "monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tue|tues|wed|thu|thur|thurs|fri|sat|sun"
        text = text.replacingOccurrences(of: #"^(day|workout|session|week)\s*\d+\s*[:\-|.]?\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"^(\#(weekdays))\b\s*[:\-|.]?\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
        var detail = ""
        if let open = text.firstIndex(where: { $0 == "(" || $0 == "[" }) {
            detail = String(text[text.index(after: open)...]).trimmingCharacters(in: CharacterSet(charactersIn: ")] "))
            text = String(text[..<open])
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " :-|.,"))
        if text.isEmpty { text = "Day \(index)" }
        return (sentenceCase(text), detail)
    }

    /// One exercise line, if the line gives sets (and usually reps or a time).
    static func entry(from line: String) -> ParsedSplit.Entry? {
        let patterns: [String] = [
            // 4 x 6-8, 4x8, 3 sets x 10 reps, 3 x 45s, 3 x AMRAP
            #"(\d{1,2})\s*(?:sets?\s*)?x\s*(\d{1,3}(?:\s*(?:-|to)\s*\d{1,3})?|amrap|max|failure)\s*(s|sec|secs|seconds|min|mins|minutes|reps?)?\b"#,
            // 3 sets of 12, 3 sets of 8-10 reps, 3 sets 12 reps
            #"(\d{1,2})\s*sets?\s*(?:of\s*)?(\d{1,3}(?:\s*(?:-|to)\s*\d{1,3})?|amrap)?\s*(s|sec|secs|seconds|min|mins|minutes|reps?)?\b"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let whole = Range(match.range, in: line) else { continue }
            func group(_ i: Int) -> String? {
                Range(match.range(at: i), in: line).map { String(line[$0]) }
            }
            guard let sets = group(1).flatMap(Int.init), (1...20).contains(sets) else { continue }
            let amount = group(2)?.lowercased() ?? ""
            let unit = group(3)?.lowercased() ?? ""
            var name = line.replacingCharacters(in: whole, with: " ")
            // Notes after the scheme ("@ RPE 8", "rest 90s") are not part of the name.
            if let at = name.range(of: #"\s(@|(rpe|rir|rest|tempo)\b).*$"#, options: [.regularExpression, .caseInsensitive]) {
                name.removeSubrange(at)
            }
            name = name.replacingOccurrences(of: #"\(\s*\)"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: " :-|,.()"))
            guard name.rangeOfCharacter(from: .letters) != nil else { continue }
            if ["s", "sec", "secs", "seconds", "min", "mins", "minutes"].contains(unit), let value = Int(amount.prefix { $0.isNumber }) {
                let seconds = unit.hasPrefix("m") ? value * 60 : value
                return .init(name: sentenceCase(name), sets: sets, repRange: "", seconds: seconds)
            }
            let reps = TrainFormat.repRange(from: amount) ?? ""
            return .init(name: sentenceCase(name), sets: sets, repRange: reps, seconds: nil)
        }
        return nil
    }

    private static func sentenceCase(_ text: String) -> String {
        let words = text.split(separator: " ")
        // Leave mixed or lower case alone; only tame SHOUTED headings and Title Case Every Word.
        let shouted = text == text.uppercased() && text.count > 3
        let titled = words.count > 1 && words.allSatisfy { $0.first?.isUppercase ?? true }
        guard shouted || titled else { return text.prefix(1).uppercased() + text.dropFirst() }
        // Single letters and short codes ("Upper A", "PPL") keep their capitals.
        let tamed = words.enumerated().map { index, word -> String in
            let keep = word.count == 1 || (word.count <= 4 && word == word.uppercased() && !shouted)
            let lower = keep ? String(word) : word.lowercased()
            return index == 0 ? lower.prefix(1).uppercased() + lower.dropFirst() : lower
        }
        return tamed.joined(separator: " ")
    }

    /// First letter in capitals, the rest as written: for a day's detail line.
    static func capitalisedFirst(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    // MARK: JSON

    private struct JSONSplit: Decodable {
        var name: String?
        var split: String?
        var days: [JSONDay]?
        var routines: [JSONDay]?
    }

    private struct JSONDay: Decodable {
        var name: String?
        var day: String?
        var exercises: [JSONExercise]
    }

    private struct JSONExercise: Decodable {
        var name: String?
        var exercise: String?
        var exerciseId: String?
        var sets: Int?
        var reps: Flexible?
        var repRange: Flexible?
        var seconds: Int?
    }

    /// Reps may be written as 10 or "8-12".
    private struct Flexible: Decodable {
        var text: String
        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Int.self) { text = String(number) } else { text = try container.decode(String.self) }
        }
    }

    private static func parseJSON(_ text: String) -> ParsedSplit? {
        let data = Data(text.utf8)
        let decoder = JSONDecoder()
        let split: JSONSplit
        if let object = try? decoder.decode(JSONSplit.self, from: data) {
            split = object
        } else if let list = try? decoder.decode([JSONDay].self, from: data) {
            split = JSONSplit(days: list)
        } else {
            return nil
        }
        let days: [ParsedSplit.Day] = (split.days ?? split.routines ?? []).enumerated().compactMap { index, day in
            let entries: [ParsedSplit.Entry] = day.exercises.compactMap { item in
                guard let name = item.name ?? item.exercise ?? item.exerciseId?.replacingOccurrences(of: "-", with: " "),
                      !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
                let reps = (item.reps ?? item.repRange)?.text ?? ""
                return .init(name: sentenceCase(name.trimmingCharacters(in: .whitespaces)), sets: min(max(item.sets ?? 3, 1), 20),
                             repRange: TrainFormat.repRange(from: reps) ?? "", seconds: item.seconds)
            }
            guard !entries.isEmpty else { return nil }
            let heading = dayHeading(day.name ?? day.day ?? "", index: index + 1)
            return .init(name: heading.name, detail: heading.detail, entries: entries)
        }
        guard !days.isEmpty else { return nil }
        return ParsedSplit(name: split.name ?? split.split ?? "", days: days)
    }
}

/// Finds the library exercise a written name means: "DB incline press" is Incline dumbbell press, "RDLs" are
/// Romanian deadlifts, "Barbell bench" is Bench press.
nonisolated enum ExerciseMatcher {
    struct Candidate: Sendable, Equatable {
        var slug: String
        var name: String
    }

    private static let replacements: [(String, String)] = [
        ("db", "dumbbell"), ("dbs", "dumbbell"), ("bb", "barbell"), ("kb", "kettlebell"), ("ez", "ez"),
        ("ohp", "overhead press"), ("rdl", "romanian deadlift"), ("sldl", "romanian deadlift"),
        ("bss", "bulgarian split squat"), ("military", "overhead"), ("tricep", "triceps"), ("tri", "triceps"), ("tris", "triceps"), ("bicep", "biceps"),
        ("pullup", "pull up"), ("chinup", "chin up"), ("pushup", "push up"), ("pullups", "pull up"), ("chinups", "chin up"), ("pushups", "push up"), ("rdls", "romanian deadlift"),
        ("sldls", "romanian deadlift"), ("pulldown", "pulldown"),
        ("skull", "skullcrusher"), ("crusher", ""), ("crushers", ""), ("flye", "fly"), ("flyes", "fly"), ("flies", "fly"),
        ("raises", "raise"), ("rows", "row"), ("curls", "curl"), ("presses", "press"), ("squats", "squat"),
        ("deadlifts", "deadlift"), ("lunges", "lunge"), ("dips", "dip"), ("extensions", "extension"),
        ("shrugs", "shrug"), ("thrusts", "thrust"), ("pulldowns", "pulldown"), ("pushdowns", "pushdown"),
        ("crunches", "crunch"), ("swings", "swing"), ("ups", "up"), ("burpees", "burpee"), ("jumps", "jump"),
        ("climber", "climbers"), ("planks", "plank"), ("bridges", "bridge"), ("walks", "walk"), ("pullovers", "pullover"),
    ]

    /// Whole names that mean a library exercise but share few words with it.
    private static let aliases: [String: String] = [
        "squat": "back squat", "barbell squat": "back squat", "bench": "bench press", "flat bench": "bench press",
        "flat bench press": "bench press", "incline bench": "incline bench press", "deadlift": "deadlift",
        "conventional deadlift": "deadlift", "overhead press": "overhead press", "shoulder press": "dumbbell shoulder press",
        "seated dumbbell press": "dumbbell shoulder press", "bent over row": "barbell row", "bent over barbell row": "barbell row",
        "pendlay row": "barbell row", "lat pull down": "lat pulldown", "cable row": "seated cable row", "seated row": "seated cable row",
        "side raise": "lateral raise", "side lateral raise": "lateral raise", "dumbbell lateral raise": "lateral raise",
        "lateral raise": "lateral raise", "rear delt raise": "rear delt fly", "reverse fly": "rear delt fly",
        "chest fly": "cable chest fly", "cable fly": "cable chest fly", "cable crossover": "cable chest fly", "pec fly": "pec deck",
        "rope pushdown": "triceps pushdown", "pushdown": "triceps pushdown", "triceps extension": "overhead triceps extension",
        "bicep curl": "dumbbell curl", "biceps curl": "dumbbell curl", "curl": "dumbbell curl", "leg curl": "seated leg curl",
        "hamstring curl": "lying leg curl", "calf raise": "standing calf raise", "calves": "standing calf raise",
        "leg raise": "hanging leg raise", "hip thrust": "hip thrust", "glute bridge": "glute bridge", "dip": "dip",
        "weighted dip": "dip", "weighted pull up": "pull up", "pull up": "pull up", "chin up": "chin up", "push up": "push up",
        "split squat": "bulgarian split squat", "lunge": "walking lunge", "row": "barbell row", "shrug": "dumbbell shrug",
        "abs": "cable crunch", "crunch": "cable crunch", "rowing": "rowing machine", "rower": "rowing machine", "bike": "exercise bike",
        "treadmill": "incline treadmill walk", "run": "running", "jump rope": "skipping rope", "skipping": "skipping rope",
        "chest press": "machine chest press", "pec deck fly": "pec deck", "face pulls": "face pull",
        "side delt fly": "lateral raise", "side delt raise": "lateral raise", "lateral fly": "lateral raise", "side fly": "lateral raise",
        "overhead triceps": "overhead triceps extension", "decline fly": "decline dumbbell fly", "incline smith": "incline smith machine press",
    ]

    /// The comparable form of a name: lower case, words only, shorthand expanded and plurals folded.
    static func key(_ name: String) -> String {
        let spaced = name.lowercased()
            .replacingOccurrences(of: "'s", with: "")
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: " ", options: .regularExpression)
        let words = spaced.split(separator: " ").flatMap { word -> [Substring] in
            let mapped = replacements.first { $0.0 == word }?.1 ?? String(word)
            return mapped.split(separator: " ")
        }
        return words.joined(separator: " ")
    }

    private static func tokens(_ key: String) -> Set<String> {
        Set(key.split(separator: " ").map(String.init))
    }

    /// The best match, or nil when nothing is close enough to be the same exercise.
    static func match(_ name: String, in candidates: [Candidate]) -> Candidate? {
        let query = key(name)
        guard !query.isEmpty else { return nil }
        let keyed = candidates.map { (candidate: $0, key: key($0.name)) }
        if let exact = keyed.first(where: { $0.key == query }) { return exact.candidate }
        if let target = aliases[query], let aliased = keyed.first(where: { $0.key == key(target) }) { return aliased.candidate }
        let wanted = tokens(query)
        // Equipment words alone do not make two exercises the same ("dumbbell curl" is not "dumbbell row").
        let equipment: Set<String> = ["barbell", "dumbbell", "cable", "machine", "kettlebell", "smith", "seated", "standing"]
        var best: (candidate: Candidate, score: Double, length: Int)?
        for (candidate, candidateKey) in keyed {
            let have = tokens(candidateKey)
            let shared = wanted.intersection(have)
            guard !shared.subtracting(equipment).isEmpty else { continue }
            // Every word the library name has must appear in what was written, apart from one equipment word,
            // so "Seated dumbbell shoulder press" finds Dumbbell shoulder press but "Preacher curl" finds nothing.
            let missing = have.subtracting(wanted)
            guard missing.isEmpty || (missing.count == 1 && missing.isSubset(of: equipment) && wanted.count >= 2) else { continue }
            let score = Double(shared.count) / Double(wanted.union(have).count)
            guard score >= 0.5 else { continue }
            if best == nil || score > best!.score || (score == best!.score && candidateKey.count < best!.length) {
                best = (candidate, score, candidateKey.count)
            }
        }
        return best?.candidate
    }

    /// Library details guessed for an exercise the library does not have.
    static func guess(for name: String, timed: Bool) -> (equipment: String, primary: MuscleGroup, kind: ExerciseKind) {
        let words = tokens(key(name))
        let equipment = ["barbell", "dumbbell", "cable", "machine", "kettlebell"].first(where: words.contains)
            ?? (words.contains("smith") ? "machine" : words.contains("ez") ? "barbell" : "other")
        let muscles: [(Set<String>, MuscleGroup)] = [
            (["curl", "biceps", "preacher", "hammer"], .biceps), (["triceps", "pushdown", "skullcrusher", "kickback"], .triceps),
            (["calf", "calves"], .calves), (["lateral", "shoulder", "delt", "overhead", "upright", "arnold"], .shoulders),
            (["leg", "squat", "lunge", "quad", "extension"], .quads), (["hamstring", "nordic", "romanian"], .hamstrings),
            (["glute", "thrust", "bridge", "abduction", "kickback"], .glutes), (["row", "pulldown", "pull", "chin", "lat", "pullover"], .back),
            (["bench", "chest", "fly", "pec", "push", "dip"], .chest), (["crunch", "plank", "ab", "abs", "core", "sit", "twist"], .core),
            (["wrist", "forearm", "grip"], .forearms),
        ]
        let primary = muscles.first { !$0.0.isDisjoint(with: words) }?.1 ?? .fullBody
        let bodyweight = !words.isDisjoint(with: ["pull", "chin", "push", "dip", "plank", "sit", "nordic", "bodyweight"])
        let kind: ExerciseKind = timed ? .timed : bodyweight && equipment == "other" ? .bodyweightReps : .weightReps
        return (equipment, primary, kind)
    }
}

extension ModelContext {
    /// Adds each day of a split as a routine after the existing ones. `choices` gives, per day and entry, the
    /// library exercise to use; nil adds the exercise to the library as a custom one (once, however often it
    /// appears). Returns the new routines.
    @discardableResult
    func importSplit(_ split: ParsedSplit, choices: [[String?]]) -> [Routine] {
        let existing = (try? fetch(FetchDescriptor<Exercise>())) ?? []
        var bySlug = Dictionary(existing.map { ($0.slug, $0) }, uniquingKeysWith: { first, _ in first })
        var created: [String: Exercise] = [:]
        let lastOrder = (try? fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.order, order: .reverse)])))?.first?.order ?? -1
        var routines: [Routine] = []
        for (dayIndex, day) in split.days.enumerated() {
            let summary = [split.name, SplitText.capitalisedFirst(day.detail)].filter { !$0.isEmpty }.joined(separator: ". ")
            let routine = Routine(name: day.name, summary: summary, order: lastOrder + 1 + dayIndex)
            insert(routine)
            for (order, entry) in day.entries.enumerated() {
                let slug = dayIndex < choices.count && order < choices[dayIndex].count ? choices[dayIndex][order] : nil
                let exercise: Exercise
                if let slug, let found = bySlug[slug] {
                    exercise = found
                    if found.isArchived { found.isArchived = false }
                } else if let made = created[ExerciseMatcher.key(entry.name)] {
                    exercise = made
                } else {
                    let guess = ExerciseMatcher.guess(for: entry.name, timed: entry.seconds != nil)
                    exercise = Exercise(name: entry.name, equipment: guess.equipment, primary: guess.primary, kind: guess.kind)
                    insert(exercise)
                    created[ExerciseMatcher.key(entry.name)] = exercise
                    bySlug[exercise.slug] = exercise
                }
                let target = exercise.kind == .timed ? entry.seconds.map(RoutineItem.holdText) ?? "" : entry.repRange
                let item = RoutineItem(exercise: exercise, sets: entry.sets, repRange: target, order: order)
                insert(item)
                item.routine = routine
            }
            routines.append(routine)
        }
        saveQuietly()
        return routines
    }
}
