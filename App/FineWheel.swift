import SwiftUI

/// The wheel over the whole screen, for an exact colour. The point comes to the finger and stays with it.
struct FineWheel: View {
    @ObservedObject var model: RoomModel
    let close: () -> Void

    @State private var spot: CGPoint?
    @GestureState private var down = false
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
        .sensoryFeedback(trigger: glow.sat >= 100) { _, edge in edge && spot != nil ? .impact(weight: .light) : nil }
    }

    private var wheel: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height), r = d / 2, reach = r - 16
            let p = spot ?? WheelFace.place(glow)
            let at = CGPoint(x: r + p.x * reach, y: r + p.y * reach)
            ZStack {
                WheelFace(d: d)
                Knob(color: glow.color, size: 36, lifted: spot != nil)
                    .position(at)
                    // Comes over to the finger instead of appearing there, and is then right under it
                    .animation(.interactiveSpring(response: 0.14, dampingFraction: 0.9), value: at)
            }
            .frame(width: d, height: d)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($down) { _, s, _ in s = true }
                .onChanged { g in move(CGPoint(x: (g.location.x - r) / reach, y: (g.location.y - r) / reach)) }
                // A finger rolls a little as it leaves, so the last place it was held counts
                .onEnded { _ in finish() })
            .onChange(of: down) { _, now in if !now { finish() } }
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityLabel("גלגל צבעים גדול")
    }

    private func move(_ to: CGPoint) {
        let k = max(1, hypot(to.x, to.y)), q = CGPoint(x: to.x / k, y: to.y / k)
        spot = q
        let (h, s) = WheelFace.color(q.x, q.y)
        model.edit(model.part, final: false) { $0.paint(hue: h, sat: s) }
    }

    private func finish() {
        guard spot != nil else { return }
        spot = nil
        model.edit(model.part, final: true) { _ in }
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
