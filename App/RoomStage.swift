import SwiftUI

/// The dark room: the ceiling lamp and the TV are its only sources of light.
/// Tap one to control it, double tap to switch it on or off.
struct RoomStage: View {
    let state: RoomState
    let part: Part
    let accent: Color
    let lampLink: Link
    let tvLink: Link
    let onSelect: (_ lamp: Bool) -> Void
    let onToggle: () -> Void

    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var lastTap: (lamp: Bool, at: Date)?

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !state.flow)) { t in
            let turn = state.flow ? (t.date.timeIntervalSinceReferenceDate * 32).truncatingRemainder(dividingBy: 360) : 0
            room(shifted(state.top, turn), shifted(state.tv, turn))
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func shifted(_ g: Glow, _ d: Double) -> Glow {
        guard d != 0 else { return g }
        var g = g
        g.paint(hue: (g.hue + d).truncatingRemainder(dividingBy: 360), sat: g.sat)
        return g
    }

    /// The first tap selects at once; a second quick one on the same object switches it
    private func tap(lamp: Bool) {
        if let l = lastTap, l.lamp == lamp, Date().timeIntervalSince(l.at) < 0.35 {
            lastTap = nil
            onToggle()
        } else {
            lastTap = (lamp, Date())
            onSelect(lamp)
        }
    }

    private func room(_ top: Glow, _ tv: Glow) -> some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let lampW = min(w * 0.76, h * 0.94), lampH = lampW * 403 / 1200
            let tvW = min(w * 0.55, h * 0.68), tvH = tvW * 627 / 1200
            let lampY = h * 0.235, tvY = h * 0.755
            let main = state.main
            ZStack {
                // Ring: colour spreading over the ceiling
                Spill(color: top.color, level: top.strength, calm: calm) {
                    Pool(w: lampW * 2.1, h: lampH * 4.8).opacity(0.55)
                    Pool(w: lampW * 1.45, h: lampH * 2.2).opacity(0.9).offset(y: lampH * 0.1)
                }
                .position(x: w / 2, y: lampY - lampH * 0.2)

                // Main light: a cone towards the floor and a bright haze around the lamp
                Spill(color: main.color, level: main.strength, calm: calm) {
                    Pool(w: lampW * 1.5, h: h * 1.1).opacity(0.3)
                }
                .position(x: w / 2, y: lampY + h * 0.27)
                Spill(color: Color(red: 1, green: 0.96, blue: 0.89), level: main.strength * main.strength, calm: calm) {
                    Pool(w: lampW * 1.14, h: lampH * 1.55).opacity(0.6)
                }
                .position(x: w / 2, y: lampY + lampH * 0.14)

                // TV: three pools, so that the wall has no edge where the light ends
                Spill(color: tv.color, level: tv.strength, calm: calm) {
                    Pool(w: tvW * 2.7, h: tvH * 3.3, falloff: 1.8).opacity(0.38)
                    Pool(w: tvW * 1.95, h: tvH * 2.35, falloff: 1.7).opacity(0.5)
                    Pool(w: tvW * 1.5, h: tvH * 1.75, falloff: 1.3).opacity(0.5)
                }
                .position(x: w / 2, y: tvY)

                lamp(top, lampW, lampH)
                    .modifier(Chosen(on: part != .tv, color: accent, calm: calm))
                    .position(x: w / 2, y: lampY)
                    .onTapGesture { tap(lamp: true) }
                    .accessibilityElement()
                    .accessibilityLabel("תאורת תקרה")
                    .accessibilityAddTraits(part != .tv ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction(named: "הדלקה או כיבוי") { onSelect(true); onToggle() }

                screen(top, tvW, tvH)
                    .modifier(Chosen(on: part == .tv, color: accent, calm: calm))
                    .position(x: w / 2, y: tvY)
                    .onTapGesture { tap(lamp: false) }
                    .accessibilityElement()
                    .accessibilityLabel("טלוויזיה")
                    .accessibilityAddTraits(part == .tv ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction(named: "הדלקה או כיבוי") { onSelect(false); onToggle() }

                if lampLink != .ok {
                    badge(lampLink, "המנורה").position(x: w / 2, y: lampY + lampH * 0.5 + 20)
                }
                if tvLink != .ok {
                    badge(tvLink, "הטלוויזיה").position(x: w / 2, y: tvY)
                }
            }
        }
    }

    private func lamp(_ top: Glow, _ w: CGFloat, _ h: CGFloat) -> some View {
        let off = Art.image("lamp-off").resizable().frame(width: w, height: h)
        let m = state.main
        return ZStack {
            off.saturation(0.5).brightness(-0.07)
            Art.image("lamp-on").resizable().frame(width: w, height: h)
                .colorMultiply(m.color).opacity(m.strength)
            // The lit panel: almost white in the middle, warming towards the rim
            ZStack {
                Ellipse().fill(m.color)
                Ellipse().fill(RadialGradient(stops: [
                    .init(color: .white, location: 0), .init(color: .white.opacity(0.95), location: 0.5),
                    .init(color: .white.opacity(0.55), location: 0.8), .init(color: .white.opacity(0), location: 1),
                ], center: .center, startRadius: 0, endRadius: w * 0.478))
            }
            .frame(width: w * 0.956, height: h * 0.78)
            .position(x: w / 2, y: h * 0.585)
            .opacity(min(1, m.strength * 1.15))
            top.color
                .mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.32)))
                .mask(off)
                .opacity(top.strength * 0.7)
        }
        .frame(width: w, height: h)
        .contentShape(Rectangle().inset(by: -14))
    }

    private func screen(_ top: Glow, _ w: CGFloat, _ h: CGFloat) -> some View {
        let img = Art.image("tv").resizable().frame(width: w, height: h)
        return img
            .overlay(
                // The ceiling reflected in the dark glass
                top.color.mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .center))
                    .mask(img).opacity(top.strength * 0.2)
            )
            .contentShape(Rectangle().inset(by: -10))
    }

    private func badge(_ l: Link, _ what: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(l == .searching ? Color.yellow : Color(red: 1, green: 0.4, blue: 0.35)).frame(width: 6, height: 6)
            Text(l == .searching ? "מחפש את \(what)" : "אין חיבור ל\(what.dropFirst())")
        }
        .font(.system(size: 12, weight: .medium, design: .rounded))
        .foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Capsule().fill(.black.opacity(0.55)))
        .environment(\.layoutDirection, .rightToLeft)
        .allowsHitTesting(false)
    }
}

/// The object being controlled: a thin line of its own light along the edge, and 3% larger
private struct Chosen: ViewModifier {
    let on: Bool
    let color: Color
    let calm: Bool
    func body(content: Content) -> some View {
        content
            .compositingGroup()
            .shadow(color: .white.opacity(on ? 0.9 : 0), radius: 0.6)
            .shadow(color: color.opacity(on ? 1 : 0), radius: 1)
            .shadow(color: color.opacity(on ? 0.75 : 0), radius: 7)
            .scaleEffect(on && !calm ? 1.03 : 1)
    }
}

/// Light that opens out from its source when switched on, and gathers back when switched off.
/// The colour is one flat layer behind a fixed mask, so that it can fade from any colour to any other.
private struct Spill<Shape: View>: View {
    let color: Color
    let level: Double
    let calm: Bool
    @ViewBuilder let shape: () -> Shape

    var body: some View {
        let lit = level > 0
        ZStack(content: shape)
            .hidden()
            .overlay(color.mask(ZStack(content: shape)))
            .opacity(level)
            .scaleEffect(lit || calm ? 1 : 0.5)
            .animation(.easeInOut(duration: lit ? 0.6 : 0.8), value: lit)
            .allowsHitTesting(false)
    }
}

struct Pool: View {
    let w: CGFloat, h: CGFloat
    var falloff = 2.4
    var body: some View {
        EllipticalGradient(stops: (0...12).map { i in
            let t = Double(i) / 12
            return .init(color: .white.opacity(pow(cos(t * .pi / 2), falloff)), location: t)
        }, center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
        .frame(width: w, height: h)
        .allowsHitTesting(false)
    }
}
