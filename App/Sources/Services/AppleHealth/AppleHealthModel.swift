import Foundation
import Observation
import SwiftData

/// What the app knows from Apple Health, for the screens to show, and the entry point for saving what
/// the user logs to Apple Health. One instance lives in the environment.
///
/// Apple never tells an app whether reading was allowed: no data looks the same as no permission. So
/// this model never claims a connection state; it only records when access was requested.
///
/// Foundation stub: the Apple Health stream replaces the bodies, keeping these names and types.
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
    /// The most recent value per measure.
    private(set) var latest: [AppleHealthMetric: AppleHealthLatest] = [:]
    private(set) var lastNight: AppleHealthSleepNight?
    /// Glucose from other apps for the last 14 days, oldest first. Empty unless the glucose log is on.
    private(set) var glucose: [AppleHealthGlucoseSample] = []
    /// Blood pressure from other apps or monitors for the last 90 days, oldest first.
    private(set) var bloodPressure: [AppleHealthBloodPressureSample] = []

    /// When the user last asked to connect, or nil if never.
    var requestedAt: Date? { HealthPreferences.appleHealthRequestedAt }
    var hasRequestedAccess: Bool { requestedAt != nil }

    init() {}

    /// Starts listening for saves and app activation so logged values reach Apple Health. Called once.
    func start(container: ModelContainer) {}

    /// Shows Apple's permission sheet for the types the app reads and saves (glucose and insulin only
    /// when the glucose log is on), records the request date, then refreshes and syncs.
    func requestAccess() async {}

    /// Re-reads everything shown from Apple Health.
    func refresh() async {}

    /// Asks for a sync of what the user logged soon, after a short pause so quick edits combine.
    func syncSoon() {}

    /// Deletes everything Neffs Health saved to Apple Health, for "Delete all my data".
    func deleteEverythingSaved() async throws {}

    /// Forgets every value held in memory, after "Delete all my data".
    func reset() {
        stepsToday = nil
        daily = [:]
        latest = [:]
        lastNight = nil
        glucose = []
        bloodPressure = []
        lastRefreshed = nil
    }
}
