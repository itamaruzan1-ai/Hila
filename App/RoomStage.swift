import SwiftUI

/// The dark room: the ceiling lamp and the TV are its only sources of light
struct RoomStage: View {
    let state: RoomState
    let part: Part
    let lampLink: Link
    let tvLink: Link
    let onLamp: () -> Void
    let onTV: () -> Void

    var body: some View {
        if state.flow {
            TimelineView(.animation(minimumInterval: 1 / 30)) { t in
                let turn = (t.date.timeIntervalSinceReferenceDate * 32).truncatingRemainder(dividingBy: 360)
                room(shifted(state.top, turn), shifted(state.tv, turn))
            }
        } else {
            room(state.top, state.tv)
        }
    }

    private func shifted(_ g: Glow, _ d: Double) -> Glow {
        var g = g
        g.hue = (g.hue + d).truncatingRemainder(dividingBy: 360)
        return g
    }

    private func room(_ top: Glow, _ tv: Glow) -> some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let lampW = min(w * 0.78, h * 1.05), lampH = lampW * 403 / 1200
            let tvW = min(w * 0.56, h * 0.74), tvH = tvW * 627 / 1200
            let lampY = h * 0.27, tvY = h * 0.75
            ZStack {
                // Ring: a pool of colour on the ceiling, falling off into the room
                Ellipse().fill(top.color)
                    .frame(width: lampW * 1.45, height: lampH * 2.5)
                    .blur(radius: 55).opacity(top.strength * 0.55)
                    .position(x: w / 2, y: lampY - lampH * 0.25)
                Ellipse().fill(top.color)
                    .frame(width: lampW * 1.06, height: lampH * 1.3)
                    .blur(radius: 20).opacity(top.strength * 0.95)
                    .position(x: w / 2, y: lampY - lampH * 0.1)

                // Main light: soft cone towards the floor
                Ellipse().fill(state.main.color)
                    .frame(width: lampW * 1.0, height: h * 0.55)
                    .blur(radius: 60).opacity(state.main.strength * 0.24)
                    .position(x: w / 2, y: lampY + h * 0.24)

                // TV: colour washing the wall behind it
                Ellipse().fill(tv.color)
                    .frame(width: tvW * 1.75, height: tvH * 2)
                    .blur(radius: 50).opacity(tv.strength * 0.5)
                    .position(x: w / 2, y: tvY)
                RoundedRectangle(cornerRadius: 20).fill(tv.color)
                    .frame(width: tvW * 1.07, height: tvH * 1.12)
                    .blur(radius: 15).opacity(tv.strength)
                    .position(x: w / 2, y: tvY)

                lamp(top, lampW, lampH)
                    .position(x: w / 2, y: lampY)
                    .onTapGesture(perform: onLamp)
                    .accessibilityLabel("מנורת תקרה")
                    .accessibilityAddTraits(.isButton)

                screen(tv, top, tvW, tvH)
                    .position(x: w / 2, y: tvY)
                    .onTapGesture(perform: onTV)
                    .accessibilityLabel("טלוויזיה")
                    .accessibilityAddTraits(.isButton)

                if lampLink != .ok {
                    badge(lampLink, "המנורה").position(x: w / 2, y: lampY + lampH * 0.5 + 16)
                }
                if tvLink != .ok {
                    badge(tvLink, "הטלוויזיה").position(x: w / 2, y: min(h - 12, tvY + tvH * 0.5 + 18))
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func lamp(_ top: Glow, _ w: CGFloat, _ h: CGFloat) -> some View {
        let off = Art.image("lamp-off").resizable().frame(width: w, height: h)
        let on = Art.image("lamp-on").resizable().frame(width: w, height: h)
        return ZStack {
            // In a dark room the white body only shows what shines on it
            off.brightness(-0.30)
            on.colorMultiply(state.main.color).opacity(state.main.strength)
            LinearGradient(colors: [top.color, top.color.opacity(0.15), .clear], startPoint: .top, endPoint: .center)
                .opacity(top.strength * 0.85)
                .blendMode(.softLight)
                .mask(off)
            LinearGradient(colors: [top.color, .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.3))
                .opacity(top.strength * 0.55)
                .mask(off)
        }
        .frame(width: w, height: h)
        .contentShape(Ellipse())
    }

    private func screen(_ tv: Glow, _ top: Glow, _ w: CGFloat, _ h: CGFloat) -> some View {
        let img = Art.image("tv").resizable().frame(width: w, height: h)
        return img.brightness(-0.12)
            .overlay(
                // The ceiling reflected in the dark glass
                LinearGradient(colors: [top.color.opacity(top.strength * 0.28), .clear],
                               startPoint: .top, endPoint: .center).mask(img)
            )
            .contentShape(Rectangle())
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
    }
}
