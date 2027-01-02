import Foundation
import Network

/// Yeelight Arwen over "LAN Control" (TCP 55443). The coloured upper ring is the lamp's
/// "background" light, so its commands carry a bg_ prefix.
actor Yeelight {
    static let port: UInt16 = 55443

    private(set) var host: String
    private let portNumber: UInt16
    private var client: LineClient?
    private var opening: Task<LineClient, Error>?
    private var nextID = 1
    private var live: LiveChannel?
    private var liveFailedAt: Date?
    private var onChange: (() -> Void)?
    /// What we last knew, so a light that is already on isn't switched on again (that is visible)
    private var ringOn: Bool?
    private var mainOn: Bool?
    private var moonOn = false
    private var mainBright = 100.0
    /// What happened to the fast channel, for the connection test
    private(set) var liveNote = "עוד לא נוסה"
    /// Counts writes; an older settle() gives up when something newer was sent
    private var writes = 0

    init(host: String, port: UInt16 = Yeelight.port) {
        self.host = host
        portNumber = port
    }

    func setHost(_ h: String) {
        guard h != host else { return }
        host = h
        drop()
    }

    func onRemoteChange(_ f: @escaping () -> Void) { onChange = f }

    func drop() {
        client?.close()
        client = nil
        opening = nil
        live?.close()
        live = nil
        ringOn = nil
        mainOn = nil
    }

    private func note(_ p: [String: Any]) {
        if let v = p["bg_power"] as? String { ringOn = v == "on" }
        if let v = p["main_power"] as? String { mainOn = v == "on" }
    }

    private func ensure(timeout: Double) async throws -> LineClient {
        if let c = client, c.isAlive { return c }
        if let t = opening { return try await t.value }
        guard !host.isEmpty else { throw LampError.noAddress }
        let c = LineClient(host: host, port: portNumber, idKey: "id")
        let f = onChange
        c.onEvent = { [weak self] o in
            guard o["method"] as? String == "props" else { return }
            if let p = o["params"] as? [String: Any] { Task { await self?.note(p) } }
            f?()
        }
        let t = Task { try await c.open(timeout: timeout); return c }
        opening = t
        defer { opening = nil }
        let ready = try await t.value
        client = ready
        return ready
    }

    @discardableResult
    func call(_ method: String, _ params: [Any] = [], timeout: Double = 2.5) async throws -> [Any] {
        var last: Error = LampError.notReachable
        for _ in 0..<2 {
            do {
                let c = try await ensure(timeout: timeout)
                let id = nextID
                nextID += 1
                let r = try await c.request(["id": id, "method": method, "params": params], id: "\(id)")
                if let e = r["error"] as? [String: Any] {
                    let m = e["message"] as? String ?? "?"
                    // The quota is counted per connection, so a fresh one clears it
                    if m.contains("quota") { client?.close(); client = nil; last = LampError.rejected(m); continue }
                    throw LampError.rejected(m)
                }
                return r["result"] as? [Any] ?? []
            } catch let e as LampError {
                if case .rejected = e { throw e }
                client?.close()
                client = nil
                last = e
            }
        }
        throw last
    }

    // MARK: - Reading

    private static let props = ["main_power", "power", "bright", "ct",
                                "active_mode", "nl_br", "flowing",
                                "bg_power", "bg_lmode", "bg_hue", "bg_sat", "bg_rgb", "bg_ct", "bg_bright", "bg_flowing"]

    func read(into s: RoomState) async throws -> RoomState {
        let v = try await call("get_prop", Self.props).map { "\($0)" }
        guard v.count == Self.props.count else { throw LampError.rejected("get_prop") }
        let p = Dictionary(uniqueKeysWithValues: zip(Self.props, v))
        var s = s
        let main = p["main_power"] ?? ""
        s.main.on = (main.isEmpty ? p["power"] : main) == "on"
        let nl = Double(p["nl_br"] ?? "") ?? 0
        if s.main.on { s.main.moon = p["active_mode"] == "1" || nl > 0 ? true : nil }
        if s.main.isMoon {
            if nl > 0 { s.main.bright = nl }
        } else if p["flowing"] != "1" {
            if let b = Double(p["bright"] ?? "") { s.main.bright = b }
            if let k = Double(p["ct"] ?? ""), k > 0 { s.main.kelvin = min(6500, max(2700, k)) }
        }
        s.top.on = p["bg_power"] == "on"
        if p["bg_flowing"] != "1", let b = Double(p["bg_bright"] ?? ""), b > 0 { s.top.bright = b }
        ringOn = s.top.on
        mainOn = s.main.on
        moonOn = s.main.on && s.main.isMoon
        mainBright = s.main.bright
        if p["bg_flowing"] != "1" {
            s.flow = false
            switch p["bg_lmode"] {
            case "1":
                // Converting back loses a little; keep our own numbers when they mean the same colour
                if let rgb = Int(p["bg_rgb"] ?? ""), rgb > 0, s.top.white != nil || rgb != s.top.rgb {
                    let (h, sa) = Self.hueSat(rgb)
                    s.top.paint(hue: h, sat: sa)
                }
            case "2":
                if let k = Double(p["bg_ct"] ?? ""), k > 0 { s.top.white = k }
            default:
                if let h = Double(p["bg_hue"] ?? ""), let sa = Double(p["bg_sat"] ?? "") { s.top.paint(hue: h, sat: sa) }
            }
        }
        return s
    }

    static func hueSat(_ rgb: Int) -> (Double, Double) {
        let r = Double(rgb >> 16 & 255), g = Double(rgb >> 8 & 255), b = Double(rgb & 255)
        let mx = max(r, g, b), d = mx - min(r, g, b)
        guard d > 0 else { return (0, 0) }
        var h = mx == r ? (g - b) / d : mx == g ? 2 + (b - r) / d : 4 + (r - g) / d
        if h < 0 { h += 6 }
        return (h * 60, d / mx * 100)
    }

    // MARK: - Writing

    private func i(_ v: Double, _ lo: Int, _ hi: Int) -> Int { min(hi, max(lo, Int(v.rounded()))) }

    /// How long the room takes to change, on screen and in the lamp
    /// Measured from the TV strip, whose own fade can't be changed, so that the two move together
    static let fade = 1600

    private func knowPower() async { if ringOn == nil || mainOn == nil { _ = try? await read(into: RoomState()) } }

    /// Colour and brightness travel together in ONE command. Sent as two, the second cuts off the
    /// fade of the first and the light jumps. A "flow" of one step that stays at its end does it.
    private func glide(_ prefix: String, _ mode: Int, _ value: Int, _ bright: Int) async throws {
        do {
            try await call(prefix + "start_cf", [1, 1, "\(Self.fade),\(mode),\(value),\(bright)"])
        } catch LampError.rejected {
            try await call(prefix + (mode == 1 ? "set_rgb" : "set_ct_abx"), [value, "smooth", Self.fade])
            try await call(prefix + "set_bright", [bright, "smooth", Self.fade])
        }
    }

    func setMain(_ m: MainLight, topStays top: Glow?) async throws {
        writes += 1
        await knowPower()
        let mine = writes, wasMoon = moonOn
        if m.on && m.isMoon {
            if mainOn == true && !moonOn && mainBright > 3 {
                // Moonlight is a separate mode: come down to the weakest ordinary light first
                try await glide("", 2, 2700, 1)
                try? await Task.sleep(nanoseconds: UInt64(Self.fade) * 1_000_000)
                if mine != writes { return }
            }
            if moonOn && mainOn == true { try await call("set_bright", [i(m.bright, 1, 100), "smooth", 500]) }
            else { try await moonlight(i(m.bright, 1, 100)) }
            moonOn = true
        } else if m.on {
            if mainOn == true && moonOn {
                // Back into the ordinary mode at its weakest, and up from there
                do { try await call("set_scene", ["ct", i(m.kelvin, 2700, 6500), 1]) }
                catch LampError.rejected { try await call("set_power", ["on", "smooth", Self.fade, 1]) }
            } else if mainOn != true { try await call("set_power", ["on", "smooth", Self.fade, 1]) }
            moonOn = false
            try await glide("", 2, i(m.kelvin, 2700, 6500), i(m.bright, 1, 100))
        } else if mainOn != false {
            try await call("set_power", ["off", "smooth", Self.fade])
            moonOn = false
        }
        mainBright = m.bright
        let changed = mainOn != m.on || wasMoon != moonOn
        mainOn = m.on
        // Switching the main light can drag the ring along with it, so put the ring back
        if let top, changed { try await call("bg_set_power", [top.on ? "on" : "off", "smooth", 400]) }
    }

    /// Goes straight to moonlight, also from off, without passing through a brighter light
    private func moonlight(_ b: Int) async throws {
        do { try await call("set_scene", ["nightlight", b]) }
        catch LampError.rejected {
            try await call("set_power", ["on", "smooth", 500, 5])
            try await call("set_bright", [b, "smooth", 500])
        }
    }

    func setTop(_ g: Glow) async throws {
        writes += 1
        await knowPower()
        guard g.on else {
            try await call("bg_set_power", ["off", "smooth", Self.fade])
            ringOn = false
            return
        }
        if ringOn != true { try await call("bg_set_power", ["on", "smooth", Self.fade]) }
        ringOn = true
        let b = i(g.bright, 1, 100)
        if let k = g.white { try await glide("bg_", 2, i(k, 2700, 6500), b) } else { try await glide("bg_", 1, max(1, g.rgb), b) }
    }

    /// After a glide, states the same values plainly, so that the lamp also reports them
    /// (to HomeKit, to Google and back to us). Nothing visible happens.
    /// `hold`: minutes after which the lights switch themselves off, if nobody touches them until then.
    func settle(main: MainLight?, top: Glow?, hold: Double? = nil) async {
        let mine = writes
        try? await Task.sleep(nanoseconds: UInt64(Self.fade + 150) * 1_000_000)
        func stale() -> Bool { mine != writes }
        if let m = main, m.on, !m.isMoon {
            if stale() { return }
            _ = try? await call("set_ct_abx", [i(m.kelvin, 2700, 6500), "sudden", 0])
            if stale() { return }
            _ = try? await call("set_bright", [i(m.bright, 1, 100), "sudden", 0])
        }
        if let g = top, g.on {
            if stale() { return }
            if let k = g.white { _ = try? await call("bg_set_ct_abx", [i(k, 2700, 6500), "sudden", 0]) }
            else { _ = try? await call("bg_set_rgb", [max(1, g.rgb), "sudden", 0]) }
            if stale() { return }
            _ = try? await call("bg_set_bright", [i(g.bright, 1, 100), "sudden", 0])
            if let hold {
                if stale() { return }
                // The lamp's own timer is made for the main light. The ring gets a flow that
                // stands still on its colour and ends in off (action 2).
                _ = try? await call("bg_start_cf", [2, 2, Self.still(g, ms: 50) + ",\(Int(hold * 60_000)),7,0,0"])
            }
        }
        if let m = main {
            if stale() { return }
            await timer(m.on ? hold : nil)
        }
    }

    private static func still(_ g: Glow, ms: Int, bright: Int? = nil) -> String {
        let b = bright ?? min(100, max(1, Int(g.bright.rounded())))
        if let k = g.white { return "\(ms),2,\(Int(k)),\(b)" }
        return "\(ms),1,\(max(1, g.rgb)),\(b)"
    }

    /// The lamp counts by itself, so this works with the phone away
    func timer(_ minutes: Double?) async {
        if let m = minutes { _ = try? await call("cron_add", [0, max(1, Int(m.rounded()))]) }
        else { _ = try? await call("cron_del", [0]) }
    }

    // MARK: - Sunrise and falling asleep
    // The whole course is handed to the lamp at once, and it runs it with the phone locked.

    /// First light: moonlight, rising for a few seconds while we are still awake to do it
    /// False if somebody changed the lamp meanwhile
    func dawn() async throws -> Bool {
        writes += 1
        let mine = writes
        try await moonlight(1)
        mainOn = true; moonOn = true
        for b in [30, 70, 100] {
            try await Task.sleep(nanoseconds: 2_500_000_000)
            if mine != writes { return false }
            _ = try? await call("set_bright", [b, "smooth", 2400])
        }
        try await Task.sleep(nanoseconds: 2_400_000_000)
        return mine == writes
    }

    /// From the weakest ordinary light to `bright`. Starts slowly, as the eye feels small steps in the dark most.
    func rise(minutes: Double, bright: Double, kelvin: Double, amber: Glow, hold: Double?) async throws {
        writes += 1
        let steps = 10, ms = max(50, Int(minutes * 60_000) / steps)
        var main = ["50,2,2700,1"], ring = [Self.still(amber, ms: 50, bright: 1)]
        for n in 1...steps {
            let f = Double(n) / Double(steps)
            main.append("\(ms),2,\(i(2700 + (kelvin - 2700) * f * f, 2700, 6500)),\(i(1 + (bright - 1) * f * f, 1, 100))")
            ring.append(Self.still(amber, ms: ms, bright: i(1 + (amber.bright - 1) * f, 1, 100)))
        }
        if let hold { ring.append("\(Int(hold * 60_000)),7,0,0") }
        try await course("", steps + 1, 1, main)
        try await course("bg_", ring.count, hold == nil ? 1 : 2, ring)
        mainOn = true; ringOn = true; moonOn = false; mainBright = bright
        await timer(hold.map { $0 + minutes })
    }

    /// Down to nothing. The ring, last to go, turns amber on the way.
    func sink(minutes: Double, from s: RoomState, amber: Glow) async throws {
        writes += 1
        let steps = 10, total = minutes * 60_000
        if s.main.on && s.main.isMoon {
            await timer(minutes)
        } else if s.main.on {
            await timer(nil)
            let ms = max(50, Int(total * (s.top.on ? 0.85 : 1)) / steps)
            let c = (1...steps).map { n -> String in
                let left = 1 - Double(n) / Double(steps)
                return "\(ms),2,\(i(2700 + (s.main.kelvin - 2700) * left, 2700, 6500)),\(i(1 + (s.main.bright - 1) * left * left, 1, 100))"
            }
            try await course("", steps, 2, c)
        }
        if s.top.on {
            let ms = max(50, Int(total) / steps)
            let c = (1...steps).map { n -> String in
                let left = 1 - Double(n) / Double(steps)
                return Self.still(n < 4 && !s.flow ? s.top : amber, ms: ms, bright: i(1 + (s.top.bright - 1) * left * left, 1, 100))
            }
            try await course("bg_", steps, 2, c)
        }
    }

    private func course(_ prefix: String, _ count: Int, _ end: Int, _ steps: [String]) async throws {
        let list = steps.joined(separator: ",")
        do { try await call(prefix + "set_scene", ["cf", count, end, list]) }
        catch LampError.rejected {
            try await call(prefix + "set_power", prefix.isEmpty ? ["on", "sudden", 0, 1] : ["on", "sudden", 0])
            try await call(prefix + "start_cf", [count, end, list])
        }
    }

    /// One round that begins in the middle: the rest of the step we are in, all the others, and at the
    /// end the part of the step that was skipped. Repeated, it is the same round over and over.
    static func round(_ c: [(rgb: Int, bright: Int)], at turn: Double, ms: Int) -> [String] {
        let n = c.count
        var p = turn / 360 * Double(n)
        // The lamp takes no step shorter than 50 ms
        let edge = 60 / Double(ms)
        if p - p.rounded(.down) < edge || p.rounded(.up) - p < edge { p = p.rounded() }
        let k = Int(p), f = p - Double(k)
        func step(_ ms: Int, _ x: (rgb: Int, bright: Int)) -> String { "\(ms),1,\(x.rgb),\(x.bright)" }
        var out = (1...n).map { j in step(j == 1 ? ms - Int(Double(ms) * f) : ms, c[(k + j) % n]) }
        if f > 0 {
            let a = c[k % n], b = c[(k + 1) % n]
            func mix(_ x: Int, _ y: Int) -> Int { Int((Double(x) + Double(y - x) * f).rounded()) }
            let rgb = [16, 8, 0].reduce(0) { $0 | mix(a.rgb >> $1 & 255, b.rgb >> $1 & 255) << $1 }
            out.append(step(Int(Double(ms) * f), (max(1, rgb), mix(a.bright, b.bright))))
        }
        return out
    }

    func apply(_ s: RoomState, hold: Double? = nil, pace: Pace? = nil, parts: Set<Part> = Set(Part.allCases)) async throws {
        if parts == [.main, .top] || parts.count == 3, s.main.on, s.main.isMoon {
            // Moonlight may take a moment to come down to, so the ring goes ahead
            ringOn = nil
            try await setTop(s.top)
            return try await setMain(s.main, topStays: s.top)
        }
        if parts.contains(.main) { try await setMain(s.main, topStays: parts.contains(.top) ? nil : s.top) }
        guard parts.contains(.top) else { return }
        // The main light may have pulled the ring with it
        if parts.contains(.main) { ringOn = nil }
        guard s.flow && s.top.on else { return try await setTop(s.top) }
        do {
            let tempo = s.tempo ?? .beat, run = pace ?? Pace(tempo)
            let colors: [(rgb: Int, bright: Int)]
            if s.isWine {
                // Arrive at the colour of the moment at the usual pace; the slow changes go on from there
                let fade = Double(Self.fade) / 1000
                try await setTop(Wine.ring(turn: run.turn(Date().addingTimeInterval(fade)), level: s.top.bright))
                let mine = writes
                try? await Task.sleep(nanoseconds: UInt64(Self.fade) * 1_000_000)
                if mine != writes { return }
                colors = (0..<Wine.ceiling.count).map { let g = Wine.ring($0, level: s.top.bright); return (max(1, g.rgb), i(g.bright, 1, 100)) }
            } else {
                await knowPower()
                if ringOn != true { try await call("bg_set_power", ["on", "smooth", Self.fade]) }
                ringOn = true
                colors = [0xFF2000, 0xFF00AA, 0x7A00FF, 0x0060FF, 0x00FFC8, 0x38FF00, 0xFFB000].map { ($0, i(s.top.bright, 1, 100)) }
            }
            writes += 1
            let steps = Self.round(colors, at: run.turn(Date()), ms: tempo.step)
            // With a limit, the party also ends by itself
            let count = hold.map { max(steps.count, Int($0 * 60_000 / Double(tempo.step * colors.count) * Double(steps.count))) } ?? 0
            try await call("bg_start_cf", [count, hold == nil ? 1 : 2, steps.joined(separator: ",")])
            if parts.contains(.main) { await timer(s.main.on ? hold : nil) }
        }
    }

    func stopFlow() async throws { try await call("bg_stop_cf") }

    // MARK: - Live dragging
    // Ordinary commands are limited to about one a second. In "music mode" the lamp connects back
    // to us and takes commands without a limit, which is what makes the ring follow the finger.

    var isLive: Bool { live?.isOpen ?? false }

    /// `wait`: stay until the lamp has connected back (the connection test does).
    /// Otherwise it joins in when it arrives, and ordinary commands carry the movement until then.
    func startLive(wait: Bool = false) async {
        if live?.isOpen == true { return }
        if live != nil && !wait { return }
        if let t = liveFailedAt, Date().timeIntervalSince(t) < 20, !wait { return }
        guard let ip = LocalNetwork.address(facing: host) else { liveNote = "אין כתובת WiFi לאייפון"; return }
        live?.close()
        let ch = LiveChannel()
        live = ch
        func fail(_ m: String) {
            liveNote = m
            liveFailedAt = Date()
            ch.close()
            if live === ch { live = nil }
        }
        let port: UInt16
        do { port = try await ch.listen() } catch { return fail("האייפון לא הצליח להאזין ברשת") }
        do {
            // A channel left over from before makes the lamp refuse a new one
            do { try await call("set_music", [1, ip, Int(port)]) }
            catch LampError.rejected {
                _ = try? await call("set_music", [0])
                try await call("set_music", [1, ip, Int(port)])
            }
        } catch { return fail("המנורה סירבה: \(error.localizedDescription)") }
        let arrival = Task {
            do {
                try await ch.waitForLamp(timeout: 4)
                liveNote = "עובד"
                liveFailedAt = nil
            } catch { fail("המנורה לא התחברה בחזרה אל \(ip):\(port)") }
        }
        if wait { await arrival.value }
    }

    func stopLive() {
        live?.close()
        live = nil
    }

    /// One step while the finger is moving; only what changed is sent
    func step(top new: Glow, from old: Glow?) async throws {
        writes += 1
        var cmds: [(String, [Any])] = []
        // Each step fades a little longer than the gap to the next one, so they join into one movement
        let ms = isLive ? 260 : 650
        if old?.on != true && ringOn != true { cmds.append(("bg_set_power", ["on", "smooth", 200])); ringOn = true }
        if old == nil || old!.rgb != new.rgb || old!.white != new.white {
            if let k = new.white { cmds.append(("bg_set_ct_abx", [i(k, 2700, 6500), "smooth", ms])) }
            else { cmds.append(("bg_set_rgb", [max(1, new.rgb), "smooth", ms])) }
        }
        if old == nil || i(old!.bright, 1, 100) != i(new.bright, 1, 100) {
            cmds.append(("bg_set_bright", [i(new.bright, 1, 100), "smooth", ms]))
        }
        try await send(cmds)
    }

    func step(main new: MainLight, from old: MainLight?) async throws {
        // Changing between moonlight and the ordinary light is not a matter of steps
        if new.isMoon ? !(moonOn && mainOn == true) : moonOn { return try await setMain(new, topStays: nil) }
        writes += 1
        var cmds: [(String, [Any])] = []
        let ms = isLive ? 260 : 650
        if old?.on != true && mainOn != true { cmds.append(("set_power", ["on", "smooth", 200, 1])); mainOn = true }
        if !new.isMoon && (old == nil || i(old!.kelvin, 2700, 6500) != i(new.kelvin, 2700, 6500)) {
            cmds.append(("set_ct_abx", [i(new.kelvin, 2700, 6500), "smooth", ms]))
        }
        if old == nil || i(old!.bright, 1, 100) != i(new.bright, 1, 100) {
            cmds.append(("set_bright", [i(new.bright, 1, 100), "smooth", ms]))
        }
        try await send(cmds)
    }

    private func send(_ cmds: [(String, [Any])]) async throws {
        for (m, p) in cmds {
            if let live, live.isOpen {
                let id = nextID
                nextID += 1
                live.post(["id": id, "method": m, "params": p])
            } else {
                try await call(m, p)
            }
        }
    }
}

/// The reverse connection used by music mode
final class LiveChannel {
    private let queue = DispatchQueue(label: "live-channel")
    private var listener: NWListener?
    private var client: LineClient?
    private var closed = false

    var isOpen: Bool { queue.sync { client }?.isAlive ?? false }

    func listen() async throws -> UInt16 {
        let p = NWParameters.tcp
        // The lamp only speaks IPv4
        (p.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
        p.allowLocalEndpointReuse = true
        let l = try NWListener(using: p)
        queue.sync { listener = l }
        l.newConnectionHandler = { [weak self] c in
            guard let self else { return c.cancel() }
            let lc = LineClient(c, tag: "חי", idKey: "id")
            Task {
                guard (try? await lc.open(timeout: 2)) != nil else { return }
                self.queue.sync { if self.closed || self.client != nil { lc.close() } else { self.client = lc } }
            }
        }
        return try await withCheckedThrowingContinuation { k in
            var done = false
            l.stateUpdateHandler = { s in
                guard !done else { return }
                switch s {
                case .ready: done = true; k.resume(returning: l.port?.rawValue ?? 0)
                case .failed, .cancelled: done = true; k.resume(throwing: LampError.notReachable)
                default: break
                }
            }
            l.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 2) {
                if !done { done = true; k.resume(throwing: LampError.timeout) }
            }
        }
    }

    func waitForLamp(timeout: Double) async throws {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if isOpen { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        throw LampError.timeout
    }

    func post(_ o: LineClient.Object) { queue.sync { client }?.post(o) }

    func close() {
        queue.async {
            self.closed = true
            self.listener?.cancel()
            self.client?.close()
            self.listener = nil
            self.client = nil
        }
    }
}
