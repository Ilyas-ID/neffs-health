import Foundation

nonisolated struct CoachEvidence {
    let factIDs: Set<String>
    private var figures = Set<Double>()
    private var dates = Set<String>()

    // Consume a whole figure, including its sign and grouping, before testing membership.
    private static let number = try! NSRegularExpression(pattern: #"(?:(?<![0-9])[+\-−])?(?:(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]+)?|\.[0-9]+)(?:[eE][+\-]?[0-9]+)?"#)
    private static let date = try! NSRegularExpression(pattern: #"\b[0-9]{4}-[0-9]{2}-[0-9]{2}\b"#)

    private static let citation = try! NSRegularExpression(pattern: #"\bF[0-9]+\b"#, options: .caseInsensitive)
    private static let spelled: NSRegularExpression = {
        let word = "(?:zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|thousand|million|billion)"
        return try! NSRegularExpression(pattern: #"\b(?:minus )?"# + word + "(?:[ -]+(?:(?:and|point) )?" + word + #")*\b"#,
                                        options: .caseInsensitive)
    }()

    init(_ digest: CoachDigest) {
        factIDs = Set(digest.facts.map(\.id))
        guard let data = try? JSONEncoder().encode(digest),
              let object = try? JSONSerialization.jsonObject(with: data) else { return }
        collect(object)
    }

    private mutating func collect(_ value: Any) {
        switch value {
        case let fields as [String: Any]:
            for (key, value) in fields where key != "id" {
                if ["asOf", "date", "weekStarting"].contains(key), let date = value as? String { dates.insert(date) }
                else { collect(value) }
            }
        case let rows as [Any]: for row in rows { collect(row) }
        case let value as NSNumber: include(value.doubleValue)
        case let words as String: for number in Self.numbers(in: words) { include(number) }
        default: break
        }
    }

    private mutating func include(_ number: Double) {
        figures.insert(number)
        figures.insert(number.rounded())
    }

    private static func numbers(in text: String) -> [Double] {
        let source = text as NSString
        let range = NSRange(location: 0, length: source.length)
        let digits = number.matches(in: text, range: range).map {
            let token = source.substring(with: $0.range).replacingOccurrences(of: ",", with: "")
                .replacingOccurrences(of: "−", with: "-")
            return Double(token) ?? .nan
        }
        let words = spelled.matches(in: text, range: range)
        guard !words.isEmpty else { return digits }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.numberStyle = .spellOut
        return digits + words.map { formatter.number(from: source.substring(with: $0.range).lowercased())?.doubleValue ?? .nan }
    }

    func supports(_ text: String) -> Bool {
        let canonical = text.precomposedStringWithCompatibilityMapping
        let normalised = canonical.map { character in
            if character.isNumber, let value = character.wholeNumberValue { return String(value) }
            return String(character)
        }.joined()
        let fullRange = NSRange(normalised.startIndex..., in: normalised)
        for match in Self.citation.matches(in: normalised, range: fullRange) {
            guard factIDs.contains((normalised as NSString).substring(with: match.range)) else { return false }
        }
        let text = Self.citation.stringByReplacingMatches(in: normalised, range: fullRange, withTemplate: " ")
        let range = NSRange(text.startIndex..., in: text)
        let matches = Self.date.matches(in: text, range: range)
        guard matches.allSatisfy({ dates.contains((text as NSString).substring(with: $0.range)) }) else { return false }
        let prose = Self.date.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
        return Self.numbers(in: prose).allSatisfy { figures.contains($0) }
    }
}

nonisolated struct CoachReview: Codable, Sendable {
    struct Point: Codable, Sendable {
        let text: String
        let fact_ids: [String]
    }

    var headline: String
    var wins: [Point]
    var watch: [Point]
    var options: [Point]
    var question: String

    static func accept(_ data: Data, digest: CoachDigest) throws -> Self {
        var review = try JSONDecoder().decode(Self.self, from: data)
        let evidence = CoachEvidence(digest)
        func checked(_ points: [Point]) -> [Point] {
            Array(points.filter {
                !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                    evidence.supports($0.text) && evidence.factIDs.isSuperset(of: $0.fact_ids)
            }.prefix(3))
        }
        review.wins = checked(review.wins)
        review.watch = checked(review.watch)
        review.options = checked(review.options)
        if !evidence.supports(review.question) { review.question = "" }
        review.headline = review.headline.trimmingCharacters(in: .whitespacesAndNewlines)
        review.question = review.question.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasHeadline = !review.headline.isEmpty && evidence.supports(review.headline)
        if !hasHeadline { review.headline = "This week’s review" }
        let points = review.wins + review.watch + review.options
        let prose = ([review.headline, review.question] + points.map(\.text)).joined(separator: " ")
        guard hasHeadline || !points.isEmpty || !review.question.isEmpty,
              prose.split(whereSeparator: \.isWhitespace).count <= 150 else {
            throw MealEstimateError.unreadableResponse
        }
        return review
    }
}

nonisolated struct CoachQuestion: Codable, Sendable {
    let answer: String
    let fact_ids: [String]
    let caveats: [String]

    static let injuryMessage = "This app can’t assess pain or injury. If it is sharp, lasting or worrying, a GP or physiotherapist is the right person to ask."
    static let unsupported = "I couldn’t answer that from your data"

    static func concernsInjury(_ text: String) -> Bool {
        ["pain", "hurt", "injur", "numb", "dizz", "chest", "swell", "sprain", "strain", "tear"]
            .contains { text.localizedCaseInsensitiveContains($0) }
    }

    static func accept(_ data: Data, digest: CoachDigest) throws -> Self {
        let reply = try JSONDecoder().decode(Self.self, from: data)
        let evidence = CoachEvidence(digest)
        guard !reply.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              evidence.factIDs.isSuperset(of: reply.fact_ids), evidence.supports(reply.answer),
              reply.caveats.allSatisfy(evidence.supports) else {
            return Self(answer: unsupported, fact_ids: [], caveats: [])
        }
        return reply
    }
}

nonisolated struct SavedCoachReview: Codable {
    let written: Date
    let review: CoachReview
    let facts: [CoachDigest.Fact]

    static func key(weekStarting day: Date) -> String {
        "coach.review." + day.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    }
}

/// The last question and its reply, kept so an answer (often a paid request) survives leaving the Coach screen.
nonisolated struct SavedCoachQuestion: Codable {
    static let key = "coach.question"
    let asked: Date
    let question: String
    let reply: CoachQuestion
}
