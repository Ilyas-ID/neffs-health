import SwiftData
import SwiftUI

/// A health reading the user typed in, as a row on the Today timeline. Apple Health data never becomes
/// one of these: a sensor can write hundreds of values a day, which would bury the meals.
enum TodayHealthItem: Identifiable {
    case glucose(GlucoseReading), insulin(InsulinDose), bloodPressure(BloodPressureReading)

    var id: PersistentIdentifier {
        switch self {
        case .glucose(let reading): reading.persistentModelID
        case .insulin(let dose): dose.persistentModelID
        case .bloodPressure(let reading): reading.persistentModelID
        }
    }

    var takenAt: Date {
        switch self {
        case .glucose(let reading): reading.takenAt
        case .insulin(let dose): dose.takenAt
        case .bloodPressure(let reading): reading.takenAt
        }
    }

    var day: Date {
        switch self {
        case .glucose(let reading): reading.day
        case .insulin(let dose): dose.day
        case .bloodPressure(let reading): reading.day
        }
    }

    /// A phrase with its spaces made non-breaking, so it wraps as one unit.
    static func unbreakable(_ phrase: String) -> String {
        phrase.replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    var isGlucose: Bool {
        if case .glucose = self { return true }
        return false
    }

    var title: String {
        switch self {
        case .glucose: "Glucose"
        case .insulin: "Insulin"
        case .bloodPressure: "Blood pressure"
        }
    }

    /// The same symbols as the Add menu, so a row reads as the thing that was logged.
    var symbol: String {
        switch self {
        case .glucose: "chart.dots.scatter"
        case .insulin: "syringe"
        case .bloodPressure: "heart.text.square"
        }
    }

    /// "5.4 mmol/L · before meal", "6 units · rapid-acting", "124/79 mmHg · pulse 62".
    var detail: String {
        switch self {
        case .glucose(let reading):
            "\(Format.glucose(reading.mmolPerL)) \u{00B7} \(reading.context.title.lowercased())"
        case .insulin(let dose):
            ([Format.insulin(dose.units), dose.kind.phrase] + (dose.name.isEmpty ? [] : [dose.name]))
                .joined(separator: " \u{00B7} ")
        case .bloodPressure(let reading):
            ([Format.bloodPressure(systolic: reading.systolic, diastolic: reading.diastolic)]
                + (reading.pulse.map { ["pulse \($0)"] } ?? []))
                .joined(separator: " \u{00B7} ")
        }
    }

    /// Where a glucose reading sits against the range the user set. Nil when no range is set, the
    /// reading is within it, or the row is not a glucose reading: only a departure is worth saying.
    func position(in range: GlucoseRange?) -> RangePosition? {
        guard case .glucose(let reading) = self, let range else { return nil }
        let position = HealthMetrics.position(of: reading.mmolPerL, in: range)
        return position == .within ? nil : position
    }

    /// Everything a screen reader needs from the row, in one sentence.
    func spokenSummary(range: GlucoseRange?) -> String {
        let time = takenAt.formatted(date: .omitted, time: .shortened)
        let flag = position(in: range).map { ", \($0.phrase.lowercased())" } ?? ""
        return "\(title), \(time), \(detail)\(flag)"
    }

    /// The readings the user can see: glucose only while its log is on, insulin only while insulin is on.
    /// Switching a log off hides its readings without deleting them.
    static func visible(glucose: [GlucoseReading], insulin: [InsulinDose], bloodPressure: [BloodPressureReading],
                        glucoseOn: Bool, insulinOn: Bool) -> [Self] {
        (glucoseOn ? glucose.map(Self.glucose) : [])
            + (glucoseOn && insulinOn ? insulin.map(Self.insulin) : [])
            + bloodPressure.map(Self.bloodPressure)
    }
}

/// Edit and Delete for a health row, in the context menu and the swipe actions.
struct TodayHealthActions: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(TodayToasts.self) private var toasts
    let item: TodayHealthItem

    var body: some View {
        Button("Edit", systemImage: "pencil") { edit() }
        Button("Delete", systemImage: "trash", role: .destructive) { toasts.removed(item, in: context) }
            .tint(.destructive)
    }

    private func edit() { TodayHealthActions.edit(item, router: router) }

    static func edit(_ item: TodayHealthItem, router: AppRouter) {
        switch item {
        case .glucose(let reading): router.present(.glucose(day: reading.day, editing: reading))
        case .insulin(let dose): router.present(.insulin(day: dose.day, editing: dose))
        case .bloodPressure(let reading): router.present(.bloodPressure(day: reading.day, editing: reading))
        }
    }
}

extension TodayToasts {
    /// Removes a health reading and offers Undo, which puts back a copy with the same id and fields, so
    /// anything that tracks the reading by id (the Apple Health sync) still recognises it.
    func removed(_ item: TodayHealthItem, in context: ModelContext) {
        let restore: () -> Void
        let name: String
        switch item {
        case .glucose(let reading):
            let copy = GlucoseReading(mmolPerL: reading.mmolPerL, context: reading.context,
                                      takenAt: reading.takenAt, note: reading.note)
            copy.id = reading.id
            copy.loggedAt = reading.loggedAt
            restore = { context.insert(copy) }
            name = "glucose reading"
            context.delete(reading)
        case .insulin(let dose):
            let copy = InsulinDose(units: dose.units, kind: dose.kind, name: dose.name, takenAt: dose.takenAt, note: dose.note)
            copy.id = dose.id
            copy.loggedAt = dose.loggedAt
            restore = { context.insert(copy) }
            name = "insulin dose"
            context.delete(dose)
        case .bloodPressure(let reading):
            let copy = BloodPressureReading(systolic: reading.systolic, diastolic: reading.diastolic, pulse: reading.pulse,
                                            takenAt: reading.takenAt, note: reading.note)
            copy.id = reading.id
            copy.loggedAt = reading.loggedAt
            restore = { context.insert(copy) }
            name = "blood pressure reading"
            context.delete(reading)
        }
        context.saveQuietly()
        offerUndo(name) {
            restore()
            context.saveQuietly()
        }
    }
}
