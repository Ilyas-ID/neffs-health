import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@Suite("Train polish") struct W2TrainTests {
    private static var containers: [ModelContainer] = []

    private func store() -> ModelContext {
        let container = AppStore.makeContainer(inMemory: true)
        Self.containers.append(container)
        return container.mainContext
    }

    // MARK: Rest alert

    @Test func restAlertsAreNotRemovedWithTheDailyReminders() {
        #expect(!RestAlert.prefix.hasPrefix(ReminderPlan.identifierPrefix))
    }

    // MARK: Rep ranges

    @Test func repRangeNormalisesToAnEnDashAndRejectsJunk() {
        #expect(TrainFormat.repRange(from: "8-12") == "8–12")
        #expect(TrainFormat.repRange(from: " 12 – 8 ") == "8–12")
        #expect(TrainFormat.repRange(from: "6 to 10") == "6–10")
        #expect(TrainFormat.repRange(from: "6 TO 10") == "6–10")
        #expect(TrainFormat.repRange(from: "5") == "5")
        #expect(TrainFormat.repRange(from: "") == "")
        #expect(TrainFormat.repRange(from: "abc") == nil)
        #expect(TrainFormat.repRange(from: "abc5") == nil)
        #expect(TrainFormat.repRange(from: "8-12-15") == nil)
        #expect(TrainFormat.repRange(from: "0") == nil)
    }

    @Test func aDisplayedRangeStaysParseable() {
        #expect(Coach.parseRepRange(TrainFormat.repRange(from: "8-12")) == 8...12)
        #expect(Coach.parseRepRange("8-12") == 8...12)
    }

    // MARK: Units and details

    @Test func numbersStayWithTheirUnits() {
        #expect(TrainFormat.load(70) == "70\u{00A0}kg")
        #expect(TrainFormat.count(7, "exercise") == "7\u{00A0}exercises")
        #expect(TrainFormat.minutes(61) == "61\u{00A0}min")
        #expect(Coach.weightText(62.5) == "62.5\u{00A0}kg")
        #expect(!TrainFormat.separator.hasPrefix(" "))
    }

    @Test func aHistoryDetailKeepsWhenAndWhatOnSeparateLines() throws {
        let context = store()
        let squat = Exercise(name: "Squat \(UUID().uuidString)")
        context.insert(squat)
        let detailed = context.checkIn(.gym, day: Date.now.addingDays(-2).dayStart, minutes: 60)
        let entry = context.addExercise(squat, to: detailed, plannedSets: 1)
        let set = try #require(entry.sortedSets.first)
        set.weightKg = 100
        set.reps = 5
        set.isDone = true
        let lines = detailed.trainingDetail.split(separator: "\n")
        #expect(lines.count == 2)
        #expect(lines[0].contains("60\u{00A0}min"))
        #expect(lines[1].contains("1\u{00A0}exercise"))
        #expect(lines[1] == "1\u{00A0}exercise\(TrainFormat.separator)1\u{00A0}set")
        #expect(!lines[1].contains("kg"))

        let bare = context.checkIn(.run, day: Date.now.dayStart)
        #expect(!bare.trainingDetail.contains("\n"))
        #expect(bare.trainingDetail.hasSuffix("Check-in"))
    }

    // MARK: Check-in editing

    @Test func editingACheckInMovesItsDayAndNeverEndsInTheFuture() throws {
        let context = store()
        let now = try #require(Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: .now))
        let workout = context.checkIn(.run, day: .now)
        let earlier = now.addingDays(-3).dayStart
        context.updateCheckIn(workout, kind: .run, minutes: 30, day: earlier, note: "", now: now)
        #expect(workout.day == earlier && Calendar.current.isDate(workout.startedAt, inSameDayAs: earlier))
        #expect(workout.endedAt == workout.startedAt.addingTimeInterval(30 * 60) && workout.trainingDuration == 30)
        context.updateCheckIn(workout, kind: .run, minutes: 45, day: now, note: "", now: now)
        #expect(workout.day == now.dayStart)
        #expect(try #require(workout.endedAt) <= now && workout.trainingDuration == 45)
        context.updateCheckIn(workout, kind: .walk, minutes: nil, day: now, note: "", now: now)
        #expect(workout.trainingDuration == nil && workout.endedAt == workout.startedAt)
    }

    @Test func aRunOffersDistanceAndTimeNotSetsAndReps() throws {
        #expect(WorkoutKind.gym.detailActionTitle == "Add sets and reps")
        #expect(WorkoutKind.run.detailActionTitle == "Add distance and time")
        #expect(WorkoutKind.cycle.detailActionTitle == "Add distance and time")
        #expect(WorkoutKind.cycle.detailExerciseSlug == "cycling")
        #expect(WorkoutKind.football.detailActionTitle == "Add details")
        let context = store()
        let running = Exercise(slug: "running", name: "Running", kind: .distance, isCustom: false)
        context.insert(running)
        let run = context.checkIn(.run, day: .now)
        context.seedDetailExercise(for: run)
        #expect(run.exercises.count == 1 && run.exercises.first?.exercise?.slug == "running")
        context.seedDetailExercise(for: run)
        #expect(run.exercises.count == 1)
        // Saving without ticking anything puts the check-in back as it was.
        context.saveTrainingEdit(run)
        #expect(!run.isDetailed)
    }

    // MARK: Equipment names

    @Test func equipmentIsSentenceCaseAndHidesThePlaceholder() {
        func title(_ equipment: String) -> String? { Exercise(name: "x", equipment: equipment).equipmentTitle }
        #expect(title("barbell") == "Barbell")
        #expect(title("EZ bar") == "EZ bar")
        #expect(title("TRX") == "TRX")
        #expect(title("resistance band") == "Resistance band")
        #expect(title("other") == nil && title("Other") == nil && title("") == nil)
        #expect(Exercise(name: "Run", equipment: "other", primary: .cardio).muscleAndEquipment == "Cardio")
        #expect(Exercise(name: "Curl", equipment: "EZ bar", primary: .biceps).muscleAndEquipment == "Biceps · EZ bar")
    }

    // MARK: Coach wording

    @Test func liftNamesReadAsWordsMidSentence() {
        #expect(Coach.inSentence("Back squat") == "back squat")
        #expect(Coach.inSentence("T-bar row") == "T-bar row")
        #expect(Coach.inSentence("EZ-bar curl") == "EZ-bar curl")
        #expect(Coach.inSentence("Romanian deadlift") == "Romanian deadlift")
        #expect(Coach.inSentence("Dumbbell Romanian deadlift") == "dumbbell Romanian deadlift")
        #expect(Coach.headline(["Overhead press", "Triceps pushdown"], noun: "lift", one: "may have stalled", many: "may have stalled")
            == "Overhead press and triceps pushdown may have stalled")
        #expect(Coach.named(["Back squat", "Barbell row", "Bench press", "Deadlift"], shown: 2) == "Back squat, barbell row and 2 more. ")
    }

    @Test func stalledLiftsAreCalledTheSameThingEverywhere() {
        let trend = Coach.Trend(state: .possiblyStalled, sessions: 5, sessionsSinceProgress: 3, change: 0, spanDays: 20)
        let status = Coach.LiftStatus(name: "Bench press", isCompound: true, trend: trend)
        #expect(status.trend.label == "May have stalled")
    }

    @Test func everyNoteHasAShortCompleteSummary() {
        let stalled = Coach.Trend(state: .possiblyStalled, sessions: 5, sessionsSinceProgress: 3, change: 0, spanDays: 20)
        let dropped = Coach.Trend(state: .dropped, sessions: 5, sessionsSinceProgress: 2, change: -0.05, spanDays: 20)
        let rising = Coach.Trend(state: .progressing, sessions: 5, sessionsSinceProgress: 0, change: 0.05, spanDays: 20)
        let week = Coach.WeekInput(
            sessionsDone: 3, sessionsPlanned: 3,
            muscles: [.init(muscle: .chest, sets: 3, band: .low), .init(muscle: .back, sets: 30, band: .high)],
            lifts: [.init(name: "Bench press", isCompound: true, trend: stalled, underRangeThisWeek: true),
                    .init(name: "Squat", isCompound: true, trend: dropped, underRangeThisWeek: true),
                    .init(name: "Row", isCompound: true, trend: dropped),
                    .init(name: "Curl", isCompound: false, trend: rising)],
            weightChangePerWeek: -0.008, proteinPerKg: 1.2, foodDaysLogged: 7)
        let notes = Coach.notes(for: week)
        #expect(notes.count >= 6)
        for note in notes {
            #expect(!note.summary.isEmpty)
            #expect(note.summary.hasSuffix("."))
            // Short enough for two lines on the Train card; the full advice stays in `detail`.
            #expect(note.summary.count <= 70)
            #expect(note.summary.count <= note.detail.count)
        }
    }

    @MainActor @Test func theSummaryMarksSetsThatWereNeverTicked() {
        let done = WorkoutSet(order: 0); done.weightKg = 80; done.reps = 5; done.isDone = true
        let planned = WorkoutSet(order: 1); planned.weightKg = 80; planned.reps = 5
        let empty = WorkoutSet(order: 2)
        #expect(done.summaryText(for: .weightReps) == "80\u{00A0}kg ×\u{00A0}5")
        #expect(planned.summaryText(for: .weightReps) == "Planned\u{00A0}· 80\u{00A0}kg ×\u{00A0}5")
        #expect(empty.summaryText(for: .weightReps) == "Planned")
    }
}
