import Foundation

/// The Health area's switches, kept in the App Group defaults so the app, widgets, intents and the
/// delete sweep all see the same values. Views read them with
/// `@AppStorage(HealthPreferences.Key.glucoseEnabled, store: AppStore.defaults)`, never plain `@AppStorage`.
enum HealthPreferences {
    enum Key {
        /// Every key starts with this, so "Delete all my data" can remove them all.
        static let prefix = "health."
        static let glucoseEnabled = "health.glucose.enabled"
        static let insulinEnabled = "health.insulin.enabled"
        static let glucoseRangeLow = "health.glucose.rangeLow"
        static let glucoseRangeHigh = "health.glucose.rangeHigh"
        static let todayCard = "health.todayCard"
        static let appleHealthRequestedAt = "health.appleHealth.requestedAt"
        static let appleHealthGlucoseRequestedAt = "health.appleHealth.glucoseRequestedAt"
        /// Stored the inverted way round so a missing value, and "Delete all my data", mean saving is on.
        static let appleHealthSavingOff = "health.appleHealth.savingOff"
        static let appleHealthHomeTimeZone = "health.appleHealth.homeTimeZone"
    }

    private static var defaults: UserDefaults { AppStore.defaults }

    /// The blood glucose log is off until the user switches it on.
    static var glucoseEnabled: Bool {
        get { defaults.bool(forKey: Key.glucoseEnabled) }
        set { defaults.set(newValue, forKey: Key.glucoseEnabled) }
    }

    /// The insulin log lives inside the glucose section and needs both switches on.
    static var insulinEnabled: Bool {
        get { glucoseEnabled && defaults.bool(forKey: Key.insulinEnabled) }
        set { defaults.set(newValue, forKey: Key.insulinEnabled) }
    }

    /// The Health card on Today is on unless the user switched it off.
    static var showsTodayCard: Bool {
        get { defaults.object(forKey: Key.todayCard) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.todayCard) }
    }

    /// The range the user typed in, or nil. No band is drawn until there is one.
    static var glucoseRange: GlucoseRange? {
        get {
            guard let low = defaults.object(forKey: Key.glucoseRangeLow) as? Double,
                  let high = defaults.object(forKey: Key.glucoseRangeHigh) as? Double else { return nil }
            return GlucoseRange(low: low, high: high)
        }
        set {
            if let newValue {
                defaults.set(newValue.low, forKey: Key.glucoseRangeLow)
                defaults.set(newValue.high, forKey: Key.glucoseRangeHigh)
            } else {
                defaults.removeObject(forKey: Key.glucoseRangeLow)
                defaults.removeObject(forKey: Key.glucoseRangeHigh)
            }
        }
    }

    /// When the user last asked to connect Apple Health. Apple never says whether reading was allowed,
    /// so this is all the app can show about the connection.
    static var appleHealthRequestedAt: Date? {
        get { (defaults.object(forKey: Key.appleHealthRequestedAt) as? Double).map(Date.init(timeIntervalSince1970:)) }
        set { defaults.set(newValue?.timeIntervalSince1970, forKey: Key.appleHealthRequestedAt) }
    }

    static var appleHealthGlucoseRequestedAt: Date? {
        get { (defaults.object(forKey: Key.appleHealthGlucoseRequestedAt) as? Double).map(Date.init(timeIntervalSince1970:)) }
        set { defaults.set(newValue?.timeIntervalSince1970, forKey: Key.appleHealthGlucoseRequestedAt) }
    }

    /// Whether what the user logs is saved to Apple Health. Deleting what was saved switches it off, so
    /// the next sync doesn't put the last 30 days straight back.
    static var savesToAppleHealth: Bool {
        get { !defaults.bool(forKey: Key.appleHealthSavingOff) }
        set { defaults.set(!newValue, forKey: Key.appleHealthSavingOff) }
    }

    /// The zone whose clock decides how long a saved day is and when a weigh-in is dated in Apple Health.
    /// Fixed to the phone's zone the first time it is asked for and kept after that, so a trip abroad never
    /// changes what was already saved. "Delete all my data" clears it, and the next sync fixes it again.
    static func appleHealthHomeTimeZone(current: TimeZone = .current,
                                        in defaults: UserDefaults = AppStore.defaults) -> TimeZone {
        if let identifier = defaults.string(forKey: Key.appleHealthHomeTimeZone),
           let zone = TimeZone(identifier: identifier) { return zone }
        defaults.set(current.identifier, forKey: Key.appleHealthHomeTimeZone)
        return current
    }

    /// Removes every Health setting, for "Delete all my data".
    static func removeAll(from defaults: UserDefaults = AppStore.defaults) {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(Key.prefix) {
            defaults.removeObject(forKey: key)
        }
    }
}
