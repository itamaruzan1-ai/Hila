import SwiftUI

extension Animation {
    /// The room's own pace, the same 1.6 seconds the lamps take. Starts at once, settles slowly.
    static var light: Animation { .timingCurve(0.25, 0.5, 0.35, 1, duration: Double(Yeelight.fade) / 1000) }
}

enum Link { case searching, ok, missing }

@MainActor
final class RoomModel: ObservableObject {
    @Published private(set) var state: RoomState
    @Published private(set) var part: Part = .top
    /// Which of the lamp's two lights the controls last showed
    private var ceilingPart: Part = .top
    @Published private(set) var linked: Bool
    @Published private(set) var moodID: String?
    @Published private(set) var moods: [Mood]
    @Published private(set) var paints: [Paint]
    @Published private(set) var lampLink: Link = .searching
    @Published private(set) var tvLink: Link = .searching
    @Published private(set) var found: [FoundDevice] = []
    @Published private(set) var scanning = false
    /// Saved at once; the lamp hears of it through retime()
    @Published var timers: Timers { didSet { store.timers = timers } }
    @Published private(set) var sleepUntil: Date?
    /// Brightness to come back to, as moonlight and the ordinary light have little in common
    private var dayBright = 60.0
    private var moonBright = 30.0

    private let store = RoomStore.shared
    private let lamp = RoomControl.lamp
    private let strip = RoomControl.tv
    private var lastEdit = Date.distantPast
    private var loop: Task<Void, Never>?
    private var moodTask: Task<Void, Never>?
    private var endLive: Task<Void, Never>?
    private var refreshSoon: Task<Void, Never>?

    // While a finger moves only the newest value matters, so each light has one sender
    // that always takes the latest state and skips everything in between.
    private var lampSender: Task<Void, Never>?
    private var tvSender: Task<Void, Never>?
    private var lampDirty = false
    private var tvDirty = false
    private var sentTop: Glow?
    private var sentMain: MainLight?
    private var dragging = false
    private var moodCount = 0

    init(preview: RoomState? = nil) {
        state = preview ?? store.state
        linked = store.linked
        moodID = store.currentMood
        moods = store.moods
        paints = store.paints
        timers = store.timers
        shakeOff = store.shakeOff
        sleepUntil = store.sleepUntil
        if preview != nil { lampLink = .ok; tvLink = .ok }
    }

    // MARK: - Connection

    func activate() {
        state = store.state
        moodID = store.currentMood
        sleepUntil = store.sleepUntil.flatMap { $0 > Date() ? $0 : nil }
        sentTop = nil; sentMain = nil
        if timers.autoOff { Reminder.ask() }
        pace = store.pace ?? (state.flow ? Pace(state.tempo ?? .beat) : nil)
        loop?.cancel()
        loop = Task {
            await lamp.onRemoteChange { [weak self] in Task { @MainActor in self?.remoteChanged() } }
            await strip.onRemoteChange { [weak self] in Task { @MainActor in self?.remoteChanged() } }
            var round = 0
            while !Task.isCancelled {
                await refresh()
                if Task.isCancelled { return }
                let need = missing
                if !need.isEmpty && round % 4 == 0 { await search(need) }
                round += 1
                let wait: UInt64 = missing.isEmpty ? 20 : 3
                try? await Task.sleep(nanoseconds: wait * 1_000_000_000)
            }
        }
    }

    func deactivate() {
        // Also called when an action from Shortcuts wakes the app up in the background
        guard loop != nil else { return }
        loop?.cancel()
        loop = nil
        refreshSoon?.cancel()
        RoomControl.reloadWidgets()
        // The last change may still be on its way, with the lamp's own timer after it
        #if os(iOS)
        let bg = UIApplication.shared.beginBackgroundTask()
        #endif
        Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if loop == nil { await lamp.drop(); await strip.drop() }
            #if os(iOS)
            UIApplication.shared.endBackgroundTask(bg)
            #endif
        }
    }

    private var missing: Set<FoundDevice.Kind> {
        var s = Set<FoundDevice.Kind>()
        if lampLink != .ok { s.insert(.lamp) }
        if tvLink != .ok { s.insert(.strip) }
        return s
    }

    private func remoteChanged() {
        guard busyFree else { return }
        refreshSoon?.cancel()
        refreshSoon = Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if !Task.isCancelled { await refresh() }
        }
    }

    private var busyFree: Bool { !dragging && Date().timeIntervalSince(lastEdit) > 4 }

    /// Reads what the lights really show, unless the user is in the middle of changing them
    func refresh() async {
        await RoomControl.syncHosts()
        let before = state
        let started = Date()
        async let a: RoomState? = try? lamp.read(into: before)
        async let b: (Glow, flowing: Bool)? = try? strip.read(into: before.tv)
        let (l, t) = await (a, b)
        if Task.isCancelled { return }
        lampLink = l != nil ? .ok : .missing
        tvLink = t != nil ? .ok : .missing
        guard busyFree, lastEdit < started else { return }
        var s = state
        if let l { s.main = l.main; s.top = l.top; s.flow = l.flow }
        if let t, !(t.flowing && s.flow) { s.tv = t.0 }
        if l != nil { sentTop = s.top; sentMain = s.main } else { sentTop = nil; sentMain = nil }
        if let u = sleepUntil, u < Date() || !s.main.on && !s.top.on { sleepUntil = nil }
        guard s != state else { return }
        if l != nil && !s.main.on && !s.top.on { Reminder.set(minutes: nil) }
        withAnimation(.easeInOut(duration: 0.5)) { state = s }
        store.state = s
    }

    func search(_ kinds: Set<FoundDevice.Kind> = [.lamp, .strip]) async {
        guard !scanning else { return }
        scanning = true
        if lampLink == .missing { lampLink = .searching }
        if tvLink == .missing { tvLink = .searching }
        let r = await Scanner.find(kinds)
        scanning = false
        found = found.filter { !kinds.contains($0.kind) } + r
        if lampLink != .ok, let f = r.first(where: { $0.kind == .lamp }) { store.lampHost = f.host }
        if tvLink != .ok, let f = r.first(where: { $0.kind == .strip }) { store.tvHost = f.host }
        await refresh()
    }

    func use(_ d: FoundDevice) {
        if d.kind == .lamp { store.lampHost = d.host } else { store.tvHost = d.host }
        Task { await refresh() }
    }

    func setHosts(lamp l: String, tv t: String) {
        store.lampHost = l.trimmingCharacters(in: .whitespaces)
        store.tvHost = t.trimmingCharacters(in: .whitespaces)
        Task { await refresh() }
    }

    // MARK: - Editing

    func select(_ p: Part) {
        part = p
        if p != .tv { ceilingPart = p }
    }

    func selectLamp() { select(ceilingPart) }

    /// The colour the controls are about
    var accent: Color { part == .main ? state.main.color : glow(part).color }

    func glow(_ p: Part) -> Glow { p == .tv ? state.tv : state.top }

    func isOn(_ p: Part) -> Bool {
        switch p {
        case .top: return state.top.on
        case .main: return state.main.on
        case .tv: return state.tv.on
        }
    }

    /// Changes hue/saturation/brightness. `final` is false while the finger is still down.
    func edit(_ p: Part, final: Bool, _ change: (inout Glow) -> Void) {
        touch(final: final)
        func set(_ k: WritableKeyPath<RoomState, Glow>) {
            change(&state[keyPath: k])
            state[keyPath: k].on = true
        }
        let both = linked
        if state.flow { leaveFlow(keep: both ? nil : p) }
        if p == .top || both { set(\.top); markLamp() }
        if p == .tv || both { set(\.tv); markTV() }
        if final { store.state = state }
    }

    func editMain(final: Bool, _ change: (inout MainLight) -> Void) {
        touch(final: final)
        change(&state.main)
        state.main.on = true
        markLamp()
        if final { store.state = state }
    }

    func setMoon(_ on: Bool) {
        guard on != state.main.isMoon || !state.main.on else { return }
        if on != state.main.isMoon {
            if on { dayBright = state.main.bright } else { moonBright = state.main.bright }
        }
        editMain(final: true) {
            $0.bright = on == $0.isMoon ? $0.bright : on ? moonBright : dayBright
            $0.moon = on ? true : nil
        }
    }

    func toggle(_ p: Part) {
        if state.flow {
            // The party goes on with whatever is still lit
            var s = state
            switch p {
            case .main: s.main.on.toggle()
            case .top: s.top.on.toggle()
            case .tv: s.tv.on.toggle()
            }
            if s.top.on || s.tv.on { setRoom(s, mood: moodID, parts: p == .tv ? [.tv] : p == .top ? [.top] : [.main, .top]) } else { s.flow = false; setRoom(s, mood: nil) }
            return
        }
        touch(final: true)
        withAnimation(.light) {
            switch p {
            case .main: state.main.on.toggle()
            case .top, .tv:
                let on = !isOn(p)
                if p == .top || linked { state.top.on = on }
                if p == .tv || linked { state.tv.on = on }
            }
        }
        store.state = state
        markLamp()
        if p != .main { markTV() }
    }

    func setLinked(_ on: Bool) {
        linked = on
        store.linked = on
        // Joining copies the light being edited to the other one
        if on && part != .main { let g = glow(part); edit(part, final: true) { $0 = g } }
    }

    private func touch(final: Bool) {
        lastEdit = Date()
        undo = nil
        moodID = nil
        store.currentMood = nil
        if sleepUntil != nil {
            // Any touch means still awake: state both lights again, which ends the descent
            sleepUntil = nil
            store.sleepUntil = nil
            sentTop = nil; sentMain = nil
        }
        dragging = !final
        endLive?.cancel()
        if final {
            endLive = Task {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if !Task.isCancelled { await lamp.stopLive() }
            }
        }
    }

    private func leaveFlow(keep p: Part?) {
        state.flow = false
        sentTop = nil
        if p == .tv { markLamp() }
        if p == .top { markTV() }
        Task { try? await lamp.stopFlow() }
    }

    private func markLamp() {
        lampDirty = true
        guard lampSender == nil else { return }
        let gate = moodTask
        lampSender = Task {
            await gate?.value
            var liveTop = false, liveMain = false
            while lampDirty {
                lampDirty = false
                let live = dragging
                if live { await lamp.startLive() }
                let t = state.top, m = state.main
                // The live channel has no confirmations, so the last value is sent properly, once
                if !live {
                    if liveTop { sentTop = nil }
                    if liveMain { sentMain = nil }
                    liveTop = false; liveMain = false
                }
                do {
                    if t != sentTop || m != sentMain {
                        if live && t.on && m.on == (sentMain?.on ?? m.on) {
                            if t != sentTop { try await lamp.step(top: t, from: sentTop); liveTop = true }
                            if m != sentMain && m.on { try await lamp.step(main: m, from: sentMain); liveMain = true }
                        } else {
                            if m != sentMain { try await lamp.setMain(m, topStays: t) }
                            if t != sentTop { try await lamp.setTop(t) }
                        }
                        sentTop = t; sentMain = m
                    }
                    lampLink = .ok
                    if !live {
                        let l = lamp, hold = timers.untouched
                        Task { await l.settle(main: m, top: state.flow ? nil : t, hold: hold) }
                        RoomControl.remind(state)
                    }
                } catch {
                    sentTop = nil; sentMain = nil
                    lampLink = .missing
                }
                let gap: UInt64 = await lamp.isLive ? 70 : 600
                if dragging { try? await Task.sleep(nanoseconds: gap * 1_000_000) }
            }
            lampSender = nil
        }
    }

    private func markTV() {
        tvDirty = true
        guard tvSender == nil else { return }
        let gate = moodTask
        tvSender = Task {
            await gate?.value
            while tvDirty {
                tvDirty = false
                do { try await strip.apply(state.tv); tvLink = .ok } catch { tvLink = .missing }
                if dragging { try? await Task.sleep(nanoseconds: 110_000_000) }
            }
            tvSender = nil
        }
    }

    // MARK: - Moods

    /// A second tap on the mood that is lit puts everything out
    func apply(_ m: Mood) {
        undo = nil
        if moodID == m.id && anyOn { allOff() } else { setRoom(m.state, mood: m.id) }
    }

    func reorder(_ from: IndexSet, _ to: Int) {
        moods.move(fromOffsets: from, toOffset: to)
        store.moodOrder = moods.map(\.id)
        moodsChanged()
    }

    // MARK: - Shaking

    @Published var shakeOff: Bool { didSet { store.shakeOff = shakeOff } }
    /// What was lit before the phone was shaken, for as long as it can be brought back
    @Published private(set) var undo: Before?
    @Published private(set) var shakes = 0
    struct Before { let state: RoomState, mood: String?, party: RoomState? }

    func shaken() {
        guard shakeOff, anyOn else { return }
        shakes += 1
        let b = Before(state: state, mood: moodID, party: store.beforeParty)
        allOff()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { undo = b }
        let mine = shakes
        Task {
            try? await Task.sleep(nanoseconds: 7_000_000_000)
            if mine == shakes { withAnimation(.easeInOut(duration: 0.3)) { undo = nil } }
        }
    }

    func bringBack() {
        guard let b = undo else { return }
        setRoom(b.state, mood: b.mood)
        withAnimation(.easeInOut(duration: 0.3)) { undo = nil }
        // The room before the party is not the dark one of a moment ago
        if b.state.flow { Task { await moodTask?.value; store.beforeParty = b.party } }
    }

    var anyOn: Bool { state.main.on || state.top.on || state.tv.on }

    func allOff() {
        var s = state
        s.main.on = false; s.top.on = false; s.tv.on = false; s.flow = false
        setRoom(s, mood: nil)
    }

    // MARK: - By the clock

    /// Half a minute of sunrise, to see what the settings mean
    func trySunrise() {
        let mark = Date().addingTimeInterval(36)
        settleDown(mark)
        var first = state
        first.flow = false
        first.main = MainLight(on: true, kelvin: 2700, bright: 40, moon: true)
        first.top = RoomControl.amber; first.top.bright = 1
        first.tv = RoomControl.amber; first.tv.bright = 4
        withAnimation(.light) { state = first; moodID = nil }
        Task {
            async let run: ()? = try? RoomControl.sunrise(trial: true)
            try? await Task.sleep(nanoseconds: 10_500_000_000)
            if lastEdit == mark { withAnimation(.easeIn(duration: 21)) { state = store.state } }
            if await run == nil, lastEdit == mark { lampLink = .missing; lastEdit = Date() }
        }
    }

    func startSleep() {
        settleDown(Date())
        Task {
            do {
                try await RoomControl.fallAsleep()
                withAnimation(.light) { state = store.state; moodID = nil }
                sleepUntil = store.sleepUntil
                lastEdit = Date()
            } catch { lampLink = .missing }
        }
    }

    func cancelSleep() { setRoom(state, mood: nil, parts: [.main, .top]) }

    private func settleDown(_ edit: Date) {
        lastEdit = edit
        dragging = false
        lampDirty = false; tvDirty = false
        sentTop = nil; sentMain = nil
    }

    /// The automatic switching off was changed in the settings
    func retime() {
        if timers.autoOff { Reminder.ask() }
        guard sleepUntil == nil else { return }
        Task { await RoomControl.keepOn() }
        if !timers.autoOff { Reminder.set(minutes: nil) }
    }

    // MARK: - Party

    private var pace: Pace?

    /// Where the changing colours are now, 0-360 for a whole round
    func turn(_ now: Date) -> Double { state.flow ? pace?.turn(now) ?? 0 : 0 }

    func setTempo(_ t: Tempo) {
        guard t != (state.tempo ?? .beat) else { return }
        var s = state
        s.tempo = t
        setRoom(s, mood: moodID, parts: [.top, .tv])
    }

    /// Shown while the finger moves, sent when it lets go. The colours go on from where they are.
    func partyBright(_ b: Double, final: Bool) {
        lastEdit = Date()
        state.top.bright = b
        state.tv.bright = state.isWine ? min(100, b * 1.5) : b
        if final { setRoom(state, mood: moodID, parts: [.top, .tv]) }
    }

    func endParty() {
        var s = store.beforeParty ?? Mood.builtIn.last!.state
        s.flow = false
        setRoom(s, mood: nil)
    }

    private func setRoom(_ s: RoomState, mood: String?, parts: Set<Part> = Set(Part.allCases)) {
        if s.flow { pace = Pace.next(s, after: state, pace) }
        if s.flow && !state.flow { store.beforeParty = state }
        lastEdit = Date()
        dragging = false
        sleepUntil = nil
        lampDirty = false; tvDirty = false
        withAnimation(.light) { state = s; moodID = mood }
        let before = moodTask
        moodCount += 1
        let mine = moodCount
        let senders = (lampSender, tvSender)
        moodTask = Task {
            await before?.value
            // A newer tap already replaced this one
            guard mine == moodCount else { return }
            await senders.0?.value
            await senders.1?.value
            let r = await RoomControl.apply(s, mood: mood, parts: parts)
            if mine == moodCount && s.flow { pace = store.pace }
            if state != s { store.state = state; store.currentMood = moodID }
            lampLink = r.lampError == nil ? .ok : .missing
            tvLink = r.tvError == nil ? .ok : .missing
            sentTop = r.lampError == nil ? s.top : nil
            sentMain = r.lampError == nil ? s.main : nil
            lastEdit = Date()
        }
    }

    // MARK: - The large wheel

    private var beforeFine: (state: RoomState, mood: String?)?

    func beginFine() { beforeFine = (state, moodID) }

    /// Back to the colour there was when the large wheel opened
    func cancelFine() {
        guard let b = beforeFine else { return }
        beforeFine = nil
        if state.top != b.state.top || state.tv != b.state.tv {
            var s = state
            s.top = b.state.top
            s.tv = b.state.tv
            setRoom(s, mood: b.mood, parts: [.top, .tv])
        }
    }

    func keepPaint(at i: Int) {
        guard part != .main, paints.indices.contains(i) else { return }
        let g = glow(part)
        paints[i] = Paint(hue: g.hue, sat: g.sat, white: g.white)
        store.paints = paints
        RoomControl.reloadWidgets()
    }

    func resetPaint(at i: Int) {
        paints[i] = Paint.original[i]
        store.paints = paints
        RoomControl.reloadWidgets()
    }

    func saveMood(_ name: String) {
        let m = Mood(id: UUID().uuidString, name: name, art: nil, state: state)
        store.customMoods.append(m)
        moods = store.moods
        moodID = m.id
        store.currentMood = m.id
        moodsChanged()
    }

    func retune(_ m: Mood) {
        if m.art == nil {
            store.customMoods = store.customMoods.map { $0.id == m.id ? Mood(id: m.id, name: m.name, art: nil, state: state) : $0 }
        } else {
            store.overrides[m.id] = state
        }
        moods = store.moods
        moodID = m.id
        store.currentMood = m.id
        moodsChanged()
    }

    func remove(_ m: Mood) {
        store.customMoods.removeAll { $0.id == m.id }
        store.overrides[m.id] = nil
        moods = store.moods
        moodsChanged()
    }

    func isRetuned(_ m: Mood) -> Bool { store.overrides[m.id] != nil }

    private func moodsChanged() {
        RoomControl.reloadWidgets()
        #if os(iOS)
        RoomShortcuts.updateAppShortcutParameters()
        #endif
    }

    // MARK: - Connection test

    func report() async -> String {
        await RoomControl.syncHosts()
        var out: [String] = []
        out.append("הרשת של האייפון: " + LocalNetwork.addresses().filter { !$0.hasPrefix("127.") }.joined(separator: ", "))
        do {
            let s = try await lamp.read(into: state)
            out.append("✓ מנורה \(store.lampHost): אור ראשי \(s.main.on ? "דולק" : "כבוי"), צבע עליון \(s.top.on ? "דולק" : "כבוי")")
        } catch { out.append("✗ מנורה \(store.lampHost): \(error.localizedDescription)") }
        if lampLink != .missing {
            await lamp.startLive(wait: true)
            out.append("גרירה מהירה של צבע התקרה: " + (await lamp.liveNote))
            await lamp.stopLive()
        }
        let th = store.tvHost
        do {
            let i = try await strip.info()
            let (g, _) = try await strip.read(into: state.tv)
            out.append("✓ טלוויזיה \(th): \(g.on ? "דולק" : "כבוי"), pid \(i["pid"] ?? "-"), גרסה \(i["sv"] ?? "-")")
        } catch { out.append("✗ טלוויזיה \(th.isEmpty ? "(אין כתובת)" : th): \(error.localizedDescription)") }
        out.append("קבוצה משותפת: " + (FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.name) != nil ? "תקינה" : "חסרה"))
        out.append("")
        out.append(WireLog.shared.text)
        return out.joined(separator: "\n")
    }
}
