import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@MainActor
@Suite struct P3TodayTests {
    private let container = AppStore.makeContainer(inMemory: true)

    @Test func todayMovesOnWhenTheDateChanges() {
        let calendar = Calendar.current
        func at(_ day: Int, _ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))! }
        let third = at(3, 0), fifth = at(5, 0), sixth = at(6, 0)
        // Showing today on the 5th; the date changes (midnight, or opening the app the next morning): today.
        #expect(AppRouter.dayToShow(showing: fifth, lastSeenDay: fifth, now: at(6, 0)) == sixth)
        #expect(AppRouter.dayToShow(showing: fifth, lastSeenDay: fifth, now: at(6, 8)) == sixth)
        // A day the user chose stays, on the same date and after it changes.
        #expect(AppRouter.dayToShow(showing: third, lastSeenDay: fifth, now: at(5, 20)) == third)
        #expect(AppRouter.dayToShow(showing: third, lastSeenDay: fifth, now: at(6, 8)) == third)
        // Yesterday chosen after midnight to back-fill stays: the date the app saw is already the 6th.
        #expect(AppRouter.dayToShow(showing: fifth, lastSeenDay: sixth, now: at(6, 1)) == fifth)
        // The router itself, including the date Today redraws on.
        let router = AppRouter()
        #expect(router.today == Date.now.dayStart)
        router.dateMayHaveChanged(now: .now.addingDays(1))
        #expect(router.day == Date.now.addingDays(1).dayStart && router.today == Date.now.addingDays(1).dayStart)
        router.day = Date.now.addingDays(2).dayStart          // a day the user chose ("Tomorrow")
        router.dateMayHaveChanged(now: .now.addingDays(2))
        #expect(router.day == Date.now.addingDays(2).dayStart && router.today == Date.now.addingDays(2).dayStart)
        router.day = Date.now.dayStart
        router.dateMayHaveChanged(now: .now.addingDays(3))
        #expect(router.day == Date.now.dayStart && router.today == Date.now.addingDays(3).dayStart)
    }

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
