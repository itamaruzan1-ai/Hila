import AppIntents
import SwiftUI
import WidgetKit

struct RoomEntry: TimelineEntry {
    var date = Date()
    var state: RoomState
    var mood: String?
    var moods: [Mood]
    var paints = Paint.original
    static var now: RoomEntry {
        let s = RoomStore.shared
        return RoomEntry(state: s.state, mood: s.currentMood, moods: s.moods, paints: s.paints)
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
        // Eight places; whatever the moods leave free goes to switching off
        let moods = entry.moods.prefix(8)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 4), spacing: 7) {
            ForEach(moods) { m in
                Button(intent: ToggleMoodIntent(m)) { tile(m.name, entry.mood == m.id) { MoodArt(mood: m) } }.buttonStyle(.plain)
            }
            if moods.count < 8 {
                Button(intent: AllOffIntent()) {
                    tile("כיבוי", false) { Image(systemName: "power").font(.system(size: 19, weight: .semibold)) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("כיבוי הכול")
            }
        }
        .foregroundStyle(.white)
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func tile<V: View>(_ name: String, _ on: Bool, @ViewBuilder _ art: () -> V) -> some View {
        VStack(spacing: 1) {
            art().frame(width: 34, height: 34)
            Text(name).font(.system(size: 12, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity).frame(height: 58)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(on ? 0.22 : 0.08)))
    }
}

/// The colour that is lit fills the widget from above, like the ring on the ceiling
struct PaintGlow: View {
    let glow: Glow
    var body: some View {
        ZStack {
            Color.ink
            LinearGradient(colors: [.white.opacity(0.07), .clear], startPoint: .top, endPoint: .bottom)
            EllipticalGradient(colors: [glow.color.opacity(0.62), glow.color.opacity(0.2), .clear],
                               center: .top, startRadiusFraction: 0, endRadiusFraction: 1.05)
                .opacity(glow.on ? 0.55 + 0.45 * glow.bright / 100 : 0)
        }
    }
}

/// A small lit bead: bright from above, deeper below, with its own light around it
struct Bead: View {
    let color: Color
    let chosen: Bool
    var body: some View {
        ZStack {
            Circle().fill(color)
            Circle().fill(LinearGradient(stops: [
                .init(color: .white.opacity(0.38), location: 0), .init(color: .clear, location: 0.45),
                .init(color: .black.opacity(0.24), location: 1),
            ], startPoint: .top, endPoint: .bottom))
            Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .frame(width: 33, height: 33)
        .shadow(color: color.opacity(chosen ? 0.85 : 0.35), radius: chosen ? 7 : 4, y: 1)
        .overlay(Circle().strokeBorder(.white, lineWidth: 2).padding(-4.5).opacity(chosen ? 1 : 0))
        .frame(width: 42, height: 42)
        .contentShape(Circle())
    }
}

struct ColorsView: View {
    let entry: RoomEntry
    var body: some View {
        let lit = entry.state.top.on ? entry.state.top : entry.state.tv
        let active = entry.state.flow ? nil : entry.paints.firstIndex { $0.matches(lit) }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 4) {
            ForEach(Array(entry.paints.prefix(8).enumerated()), id: \.offset) { i, p in
                Button(intent: SetPaintIntent(i)) { Bead(color: p.glow.color, chosen: i == active) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("צבע \(i + 1)")
            }
            Button(intent: AllOffIntent()) {
                Image(systemName: "power").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(.white.opacity(0.16)))
                    .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                    .frame(width: 42, height: 42)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("כיבוי הכול")
        }
        .environment(\.layoutDirection, .rightToLeft)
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
            ColorsView(entry: e).containerBackground(for: .widget) { PaintGlow(glow: e.state.top.on ? e.state.top : e.state.tv) }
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
