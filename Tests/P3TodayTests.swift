import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@MainActor
@Suite struct P3TodayTests {
    private let container = AppStore.makeContainer(inMemory: true)

    @Test func manualSleepOffersHalfHourStepsFromFourToEleven() {
        let options = ManualSleep.options
        #expect(options.first == 4)
        #expect(options.last == 11)
        #expect(options.count == 15)
        #expect(options.contains(7.5))
        #expect(ManualSleep.label(7.5) == "7\u{00A0}h 30\u{00A0}min")
        #expect(ManualSleep.label(8) == "8\u{00A0}h")
    }

    @Test func manualSleepIsOfferedTodayOrToCorrectAPastValueWithoutAppleHealthSleep() {
        #expect(ManualSleep.isOffered(isToday: true, hasValue: false, appleHealthHasSleep: false))
        #expect(!ManualSleep.isOffered(isToday: true, hasValue: false, appleHealthHasSleep: true))
        #expect(!ManualSleep.isOffered(isToday: false, hasValue: false, appleHealthHasSleep: false))
        // A past value can be changed or cleared, unless Apple Health has sleep.
        #expect(ManualSleep.isOffered(isToday: false, hasValue: true, appleHealthHasSleep: false))
        #expect(!ManualSleep.isOffered(isToday: false, hasValue: true, appleHealthHasSleep: true))
    }

    @Test func manualSleepRoundTripsThroughTheDayRecord() {
        let context = container.mainContext
        let day = Date.now.dayStart
        context.setSleepHours(7.5, on: day)
        #expect(context.dayRecord(on: day, createIfMissing: false)?.sleepHours == 7.5)
        context.setSleepHours(nil, on: day)
        #expect(context.dayRecord(on: day, createIfMissing: false)?.sleepHours == nil)
    }

    @Test func oneSignpostWheneverGlucoseShowsOnToday() {
        #expect(HealthTodayRules.showsTimelineSignpost(cardShown: false, hasGlucoseRows: true))
        #expect(!HealthTodayRules.showsTimelineSignpost(cardShown: true, hasGlucoseRows: true))
        #expect(!HealthTodayRules.showsTimelineSignpost(cardShown: false, hasGlucoseRows: false))
    }

    @Test func glucoseRowsAreRecognisedAndUseTheScatterSymbol() {
        let context = container.mainContext
        let reading = context.logGlucose(5.4, context: .waking, at: .now)
        let dose = context.logInsulin(4, kind: .long, at: .now)
        #expect(TodayHealthItem.glucose(reading).isGlucose)
        #expect(!TodayHealthItem.insulin(dose).isGlucose)
        #expect(TodayHealthItem.glucose(reading).symbol == "chart.dots.scatter")
    }

    @Test func rangePhraseWrapsAsOneUnit() {
        let phrase = TodayHealthItem.unbreakable("above your range")
        #expect(phrase == "above\u{00A0}your\u{00A0}range")
        #expect(!phrase.contains(" "))
    }

    @Test func insulinMessagesJoinNumbersToUnits() {
        var draft = InsulinDraft(takenAt: .now)
        draft.unitsText = "150"
        #expect(draft.message()?.contains("100\u{00A0}units") == true)
        draft.unitsText = "6.2"
        #expect(draft.message()?.contains("0.5\u{00A0}units") == true)
    }
}
