import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@MainActor
@Suite struct TodayHealthTests {
    private let day = Date(timeIntervalSince1970: 1_800_000_000).dayStart

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    private func emptySummary() -> DaySummary {
        DaySummary(day: day, logs: [], workouts: [], weight: nil, record: nil, targets: .zero, waterTargetMl: 2500)
    }

    @Test func healthEventsSortIntoTheDayByTime() {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let bp = context.logBloodPressure(systolic: 124, diastolic: 79, pulse: 62, at: at(8))
        let glucose = context.logGlucose(5.4, context: .beforeMeal, at: at(12, 40))
        let dose = context.logInsulin(6, kind: .rapid, at: at(12, 45))
        let weight = context.recordWeight(kg: 70, day: day)
        weight.loggedAt = at(7)
        let items: [TodayHealthItem] = [.glucose(glucose), .insulin(dose), .bloodPressure(bp)]
        let events = TodayEvent.ordered(summary: context.summary(for: day), plans: [], now: day.addingDays(1), health: items)
        #expect(events.map(\.id) == [.record(weight.persistentModelID), .record(bp.persistentModelID),
                                    .record(glucose.persistentModelID), .record(dose.persistentModelID)])
        // The default keeps every existing call site unchanged.
        #expect(TodayEvent.ordered(summary: emptySummary(), plans: [], now: day.addingDays(1)).isEmpty)
    }

    @Test func switchedOffLogsHideTheirReadingsWithoutDeletingThem() {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let glucose = context.logGlucose(5.4, context: .waking, at: at(7))
        let dose = context.logInsulin(4, kind: .long, at: at(21))
        let bp = context.logBloodPressure(systolic: 120, diastolic: 80, at: at(9))
        func shown(glucoseOn: Bool, insulinOn: Bool) -> Int {
            TodayHealthItem.visible(glucose: [glucose], insulin: [dose], bloodPressure: [bp],
                                    glucoseOn: glucoseOn, insulinOn: insulinOn).count
        }
        #expect(shown(glucoseOn: false, insulinOn: false) == 1)
        #expect(shown(glucoseOn: true, insulinOn: false) == 2)
        #expect(shown(glucoseOn: true, insulinOn: true) == 3)
        // Insulin lives inside the glucose section, so it never shows without it.
        #expect(shown(glucoseOn: false, insulinOn: true) == 1)
        #expect(context.glucoseReadings(from: day, through: day).count == 1)
    }

    @Test func rowTextFollowsTheDesign() throws {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let low = TodayHealthItem.glucose(context.logGlucose(3.6, context: .beforeMeal, at: at(8)))
        let fine = TodayHealthItem.glucose(context.logGlucose(5.4, context: .afterMeal, at: at(9)))
        let range = GlucoseRange(low: 4, high: 10)
        #expect(low.detail == "3.6\u{00A0}mmol/L \u{00B7} before meal")
        #expect(low.position(in: range) == .below)
        #expect(fine.position(in: range) == nil)
        #expect(low.position(in: nil) == nil)
        let named = TodayHealthItem.insulin(context.logInsulin(6, kind: .rapid, name: "Pen A", at: at(10)))
        let plain = TodayHealthItem.insulin(context.logInsulin(1, kind: .long, at: at(11)))
        #expect(named.detail == "6\u{00A0}units \u{00B7} rapid-acting \u{00B7} Pen A")
        #expect(plain.detail == "1\u{00A0}unit \u{00B7} long-acting")
        let pressure = TodayHealthItem.bloodPressure(context.logBloodPressure(systolic: 124, diastolic: 79, pulse: 62, at: at(12)))
        let noPulse = TodayHealthItem.bloodPressure(context.logBloodPressure(systolic: 118, diastolic: 76, at: at(13)))
        #expect(pressure.detail == "124/79\u{00A0}mmHg \u{00B7} pulse 62")
        #expect(noPulse.detail == "118/76\u{00A0}mmHg")
        #expect(low.spokenSummary(range: range).contains("below your range"))
    }

    @Test func cardVisibilityRule() {
        let now = day.addingTimeInterval(10 * 3600)
        #expect(HealthTodayRules.isVisible(day: day, showsCard: true, hasEntries: false, now: now))
        #expect(!HealthTodayRules.isVisible(day: day, showsCard: false, hasEntries: true, now: now))
        #expect(!HealthTodayRules.isVisible(day: day.addingDays(-1), showsCard: true, hasEntries: false, now: now))
        #expect(HealthTodayRules.isVisible(day: day.addingDays(-1), showsCard: true, hasEntries: true, now: now))
        #expect(!HealthTodayRules.isVisible(day: day.addingDays(1), showsCard: true, hasEntries: true, now: now))
    }

    @Test func pastDayHasEntriesOnlyWithAnEnergyRatingOrReading() {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let past = day.addingDays(-1)
        #expect(!context.hasHealthEntries(on: past))
        context.setEnergy(3, on: past)
        #expect(context.hasHealthEntries(on: past))
        context.setEnergy(nil, on: past)
        #expect(!context.hasHealthEntries(on: past))
        context.logBloodPressure(systolic: 120, diastolic: 80, at: at(9).addingDays(-1))
        #expect(context.hasHealthEntries(on: past))
    }

    @Test func settingAndClearingEnergy() {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        context.setEnergy(4, on: day)
        #expect(context.dayRecord(on: day)?.energy == 4)
        context.setEnergy(2, on: day)
        #expect(context.dayRecord(on: day)?.energy == 2)
        context.setEnergy(nil, on: day)
        #expect(context.dayRecord(on: day)?.energy == nil)
        #expect(EnergyScale.label(1) == "1, flat")
        #expect(EnergyScale.label(5) == "5, great")
        #expect(EnergyScale.summary(4) == "Energy 4 of 5")
        #expect(EnergyScale.prompt(isToday: false) == "How was your energy?")
    }

    @Test func glucoseLineMatchesTheDesign() {
        #expect(HealthTodayRules.glucoseLine(count: 0, latest: nil, at: nil) == nil)
        let line = HealthTodayRules.glucoseLine(count: 3, latest: 5.4, at: at(12, 40))
        #expect(line?.hasPrefix("3 readings \u{00B7} latest 5.4\u{00A0}mmol/L at ") == true)
        #expect(HealthTodayRules.glucoseLine(count: 1, latest: 5.4, at: at(8))?.hasPrefix("1 reading \u{00B7}") == true)
    }

    @Test func undoRestoresADeletedReadingWithItsIdAndFields() throws {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let reading = context.logGlucose(7.2, context: .afterMeal, at: at(14), note: "Pasta")
        let id = reading.id
        let loggedAt = reading.loggedAt
        let dose = context.logInsulin(6, kind: .rapid, name: "Pen A", at: at(14, 5), note: "With lunch")
        let doseID = dose.id
        let pressure = context.logBloodPressure(systolic: 130, diastolic: 82, pulse: 70, at: at(9))
        let pressureID = pressure.id
        let toasts = TodayToasts()

        toasts.removed(.glucose(reading), in: context)
        #expect(context.glucoseReadings(from: day, through: day).isEmpty)
        #expect(toasts.toast?.message == "Removed glucose reading")
        toasts.undo()
        let restored = try #require(context.glucoseReadings(from: day, through: day).first)
        #expect(restored.id == id)
        #expect(restored.mmolPerL == 7.2)
        #expect(restored.context == .afterMeal)
        #expect(restored.note == "Pasta")
        #expect(restored.takenAt == at(14))
        #expect(restored.loggedAt == loggedAt)

        toasts.removed(.insulin(dose), in: context)
        toasts.undo()
        let dose2 = try #require(context.insulinDoses(from: day, through: day).first)
        #expect(dose2.id == doseID && dose2.units == 6 && dose2.name == "Pen A" && dose2.kind == .rapid && dose2.note == "With lunch")

        toasts.removed(.bloodPressure(pressure), in: context)
        #expect(context.bloodPressureReadings(from: day, through: day).isEmpty)
        toasts.undo()
        let pressure2 = try #require(context.bloodPressureReadings(from: day, through: day).first)
        #expect(pressure2.id == pressureID)
        #expect(pressure2.systolic == 130 && pressure2.diastolic == 82 && pressure2.pulse == 70)
    }
}
