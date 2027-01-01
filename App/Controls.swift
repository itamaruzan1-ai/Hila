import SwiftUI

struct Glass: ViewModifier {
    var radius: CGFloat = 28
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.13), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(.white.opacity(0.13), lineWidth: 1)
            )
    }
}

/// Hue around, saturation outwards. Lit from above like the rest of the 3D set.
struct ColorWheel: View {
    let glow: Glow
    let onChange: (Double, Double, Bool) -> Void

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height), r = d / 2
            let a = glow.hue * .pi / 180, k = glow.white == nil ? glow.sat / 100 * (r - 14) : 0
            ZStack {
                Circle().fill(AngularGradient(
                    colors: (0...12).map { Color(hue: Double($0) / 12, saturation: 0.95, brightness: 1) }, center: .center))
                Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: r * 0.9))
                // Depth: shade gathering at the lower edge, a soft light at the upper one
                Circle().fill(RadialGradient(stops: [
                    .init(color: .clear, location: 0.82), .init(color: .black.opacity(0.26), location: 1),
                ], center: UnitPoint(x: 0.5, y: 0.45), startRadius: 0, endRadius: r * 1.1))
                Circle().strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.08)], startPoint: .top, endPoint: .center), lineWidth: 1.5)
                Circle()
                    .fill(glow.color)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                    .frame(width: 30, height: 30)
                    .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                    .position(x: r + cos(a) * k, y: r + sin(a) * k)
            }
            .frame(width: d, height: d)
            .background(Circle().fill(.black.opacity(0.6)).shadow(color: .black.opacity(0.45), radius: 9, y: 6))
            .opacity(glow.on ? 1 : 0.45)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { send($0.location, r, false) }
                .onEnded { send($0.location, r, true) })
        }
        .aspectRatio(1, contentMode: .fit)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityLabel("גלגל צבעים")
    }

    private func send(_ p: CGPoint, _ r: CGFloat, _ end: Bool) {
        let x = p.x - r, y = p.y - r
        var h = atan2(y, x) * 180 / .pi
        if h < 0 { h += 360 }
        onChange(h, min(100, hypot(x, y) / (r - 14) * 100), end)
    }
}

/// An upright slider that behaves like the ones in Control Center: it moves with the finger from
/// wherever it is, its sun grows with the light, and pulling past an end stretches it like rubber.
struct TallSlider: View {
    let value: Double // 0...1
    let color: Color
    let on: Bool
    /// Cool to warm scale with a handle, instead of a filling
    var scale: [Color]?
    /// The filling is pale, so the sun on top of it has to be dark
    var pale = false
    let label: String
    let spoken: String
    let onChange: (Double, Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var start: Double?
    /// How far past the end the slider is stretched, -1 (down) to 1 (up)
    @State private var pull = 0.0
    @State private var bumps = 0

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let filled = on ? max(6, value * h) : 0
            ZStack(alignment: .bottom) {
                if let scale {
                    LinearGradient(colors: scale, startPoint: .top, endPoint: .bottom)
                    Capsule().fill(.white)
                        .frame(height: 8).padding(.horizontal, w * 0.16)
                        .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                        .padding(.bottom, 16 + value * (h - 40))
                } else {
                    Color.white.opacity(0.1)
                    color.frame(height: filled)
                    sun(.white)
                    // The part of the sun that the filling has reached
                    if pale {
                        sun(.black.opacity(0.55))
                            .mask(alignment: .bottom) { Rectangle().frame(height: filled) }
                    }
                }
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: min(w / 2, 33), style: .continuous))
            .opacity(on ? 1 : 0.55)
            // Measured from Apple's own: a little taller and narrower, and the whole bar follows the pull
            .scaleEffect(x: 1 - 0.05 * abs(pull), y: 1 + 0.055 * abs(pull), anchor: pull >= 0 ? .bottom : .top)
            .offset(y: -4 * pull)
            .scaleEffect(start != nil && !calm ? 1.025 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: start != nil)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { drag($0, h, end: false) }
                .onEnded { drag($0, h, end: true) })
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: bumps)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(spoken)
        .accessibilityAdjustableAction { d in
            onChange(min(1, max(0, value + (d == .increment ? 0.1 : -0.1))), true)
        }
    }

    private func sun(_ c: Color) -> some View {
        ZStack(alignment: .bottom) {
            Color.clear
            Sun(level: on ? value + (calm ? 0 : 0.25 * max(0, pull)) : 0, color: c)
                .frame(width: 32, height: 32)
                .padding(.bottom, 13)
        }
    }

    private func drag(_ g: DragGesture.Value, _ h: CGFloat, end: Bool) {
        let from = start ?? value
        if start == nil { start = from }
        let raw = from - g.translation.height / h
        let v = min(1, max(0, raw))
        let over = (raw - v) * h
        // Rubber: gives easily at first, then less and less
        let p = calm ? 0 : over / (abs(over) + 70)
        if pull == 0 && p != 0 { bumps += 1 }
        withAnimation(.interactiveSpring(response: 0.16, dampingFraction: 0.86)) {
            if !end { pull = p }
            onChange(v, end)
        }
        if end {
            start = nil
            withAnimation(.spring(response: 0.38, dampingFraction: 0.5)) { pull = 0 }
        }
    }
}

/// The brightness sun: eight dots that grow into rays as the light gets stronger
struct Sun: View, Animatable {
    var level: Double
    let color: Color
    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    var body: some View {
        Canvas { g, size in
            let k = size.width / 32, l = max(0, level)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let r = (4.9 + 1.5 * min(1, l)) * k
            g.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(color))
            let near = r + 3.2 * k, far = near + 4.2 * l * k
            var rays = Path()
            for i in 0..<8 {
                let a = Double(i) * .pi / 4
                rays.move(to: CGPoint(x: c.x + cos(a) * near, y: c.y + sin(a) * near))
                rays.addLine(to: CGPoint(x: c.x + cos(a) * (far + 0.01), y: c.y + sin(a) * (far + 0.01)))
            }
            g.opacity = 0.75
            g.stroke(rays, with: .color(color), style: StrokeStyle(lineWidth: 2.2 * k, lineCap: .round))
        }
    }
}

struct RoundKey: View {
    let icon: String
    let title: String
    let on: Bool
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 20, weight: .medium))
                    .frame(width: 54, height: 54)
                    .background(Circle().fill(tint.opacity(on ? 0.24 : 0)))
                    .modifier(Glass(radius: 27))
                    .overlay(Circle().strokeBorder(tint.opacity(on ? 0.9 : 0), lineWidth: 1.5))
                Text(title).font(.system(size: 12, design: .rounded)).foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1).fixedSize().contentTransition(.opacity)
            }
            .frame(width: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.25), value: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct Swatch: View {
    let color: Color
    let name: String
    let chosen: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Circle().fill(color).frame(width: 31, height: 31)
                .overlay(Circle().strokeBorder(.white, lineWidth: 2).padding(-4).opacity(chosen ? 1 : 0))
                .frame(maxWidth: .infinity).frame(height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

struct MoodTile: View {
    let mood: Mood
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let s = mood.state
        let glow = s.top.on ? s.top.color : s.tv.on ? s.tv.color : s.main.color
        Button(action: action) {
            VStack(spacing: 5) {
                MoodArt(mood: mood)
                    .frame(width: 50, height: 50)
                    .background(glow.frame(width: 90, height: 90).mask(Pool(w: 90, h: 90)).opacity(selected ? 0.75 : 0.28))
                Text(mood.name)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular, design: .rounded))
                    .foregroundStyle(.white.opacity(selected ? 1 : 0.7))
                    .lineLimit(1)
            }
            .frame(width: 74, height: 86)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(glow.opacity(selected ? 0.14 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(glow.opacity(selected ? 0.85 : 0), lineWidth: 1.5)
                .shadow(color: glow.opacity(selected ? 0.6 : 0), radius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.35), value: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
