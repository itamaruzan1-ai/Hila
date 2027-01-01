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
                                "bg_power", "bg_lmode", "bg_hue", "bg_sat", "bg_rgb", "bg_ct", "bg_bright", "bg_flowing"]

    func read(into s: RoomState) async throws -> RoomState {
        let v = try await call("get_prop", Self.props).map { "\($0)" }
        guard v.count == Self.props.count else { throw LampError.rejected("get_prop") }
        let p = Dictionary(uniqueKeysWithValues: zip(Self.props, v))
        var s = s
        let main = p["main_power"] ?? ""
        s.main.on = (main.isEmpty ? p["power"] : main) == "on"
        if let b = Double(p["bright"] ?? "") { s.main.bright = b }
        if let k = Double(p["ct"] ?? ""), k > 0 { s.main.kelvin = min(6500, max(2700, k)) }
        s.top.on = p["bg_power"] == "on"
        if p["bg_flowing"] != "1", let b = Double(p["bg_bright"] ?? ""), b > 0 { s.top.bright = b }
        ringOn = s.top.on
        mainOn = s.main.on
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
        if m.on {
            if mainOn != true { try await call("set_power", ["on", "smooth", Self.fade, 1]) }
            try await glide("", 2, i(m.kelvin, 2700, 6500), i(m.bright, 1, 100))
        } else if mainOn != false {
            try await call("set_power", ["off", "smooth", Self.fade])
        }
        let changed = mainOn != m.on
        mainOn = m.on
        // Switching the main light can drag the ring along with it, so put the ring back
        if let top, changed { try await call("bg_set_power", [top.on ? "on" : "off", "smooth", 400]) }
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
    func settle(main: MainLight?, top: Glow?) async {
        let mine = writes
        try? await Task.sleep(nanoseconds: UInt64(Self.fade + 150) * 1_000_000)
        func stale() -> Bool { mine != writes }
        if let m = main, m.on {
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
        }
    }

    func apply(_ s: RoomState, parts: Set<Part> = Set(Part.allCases)) async throws {
        if parts.contains(.main) { try await setMain(s.main, topStays: parts.contains(.top) ? nil : s.top) }
        guard parts.contains(.top) else { return }
        // The main light may have pulled the ring with it
        if parts.contains(.main) { ringOn = nil }
        try await setTop(s.top)
        if s.flow && s.top.on {
            writes += 1
            let b = i(s.top.bright, 1, 100), ms = (s.tempo ?? .beat).step
            let step = [0xFF00AA, 0x7A00FF, 0x0060FF, 0x00FFC8, 0x38FF00, 0xFFB000, 0xFF2000]
                .map { "\(ms),1,\($0),\(b)" }.joined(separator: ",")
            try await call("bg_start_cf", [0, 1, step])
        }
    }

    func stopFlow() async throws { try await call("bg_stop_cf") }

    // MARK: - Live dragging
    // Ordinary commands are limited to about one a second. In "music mode" the lamp connects back
    // to us and takes commands without a limit, which is what makes the ring follow the finger.

    var isLive: Bool { live?.isOpen ?? false }

    func startLive() async {
        if live?.isOpen == true { return }
        if let t = liveFailedAt, Date().timeIntervalSince(t) < 60 { return }
        guard let ip = LocalNetwork.address(facing: host) else { return }
        live?.close()
        let ch = LiveChannel()
        live = ch
        do {
            let port = try await ch.listen()
            try await call("set_music", [1, ip, Int(port)])
            try await ch.waitForLamp(timeout: 1.5)
        } catch {
            liveFailedAt = Date()
            ch.close()
            if live === ch { live = nil }
        }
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
        writes += 1
        var cmds: [(String, [Any])] = []
        let ms = isLive ? 260 : 650
        if old?.on != true && mainOn != true { cmds.append(("set_power", ["on", "smooth", 200, 1])); mainOn = true }
        if old == nil || i(old!.kelvin, 2700, 6500) != i(new.kelvin, 2700, 6500) {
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
