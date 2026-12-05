import Foundation

/// Chooses meals for the empty slots of a day so that the whole day lands near the energy and
/// protein targets. It works on plain values so it can be tested without a database.
nonisolated struct MealPlanner: Sendable {
    /// A meal the planner may choose, reduced to what the choice depends on.
    struct Candidate: Hashable, Sendable {
        var id: String
        /// Slots the meal suits; the first is its usual one.
        var slots: [MealSlot]
        var kcal: Double
        var protein: Double
        var isFavourite = false
        /// Whole days between the day being planned and the nearest day this meal was eaten or is
        /// already planned for. `nil` when it has not come up recently.
        var daysSinceEaten: Int? = nil
    }

    struct Pick: Hashable, Sendable {
        var slot: MealSlot
        var mealID: String
        var servings: Double
    }

    var targetKcal: Double
    var targetProtein: Double
    /// A meal eaten within this many days counts as recent and is avoided where possible.
    var freshDays = 4

    private enum Tuning {
        /// A day within this share of a target counts as on target, so that among days that all fit,
        /// favourites and variety decide rather than the last few kilocalories.
        static let tolerance = 0.05
        static let favouriteBonus = 0.05
        static let recentPenalty = 0.3
        static let offSlotPenalty = 0.02
        static let repeatPenalty = 0.6
        /// Small enough never to outweigh a favourite, large enough that asking twice varies the day.
        static let jitter = 0.02
        /// Keeps the search small however many meals the user adds.
        static let poolLimit = 24
    }

    private struct Option {
        var candidate: Candidate
        var cost: Double
    }

    /// One pick for each empty slot that has at least one suitable meal.
    /// - Parameters:
    ///   - emptySlots: the slots to fill; every other slot is left exactly as it is.
    ///   - plannedKcal: energy already planned or eaten in the other slots.
    ///   - plannedProtein: protein already planned or eaten in the other slots.
    func suggest<Generator: RandomNumberGenerator>(
        emptySlots: [MealSlot],
        plannedKcal: Double = 0,
        plannedProtein: Double = 0,
        candidates: [Candidate],
        using generator: inout Generator
    ) -> [Pick] {
        var pools: [(slot: MealSlot, options: [Option])] = []
        for slot in MealSlot.allCases where emptySlots.contains(slot) {
            var options: [Option] = []
            for candidate in candidates where candidate.slots.contains(slot) && candidate.kcal > 0 {
                let cost = preferenceCost(of: candidate, in: slot)
                    + Double.random(in: 0..<Tuning.jitter, using: &generator)
                options.append(Option(candidate: candidate, cost: cost))
            }
            options.sort { ($0.cost, $0.candidate.id) < ($1.cost, $1.candidate.id) }
            if !options.isEmpty { pools.append((slot, Array(options.prefix(Tuning.poolLimit)))) }
        }
        guard !pools.isEmpty else { return [] }

        // Try every combination: at most poolLimit^4, a few hundred thousand cheap sums.
        var current = [Int](repeating: 0, count: pools.count)
        var best = current
        var bestCost = Double.infinity
        search: while true {
            var kcal = plannedKcal, protein = plannedProtein, cost = 0.0
            for (position, index) in current.enumerated() {
                let option = pools[position].options[index]
                kcal += option.candidate.kcal
                protein += option.candidate.protein
                cost += option.cost
                for earlier in 0..<position
                where pools[earlier].options[current[earlier]].candidate.id == option.candidate.id {
                    cost += Tuning.repeatPenalty
                }
            }
            cost += fitCost(kcal: kcal, protein: protein)
            if cost < bestCost {
                bestCost = cost
                best = current
            }
            var position = pools.count - 1
            while true {
                current[position] += 1
                if current[position] < pools[position].options.count { break }
                current[position] = 0
                position -= 1
                if position < 0 { break search }
            }
        }

        let chosen = best.enumerated().map { pools[$0.offset].options[$0.element].candidate }
        let servings = scaledServings(for: chosen, in: pools.map(\.slot),
                                      plannedKcal: plannedKcal, plannedProtein: plannedProtein)
        return chosen.indices.map {
            Pick(slot: pools[$0].slot, mealID: chosen[$0].id, servings: servings[$0])
        }
    }

    /// How far a day's totals are from the targets. Zero is a perfect day; being short on protein
    /// counts, having more than the target does not.
    func fitCost(kcal: Double, protein: Double) -> Double {
        let energyMiss = targetKcal > 0 ? abs(kcal - targetKcal) / targetKcal : 0
        let proteinMiss = targetProtein > 0 ? max(0, targetProtein - protein) / targetProtein : 0
        return 0.2 * (energyMiss + proteinMiss)
            + 4 * (max(0, energyMiss - Tuning.tolerance) + max(0, proteinMiss - Tuning.tolerance))
    }

    private func preferenceCost(of candidate: Candidate, in slot: MealSlot) -> Double {
        var cost = 0.0
        if candidate.isFavourite { cost -= Tuning.favouriteBonus }
        if candidate.slots.first != slot { cost += Tuning.offSlotPenalty }
        if let days = candidate.daysSinceEaten, days < freshDays, freshDays > 0 {
            cost += Tuning.recentPenalty * (1 - Double(max(0, days)) / Double(freshDays))
        }
        return cost
    }

    /// When one serving of everything still leaves the day short (a high target, or few slots left
    /// to fill), larger portions of the main meals close the gap in half-serving steps.
    private func scaledServings(for chosen: [Candidate], in slots: [MealSlot],
                                plannedKcal: Double, plannedProtein: Double) -> [Double] {
        var servings = [Double](repeating: 1, count: chosen.count)
        func cost(_ servings: [Double]) -> Double {
            var kcal = plannedKcal, protein = plannedProtein
            for (index, candidate) in chosen.enumerated() {
                kcal += candidate.kcal * servings[index]
                protein += candidate.protein * servings[index]
            }
            return fitCost(kcal: kcal, protein: protein)
        }
        var currentCost = cost(servings)
        while true {
            var step: (index: Int, cost: Double)?
            for index in chosen.indices where slots[index] != .snack && servings[index] < 2 {
                var trial = servings
                trial[index] += 0.5
                let trialCost = cost(trial)
                if trialCost < (step?.cost ?? currentCost) - 0.0001 { step = (index, trialCost) }
            }
            guard let step else { break }
            servings[step.index] += 0.5
            currentCost = step.cost
        }
        return servings
    }
}
