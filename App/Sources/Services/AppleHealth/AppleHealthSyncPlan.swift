import Foundation

/// What one sync should do, worked out by comparing the records Neffs Health wants in Apple Health with
/// the ledger of what it saved. Pure, so every rule is unit-tested:
/// - a new identifier, or one whose fingerprint changed, is written;
/// - an identifier in the ledger for a day inside the window, of a kind being synced, that is no longer
///   wanted is deleted;
/// - anything filed before the window (30 days including today) is left alone, wanted or not;
/// - a kind that is switched off or not allowed is skipped entirely: nothing written, nothing deleted.
nonisolated struct AppleHealthSyncPlan: Equatable, Sendable {
    struct Deletion: Equatable, Sendable {
        var identifier: String
        var kind: AppleHealthRecordKind
    }

    /// Days synced, today included.
    static let windowDays = 30

    private(set) var writes: [AppleHealthRecord] = []
    private(set) var deletions: [Deletion] = []

    var isEmpty: Bool { writes.isEmpty && deletions.isEmpty }

    /// The first day inside the window: the start of the day 29 days before today.
    static func windowStart(now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(windowDays - 1), to: today) ?? today
    }

    init(desired: [AppleHealthRecord], ledger: AppleHealthLedger, kinds: Set<AppleHealthRecordKind>, windowStart: Date) {
        // Window membership uses the date the identifier is built from, so a date with entries logged in
        // two zones is wholly in or wholly out and its total is never cut down to one side at the edge.
        let wanted = desired.filter { kinds.contains($0.kind) && AppleHealthRecords.isInWindow($0.day, windowStart: windowStart) }
        let wantedIDs = Set(wanted.map(\.identifier))

        writes = wanted
            .filter { record in ledger.entries[record.identifier]?.hash != record.contentHash }
            .sorted { ($0.kind, $0.identifier) < ($1.kind, $1.identifier) }

        deletions = ledger.entries
            .filter { identifier, entry in
                kinds.contains(entry.kind) && AppleHealthRecords.isInWindow(entry.day, windowStart: windowStart)
                    && !wantedIDs.contains(identifier)
            }
            .map { Deletion(identifier: $0.key, kind: $0.value.kind) }
            .sorted { ($0.kind, $0.identifier) < ($1.kind, $1.identifier) }
    }

    func writes(of kind: AppleHealthRecordKind) -> [AppleHealthRecord] { writes.filter { $0.kind == kind } }
    func deletions(of kind: AppleHealthRecordKind) -> [Deletion] { deletions.filter { $0.kind == kind } }
}

/// Whether syncing may run at all. Apple Health must never receive demo data, UI-test data or anything
/// written while unit tests run, and nothing is written before the user asked to connect.
nonisolated enum AppleHealthSyncGate {
    enum Block: Equatable, Sendable {
        case unavailable, neverRequested, savingOff, demoStore, launchArgument(String), underTests

        var explanation: String {
            switch self {
            case .unavailable: "Apple Health isn't available on this device."
            case .neverRequested: "Apple Health access hasn't been requested."
            case .savingOff: "Saving to Apple Health is switched off."
            case .demoStore: "This database holds demo data."
            case .launchArgument(let name): "Launched with -\(name)."
            case .underTests: "Unit tests are running."
            }
        }
    }

    struct Conditions: Equatable, Sendable {
        var isAvailable: Bool
        var accessRequested: Bool
        /// `demoDataApplied` in the shared defaults: set once demo history was seeded, so a seeded store is
        /// recognised on every later launch, not only the one with `-demoData`.
        var demoDataApplied: Bool
        /// `demoHealthApplied` in the shared defaults: set once `-demoHealth` seeded fake health readings.
        var demoHealthApplied = false
        /// The names of the `-demoData`, `-demoHealth` or `-uiTesting` launch arguments that are on.
        var launchArguments: [String]
        var underTests: Bool
        /// The "Save to Apple Health" switch in Settings > Health.
        var savingOn = true
    }

    static let blockingLaunchArguments = ["demoData", "demoHealth", "uiTesting"]

    /// The first reason not to sync, or nil when syncing may run. Tests come first so a test host never
    /// gets as far as anything else.
    static func block(_ conditions: Conditions) -> Block? {
        if conditions.underTests { return .underTests }
        if !conditions.isAvailable { return .unavailable }
        if let argument = conditions.launchArguments.first { return .launchArgument(argument) }
        if conditions.demoDataApplied || conditions.demoHealthApplied { return .demoStore }
        if !conditions.accessRequested { return .neverRequested }
        if !conditions.savingOn { return .savingOff }
        return nil
    }

    /// The process is a unit-test host.
    static var isUnderTests: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

    @MainActor
    static func current(isAvailable: Bool) -> Conditions {
        Conditions(
            isAvailable: isAvailable,
            accessRequested: HealthPreferences.appleHealthRequestedAt != nil,
            demoDataApplied: AppStore.defaults.bool(forKey: "demoDataApplied"),
            // The literal key DemoHealthData writes; that type is DEBUG-only, so it can't be named here.
            demoHealthApplied: AppStore.defaults.bool(forKey: "demoHealthApplied"),
            launchArguments: blockingLaunchArguments.filter { UserDefaults.standard.bool(forKey: $0) },
            underTests: isUnderTests,
            savingOn: HealthPreferences.savesToAppleHealth)
    }
}
