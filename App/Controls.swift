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

/// An upright slider like the ones in Control Center: it moves with the finger from wherever it is,
/// so touching it never makes the light leap.
struct TallSlider: View {
    let value: Double // 0...1
    let color: Color
    let on: Bool
    /// Cool to warm scale with a handle, instead of a filling
    var scale: [Color]?
    let icon: String
    let label: String
    let spoken: String
    let onChange: (Double, Bool) -> Void
    @State private var start: Double?

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            ZStack(alignment: .bottom) {
                if let scale {
                    LinearGradient(colors: scale, startPoint: .top, endPoint: .bottom)
                    Capsule().fill(.white)
                        .frame(height: 8).padding(.horizontal, 9)
                        .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                        .padding(.bottom, 14 + value * (h - 36))
                } else {
                    Color.white.opacity(0.1)
                    color.frame(height: on ? max(8, value * h) : 0)
                    Image(systemName: icon).font(.system(size: 20, weight: .medium))
                        .shadow(color: .black.opacity(0.35), radius: 2)
                        .padding(.bottom, 13)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .opacity(on ? 1 : 0.55)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { onChange(moved($0, h), false) }
                .onEnded { onChange(moved($0, h), true); start = nil })
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(spoken)
        .accessibilityAdjustableAction { d in
            onChange(min(1, max(0, value + (d == .increment ? 0.1 : -0.1))), true)
        }
    }

    private func moved(_ g: DragGesture.Value, _ h: CGFloat) -> Double {
        let s = start ?? value
        if start == nil { start = s }
        return min(1, max(0, s - g.translation.height / h))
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
