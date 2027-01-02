import SwiftUI

struct RoomView: View {
    @ObservedObject var model: RoomModel
    /// The preview renderer can't draw scroll views
    var still = false
    @Environment(\.accessibilityReduceMotion) private var calm
    @Namespace private var tabs
    @State private var showSettings = false
    @State private var naming = false
    @State private var newName = ""
    @State private var ordering = false
    @State private var fine = false
    @State private var fineFrom = UnitPoint.center
    @State private var screen = CGRect.zero

    var body: some View {
        VStack(spacing: 10) {
            header
            RoomStage(state: model.state, part: model.part, turn: model.turn,
                      lampLink: model.lampLink, tvLink: model.tvLink,
                      onSelect: { lamp in choose { lamp ? model.selectLamp() : model.select(.tv) } },
                      onToggle: { model.toggle(model.part) })
                .frame(minHeight: 190)
                .zIndex(-1)
            moods
            ZStack {
                if model.state.isWine {
                    WineCard(model: model, calm: calm).transition(change)
                } else if model.state.flow {
                    PartyCard(model: model, calm: calm).transition(change)
                } else {
                    panel.transition(change)
                }
            }
            .animation(.easeInOut(duration: 0.45), value: [model.state.flow, model.state.isWine])
            .padding(.horizontal, 10)
        }
        .padding(.bottom, 6)
        .background {
            ZStack {
                Color.ink
                // The whole room takes on a little of the light being changed
                model.accent
                    .mask(EllipticalGradient(colors: [.white, .clear], center: .bottom, startRadiusFraction: 0, endRadiusFraction: 0.85))
                    .opacity(model.state.flow ? 0 : model.isOn(model.part) ? 0.14 : 0.04)
            }
            .ignoresSafeArea()
        }
        .background(GeometryReader { g in
            Color.clear.onChange(of: g.frame(in: .global), initial: true) { _, f in screen = f }
        })
        .accessibilityHidden(fine)
        .overlay {
            if fine {
                FineWheel(model: model) { withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { fine = false } }
                    .transition(calm ? .opacity : .scale(scale: 0.4, anchor: fineFrom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            if model.undo != nil {
                HStack(spacing: 14) {
                    Image(systemName: "power").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                    Text("הכול כבוי").font(.system(size: 15, weight: .medium, design: .rounded))
                    Button { model.bringBack() } label: {
                        Text("להחזיר").font(.system(size: 15, weight: .bold, design: .rounded))
                            .padding(.horizontal, 16).frame(height: 36)
                            .background(Capsule().fill(.white.opacity(0.18))).contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.leading, 20).padding(.trailing, 8).frame(height: 52)
                .background(Capsule().fill(Color(red: 0.16, green: 0.14, blue: 0.24)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 1))
                .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
                .padding(.bottom, 14)
                .transition(calm ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "he"))
        .foregroundStyle(.white)
        .sensoryFeedback(.impact(weight: .light), trigger: model.moodID)
        .sensoryFeedback(.selection, trigger: model.part)
        .sensoryFeedback(.impact(weight: .medium), trigger: [model.state.main.on, model.state.top.on, model.state.tv.on])
        .sensoryFeedback(.impact(weight: .heavy), trigger: model.shakes)
        .onReceive(NotificationCenter.default.publisher(for: .shaken)) { _ in if !naming { model.shaken() } }
        .sheet(isPresented: $ordering) { MoodOrder(model: model) }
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

    private func choose(_ f: () -> Void) { withAnimation(.snappy(duration: 0.35)) { f() } }
    private func fade(_ f: () -> Void) { withAnimation(.light) { f() } }

    private var header: some View {
        HStack(spacing: 8) {
            Text("אווירה").font(.system(size: 28, weight: .bold, design: .rounded))
            Spacer()
            Menu {
                if model.sleepUntil != nil {
                    Button { model.cancelSleep() } label: { Label("ביטול טיימר השינה", systemImage: "xmark") }
                } else {
                    Button { model.startSleep() } label: { Label("טיימר שינה, \(Int(model.timers.sleepMinutes)) דקות", systemImage: "moon.zzz.fill") }
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "power").font(.system(size: 14, weight: .semibold))
                    Text(model.sleepUntil.map { "ייכבה ב־" + $0.formatted(date: .omitted, time: .shortened) } ?? "כיבוי הכול")
                        .font(.system(size: 14, weight: .semibold, design: .rounded)).monospacedDigit()
                }
                .padding(.horizontal, 14).frame(height: 40)
                .modifier(Glass(radius: 20)).contentShape(Capsule())
            } primaryAction: { model.allOff() }
            .buttonStyle(.plain)
            .opacity(model.anyOn ? 1 : 0.4).disabled(!model.anyOn)
            .accessibilityHint("מכבה את כל התאורה בחדר. לחיצה ארוכה לטיימר שינה")
            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill").font(.system(size: 16, weight: .semibold))
                    .frame(width: 40, height: 40).modifier(Glass(radius: 20)).contentShape(Circle())
            }
            .buttonStyle(.plain).accessibilityLabel("הגדרות")
        }
        .padding(.horizontal, 20).padding(.top, 6)
    }

    @ViewBuilder private var moods: some View {
        if still { moodRow } else {
            ScrollView(.horizontal) { moodRow }.scrollIndicators(.hidden).padding(.vertical, -8)
        }
    }

    private var moodRow: some View {
        HStack(spacing: 4) {
            ForEach(model.moods) { m in
                MoodTile(mood: m, selected: model.moodID == m.id) { model.apply(m) }
                    .contextMenu {
                        Button { model.retune(m) } label: { Label("עדכון לפי מה שדולק עכשיו", systemImage: "arrow.triangle.2.circlepath") }
                        Button { ordering = true } label: { Label("שינוי סדר", systemImage: "arrow.left.arrow.right") }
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
                    Text("שמירה").font(.system(size: 13, design: .rounded))
                }
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 74, height: 86)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("שמירת מצב חדש")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    // MARK: - Panel

    private var panel: some View {
        let p = model.part, isMain = p == .main
        let shape = RoundedRectangle(cornerRadius: 36, style: .continuous)
        return VStack(spacing: 10) {
            titleRow
            HStack(spacing: 0) {
                ZStack {
                    if isMain && model.state.main.isMoon { moonCard.transition(change) } else if isMain { warmth.transition(change) } else { wheel.transition(change) }
                }
                .frame(width: isMain ? 118 : 164)
                Spacer(minLength: 8)
                // The same slider stays and widens while its neighbour changes
                brightness.frame(width: isMain ? 118 : 66)
                    .background {
                        MainLight.moonColor.mask(Pool(w: 250, h: 290, falloff: 1.6)).frame(width: 250, height: 290)
                            .opacity(isMain && model.state.main.isMoon && model.state.main.on ? 0.34 : 0)
                            .allowsHitTesting(false)
                    }
                Spacer(minLength: 8)
                VStack(spacing: 10) {
                    RoundKey(icon: "power", title: model.isOn(p) ? "דולק" : "כבוי", on: model.isOn(p), tint: model.accent) { model.toggle(p) }
                    if !isMain {
                        RoundKey(icon: "link", title: model.linked ? "מסונכרן" : "נפרד", on: model.linked, tint: model.accent) {
                            fade { model.setLinked(!model.linked) }
                        }
                        .accessibilityHint("אותו צבע בתקרה ובטלוויזיה")
                        .transition(change)
                    }
                }
            }
            .frame(height: 164)
            ZStack {
                if isMain { warmSwatches.transition(.opacity) } else { colorSwatches.transition(.opacity) }
            }
            .frame(height: 40)
        }
        .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 12)
        .background {
            ZStack {
                shape.fill(.white.opacity(0.035))
                model.accent.mask(shape.fill(LinearGradient(colors: [.white.opacity(0.17), .white.opacity(0.07)], startPoint: .top, endPoint: .bottom)))
                shape.strokeBorder(model.accent.opacity(0.2), lineWidth: 1)
            }
        }
    }

    private var change: AnyTransition { calm ? .opacity : .opacity.combined(with: .scale(scale: 0.9)) }

    private var titleRow: some View {
        let p = model.part, on = model.isOn(p)
        let b = p == .main ? model.state.main.bright : model.glow(p).bright
        return HStack(spacing: 8) {
            Text(p == .tv ? "טלוויזיה" : "תאורת תקרה")
                .font(.system(size: 19, weight: .bold, design: .rounded)).lineLimit(1).fixedSize()
            Text(on ? "\(Int(b.rounded()))%" : "כבוי")
                .font(.system(size: 15, design: .rounded)).monospacedDigit().foregroundStyle(.white.opacity(0.6))
            Spacer(minLength: 4)
            if p != .tv {
                HStack(spacing: 0) {
                    tab("צבע", .top)
                    tab("אור ראשי", .main)
                }
                .padding(3).background(Capsule().fill(.black.opacity(0.28)))
                .transition(.opacity)
            }
        }
        .frame(height: 38)
    }

    private func tab(_ name: String, _ p: Part) -> some View {
        Button { choose { model.select(p) } } label: {
            Text(name).font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(1).fixedSize()
                .foregroundStyle(.white.opacity(model.part == p ? 1 : 0.6))
                .padding(.horizontal, 12).frame(height: 32)
                .background { if model.part == p { Capsule().fill(.white.opacity(0.18)).matchedGeometryEffect(id: "tab", in: tabs) } }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(model.part == p ? .isSelected : [])
    }

    private var wheel: some View {
        ColorWheel(glow: model.glow(model.part), onHold: { from in
            // Opens out of the small wheel
            fineFrom = from.isEmpty || screen.isEmpty ? .center
                : UnitPoint(x: (from.midX - screen.minX) / screen.width, y: (from.midY - screen.minY) / screen.height)
            model.beginFine()
            withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) { fine = true }
        }) { h, s, end in
            model.edit(model.part, final: end) { $0.paint(hue: h, sat: s) }
        }
        .frame(width: 154, height: 154)
    }

    private var moonCard: some View {
        VStack(spacing: 3) {
            Art.image("moonlight").resizable().scaledToFit().frame(height: 78)
                .background(MainLight.moonColor.mask(Pool(w: 130, h: 120)).frame(width: 130, height: 120)
                    .opacity(model.state.main.on ? 0.55 : 0.15))
            Text("אור ירח").font(.system(size: 15, weight: .bold, design: .rounded))
            Text("תאורה עדינה שלא מסנוורת בלילה")
                .font(.system(size: 12, design: .rounded)).foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 6)
        .frame(width: 118, height: 164)
        .background(RoundedRectangle(cornerRadius: 33, style: .continuous).fill(.white.opacity(0.08)))
        .accessibilityElement(children: .combine)
    }

    private var warmth: some View {
        let m = model.state.main
        return TallSlider(value: (m.kelvin - 2700) / 3800, color: m.color, on: m.on,
                          scale: [MainLight.tint(6500), MainLight.tint(4600), MainLight.tint(2700)],
                          label: "גוון האור", spoken: "\(Int((m.kelvin / 100).rounded()) * 100) קלווין") { v, end in
            model.editMain(final: end) { $0.kelvin = 2700 + v * 3800 }
        }
    }

    private var brightness: some View {
        let p = model.part
        let b = p == .main ? model.state.main.bright : model.glow(p).bright
        return TallSlider(value: b / 100, color: model.accent, on: model.isOn(p), pale: p == .main || model.glow(p).isPale,
                          label: "בהירות", spoken: model.isOn(p) ? "\(Int(b.rounded()))%" : "כבוי") { v, end in
            let n = max(1, v * 100)
            if p == .main { model.editMain(final: end) { $0.bright = n } } else { model.edit(p, final: end) { $0.bright = n } }
        }
    }

    private var colorSwatches: some View {
        let p = model.part, g = model.glow(p)
        return HStack(spacing: 0) {
            ForEach(Array(model.paints.enumerated()), id: \.offset) { i, c in
                let look = Glow(hue: c.hue, sat: c.sat, white: c.white)
                let same = c.white == nil ? g.white == nil && abs(g.hue - c.hue) < 1.5 && abs(g.sat - c.sat) < 1.5
                    : g.white.map { abs($0 - c.white!) < 60 } == true
                Swatch(color: look.color, name: "צבע \(i + 1)", chosen: g.on && same) {
                    fade { model.edit(p, final: true) { $0.paint(hue: c.hue, sat: c.sat); $0.white = c.white } }
                }
                .contextMenu {
                    Button { model.keepPaint(at: i) } label: { Label("שמירת הצבע שדולק עכשיו", systemImage: "eyedropper.halffull") }
                    if c != Paint.original[i] {
                        Button { model.resetPaint(at: i) } label: { Label("חזרה לצבע המקורי", systemImage: "arrow.uturn.backward") }
                    }
                }
            }
        }
    }

    private var warmSwatches: some View {
        let m = model.state.main
        return HStack(spacing: 0) {
            Button { fade { model.setMoon(true) } } label: {
                Image(systemName: "moon.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(MainLight.moonColor)
                    .frame(width: 31, height: 31)
                    .background(Circle().fill(Color(red: 0.13, green: 0.11, blue: 0.22)))
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2).padding(-4).opacity(m.on && m.isMoon ? 1 : 0))
                    .frame(maxWidth: .infinity).frame(height: 40).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("אור ירח").accessibilityAddTraits(m.on && m.isMoon ? .isSelected : [])
            ForEach([(2700.0, "נר"), (3300.0, "חם"), (4000.0, "טבעי"), (5000.0, "בהיר"), (6500.0, "אור יום")], id: \.0) { k, name in
                Swatch(color: MainLight.tint(k), name: name, chosen: m.on && !m.isMoon && abs(m.kelvin - k) < 60) {
                    fade {
                        if m.isMoon { model.setMoon(false) }
                        model.editMain(final: true) { $0.kelvin = k }
                    }
                }
            }
        }
    }
}
