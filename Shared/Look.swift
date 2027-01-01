import SwiftUI

extension Color {
    static let ink = Color(red: 0.035, green: 0.035, blue: 0.06)
}

extension Glow {
    /// The light as seen in the room; strength is carried by opacity, not by darkening
    var color: Color { Color(hue: hue / 360, saturation: sat / 100 * 0.95, brightness: 1) }
    var strength: Double { on ? 0.35 + 0.65 * bright / 100 : 0 }
    /// Blue and purple need white text on them
    var needsLightText: Bool {
        func ch(_ n: Double) -> Double {
            let k = (n + hue / 60).truncatingRemainder(dividingBy: 6)
            return 1 - sat / 100 * 0.95 * max(0, min(k, 4 - k, 1))
        }
        return 0.299 * ch(5) + 0.587 * ch(3) + 0.114 * ch(1) < 0.45
    }
}

extension MainLight {
    var color: Color { Self.tint(kelvin) }
    var strength: Double { on ? 0.3 + 0.7 * bright / 100 : 0 }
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
