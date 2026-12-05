import Foundation
import SwiftData

struct WeightEntryDraft {
    var kg: Double
    var note: String

    init(existing: WeightEntry?, latest: WeightEntry?) {
        kg = existing?.kg ?? latest?.kg ?? 75
        note = existing?.note ?? ""
    }

    mutating func changeDay(previous: WeightEntry?, next: WeightEntry?, latest: WeightEntry?) {
        if let next {
            self = WeightEntryDraft(existing: next, latest: latest)
        } else if let previous {
            // Carry explicit edits to a new day, without copying another day's saved note.
            if kg == previous.kg { kg = latest?.kg ?? 75 }
            if note == previous.note { note = "" }
        }
    }

    func save(on day: Date, in context: ModelContext) {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        // recordWeight preserves a note when none is supplied. Here an empty edit is intentional.
        if text.isEmpty { context.weightEntry(on: day)?.note = "" }
        context.recordWeight(kg: kg, day: day, note: text)
    }
}
