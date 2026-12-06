import Foundation
import Testing
@testable import NeffsHealth

@Suite("Wave 2: coach and guidance")
struct W2CoachAiTests {
    private func bundled() throws -> GuidanceFile {
        GuidanceStore.load(bundle: Bundle(for: Token.self).url(forResource: "guidance", withExtension: "json") != nil
                           ? Bundle(for: Token.self) : .main)
    }
    private final class Token {}

    // MARK: Units and wording

    @Test func figuresStayWithTheirUnits() {
        #expect(Format.keepingUnitsTogether("at 10 pm, 400 mg and 2.5 L") == "at 10\u{00A0}pm, 400\u{00A0}mg and 2.5\u{00A0}L")
        #expect(Format.keepingUnitsTogether("10 minutes of 5 reps") == "10\u{00A0}minutes of 5\u{00A0}reps")
        #expect(Format.keepingUnitsTogether("a 10 percent rise") == "a 10 percent rise")
    }

    @Test func bundledCopyNeverSplitsAFigureFromItsUnit() throws {
        let file = try bundled()
        let all = file.insights.flatMap { [$0.title, $0.body] } + file.huberman.flatMap { [$0.title, $0.claim, $0.why] }
        #expect(!all.isEmpty)
        let loose = try NSRegularExpression(pattern: #"[0-9] (kg|g|mg|micrograms?|kcal|ml|L|am|pm|minutes?|hours?|reps)\b"#)
        for text in all {
            #expect(loose.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil, "\(text)")
        }
    }

    @Test func unitsMissingFromTheNormaliserListAreStillCaught() throws {
        let file = try bundled()
        let vitaminD = try #require(file.insights.first { $0.id == "vitamin-d-in-winter" })
        #expect(vitaminD.body.contains("10\u{00A0}microgram"))
        #expect(vitaminD.body.contains("100\u{00A0}micrograms"))
        let nsdr = try #require(file.huberman.first { $0.claim.contains("non-sleep deep rest") })
        #expect(nsdr.claim.contains("30\u{00A0}minute"))
    }

    @Test func progressNoteNamesLiftsMidSentence() {
        let up = Coach.Trend(state: .progressing, sessions: 5, sessionsSinceProgress: 0, change: 0.05, spanDays: 20)
        let names = ["Back squat", "Barbell row", "Bench press", "Romanian deadlift"]
        let week = Coach.WeekInput(sessionsDone: 3, sessionsPlanned: 3,
                                   lifts: names.map { .init(name: $0, isCompound: true, trend: up) })
        let note = Coach.notes(for: week).first { $0.kind == .progress }
        #expect(note?.detail.contains("on back squat, barbell row, bench press and Romanian deadlift") == true)
    }

    @Test func exerciseNamesLoseTheirCapitalMidSentence() {
        #expect(Coach.inSentence("Barbell row") == "barbell row")
        #expect(Coach.inSentence("Romanian deadlift") == "Romanian deadlift")
        #expect(Coach.inSentence("T-bar row") == "T-bar row")
        #expect(Coach.inSentence("Dumbbell Romanian deadlift") == "dumbbell Romanian deadlift")
        #expect(Coach.inSentence("Farmer’s walk") == "farmer’s walk")
        #expect(Coach.headline(["Overhead press", "Triceps pushdown"], noun: "lift", one: "may have stalled", many: "may have stalled")
                == "Overhead press and triceps pushdown may have stalled")
        #expect(Coach.named(["Back squat", "Barbell row", "Bench press"], shown: 3) == "Back squat, barbell row and bench press. ")
    }

    // MARK: Guidance

    @Test func proteinNoteQuotesTheUsersOwnTarget() throws {
        let file = try bundled()
        let note = try #require(file.insights.first { $0.id == "protein-daily-target" })
        #expect(note.body.contains("{protein}"))
        let targets = GuidanceTargets(waterMl: 2_500, proteinG: 120)
        for text in [note.heading(targets), note.text(targets)] {
            #expect(!text.contains("160"))
            #expect(!text.contains("130–180"))
        }
        #expect(note.text(targets).contains("120\u{00A0}g"))
    }

    @Test func everyTopicIsListedAndStraightApostrophesAreGone() throws {
        let file = try bundled()
        let known = Set(GuidanceStore.topicOrder.map(\.id))
        #expect(Set(file.insights.map(\.topic)).isSubset(of: known))
        let straight = try NSRegularExpression(pattern: "[A-Za-z]'[A-Za-z]")
        let text = file.insights.flatMap { [$0.title, $0.body, $0.sourceTitle] }
            + file.huberman.flatMap { [$0.title, $0.claim, $0.why, $0.sourceTitle] }
            + [CoachQuestion.injuryMessage, CoachQuestion.unsupported]
        for line in text { #expect(!line.contains("'"), "\(line)") }
        for line in text { #expect(straight.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) == nil, "\(line)") }
    }

    @Test func supplementsAndSugarsAreFiledUnderTheirOwnTopics() throws {
        let file = try bundled()
        let topic = { (id: String) in file.insights.first { $0.id == id }?.topic }
        #expect(topic("creatine-optional") == "supplements")
        #expect(topic("omega-3-supplements") == "supplements")
        #expect(topic("free-sugars-30g") == "fats-and-sugars")
        #expect(file.insights.count == 56)
    }

    // MARK: Saved answer

    @Test func savedQuestionRoundTrips() throws {
        let saved = SavedCoachQuestion(asked: Date(timeIntervalSince1970: 1_800_000_000), question: "Is my squat stalling?",
                                       reply: CoachQuestion(answer: "It has been level for three weeks.", fact_ids: ["F1"], caveats: ["Small sample."]))
        let back = try JSONDecoder().decode(SavedCoachQuestion.self, from: JSONEncoder().encode(saved))
        #expect(back.question == saved.question)
        #expect(back.reply.answer == saved.reply.answer)
        #expect(back.reply.caveats == ["Small sample."])
        #expect(back.asked == saved.asked)
    }
}
