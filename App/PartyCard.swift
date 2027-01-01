import SwiftUI

/// Takes the place of the controls during a party: the colours change by themselves,
/// so what is left to choose is how fast, how bright and when to stop.
struct PartyCard: View {
    @ObservedObject var model: RoomModel
    let calm: Bool

    private var tempo: Tempo { model.state.tempo ?? .beat }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 36, style: .continuous)
        VStack(spacing: 10) {
            HStack {
                Text("מסיבה").font(.system(size: 19, weight: .bold, design: .rounded))
                Spacer()
                Button { model.endParty() } label: {
                    Text("סיום").font(.system(size: 14, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 18).frame(height: 36)
                        .modifier(Glass(radius: 18)).contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("מחזיר את החדר למה שהיה לפני המסיבה")
            }
            .frame(height: 38)

            HStack(spacing: 0) {
                ball.frame(maxWidth: .infinity)
                TallSlider(value: bright / 100, color: .white.opacity(0.85), on: true, icon: "sun.max.fill",
                           label: "בהירות כל החדר", spoken: "\(Int(bright.rounded()))%") { v, end in
                    model.partyBright(max(1, v * 100), final: end)
                }
                .frame(width: 66)
            }
            .frame(height: 118)

            HStack(spacing: 8) {
                ForEach(Tempo.allCases, id: \.self, content: tile)
            }
            .frame(height: 86)
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background {
            TimelineView(.animation(minimumInterval: 1 / 30)) { t in
                let d = model.turn(t.date)
                let a = model.state.top.turned(d).color, b = model.state.tv.turned(d).color
                ZStack {
                    shape.fill(.white.opacity(0.035))
                    a.opacity(0.2).mask(LinearGradient(colors: [.white, .clear], startPoint: .topTrailing, endPoint: .bottomLeading))
                    b.opacity(0.2).mask(LinearGradient(colors: [.clear, .white], startPoint: .topTrailing, endPoint: .bottomLeading))
                    Sparks(angle: calm ? 0.6 : angle(t.date), colors: [a, .white, b])
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(a.opacity(0.25), lineWidth: 1))
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: tempo)
    }

    private var bright: Double { model.state.top.on ? model.state.top.bright : model.state.tv.bright }

    /// The ball turns slowly at every tempo, as they do
    private func angle(_ d: Date) -> Double { d.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600) * 0.35 }

    private var ball: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { t in
            let d = model.turn(t.date)
            let a = model.state.top.turned(d).color, b = model.state.tv.turned(d).color
            let img = Art.image("party").resizable().scaledToFit()
            img
                .overlay(
                    LinearGradient(colors: [a.opacity(0.7), .white.opacity(0.1), b.opacity(0.7)], startPoint: .topTrailing, endPoint: .bottomLeading)
                        .blendMode(.multiply).mask(img)
                )
                .compositingGroup()
                .frame(width: 118, height: 118)
                .background(a.opacity(0.55).frame(width: 210, height: 210).mask(Pool(w: 210, h: 210)))
        }
        .accessibilityHidden(true)
    }

    private func tile(_ t: Tempo) -> some View {
        let on = t == tempo
        return Button { model.setTempo(t) } label: {
            VStack(spacing: 4) {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !on || calm)) { c in
                    let s = on && !calm ? c.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600) : 0
                    Art.image(t.rawValue).resizable().scaledToFit().frame(width: 48, height: 48)
                        .scaleEffect(t == .beat ? 1 + 0.09 * beat(s) : 1)
                        .rotationEffect(.degrees(t == .slow ? 7 * sin(s * 1.1) : t == .wild ? 5 * sin(s * 9) : 0))
                }
                Text(t.title).font(.system(size: 13, weight: on ? .semibold : .regular, design: .rounded))
                    .foregroundStyle(.white.opacity(on ? 1 : 0.7))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(on ? 1 : 0.75)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(on ? 0.16 : 0.05)))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(on ? 0.85 : 0), lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.25), value: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// A quick push and a slow return, twice in the time the lamp takes for one colour
    private func beat(_ s: Double) -> Double {
        let phase = (s / 0.75).truncatingRemainder(dividingBy: 1)
        return exp(-5 * phase)
    }
}

/// Spots of light thrown by the ball, travelling around the card as it turns
struct Sparks: View {
    let angle: Double
    let colors: [Color]

    var body: some View {
        Canvas { g, size in
            for i in 0..<34 {
                let seed = Double(i)
                let around = angle + seed * 2.39996
                let front = cos(around)
                guard front > 0 else { continue }
                let height = (seed * 0.618034).truncatingRemainder(dividingBy: 1)
                let x = size.width * (0.5 + 0.56 * sin(around))
                let y = size.height * (0.04 + 0.92 * height)
                let r = 2.5 + 3.5 * (seed * 0.37).truncatingRemainder(dividingBy: 1)
                // Spots stretch towards the edges, where the light arrives at a slant
                let w = r * (1 + 0.9 * (1 - front))
                let c = colors[i % colors.count]
                let box = CGRect(x: x - w, y: y - r, width: w * 2, height: r * 2)
                g.fill(Path(ellipseIn: box.insetBy(dx: -w * 0.9, dy: -r * 0.9)), with: .color(c.opacity(0.10 * front)))
                g.fill(Path(ellipseIn: box), with: .color(c.opacity(0.42 * front)))
            }
        }
        .allowsHitTesting(false)
    }
}
