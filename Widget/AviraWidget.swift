import AppIntents
import SwiftUI
import WidgetKit

struct RoomEntry: TimelineEntry {
    var date = Date()
    var state: RoomState
    var mood: String?
    var moods: [Mood]
    static var now: RoomEntry {
        let s = RoomStore.shared
        return RoomEntry(state: s.state, mood: s.currentMood, moods: s.moods)
    }
}

struct RoomProvider: TimelineProvider {
    func placeholder(in: Context) -> RoomEntry { RoomEntry(state: RoomState(), mood: "movie", moods: Mood.builtIn) }
    func getSnapshot(in: Context, completion: @escaping (RoomEntry) -> Void) { completion(.now) }
    func getTimeline(in: Context, completion: @escaping (Timeline<RoomEntry>) -> Void) {
        completion(Timeline(entries: [.now], policy: .never))
    }
}

/// Dark wall with the room's two colours shining on it
struct WidgetGlow: View {
    let state: RoomState
    var body: some View {
        ZStack {
            Color.ink
            RadialGradient(colors: [state.top.color.opacity(state.top.strength * 0.55), .clear], center: .top, startRadius: 0, endRadius: 170)
            RadialGradient(colors: [state.tv.color.opacity(state.tv.strength * 0.4), .clear], center: .bottom, startRadius: 0, endRadius: 150)
        }
    }
}

struct MoodsView: View {
    let entry: RoomEntry
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(entry.moods.prefix(6)) { m in
                Button(intent: SetMoodIntent(m)) {
                    HStack(spacing: 6) {
                        MoodArt(mood: m).frame(width: 34, height: 34)
                        Text(m.name).font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(entry.mood == m.id ? 0.22 : 0.08)))
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(.white)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

struct ColorsView: View {
    private let colors: [NamedColor] = [.red, .orange, .green, .turquoise, .blue, .purple, .pink, .white]
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 8) {
            ForEach(colors, id: \.self) { c in
                Button(intent: SetColorIntent(c)) {
                    Circle().fill(Color(hue: c.hueSat.0 / 360, saturation: c.hueSat.1 / 100 * 0.95, brightness: 1)).frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
            }
            Button(intent: AllOffIntent()) {
                Image(systemName: "power").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 36, height: 36).background(Circle().fill(.white.opacity(0.15)))
            }
            .buttonStyle(.plain)
        }
    }
}

struct MoodsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "moods", provider: RoomProvider()) { e in
            MoodsView(entry: e).containerBackground(for: .widget) { WidgetGlow(state: e.state) }
        }
        .configurationDisplayName("מצבים")
        .description("כל המצבים של החדר בלחיצה אחת")
        .supportedFamilies([.systemMedium])
    }
}

struct ColorsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "colors", provider: RoomProvider()) { e in
            ColorsView().containerBackground(for: .widget) { WidgetGlow(state: e.state) }
        }
        .configurationDisplayName("צבעים")
        .description("צבע אחד לתקרה ולטלוויזיה")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - Control Center, Lock Screen and Action button

struct PickMoodIntent: ControlConfigurationIntent {
    static var title: LocalizedStringResource = "בחירת מצב"
    @Parameter(title: "מצב") var mood: MoodEntity?
}

struct MoodControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "moodControl", intent: PickMoodIntent.self) { c in
            let all = RoomStore.shared.moods
            let m = all.first { $0.id == c.mood?.id } ?? all[0]
            ControlWidgetButton(action: SetMoodIntent(m)) {
                Label(m.name, systemImage: m.symbol)
            }
        }
        .displayName("מצב")
        .description("מעביר את כל החדר למצב שבחרת")
        .promptsForUserConfiguration()
    }
}

struct TopControl: ControlWidget {
    struct Provider: ControlValueProvider {
        var previewValue: Bool { true }
        func currentValue() async throws -> Bool { RoomStore.shared.state.top.on }
    }
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "topControl", provider: Provider()) { on in
            ControlWidgetToggle("צבע עליון", isOn: on, action: ToggleTopIntent()) { on in
                Label(on ? "דולק" : "כבוי", systemImage: on ? "light.recessed.3.fill" : "light.recessed.3")
            }
            .tint(.purple)
        }
        .displayName("צבע עליון")
        .description("מדליק ומכבה את הצבע שמעל מנורת התקרה")
    }
}

@main
struct AviraWidgets: WidgetBundle {
    var body: some Widget {
        MoodsWidget()
        ColorsWidget()
        MoodControl()
        TopControl()
    }
}
