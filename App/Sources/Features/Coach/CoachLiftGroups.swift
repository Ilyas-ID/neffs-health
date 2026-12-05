import Foundation

/// Splits the lifts list so the few that need a look stand out and the calm ones can fold away.
/// The input order is kept inside each group, so the order `CoachQueries` computes still holds.
nonisolated struct CoachLiftGroups<Element> {
    var needsLook: [Element] = []
    var progressing: [Element] = []
    /// Steady, new and returning lifts: nothing to act on, so the screen hides them until asked.
    var calm: [Element] = []

    init(_ items: [Element], state: (Element) -> Coach.Trend.State) {
        for item in items {
            switch state(item) {
            case .possiblyStalled, .plateau, .dropped: needsLook.append(item)
            case .progressing: progressing.append(item)
            case .steady, .new, .returning: calm.append(item)
            }
        }
    }

    /// Keeps every flagged lift, then fills up to `limit` rows with progressing and then calm lifts, in order.
    func collapsed(limit: Int) -> CoachLiftGroups {
        var copy = self
        var room = max(0, limit - needsLook.count)
        copy.progressing = Array(progressing.prefix(room))
        room -= copy.progressing.count
        copy.calm = Array(calm.prefix(room))
        return copy
    }

    var count: Int { needsLook.count + progressing.count + calm.count }
}
