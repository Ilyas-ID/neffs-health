import Foundation
import UserNotifications

/// Schedules the optional local reminders. Nothing is requested or scheduled until the user switches
/// a reminder on.
enum ReminderScheduler {
    enum Permission { case allowed, denied, undecided }

    static func permission() async -> Permission {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return .allowed
        case .denied: return .denied
        default: return .undecided
        }
    }

    /// Asks the system for permission when it has not been asked yet. Returns whether alerts are allowed.
    static func requestPermissionIfNeeded() async -> Bool {
        switch await permission() {
        case .allowed: return true
        case .denied: return false
        case .undecided:
            return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        }
    }

    /// Replaces every reminder this app has scheduled with the ones in `plan`.
    static func apply(_ plan: ReminderPlan) async {
        let center = UNUserNotificationCenter.current()
        await removeReminders()
        guard plan.anyOn else { return }
        for request in plan.requests {
            let content = UNMutableNotificationContent()
            content.title = request.title
            content.body = request.body
            content.sound = .default
            var parts = DateComponents(hour: request.hour, minute: request.minute)
            parts.weekday = request.weekday
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: true)
            try? await center.add(UNNotificationRequest(identifier: request.id, content: content, trigger: trigger))
        }
    }

    /// Removes every notification this app has scheduled: the daily reminders and any rest alert.
    static func removeAll() async {
        await removeReminders()
        await RestAlert.cancelAll()
    }

    /// Only the daily reminders, so changing them never cancels a rest alert that is counting down.
    private static func removeReminders() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let ours = pending.map(\.identifier).filter { $0.hasPrefix(ReminderPlan.identifierPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: ours)
    }
}
