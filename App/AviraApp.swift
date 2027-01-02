import SwiftUI
import UserNotifications

/// Receives the two buttons of the reminder, also when the app isn't open
final class Delegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Reminder.register()
        return true
    }

    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        switch r.actionIdentifier {
        case Reminder.keep: await RoomControl.keepOn()
        case Reminder.off: await RoomControl.allOff()
        default: break
        }
    }

    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

@main
struct AviraApp: App {
    @UIApplicationDelegateAdaptor private var delegate: Delegate
    @StateObject private var model = RoomModel()
    @Environment(\.scenePhase) private var phase

    init() { RoomShortcuts.updateAppShortcutParameters() }

    var body: some Scene {
        WindowGroup {
            RoomView(model: model)
                .preferredColorScheme(.dark)
                .onChange(of: phase, initial: true) { _, p in
                    if p == .active { model.activate() }
                    if p == .background { model.deactivate() }
                }
        }
    }
}
