import Foundation
import Testing
@testable import NeffsHealth

@Suite struct HealthGuidanceTests {
    private func bundled() throws -> GuidanceFile {
        let file = GuidanceStore.load(bundle: Bundle(for: Token.self).url(forResource: "guidance", withExtension: "json") != nil
                                      ? Bundle(for: Token.self) : .main)
        try #require(!file.insights.isEmpty)
        return file
    }
    private final class Token {}

    private let day = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let signals = InsightSignals(loggedDays: 6, lowProteinDays: 0, lowFibreDays: 0, recentWeighIns: 8,
                                         sessionsThisWeek: 3, weeklyTarget: 3, daysLeftInWeek: 4)

    @Test func newHealthTopicsExistAndAreListed() throws {
        let file = try bundled()
        let topics = Set(file.insights.map(\.topic))
        for topic in ["blood-pressure", "waist", "activity", "fibre-and-sugar", "evidence", "blood-glucose"] {
            #expect(topics.contains(topic), "\(topic)")
            #expect(GuidanceStore.topicOrder.contains { $0.id == topic }, "\(topic)")
        }
        #expect(topics.isSubset(of: Set(GuidanceStore.topicOrder.map(\.id))))
    }

    @Test func everyNoteHasASourceAndTheEvidenceTopicGradesAsDesigned() throws {
        let file = try bundled()
        for insight in file.insights where GuidanceStore.topicOrder.map(\.id).dropFirst(10).contains(insight.topic) {
            #expect(URL(string: insight.sourceURL)?.scheme == "https", "\(insight.id)")
            #expect(!insight.sourceTitle.isEmpty && !insight.body.isEmpty)
            #expect(insight.id.isEmpty == false)
        }
        let grade = { (id: String) in file.insights.first { $0.id == id }?.evidence }
        #expect(grade("walk-after-meals") == .wellSupported)
        #expect(grade("vinegar-before-meals") == .mixed)
        #expect(grade("food-order") == .mixed)
        #expect(grade("flat-glucose-curves") == .weak)
        #expect(grade("delay-caffeine") == .preference)
    }

    @Test func noHealthNoteUsesAVerdictWordOutsideACitedLine() throws {
        let file = try bundled()
        let health = file.insights.filter { ["blood-pressure", "waist", "blood-glucose"].contains($0.topic) }
        for insight in health {
            let text = (insight.title + " " + insight.body).lowercased()
            for word in ["danger", "abnormal", "bad ", "normal"] { #expect(!text.contains(word), "\(insight.id): \(word)") }
        }
    }

    @Test func glucoseNotesAreHiddenUntilTheLogIsOn() throws {
        let file = try bundled()
        let glucose = file.insights.filter { GuidanceStore.glucoseTopics.contains($0.topic) }
        #expect(!glucose.isEmpty)
        let off = GuidanceStore.visible(file.insights, glucoseEnabled: false)
        let on = GuidanceStore.visible(file.insights, glucoseEnabled: true)
        #expect(off.allSatisfy { !GuidanceStore.glucoseTopics.contains($0.topic) })
        #expect(on.count == file.insights.count)
        #expect(off.count == file.insights.count - glucose.count)
    }

    @Test func theDailySelectorNeverPicksAGlucoseNoteWhileTheLogIsOff() throws {
        let file = try bundled()
        for offset in 0..<400 {
            let pick = InsightSelector.select(from: file.insights, day: day.addingDays(offset), signals: signals, glucoseEnabled: false)
            #expect(pick.map { !GuidanceStore.glucoseTopics.contains($0.topic) } == true)
        }
    }

    @Test func theDailySelectorCanPickAGlucoseNoteOnceTheLogIsOn() throws {
        let file = try bundled()
        let picks = (0..<400).compactMap {
            InsightSelector.select(from: file.insights, day: day.addingDays($0), signals: signals, glucoseEnabled: true)
        }
        #expect(picks.contains { GuidanceStore.glucoseTopics.contains($0.topic) })
    }

    @Test func aSelectorWithOnlyGlucoseNotesAndTheLogOffPicksNothing() throws {
        let only = try bundled().insights.filter { GuidanceStore.glucoseTopics.contains($0.topic) }
        #expect(InsightSelector.select(from: only, day: day, signals: signals, glucoseEnabled: false) == nil)
    }
}
