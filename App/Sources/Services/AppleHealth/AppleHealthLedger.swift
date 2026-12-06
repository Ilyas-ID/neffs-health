import Foundation

/// What Neffs Health has saved to Apple Health: each sync identifier with a fingerprint of what was
/// saved, its day and its kind. It holds no readings, only fingerprints, and lets a sync tell an edit
/// (a changed fingerprint) and a deletion (an identifier no longer wanted) from what is already there.
nonisolated struct AppleHealthLedger: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable {
        var kind: AppleHealthRecordKind
        var day: Date
        var hash: String
        /// The sync version last saved, so the next one is always greater.
        var version: Int
    }

    var entries: [String: Entry] = [:]

    var isEmpty: Bool { entries.isEmpty }

    /// Notes a save Apple Health has confirmed.
    mutating func recordSaved(_ record: AppleHealthRecord, version: Int) {
        entries[record.identifier] = Entry(kind: record.kind, day: record.day, hash: record.contentHash, version: version)
    }

    /// Notes a delete Apple Health has confirmed.
    mutating func recordDeleted(_ identifier: String) {
        entries[identifier] = nil
    }

    mutating func removeAll(of kind: AppleHealthRecordKind) {
        entries = entries.filter { $0.value.kind != kind }
    }

    /// Entries far older than the sync window can never be written or deleted again, so they are let go
    /// to keep the file small.
    mutating func prune(before cutoff: Date) {
        entries = entries.filter { $0.value.day >= cutoff }
    }
}

/// The ledger on disk: a JSON file in the app's own Application Support folder. Not the App Group,
/// because only the app syncs; the widgets have no use for it.
@MainActor
final class AppleHealthLedgerFile {
    private let url: URL
    private(set) var ledger = AppleHealthLedger()
    private var isLoaded = false

    init(url: URL = URL.applicationSupportDirectory.appending(path: "AppleHealthLedger.json")) {
        self.url = url
    }

    /// Reads the file once. A missing file is an empty ledger. A file that can't be read throws, so the
    /// sync stops rather than taking "nothing saved" as fact. A file that reads but won't decode starts an
    /// empty ledger: that can only cause a harmless rewrite (sync identifiers replace), never a delete.
    func loadIfNeeded() throws {
        guard !isLoaded else { return }
        if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            let data = try Data(contentsOf: url)
            ledger = (try? JSONDecoder().decode(AppleHealthLedger.self, from: data)) ?? AppleHealthLedger()
        }
        isLoaded = true
    }

    func update(_ change: (inout AppleHealthLedger) -> Void) {
        change(&ledger)
        save()
    }

    /// Forgets everything, on disk too.
    func clear() {
        ledger = AppleHealthLedger()
        isLoaded = true
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(ledger)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            // The in-memory ledger stays right for this run. After a relaunch the worst case is a rewrite
            // of the same samples, which their sync identifiers turn into replacements.
            print("Apple Health ledger not saved: \(error)")
        }
    }
}
