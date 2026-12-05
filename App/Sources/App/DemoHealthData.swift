#if DEBUG
import Foundation
import SwiftData

/// Health readings for screenshots and development, applied once with `-demoHealth YES`. They are
/// written to the app's database only, never to Apple Health.
///
/// Foundation placeholder: the Health view stream fills this in.
enum DemoHealthData {
    static func applyLaunchArguments(to context: ModelContext) {}

    /// Apple Health values to show in memory alongside the readings.
    static func appleHealth() -> AppleHealthDemo {
        AppleHealthDemo(stepsToday: nil, daily: [:], latest: [:], lastNight: nil, glucose: [], bloodPressure: [])
    }
}
#endif
