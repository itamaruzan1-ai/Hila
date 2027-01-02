import SwiftUI

extension Color {
    static let ink = Color(red: 0.035, green: 0.035, blue: 0.06)
}

extension Glow {
    /// The light as seen in the room; strength is carried by opacity, not by darkening
    var color: Color {
        white.map(MainLight.tint) ?? Color(hue: hue / 360, saturation: sat / 100 * 0.95, brightness: 1)
    }
    func turned(_ degrees: Double) -> Glow {
        guard degrees != 0 else { return self }
        var g = self
        g.paint(hue: (hue + degrees).truncatingRemainder(dividingBy: 360), sat: sat)
        return g
    }
    var strength: Double { on ? 0.35 + 0.65 * bright / 100 : 0 }
}

extension RoomState {
    /// The two colours at a moment of the party or the wine mood
    func lit(_ turn: Double) -> (top: Glow, tv: Glow) {
        guard isWine else { return (top.turned(turn), tv.turned(turn)) }
        var a = Wine.ring(turn: turn, level: top.bright), b = Wine.tv(turn: turn, level: tv.bright)
        a.on = top.on
        b.on = tv.on
        return (a, b)
    }
}

extension MainLight {
    static let moonColor = Color(red: 1, green: 0.69, blue: 0.36)
    var color: Color { isMoon ? Self.moonColor : Self.tint(kelvin) }
    var strength: Double { !on ? 0 : isMoon ? 0.2 + 0.22 * bright / 100 : 0.3 + 0.7 * bright / 100 }
    static func tint(_ k: Double) -> Color {
        let t = min(1, max(0, (k - 2700) / 3800))
        return Color(red: 1 - 0.17 * t, green: 0.80 + 0.12 * t, blue: 0.55 + 0.45 * t)
    }
}

enum Art {
    static func image(_ name: String) -> Image {
        #if os(iOS)
        return Image(name)
        #else
        let dir = ProcessInfo.processInfo.environment["ART_DIR"] ?? ""
        return Image(nsImage: NSImage(contentsOfFile: "\(dir)/\(name).imageset/\(name).png") ?? NSImage())
        #endif
    }
}

/// A white clay object lit by the two colours of its mood
struct MoodArt: View {
    let mood: Mood
    var body: some View {
        let s = mood.state
        let a = s.top.on ? s.top.color : s.main.color
        let b = s.tv.on ? s.tv.color : a
        if let art = mood.art {
            let img = Art.image(art).resizable().scaledToFit()
            img
                .overlay(
                    LinearGradient(colors: [a.opacity(0.75), .white.opacity(0.1), b.opacity(0.75)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                        .blendMode(.multiply)
                        .mask(img)
                )
                .compositingGroup()
        } else {
            // The user's own moods are a glass bead holding both colours
            Circle()
                .fill(LinearGradient(colors: [a, b], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Circle().fill(RadialGradient(colors: [.white.opacity(0.75), .clear],
                                                      center: UnitPoint(x: 0.35, y: 0.25), startRadius: 0, endRadius: 22)))
                .padding(4)
                .aspectRatio(1, contentMode: .fit)
        }
    }
}
