import Foundation
import UserNotifications

/// Rings when a rest period ends while Neffs Health is in the background, the phone is locked or the
/// logger is closed. When the logger is on screen, its own bar and haptic are the cue.
///
/// Permission is asked for the first time a rest timer starts, which is the moment the reason is
/// obvious, and never at launch. When it is denied the alert simply does not exist: the in-app bar
/// and haptic still work.
enum RestAlert {
    /// Must not start with `ReminderPlan.identifierPrefix`: rescheduling the daily reminders removes
    /// everything under that prefix.
    nonisolated static let prefix = "health.neffs.rest."
    /// The workout whose logger is visible, so the system does not show a banner over its own rest bar.
    static var onScreenWorkoutID: UUID?
    private static var pending: [UUID: Task<Void, Never>] = [:]

    /// Makes the app the notification centre's delegate so a rest alert can show while the app is open
    /// but the logger is not (for example after closing it to log a meal).
    static func install() {
        UNUserNotificationCenter.current().delegate = Presenter.shared
    }

    /// Replaces the alert for `workoutID` with one at `deadline`, or removes it when `deadline` is nil.
    static func schedule(at deadline: Date?, workoutID: UUID) {
        let id = prefix + workoutID.uuidString
        pending[workoutID]?.cancel()
        pending[workoutID] = nil
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
        guard let deadline else { return }
        pending[workoutID] = Task {
            // Re-check afterwards: a Skip or a new set while the system prompt is open cancels this task.
            guard await ReminderScheduler.requestPermissionIfNeeded(), !Task.isCancelled else { return }
            let seconds = deadline.timeIntervalSinceNow
            guard seconds >= 1 else { return }
            let content = UNMutableNotificationContent()
            content.title = "Rest over"
            content.body = "Time for your next set."
            content.sound = .default
            content.interruptionLevel = .timeSensitive
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }

    static func cancel(workoutID: UUID) { schedule(at: nil, workoutID: workoutID) }

    /// Removes every rest alert, pending or already delivered.
    static func cancelAll() async {
        pending.values.forEach { $0.cancel() }
        pending = [:]
        let center = UNUserNotificationCenter.current()
        let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        let delivered = await center.deliveredNotifications().map(\.request.identifier).filter { $0.hasPrefix(prefix) }
        center.removeDeliveredNotifications(withIdentifiers: delivered)
    }

    private final class Presenter: NSObject, UNUserNotificationCenterDelegate {
        static let shared = Presenter()

        nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
            let id = notification.request.identifier
            // Daily reminders keep their usual behaviour of not showing over the open app.
            guard id.hasPrefix(RestAlert.prefix) else { return [] }
            let onScreen = await MainActor.run { RestAlert.onScreenWorkoutID.map { RestAlert.prefix + $0.uuidString } }
            return id == onScreen ? [] : [.banner, .sound, .list]
        }
    }
}
