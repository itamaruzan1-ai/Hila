import SwiftUI

/// The controls of the wine mood: how strong, and when to stop. The rest happens by itself.
struct WineCard: View {
    @ObservedObject var model: RoomModel
    let calm: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 36, style: .continuous)
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("יין").font(.system(size: 19, weight: .bold, design: .rounded))
                Text("\(Int(bright.rounded()))%").font(.system(size: 15, design: .rounded)).monospacedDigit().foregroundStyle(.white.opacity(0.6))
                Spacer()
                Button { model.endParty() } label: {
                    Text("סיום").font(.system(size: 14, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 18).frame(height: 36)
                        .modifier(Glass(radius: 18)).contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("מחזיר את החדר למה שהיה קודם")
            }
            .frame(height: 38)
            TimelineView(.animation(minimumInterval: 1 / 20)) { t in
                let turn = model.turn(t.date), c = model.state.lit(turn)
                // 0...1 with the breath of the ring
                let air = calm ? 0.5 : min(1, max(0, (c.top.bright / max(1, model.state.top.bright) - 0.75) * 2))
                VStack(spacing: 10) {
                    HStack(spacing: 0) {
                        glass(c.top.color, c.tv.color, air).frame(maxWidth: .infinity)
                        TallSlider(value: bright / 100, color: c.top.color, on: true,
                                   label: "בהירות כל החדר", spoken: "\(Int(bright.rounded()))%") { v, end in
                            model.partyBright(max(1, v * 100), final: end)
                        }
                        .frame(width: 66)
                    }
                    .frame(height: 164)
                    course(turn).frame(height: 40)
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background {
            TimelineView(.animation(minimumInterval: 1 / 20)) { t in
                let c = model.state.lit(model.turn(t.date)), a = c.top.color, b = c.tv.color
                ZStack {
                    shape.fill(.white.opacity(0.03))
                    a.opacity(0.24).mask(LinearGradient(colors: [.white, .clear], startPoint: .topTrailing, endPoint: .bottomLeading))
                    b.opacity(0.16).mask(LinearGradient(colors: [.clear, .white], startPoint: .topTrailing, endPoint: .bottomLeading))
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(a.opacity(0.25), lineWidth: 1))
            }
        }
    }

    private var bright: Double { model.state.top.on ? model.state.top.bright : model.state.tv.bright / 1.5 }

    private func glass(_ a: Color, _ b: Color, _ air: Double) -> some View {
        let img = Art.image("wine").resizable().scaledToFit()
        return img
            .overlay(LinearGradient(colors: [a.opacity(0.85), a.opacity(0.35), b.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                .blendMode(.multiply).mask(img))
            .compositingGroup()
            .frame(width: 150, height: 150)
            .background(a.opacity(0.35 + 0.3 * air).frame(width: 240, height: 240).mask(Pool(w: 240, h: 240)).scaleEffect(0.92 + 0.12 * air))
            .accessibilityHidden(true)
    }

    /// The round of colours, and where in it the ceiling is now
    private func course(_ turn: Double) -> some View {
        let n = Wine.ceiling.count
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                LinearGradient(colors: (0...n).map { Wine.ring($0, level: 50).color }, startPoint: .leading, endPoint: .trailing)
                    .frame(height: 8).clipShape(Capsule()).opacity(0.85)
                Circle().fill(Wine.ring(turn: turn, level: 50).color)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
                    .frame(width: 22, height: 22)
                    .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                    .offset(x: (geo.size.width - 22) * turn / 360)
            }
            .frame(maxHeight: .infinity)
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(.horizontal, 6)
        .accessibilityHidden(true)
    }
}
