import SwiftUI

/// The wheel over the whole screen, for an exact colour. The point moves along with the finger from
/// where it is, and the slower the finger the smaller its steps. A tap takes it straight to a place.
struct FineWheel: View {
    @ObservedObject var model: RoomModel
    let close: () -> Void

    @State private var spot: CGPoint?
    @State private var last: DragGesture.Value?
    @State private var saving = false
    @State private var saved = 0

    private var glow: Glow { model.glow(model.part) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                key("ביטול") { model.cancelFine(); close() }
                Spacer()
                key("סיום", strong: true, close)
            }
            .overlay { Text(model.linked ? "תקרה וטלוויזיה" : model.part == .tv ? "טלוויזיה" : "צבע התקרה")
                .font(.system(size: 17, weight: .bold, design: .rounded)) }
            .padding(.horizontal, 20).padding(.top, 8)
            Spacer(minLength: 20)
            wheel.padding(.horizontal, 20).zIndex(1)
            Spacer(minLength: 20)
            VStack(spacing: 22) {
                HStack(spacing: 14) {
                    Image(systemName: "sun.min.fill").foregroundStyle(.white.opacity(0.6))
                    Slider(value: Binding(get: { glow.bright }, set: { b in model.edit(model.part, final: false) { $0.bright = b } }), in: 1...100) { down in
                        if !down { model.edit(model.part, final: true) { _ in } }
                    }
                    .tint(glow.color)
                    .accessibilityLabel("בהירות")
                    Image(systemName: "sun.max.fill").foregroundStyle(.white.opacity(0.6))
                    Text("\(Int(glow.bright.rounded()))%").font(.system(size: 15, design: .rounded)).monospacedDigit()
                        .frame(width: 46, alignment: .trailing)
                }
                ZStack {
                    if saving { shelf.transition(.opacity) } else {
                        key("שמירה לשורה") { withAnimation(.easeInOut(duration: 0.25)) { saving = true } }.transition(.opacity)
                    }
                }
                .frame(height: 70)
            }
            .padding(.horizontal, 24).padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                Color.ink
                glow.color.mask(EllipticalGradient(colors: [.white, .clear], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.75))
                    .opacity(0.2)
            }
            .ignoresSafeArea()
        }
        .sensoryFeedback(.success, trigger: saved)
    }

    private var wheel: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height), r = d / 2, reach = r - 16
            let p = spot ?? WheelFace.place(glow)
            let at = CGPoint(x: r + p.x * reach, y: r + p.y * reach)
            ZStack {
                WheelFace(d: d)
                Circle().fill(glow.color)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                    .frame(width: 34, height: 34)
                    .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                    .position(at)
                // The finger hides the point, so the colour is shown above it
                Circle().fill(glow.color)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 4))
                    .frame(width: 76, height: 76)
                    .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
                    .scaleEffect(last == nil ? 0.3 : 1, anchor: .bottom)
                    .opacity(last == nil ? 0 : 1)
                    .position(x: last?.location.x ?? at.x, y: (last?.location.y ?? at.y) - 88)
                    .animation(.spring(response: 0.28, dampingFraction: 0.75), value: last == nil)
                    .allowsHitTesting(false)
            }
            .frame(width: d, height: d)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    let before = last
                    last = g
                    guard let before, hypot(g.translation.width, g.translation.height) > 4 else { return }
                    let speed = hypot(g.velocity.width, g.velocity.height)
                    let gain = min(1, max(0.2, speed / 320))
                    move(CGPoint(x: p.x + (g.location.x - before.location.x) / reach * gain,
                                 y: p.y + (g.location.y - before.location.y) / reach * gain), final: false)
                }
                .onEnded { g in
                    let tap = hypot(g.translation.width, g.translation.height) <= 4
                    let to = tap ? CGPoint(x: (g.location.x - r) / reach, y: (g.location.y - r) / reach) : p
                    last = nil
                    if tap { withAnimation(.light) { move(to, final: true) } } else { move(to, final: true) }
                    spot = nil
                })
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityLabel("גלגל צבעים גדול")
    }

    private func move(_ to: CGPoint, final: Bool) {
        let k = max(1, hypot(to.x, to.y)), q = CGPoint(x: to.x / k, y: to.y / k)
        spot = q
        let (h, s) = WheelFace.color(q.x, q.y)
        model.edit(model.part, final: final) { $0.paint(hue: h, sat: s) }
    }

    private var shelf: some View {
        VStack(spacing: 6) {
            Text("במקום איזה צבע לשמור?").font(.system(size: 14, design: .rounded)).foregroundStyle(.white.opacity(0.75))
            HStack(spacing: 0) {
                ForEach(Array(model.paints.enumerated()), id: \.offset) { i, c in
                    Swatch(color: c.glow.color, name: "צבע \(i + 1)", chosen: c.matches(glow)) {
                        withAnimation(.easeInOut(duration: 0.3)) { model.keepPaint(at: i) }
                        saved += 1
                        Task {
                            try? await Task.sleep(nanoseconds: 700_000_000)
                            withAnimation(.easeInOut(duration: 0.25)) { saving = false }
                        }
                    }
                }
            }
        }
    }

    private func key(_ title: String, strong: Bool = false, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            Text(title).font(.system(size: 15, weight: .semibold, design: .rounded))
                .padding(.horizontal, 20).frame(height: 40)
                .background(Capsule().fill(.white.opacity(strong ? 0.14 : 0)))
                .modifier(Glass(radius: 20)).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
