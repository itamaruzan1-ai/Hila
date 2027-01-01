import SwiftUI

struct Glass: ViewModifier {
    var radius: CGFloat = 28
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.11), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            )
    }
}

/// Hue around, saturation outwards
struct ColorWheel: View {
    let hue: Double
    let sat: Double
    let dim: Bool
    let onChange: (Double, Double, Bool) -> Void

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height), r = d / 2
            let a = hue * .pi / 180, k = sat / 100 * (r - 14)
            ZStack {
                Circle().fill(AngularGradient(
                    colors: (0...12).map { Color(hue: Double($0) / 12, saturation: 0.95, brightness: 1) }, center: .center))
                Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: r * 0.92))
                Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1)
                Circle()
                    .fill(Color(hue: hue / 360, saturation: sat / 100 * 0.95, brightness: 1))
                    .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                    .frame(width: 30, height: 30)
                    .shadow(color: .black.opacity(0.45), radius: 5, y: 2)
                    .position(x: r + cos(a) * k, y: r + sin(a) * k)
            }
            .frame(width: d, height: d)
            .opacity(dim ? 0.4 : 1)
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

/// A thick slider that fills from the right, like the rest of a Hebrew interface
struct LightSlider: View {
    let value: Double // 0...1
    let icon: String
    let text: String
    let colors: [Color]
    /// true: the colours are a scale and the whole track shows them
    var scale = false
    let dim: Bool
    let label: String
    let onChange: (Double, Bool) -> Void

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let x = h / 2 + (1 - value) * (w - h)
            ZStack(alignment: .trailing) {
                Capsule().fill(.white.opacity(0.09))
                if scale {
                    Capsule().fill(LinearGradient(colors: colors, startPoint: .trailing, endPoint: .leading)).opacity(0.85)
                } else {
                    Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                        .frame(width: w - x + h / 2)
                }
                HStack {
                    Text(text).monospacedDigit()
                    Spacer()
                    Image(systemName: icon)
                }
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(scale ? Color.black.opacity(0.6) : .white)
                .shadow(color: scale ? .clear : .black.opacity(0.5), radius: 2)
                .padding(.horizontal, 16)
                .allowsHitTesting(false)
                Circle().fill(.white)
                    .frame(width: h - 10, height: h - 10)
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                    .position(x: x, y: h / 2)
            }
            .opacity(dim ? 0.45 : 1)
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { onChange(at($0.location.x, w, h), false) }
                .onEnded { onChange(at($0.location.x, w, h), true) })
        }
        .frame(height: 42)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(text)
        .accessibilityAdjustableAction { d in
            onChange(min(1, max(0, value + (d == .increment ? 0.1 : -0.1))), true)
        }
    }

    private func at(_ x: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Double {
        min(1, max(0, 1 - (x - h / 2) / (w - h)))
    }
}

struct RoundKey: View {
    let icon: String
    let title: String
    let on: Bool
    var tint: Color = .white
    var lightText = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                Text(title).font(.system(size: 15, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(on && !lightText ? Color.black.opacity(0.85) : .white.opacity(on ? 1 : 0.85))
            .frame(maxWidth: .infinity).frame(height: 46)
            .background(Capsule().fill(on ? AnyShapeStyle(tint) : AnyShapeStyle(Color.white.opacity(0.1))))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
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
                    .background(Pool(color: glow, w: 96, h: 96).opacity(selected ? 0.9 : 0.35))
                Text(mood.name)
                    .font(.system(size: 13, weight: selected ? .bold : .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(selected ? 1 : 0.75))
                    .lineLimit(1)
            }
            .frame(width: 76, height: 90)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(selected ? 0.13 : 0.05)))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(selected ? glow.opacity(0.9) : .white.opacity(0.08), lineWidth: selected ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
