import Foundation
import HealthKit
import SwiftData

/// What one sync did, kept for the debug section of the Apple Health screen.
struct AppleHealthSyncReport: Sendable {
    var finishedAt: Date
    var blocked: AppleHealthSyncGate.Block?
    var written: [AppleHealthRecordKind: Int] = [:]
    var deleted: [AppleHealthRecordKind: Int] = [:]
    /// Kinds left out, with why: switched off, not allowed in Apple Health, or a failed read.
    var skipped: [AppleHealthRecordKind: String] = [:]
    var problems: [String] = []
}

/// Saves what the user logs in Neffs Health to Apple Health, following the design's safety rules:
/// - it runs only when the gate allows (access requested, no demo data, not under tests);
/// - kinds that are switched off, or that Apple Health won't let the app save, are skipped entirely;
/// - a failed read of the app's own records ends that kind's sync with nothing written or deleted;
/// - each Apple Health type is saved in its own call, so one failure never stops the others;
/// - the ledger changes only after Apple Health confirms a save or delete.
/// Syncs never overlap: a request during a sync runs once more after it.
@MainActor
final class AppleHealthSync {
    private let service: AppleHealthService
    private let ledger: AppleHealthLedgerFile
    private let container: ModelContainer
    private let isAvailable: Bool

    private var pending: Task<Void, Never>?
    private var running: Task<Void, Never>?
    private var runAgain = false
    /// Raised when the ledger is forgotten or everything saved is deleted, so a sync already under way
    /// stops instead of recording saves against a ledger that has just been cleared.
    private var generation = 0
    private var isPaused = false
    private(set) var lastReport: AppleHealthSyncReport?

    init(service: AppleHealthService, ledger: AppleHealthLedgerFile, container: ModelContainer, isAvailable: Bool) {
        self.service = service
        self.ledger = ledger
        self.container = container
        self.isAvailable = isAvailable
    }

    /// Syncs after `delay`, replacing any sync already waiting, so quick edits combine into one.
    func schedule(after delay: Duration) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.run()
        }
    }

    /// Syncs now, or once more after the sync under way.
    func run() async {
        guard !isPaused else { return }
        if let running {
            runAgain = true
            await running.value
            return
        }
        // `running` is cleared inside the task, in the same main-actor step that checks `runAgain`, so a
        // request arriving as the last sync finishes is never dropped.
        let task = Task { [weak self] in
            guard let self else { return }
            repeat {
                runAgain = false
                await syncOnce()
            } while runAgain && !isPaused
            running = nil
        }
        running = task
        await task.value
    }

    /// Stops any waiting sync, waits for one under way to stop, and keeps new ones from starting until
    /// `resume()`. Used around deleting everything saved and forgetting the ledger.
    func pause() async {
        isPaused = true
        generation += 1
        pending?.cancel()
        pending = nil
        await running?.value
    }

    func resume() { isPaused = false }

    /// Drops a waiting sync and makes one under way stop at its next step, without waiting for it.
    func invalidate() {
        generation += 1
        pending?.cancel()
        pending = nil
    }

    // MARK: - One sync

    private func syncOnce() async {
        let started = generation
        var report = AppleHealthSyncReport(finishedAt: .now)
        defer { report.finishedAt = .now; lastReport = report }

        if let block = AppleHealthSyncGate.block(AppleHealthSyncGate.current(isAvailable: isAvailable)) {
            report.blocked = block
            return
        }
        do {
            try ledger.loadIfNeeded()
        } catch {
            report.problems.append("The ledger couldn't be read: \(error.localizedDescription)")
            return
        }

        let now = Date.now
        let calendar = Calendar.current
        // Day lengths and weigh-in times come from the home zone, fixed the first time this runs, so syncing
        // abroad and then at home builds the same records and rewrites nothing. The window is the phone's.
        var home = Calendar.current
        home.timeZone = HealthPreferences.appleHealthHomeTimeZone()
        let windowStart = AppleHealthSyncPlan.windowStart(now: now, calendar: calendar)
        // Entries logged in a zone east of this one carry a midnight a few hours before the local one, so
        // the fetch reaches back far enough to find every entry whose date is inside the window. The plan
        // then applies the exact rule.
        let fetchStart = AppleHealthRecords.earliestDay(inWindowFrom: windowStart)

        // Which kinds to sync: switched on in Neffs Health and allowed in Apple Health.
        var kinds = Set(AppleHealthRecordKind.allCases)
        if !HealthPreferences.glucoseEnabled { kinds.remove(.glucose) }
        if !HealthPreferences.insulinEnabled { kinds.remove(.insulin) }
        for kind in AppleHealthRecordKind.allCases where !kinds.contains(kind) { report.skipped[kind] = "switched off" }
        for kind in kinds where !service.canShare(kind) {
            kinds.remove(kind)
            report.skipped[kind] = "saving not allowed in Apple Health"
        }

        // What should be in Apple Health. Each read throws rather than returning an empty list, because
        // an empty list would plan the deletion of everything in the window.
        let context = ModelContext(container)
        var desired: [AppleHealthRecord] = []
        func gather(_ group: [AppleHealthRecordKind], _ read: () throws -> [AppleHealthRecord]) {
            guard group.contains(where: kinds.contains) else { return }
            do {
                desired += try read()
            } catch {
                for kind in group where kinds.contains(kind) {
                    kinds.remove(kind)
                    report.skipped[kind] = "couldn't read Neffs Health's records"
                }
                report.problems.append("Reading \(group.map(\.title).joined(separator: ", ")) failed: \(error.localizedDescription)")
            }
        }
        gather([.weight]) {
            let entries = try context.fetch(FetchDescriptor<WeightEntry>(predicate: #Predicate { $0.day >= fetchStart }))
            return AppleHealthRecords.weights(entries.map { .init(day: $0.day, kg: $0.kg, loggedAt: $0.loggedAt) }, calendar: home)
        }
        gather([.water]) {
            let records = try context.fetch(FetchDescriptor<DayRecord>(predicate: #Predicate { $0.day >= fetchStart }))
            return AppleHealthRecords.water(records.map { .init(day: $0.day, millilitres: $0.waterMl) }, now: now, calendar: home)
        }
        gather(AppleHealthRecordKind.diet) {
            let logs = try context.fetch(FetchDescriptor<FoodLog>(predicate: #Predicate { $0.day >= fetchStart }))
            return AppleHealthRecords.diet(logs.map { .init(day: $0.day, nutrition: $0.nutrition) }, now: now, calendar: home)
        }
        gather([.glucose]) {
            let readings = try context.fetch(FetchDescriptor<GlucoseReading>(predicate: #Predicate { $0.day >= fetchStart }))
            return AppleHealthRecords.glucose(readings.map {
                .init(id: $0.id, day: $0.day, takenAt: $0.takenAt, mmolPerL: $0.mmolPerL, context: $0.context)
            }, calendar: home)
        }
        gather([.insulin]) {
            let doses = try context.fetch(FetchDescriptor<InsulinDose>(predicate: #Predicate { $0.day >= fetchStart }))
            return AppleHealthRecords.insulin(doses.map {
                .init(id: $0.id, day: $0.day, takenAt: $0.takenAt, units: $0.units, kind: $0.kind)
            }, calendar: home)
        }
        gather([.waist]) {
            let waist = BodyMeasurementKind.waist.rawValue
            let measurements = try context.fetch(FetchDescriptor<BodyMeasurement>(
                predicate: #Predicate { $0.day >= fetchStart && $0.kindRaw == waist }))
            return AppleHealthRecords.waist(measurements.map {
                .init(id: $0.id, day: $0.day, takenAt: $0.takenAt, centimetres: $0.value)
            }, calendar: home)
        }
        gather([.bloodPressure]) {
            let readings = try context.fetch(FetchDescriptor<BloodPressureReading>(predicate: #Predicate { $0.day >= fetchStart }))
            return AppleHealthRecords.bloodPressure(readings.map {
                .init(id: $0.id, day: $0.day, takenAt: $0.takenAt, systolic: $0.systolic, diastolic: $0.diastolic)
            }, calendar: home)
        }

        let plan = AppleHealthSyncPlan(desired: desired, ledger: ledger.ledger, kinds: kinds, windowStart: windowStart)
        for kind in AppleHealthRecordKind.allCases where kinds.contains(kind) {
            guard generation == started else { return }
            if kind == .bloodPressure {
                await syncBloodPressure(plan, started: started, report: &report)
            } else {
                await syncSamples(of: kind, plan: plan, started: started, report: &report)
            }
        }
        if generation == started, let cutoff = calendar.date(byAdding: .day, value: -60, to: windowStart) {
            ledger.update { $0.prune(before: cutoff) }
        }
    }

    /// Plain samples: one save call and one delete call for the type.
    private func syncSamples(of kind: AppleHealthRecordKind, plan: AppleHealthSyncPlan, started: Int,
                             report: inout AppleHealthSyncReport) async {
        let writes = plan.writes(of: kind).map { record in
            AppleHealthWrite(record: record, version: AppleHealthRecords.syncVersion(
                at: .now, previous: ledger.ledger.entries[record.identifier]?.version))
        }
        if !writes.isEmpty {
            do {
                try await service.save(writes)
                guard generation == started else { return }
                ledger.update { ledger in writes.forEach { ledger.recordSaved($0.record, version: $0.version) } }
                report.written[kind] = writes.count
            } catch {
                report.problems.append("Saving \(kind.title) failed: \(error.localizedDescription)")
            }
        }

        let identifiers = plan.deletions(of: kind).map(\.identifier)
        if !identifiers.isEmpty {
            do {
                try await service.deleteOwn(kind, identifiers: identifiers)
                guard generation == started else { return }
                ledger.update { ledger in identifiers.forEach { ledger.recordDeleted($0) } }
                report.deleted[kind] = identifiers.count
            } catch {
                report.problems.append("Deleting \(kind.title) failed: \(error.localizedDescription)")
            }
        }
    }

    /// Blood pressure, one reading at a time: the old correlation is found in Apple Health by this app's
    /// source and its sync identifier (never trusting the ledger alone) and deleted, then the new one is
    /// saved. A failed lookup or delete ends blood pressure for this sync.
    private func syncBloodPressure(_ plan: AppleHealthSyncPlan, started: Int, report: inout AppleHealthSyncReport) async {
        for deletion in plan.deletions(of: .bloodPressure) {
            do {
                try await service.deleteOwnBloodPressure(identifier: deletion.identifier)
            } catch {
                report.problems.append("Deleting blood pressure failed, so blood pressure stopped: \(error.localizedDescription)")
                return
            }
            guard generation == started else { return }
            ledger.update { $0.recordDeleted(deletion.identifier) }
            report.deleted[.bloodPressure, default: 0] += 1
        }

        for record in plan.writes(of: .bloodPressure) {
            let previous = ledger.ledger.entries[record.identifier]
            do {
                try await service.deleteOwnBloodPressure(identifier: record.identifier)
            } catch {
                report.problems.append("Finding the earlier blood pressure failed, so blood pressure stopped: \(error.localizedDescription)")
                return
            }
            guard generation == started else { return }
            // The old reading is gone from Apple Health now, whatever happens to the save.
            if previous != nil { ledger.update { $0.recordDeleted(record.identifier) } }
            let write = AppleHealthWrite(record: record, version: AppleHealthRecords.syncVersion(at: .now, previous: previous?.version))
            do {
                try await service.saveBloodPressure(write)
                guard generation == started else { return }
                ledger.update { $0.recordSaved(record, version: write.version) }
                report.written[.bloodPressure, default: 0] += 1
            } catch {
                report.problems.append("Saving blood pressure failed: \(error.localizedDescription)")
            }
        }
    }
}

/// Raised when some of what Neffs Health saved couldn't be deleted from Apple Health.
struct AppleHealthDeleteError: LocalizedError {
    /// Lower-case names, for example "weight" and "water".
    var types: [String]

    var errorDescription: String? {
        let list = ListFormatter.localizedString(byJoining: types)
        return "Neffs Health couldn't delete its \(list) from Apple Health. You can delete them in the Health app: open the category, tap Show All Data, then Edit."
    }
}
