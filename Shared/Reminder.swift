import Foundation
#if os(iOS)
import UserNotifications
#endif

/// Tells ahead of time that the lights are about to go out by themselves
enum Reminder {
    static let id = "auto-off", keep = "keep", off = "off"
    static let ahead = 10.0 // minutes

    static func ask() {
        #if os(iOS)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        #endif
    }

    /// nil takes the reminder back
    static func set(minutes: Double?) {
        #if os(iOS)
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: [id])
        c.removeDeliveredNotifications(withIdentifiers: [id])
        guard let minutes, minutes > ahead + 1 else { return }
        let n = UNMutableNotificationContent()
        n.title = "האור עוד דולק"
        let h = Int((minutes / 60).rounded())
        let hours = h == 1 ? "שעה" : h == 2 ? "שעתיים" : "\(h) שעות"
        n.body = "לא נגעת בו כמעט \(hours). ייכבה בעוד 10 דקות"
        n.categoryIdentifier = id
        n.sound = .default
        c.add(UNNotificationRequest(identifier: id, content: n,
                                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: (minutes - ahead) * 60, repeats: false)))
        #endif
    }

    #if os(iOS)
    static func register() {
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: id, actions: [
                UNNotificationAction(identifier: keep, title: "להשאיר דולק"),
                UNNotificationAction(identifier: off, title: "לכבות עכשיו"),
            ], intentIdentifiers: []),
        ])
    }
    #endif
}
