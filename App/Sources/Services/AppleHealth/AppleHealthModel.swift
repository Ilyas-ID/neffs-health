import Foundation
import HealthKit
import Observation
import SwiftData
import UIKit

/// What the app knows from Apple Health, for the screens to show, and the entry point for saving what
/// the user logs to Apple Health. One instance lives in the environment.
///
/// Apple never tells an app whether reading was allowed: no data looks the same as no permission. So
/// this model never claims a connection state; it only records when access was requested.
///
/// Values read from Apple Health live in memory only. Nothing read is written to the database, to disk
/// or to widgets, and none of it is ever put in an AI request.
@MainActor
@Observable
final class AppleHealthModel {
    /// False on devices without Apple Health (iPad without the Health app).
    private(set) var isAvailable = false
    private(set) var isRefreshing = false
    private(set) var lastRefreshed: Date?

    /// Today's steps so far.
    private(set) var stepsToday: Double?
    /// Up to 90 days of daily values per measure, oldest first.
    private(set) var daily: [AppleHealthMetric: [AppleHealthDailyValue]] = [:]
    /// The most recent value per measure. For steps and active energy it is that day's total, dated at
    /// the latest sample; for sleep, the latest night, dated when it ended.
    private(set) var latest: [AppleHealthMetric: AppleHealthLatest] = [:]
    private(set) var lastNight: AppleHealthSleepNight?
    /// Apple Health holds any sleep at all. Manual sleep is offered and shown only when it holds none.
    var hasAnySleep: Bool { lastNight != nil || !(daily[.sleep] ?? []).isEmpty }
    /// Glucose from other apps for the last 14 days, oldest first. Empty unless the glucose log is on.
    private(set) var glucose: [AppleHealthGlucoseSample] = []
    /// Blood pressure from other apps or monitors for the last 90 days, oldest first.
    private(set) var bloodPressure: [AppleHealthBloodPressureSample] = []

    /// The last request couldn't show Apple's sheet (for example while the phone was locked).
    private(set) var requestFailed = false
    /// The last request had nothing new to ask: every type was already answered, so Apple showed no sheet.
    private(set) var lastRequestAskedNothing = false
    /// Some type the app would ask for has never been answered, for example glucose after the glucose
    /// log was switched on. Only known once `checkForNewTypes()` has run.
    private(set) var hasTypesToAsk = false
    private(set) var isRequesting = false
    /// Set when a request arrives while another is still running, so that one asks again when it ends.
    @ObservationIgnored private var requestAgain = false

    /// Bumped whenever the request date changes, so views reading `requestedAt` redraw: the date itself
    /// lives in the shared defaults, which Observation can't see.
    private var requestRevision = 0

    /// When the user last asked to connect, or nil if never.
    var requestedAt: Date? {
        _ = requestRevision
        return HealthPreferences.appleHealthRequestedAt
    }
    var hasRequestedAccess: Bool { requestedAt != nil }

    @ObservationIgnored private var serviceStorage: AppleHealthService?
    @ObservationIgnored private let ledger = AppleHealthLedgerFile()
    @ObservationIgnored private var sync: AppleHealthSync?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var lastRefreshAttempt: Date?

    /// Reads run at most this often unless forced: activation, the Health view and Today all ask.
    static let refreshInterval: TimeInterval = 60
    /// The pause before syncing after a save, so quick edits combine into one sync.
    static let syncDelay: Duration = .seconds(2)

    init() {
        isAvailable = AppleHealthService.isHealthDataAvailable
    }

    /// The Health store is made on first use, never in a unit-test host.
    private var service: AppleHealthService {
        if let serviceStorage { return serviceStorage }
        let service = AppleHealthService()
        serviceStorage = service
        return service
    }

    /// Reading is off before access was requested, while demo values are shown, and under unit tests,
    /// which must never touch a real Health store.
    private var mayRead: Bool {
        #if DEBUG
        if showsDemo { return false }
        #endif
        return isAvailable && hasRequestedAccess && !AppleHealthSyncGate.isUnderTests
    }

    /// Starts listening for saves and app activation so logged values reach Apple Health. Called once.
    func start(container: ModelContainer) {
        guard sync == nil, !AppleHealthSyncGate.isUnderTests else { return }
        sync = AppleHealthSync(service: service, ledger: ledger, container: container, isAvailable: isAvailable)
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated { self.syncSoon() }
        })
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.syncSoon()
                // Forced: changed permissions or new data must show on return, not wait out the throttle.
                Task { await self.refresh(force: true) }
            }
        })
        syncSoon()
        Task { await refresh() }
    }

    /// Shows Apple's permission sheet for the types the app reads and saves (glucose and insulin only
    /// when the glucose log is on), records the request date, then refreshes and syncs. Asking again
    /// later shows the sheet only for types never answered, such as glucose after its log was switched on.
    ///
    /// A request made while one is still refreshing or syncing (insulin switched on straight after glucose)
    /// is queued rather than dropped: the running request goes round again, reading the switches afresh.
    func requestAccess() async {
        guard isAvailable, !AppleHealthSyncGate.isUnderTests else { return }
        guard !isRequesting else {
            requestAgain = true
            return
        }
        isRequesting = true
        defer { isRequesting = false }
        var queued = false
        repeat {
            requestAgain = false
            let glucoseOn = HealthPreferences.glucoseEnabled
            let insulinOn = HealthPreferences.insulinEnabled
            let wouldAsk = try? await service.hasTypesToAsk(glucose: glucoseOn, insulin: insulinOn)
            // A queued request with nothing new to ask (the switch went off again) does nothing, so the
            // "nothing new to ask" note never appears for a request the user didn't see.
            if queued && wouldAsk == false { break }
            queued = true
            do {
                try await service.requestAccess(glucose: glucoseOn, insulin: insulinOn)
            } catch {
                requestFailed = true
                return
            }
            requestFailed = false
            lastRequestAskedNothing = wouldAsk == false
            HealthPreferences.appleHealthRequestedAt = .now
            if glucoseOn { HealthPreferences.appleHealthGlucoseRequestedAt = .now }
            requestRevision += 1
            hasTypesToAsk = false
            await refresh(force: true)
            await sync?.run()
        } while requestAgain
    }

    /// Finds out whether asking again would show Apple's sheet, for the "Review access" prompt.
    func checkForNewTypes() async {
        guard isAvailable, hasRequestedAccess, !AppleHealthSyncGate.isUnderTests else {
            hasTypesToAsk = false
            return
        }
        if let answer = try? await service.hasTypesToAsk(glucose: HealthPreferences.glucoseEnabled,
                                                         insulin: HealthPreferences.insulinEnabled) {
            hasTypesToAsk = answer
        }
    }

    /// Re-reads everything shown from Apple Health, at most once a minute unless `force` is set. A read
    /// that fails keeps the value already shown; one that succeeds with nothing clears it, so data from
    /// a type the user stopped sharing disappears.
    func refresh(force: Bool = false) async {
        guard mayRead, !isRefreshing else { return }
        if !force, let lastRefreshAttempt, Date.now.timeIntervalSince(lastRefreshAttempt) < Self.refreshInterval { return }
        lastRefreshAttempt = .now
        isRefreshing = true
        defer { isRefreshing = false }

        let service = self.service
        let now = Date.now
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -89, to: today) ?? today
        var newDaily = daily
        var newLatest = latest
        var newStepsToday = stepsToday
        var newLastNight = lastNight
        var newGlucose = glucose
        var newBloodPressure = bloodPressure
        var anyRead = false

        for metric in AppleHealthMetric.allCases {
            guard let reading = AppleHealthTypes.reading(metric) else { continue }
            do {
                newDaily[metric] = try await service.daily(reading.type, unit: reading.unit, statistic: reading.statistic,
                                                           days: 90, now: now)
                anyRead = true
            } catch {}
            do {
                var found = try await service.latest(reading.type, unit: reading.unit, since: start, now: now)
                // A total is shown for its day, so the latest step count is that day's total.
                if reading.statistic == .sum, let sample = found {
                    let day = calendar.startOfDay(for: sample.date)
                    found = newDaily[metric]?.last(where: { $0.day == day }).map { AppleHealthLatest(value: $0.value, date: sample.date) }
                }
                newLatest[metric] = found
                anyRead = true
            } catch {}
        }

        do {
            newStepsToday = try await service.total(AppleHealthTypes.steps, unit: AppleHealthUnits.count, from: today, to: now)
            anyRead = true
        } catch {}

        do {
            let firstEvening = AppleHealthSleep.window(morning: start, calendar: calendar).start
            let nights = AppleHealthSleep.nights(from: try await service.asleepIntervals(from: firstEvening, to: now), calendar: calendar)
            newDaily[.sleep] = nights.map { AppleHealthDailyValue(day: $0.day, value: $0.asleepHours) }
            newLastNight = nights.last { $0.day == today }
            newLatest[.sleep] = nights.last.map { AppleHealthLatest(value: $0.asleepHours, date: $0.end) }
            anyRead = true
        } catch {}

        if HealthPreferences.glucoseEnabled {
            do {
                let from = calendar.date(byAdding: .day, value: -14, to: now) ?? now
                newGlucose = try await service.glucoseFromOtherApps(from: from, to: now)
                anyRead = true
            } catch {}
        } else {
            newGlucose = []
        }

        do {
            newBloodPressure = try await service.bloodPressureFromOtherApps(from: start, to: now)
            anyRead = true
        } catch {}

        // Demo values may have arrived while reading; they win.
        #if DEBUG
        if showsDemo { return }
        #endif
        daily = newDaily
        latest = newLatest
        stepsToday = newStepsToday
        lastNight = newLastNight
        glucose = newGlucose
        bloodPressure = newBloodPressure
        if anyRead { lastRefreshed = now }
    }

    /// Asks for a sync of what the user logged soon, after a short pause so quick edits combine.
    func syncSoon() {
        guard !AppleHealthSyncGate.isUnderTests else { return }
        sync?.schedule(after: Self.syncDelay)
    }

    /// Deletes everything Neffs Health saved to Apple Health, for "Delete all my data", and forgets
    /// what was saved. Every type is tried, glucose and insulin included even if their logs are now off;
    /// types never asked for are skipped. Throws `AppleHealthDeleteError` naming any type that failed.
    ///
    /// Saving to Apple Health is switched off first and stays off, even when this throws: after a partial
    /// failure the ledger no longer lists the kinds that were removed, so a sync with saving still on
    /// would put them back. The user turns saving on again in Settings > Health.
    func deleteEverythingSaved() async throws {
        guard !AppleHealthSyncGate.isUnderTests else { return }
        HealthPreferences.savesToAppleHealth = false
        await sync?.pause()
        defer { sync?.resume() }
        // Not gated on the request date: "Delete all my data" may already have removed it. Types never
        // asked for are skipped one by one below instead.
        guard isAvailable else {
            ledger.clear()
            return
        }
        let ledgerLoaded = (try? ledger.loadIfNeeded()) != nil

        let service = self.service
        var failed: [AppleHealthRecordKind] = []

        // Correlations first, then their member types with the other plain types below.
        if service.shareStatus(of: AppleHealthTypes.systolic) != .notDetermined {
            do {
                try await service.deleteAllOwnBloodPressure()
            } catch {
                failed.append(.bloodPressure)
            }
        }
        for (_, kind, type) in AppleHealthTypes.everySaved {
            if service.shareStatus(of: type) == .notDetermined { continue }   // never asked, so nothing saved
            do {
                try await service.deleteAllOwn(type)
            } catch where AppleHealthService.isAuthorisationError(error) {
                // Saving was switched off, so deleting isn't allowed. It only matters if something is there.
                let remaining = (try? await service.countOwn(type))?.count
                if remaining != 0, !failed.contains(kind) { failed.append(kind) }
            } catch {
                if !failed.contains(kind) { failed.append(kind) }
            }
        }

        guard !failed.isEmpty else {
            ledger.clear()
            return
        }
        // Keep entries only for what is still there, so a later sync can still delete it.
        if ledgerLoaded {
            ledger.update { ledger in
                for kind in AppleHealthRecordKind.allCases where !failed.contains(kind) { ledger.removeAll(of: kind) }
            }
        }
        throw AppleHealthDeleteError(types: failed.map(\.title))
    }

    /// Forgets which records were saved to Apple Health, leaving them there. Called after the app's own
    /// data is deleted, so the next sync cannot mistake the empty database for deletions to copy across.
    func forgetSavedRecords() {
        sync?.invalidate()
        ledger.clear()
    }

    #if DEBUG
    /// For screenshots with `-demoHealth YES`: values held in memory only, never written to Apple Health.
    /// Once applied, `refresh()` leaves them alone.
    private(set) var showsDemo = false

    func applyDemo(_ demo: AppleHealthDemo) {
        showsDemo = true
        stepsToday = demo.stepsToday
        daily = demo.daily
        latest = demo.latest
        lastNight = demo.lastNight
        glucose = demo.glucose
        bloodPressure = demo.bloodPressure
        lastRefreshed = .now
    }

    /// What the last sync did, for the debug section of the Apple Health screen.
    var lastSyncReport: AppleHealthSyncReport? { sync?.lastReport }

    /// Syncs at once rather than after the usual pause, for round-trip checks.
    func syncNow() async {
        await sync?.run()
    }

    /// How many objects from Neffs Health Apple Health holds, per type, for round-trip checks: after
    /// creating, editing and deleting one reading, its type should show 1, 1 and 0. Blood pressure shows
    /// the correlation and each member type, so a member left behind would be seen.
    func savedCounts() async -> [AppleHealthSavedCount] {
        guard isAvailable, !AppleHealthSyncGate.isUnderTests else { return [] }
        let service = self.service
        var counts: [AppleHealthSavedCount] = []
        for (title, _, type) in AppleHealthTypes.everySaved {
            do {
                let own = try await service.countOwn(type)
                counts.append(AppleHealthSavedCount(title: title, count: own.count, latest: own.latest))
            } catch {
                counts.append(AppleHealthSavedCount(title: title, failure: error.localizedDescription))
            }
        }
        do {
            counts.append(AppleHealthSavedCount(title: "Blood pressure", count: try await service.countOwnBloodPressure()))
        } catch {
            counts.append(AppleHealthSavedCount(title: "Blood pressure", failure: error.localizedDescription))
        }
        return counts
    }
    #endif

    /// Forgets every value held in memory, after "Delete all my data".
    func reset() {
        stepsToday = nil
        daily = [:]
        latest = [:]
        lastNight = nil
        glucose = []
        bloodPressure = []
        lastRefreshed = nil
        lastRefreshAttempt = nil
        requestRevision += 1
    }
}
