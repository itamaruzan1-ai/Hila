import Foundation

/// The CozyLife LED behind the TV, spoken to directly on the home network (TCP 5555).
/// Attributes: 1 power, 2 mode (0 colour, 1 effect), 3 warmth, 4 brightness 0-1000, 5 hue 0-360, 6 saturation 0-1000.
actor CozyLife {
    static let port: UInt16 = 5555

    private(set) var host: String
    private let portNumber: UInt16
    private var client: LineClient?
    private var opening: Task<LineClient, Error>?
    private var lastSN = 0
    private var onChange: (() -> Void)?
    /// Whether this strip has white LEDs (attribute 3); learned on the first read
    private var hasWhite: Bool?

    init(host: String, port: UInt16 = CozyLife.port) {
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
    }

    private func ensure(timeout: Double) async throws -> LineClient {
        if let c = client, c.isAlive { return c }
        if let t = opening { return try await t.value }
        guard !host.isEmpty else { throw LampError.noAddress }
        let c = LineClient(host: host, port: portNumber, idKey: "sn")
        let f = onChange
        c.onEvent = { if $0["cmd"] as? Int == 10 { f?() } }
        let t = Task { try await c.open(timeout: timeout); return c }
        opening = t
        defer { opening = nil }
        let ready = try await t.value
        client = ready
        return ready
    }

    private func call(_ cmd: Int, _ msg: [String: Any], timeout: Double = 2.5) async throws -> [String: Any] {
        var last: Error = LampError.notReachable
        for _ in 0..<2 {
            do {
                let c = try await ensure(timeout: timeout)
                lastSN = max(lastSN + 1, Int(Date().timeIntervalSince1970 * 1000))
                let sn = "\(lastSN)"
                let r = try await c.request(["cmd": cmd, "pv": 0, "sn": sn, "msg": msg], id: sn)
                if let code = r["res"] as? Int, code != 0 { throw LampError.rejected("\(code)") }
                return r["msg"] as? [String: Any] ?? [:]
            } catch let e as LampError {
                if case .rejected = e { throw e }
                client?.close()
                client = nil
                last = e
            }
        }
        throw last
    }

    func info() async throws -> [String: Any] { try await call(0, [:]) }

    private func set(_ data: [String: Any]) async throws {
        _ = try await call(3, ["attr": data.keys.compactMap { Int($0) }.sorted(), "data": data])
    }

    func read(into g: Glow) async throws -> (Glow, flowing: Bool) {
        let d = try await call(2, ["attr": [0]])["data"] as? [String: Any] ?? [:]
        func n(_ k: String) -> Double? { (d[k] as? NSNumber)?.doubleValue }
        var g = g
        if let p = n("1") { g.on = p > 0 }
        if let b = n("4"), b <= 1000 { g.bright = max(1, b / 10) }
        hasWhite = n("3") != nil
        // 65535 means "not in use", but not every strip clears the old colour when it shows white
        if let k = g.white, let t = n("3"), t <= 1000, abs(2700 + t * 3.8 - k) < 5 {
            // still the white we set
        } else if let h = n("5"), let s = n("6"), h <= 360, s <= 1000 {
            // A strip without white LEDs shows our whites as a pale colour; keep calling it white
            if let k = g.white, hasWhite == false, Self.pale(k) == (Int(h), Int(s)) { g.white = k }
            else { g.paint(hue: h, sat: s / 10) }
        } else if let t = n("3"), t <= 1000 { g.white = 2700 + t * 3.8 }
        return (g, (n("2") ?? 0) > 0)
    }

    private static func pale(_ kelvin: Double) -> (Int, Int) {
        let t = min(1, max(0, (kelvin - 2700) / 3800))
        return t < 0.75 ? (30, Int((1 - t / 0.75) * 550)) : (215, Int((t - 0.75) / 0.25 * 150))
    }

    func apply(_ g: Glow, flow: Bool = false) async throws {
        guard g.on else { return try await set(["1": 0]) }
        let b = Int((min(100, max(1, g.bright)) * 10).rounded())
        if flow {
            // Operator 03, then seven colours as HHHH SSSS TTTT
            let scene = "03" + [325, 269, 217, 167, 107, 41, 8]
                .map { String(format: "%04X03E8FFFF", $0) }.joined()
            return try await set(["1": 1, "2": 1, "4": b, "7": scene, "8": 500])
        }
        if let k = g.white {
            if hasWhite == nil { _ = try await read(into: g) }
            if hasWhite == true {
                return try await set(["1": 1, "2": 0, "4": b, "3": Int(min(1000, max(0, (k - 2700) / 3.8)).rounded())])
            }
            let (h, s) = Self.pale(k)
            return try await set(["1": 1, "2": 0, "4": b, "5": h, "6": s])
        }
        try await set(["1": 1, "2": 0, "4": b,
                       "5": Int(g.hue.rounded()) % 360,
                       "6": Int((min(100, max(0, g.sat)) * 10).rounded())])
    }
}
