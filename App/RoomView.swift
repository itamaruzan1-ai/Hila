import SwiftUI

struct RoomView: View {
    @ObservedObject var model: RoomModel
    /// The preview renderer can't draw scroll views
    var still = false
    @State private var showSettings = false
    @State private var naming = false
    @State private var newName = ""

    var body: some View {
        VStack(spacing: 12) {
            header
            RoomStage(state: model.state, part: model.part, lampLink: model.lampLink, tvLink: model.tvLink,
                      onLamp: { select(model.part == .top ? .main : .top) }, onTV: { select(.tv) })
                .frame(minHeight: 190)
                // Light spills under the header and the panel
                .padding(.vertical, -18)
                .zIndex(-1)
            moods
            panel.padding(.horizontal, 14)
        }
        .padding(.bottom, 6)
        .background(Color.ink.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "he"))
        .foregroundStyle(.white)
        .sensoryFeedback(.impact(weight: .light), trigger: model.moodID)
        .sensoryFeedback(.selection, trigger: model.part)
        .sensoryFeedback(.impact(weight: .medium), trigger: [model.state.main.on, model.state.top.on, model.state.tv.on])
        .sheet(isPresented: $showSettings) { SettingsView(model: model) }
        .alert("שם למצב", isPresented: $naming) {
            TextField("למשל: ערב שבת", text: $newName)
            Button("שמירה") {
                let n = newName.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { model.saveMood(n) }
            }
            Button("ביטול", role: .cancel) {}
        } message: {
            Text("כל האורות יישמרו בדיוק כמו שהם עכשיו")
        }
    }

    private func select(_ p: Part) { withAnimation(.snappy(duration: 0.25)) { model.part = p } }

    private var header: some View {
        HStack(spacing: 10) {
            Text("אווירה").font(.system(size: 26, weight: .bold, design: .rounded))
            Spacer()
            circleKey("power", "כיבוי הכול") { model.allOff() }
                .opacity(model.anyOn ? 1 : 0.35).disabled(!model.anyOn)
            circleKey("gearshape.fill", "הגדרות") { showSettings = true }
        }
        .padding(.horizontal, 20).padding(.top, 6)
    }

    private func circleKey(_ icon: String, _ label: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                .frame(width: 42, height: 42).modifier(Glass(radius: 21)).contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    @ViewBuilder private var moods: some View {
        if still { moodRow } else {
            ScrollView(.horizontal) { moodRow }.scrollIndicators(.hidden)
        }
    }

    private var moodRow: some View {
        HStack(spacing: 9) {
            ForEach(model.moods) { m in
                MoodTile(mood: m, selected: model.moodID == m.id) { model.apply(m) }
                    .contextMenu {
                        Button { model.retune(m) } label: { Label("עדכון לפי מה שדולק עכשיו", systemImage: "arrow.triangle.2.circlepath") }
                        if m.art == nil {
                            Button(role: .destructive) { model.remove(m) } label: { Label("מחיקה", systemImage: "trash") }
                        } else if model.isRetuned(m) {
                            Button { model.remove(m) } label: { Label("חזרה למצב המקורי", systemImage: "arrow.uturn.backward") }
                        }
                    }
            }
            Button { newName = ""; naming = true } label: {
                VStack(spacing: 5) {
                    Image(systemName: "plus").font(.system(size: 22, weight: .medium)).frame(width: 50, height: 50)
                    Text("שמירה").font(.system(size: 13, weight: .medium, design: .rounded))
                }
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 76, height: 90)
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(.white.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("שמירת מצב חדש")
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Panel

    private var panel: some View {
        VStack(spacing: 14) {
            HStack(spacing: 4) {
                ForEach(Part.allCases, id: \.self) { p in
                    Button { select(p) } label: {
                        HStack(spacing: 6) {
                            Circle().fill(dot(p)).frame(width: 8, height: 8)
                            Text(p.title).font(.system(size: 14, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(.white.opacity(model.part == p ? 1 : 0.6))
                        .frame(maxWidth: .infinity).frame(height: 36)
                        .background(Capsule().fill(.white.opacity(model.part == p ? 0.17 : 0)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(model.part == p ? .isSelected : [])
                }
            }
            .padding(4).background(Capsule().fill(.black.opacity(0.3)))

            if model.part == .main { mainControls } else { colorControls }
        }
        .padding(14)
        .modifier(Glass())
    }

    private func dot(_ p: Part) -> Color {
        guard model.isOn(p) else { return .white.opacity(0.2) }
        return p == .main ? model.state.main.color : model.glow(p).color
    }

    private static let swatches: [(Double, Double)] = [(0, 100), (22, 100), (45, 95), (120, 95), (172, 90), (228, 95), (272, 90), (325, 78)]

    private var colorControls: some View {
        let p = model.part, g = model.glow(p)
        return VStack(spacing: 14) {
            HStack(spacing: 16) {
                ColorWheel(hue: g.hue, sat: g.sat, dim: !g.on) { h, s, end in
                    model.edit(p, final: end) { $0.hue = h; $0.sat = s }
                }
                .frame(width: 172, height: 172)
                VStack(spacing: 10) {
                    power(p, tint: g.color, lightText: g.needsLightText)
                    RoundKey(icon: "link", title: model.linked ? "מחוברים" : "חיבור", on: model.linked) { model.setLinked(!model.linked) }
                        .accessibilityHint("אותו צבע בתקרה ובטלוויזיה")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 8) {
                        ForEach(Self.swatches, id: \.0) { h, s in
                            Button { model.edit(p, final: true) { $0.hue = h; $0.sat = s } } label: {
                                Circle().fill(Color(hue: h / 360, saturation: s / 100 * 0.95, brightness: 1))
                                    .frame(width: 27, height: 27)
                                    .frame(maxWidth: .infinity).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityLabel("צבע")
                        }
                    }
                }
            }
            LightSlider(value: (g.bright - 1) / 99, icon: "sun.max.fill", text: g.on ? "\(Int(g.bright.rounded()))%" : "כבוי",
                        colors: [g.color.opacity(0.95), g.color.opacity(0.35)], dim: !g.on, label: "בהירות") { v, end in
                model.edit(p, final: end) { $0.bright = 1 + v * 99 }
            }
        }
    }

    private var mainControls: some View {
        let m = model.state.main
        return VStack(spacing: 14) {
            power(.main, tint: m.color)
            HStack(spacing: 8) {
                ForEach([(2700.0, "נר"), (3500.0, "חם"), (4500.0, "טבעי"), (6500.0, "יום")], id: \.0) { k, name in
                    let near = abs(m.kelvin - k) < 200
                    Button { model.editMain(final: true) { $0.kelvin = k } } label: {
                        VStack(spacing: 6) {
                            Circle().fill(MainLight.tint(k)).frame(width: 34, height: 34)
                                .overlay(Circle().strokeBorder(.white, lineWidth: near ? 3 : 0).padding(-4))
                            Text(name).font(.system(size: 13, weight: near ? .bold : .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(near ? 1 : 0.7))
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(height: 70)
            LightSlider(value: (m.kelvin - 2700) / 3800, icon: "thermometer.medium", text: "\(Int((m.kelvin / 100).rounded()) * 100)K",
                        colors: [MainLight.tint(2700), MainLight.tint(4600), MainLight.tint(6500)], scale: true,
                        dim: !m.on, label: "גוון האור") { v, end in
                model.editMain(final: end) { $0.kelvin = 2700 + v * 3800 }
            }
            LightSlider(value: (m.bright - 1) / 99, icon: "sun.max.fill", text: m.on ? "\(Int(m.bright.rounded()))%" : "כבוי",
                        colors: [m.color.opacity(0.9), m.color.opacity(0.3)], dim: !m.on, label: "בהירות") { v, end in
                model.editMain(final: end) { $0.bright = 1 + v * 99 }
            }
        }
        .frame(height: 228)
    }

    private func power(_ p: Part, tint: Color, lightText: Bool = false) -> some View {
        RoundKey(icon: "power", title: model.isOn(p) ? "דולק" : "כבוי", on: model.isOn(p), tint: tint, lightText: lightText) { model.toggle(p) }
    }
}
