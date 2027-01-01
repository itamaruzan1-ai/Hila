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
    }

    private func ensure(timeout: Double) async throws -> LineClient {
        if let c = client, c.isAlive { return c }
        if let t = opening { return try await t.value }
        guard !host.isEmpty else { throw LampError.noAddress }
        let c = LineClient(host: host, port: portNumber, idKey: "id")
        let f = onChange
        c.onEvent = { if $0["method"] as? String == "props" { f?() } }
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
                                "bg_power", "bg_lmode", "bg_hue", "bg_sat", "bg_rgb", "bg_bright", "bg_flowing"]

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
        if let b = Double(p["bg_bright"] ?? ""), b > 0 { s.top.bright = b }
        let flowing = p["bg_flowing"] == "1"
        if !flowing {
            s.flow = false
            switch p["bg_lmode"] {
            case "1":
                if let rgb = Int(p["bg_rgb"] ?? ""), rgb > 0 { (s.top.hue, s.top.sat) = Self.hueSat(rgb) }
            case "2":
                s.top.sat = 0
            default:
                if let h = Double(p["bg_hue"] ?? ""), let sa = Double(p["bg_sat"] ?? "") { s.top.hue = h; s.top.sat = sa }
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

    func setMain(_ m: MainLight, topStays top: Glow?) async throws {
        if m.on {
            try await call("set_power", ["on", "smooth", 400, 1])
            try await call("set_ct_abx", [i(m.kelvin, 2700, 6500), "smooth", 400])
            try await call("set_bright", [i(m.bright, 1, 100), "smooth", 400])
        } else {
            try await call("set_power", ["off", "smooth", 400])
        }
        // Switching the main light can drag the ring along with it, so put the ring back
        if let top { try await call("bg_set_power", [top.on ? "on" : "off", "smooth", 400]) }
    }

    func setTop(_ g: Glow) async throws {
        guard g.on else {
            try await call("bg_set_power", ["off", "smooth", 400])
            return
        }
        try await call("bg_set_power", ["on", "smooth", 400])
        try await call("bg_set_hsv", [i(g.hue, 0, 359), i(g.sat, 0, 100), "smooth", 400])
        try await call("bg_set_bright", [i(g.bright, 1, 100), "smooth", 400])
    }

    func apply(_ s: RoomState, wasFlowing: Bool) async throws {
        if wasFlowing { _ = try? await call("bg_stop_cf") }
        try await setMain(s.main, topStays: nil)
        try await setTop(s.top)
        if s.flow && s.top.on {
            let b = i(s.top.bright, 1, 100)
            let step = [0xFF00AA, 0x7A00FF, 0x0060FF, 0x00FFC8, 0x38FF00, 0xFFB000, 0xFF2000]
                .map { "1600,1,\($0),\(b)" }.joined(separator: ",")
            try await call("bg_start_cf", [0, 0, step])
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
        var cmds: [(String, [Any])] = []
        if old?.on != true { cmds.append(("bg_set_power", ["on", "sudden", 0])) }
        if old == nil || old!.hue != new.hue || old!.sat != new.sat {
            cmds.append(("bg_set_hsv", [i(new.hue, 0, 359), i(new.sat, 0, 100), "smooth", 120]))
        }
        if old == nil || old!.bright != new.bright {
            cmds.append(("bg_set_bright", [i(new.bright, 1, 100), "smooth", 120]))
        }
        try await send(cmds)
    }

    func step(main new: MainLight, from old: MainLight?) async throws {
        var cmds: [(String, [Any])] = []
        if old?.on != true { cmds.append(("set_power", ["on", "sudden", 0, 1])) }
        if old == nil || old!.kelvin != new.kelvin {
            cmds.append(("set_ct_abx", [i(new.kelvin, 2700, 6500), "smooth", 120]))
        }
        if old == nil || old!.bright != new.bright {
            cmds.append(("set_bright", [i(new.bright, 1, 100), "smooth", 120]))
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
