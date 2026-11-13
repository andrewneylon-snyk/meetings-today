import AppKit
import UserNotifications

/// Shows a Mac notification 2 minutes before each meeting, with a Join button.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private let leadTime: TimeInterval = 120
    private let idPrefix = "meeting-"

    func setup() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let join = UNNotificationAction(identifier: "join", title: "Join", options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "meeting", actions: [join], intentIdentifiers: [])
        ])
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Replaces all scheduled reminders with ones for the meetings still to come.
    @MainActor func schedule(_ meetings: [Meeting]) {
        let center = UNUserNotificationCenter.current()
        let now = Date()
        let items: [(String, String, String)] = meetings
            .filter { !$0.allDay && $0.start.addingTimeInterval(-leadTime) > now }
            .map { ($0.id, $0.title, MeetingStore.destination(for: $0)?.absoluteString ?? "") }
        let starts = Dictionary(uniqueKeysWithValues: meetings.map { ($0.id, $0.start) })
        center.getPendingNotificationRequests { [idPrefix, leadTime] pending in
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(idPrefix) })
            for (id, title, url) in items {
                guard let start = starts[id] else { continue }
                let content = UNMutableNotificationContent()
                content.title = "Starting in 2 minutes"
                content.body = title
                content.sound = .default
                content.categoryIdentifier = "meeting"
                content.userInfo = ["url": url]
                let wait = start.addingTimeInterval(-leadTime).timeIntervalSinceNow
                guard wait > 1 else { continue }
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)
                center.add(UNNotificationRequest(identifier: idPrefix + id, content: content, trigger: trigger))
            }
        }
    }

    // Show the banner even if the app is "active".
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .sound])
    }

    // Join button (or clicking the banner) opens the meeting.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        if let s = response.notification.request.content.userInfo["url"] as? String, let url = URL(string: s) {
            DispatchQueue.main.async { MeetingStore.launch(url) }
        }
        done()
    }
}
