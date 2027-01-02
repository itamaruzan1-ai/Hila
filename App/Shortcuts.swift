#if os(iOS)
import AppIntents

struct RoomShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SetMoodIntent(), phrases: [
            "\(.applicationName) \(\.$mood)",
            "מצב \(\.$mood) ב\(.applicationName)",
            "הפעל \(\.$mood) ב\(.applicationName)",
        ], shortTitle: "מצב", systemImageName: "sparkles")
        AppShortcut(intent: SetColorIntent(), phrases: [
            "צבע \(\.$color) ב\(.applicationName)",
            "\(.applicationName) בצבע \(\.$color)",
        ], shortTitle: "צבע", systemImageName: "paintpalette.fill")
        AppShortcut(intent: AllOffIntent(), phrases: [
            "כבה הכול ב\(.applicationName)",
            "כבה את \(.applicationName)",
        ], shortTitle: "כיבוי הכול", systemImageName: "power")
        AppShortcut(intent: SunriseIntent(), phrases: ["זריחה ב\(.applicationName)"],
                    shortTitle: "זריחה", systemImageName: "sunrise.fill")
        AppShortcut(intent: FallAsleepIntent(), phrases: ["טיימר שינה ב\(.applicationName)"],
                    shortTitle: "טיימר שינה", systemImageName: "moon.zzz.fill")
    }
}
#endif
