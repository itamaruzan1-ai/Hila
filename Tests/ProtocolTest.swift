import Foundation

func check(_ ok: Bool, _ what: String) {
    print(ok ? "ok  " : "FAIL", what)
    if !ok { exit(1) }
}

@main struct ProtocolTest {
    static func main() async throws {
        let y = Yeelight(host: "127.0.0.1"), c = CozyLife(host: "127.0.0.1")
        var s = try await y.read(into: RoomState())
        check(s.main.on && !s.top.on && s.top.hue == 240 && s.top.sat == 100, "read lamp, rgb mode")
        for m in Mood.builtIn {
            try await y.apply(m.state, wasFlowing: true)
            s = try await y.read(into: m.state)
            check(s.main.on == m.state.main.on && (!s.main.on || s.main == m.state.main) && s.top == m.state.top && s.flow == m.state.flow, "mood \(m.id) reads back from the lamp")
            try await c.apply(m.state.tv, flow: m.state.flow)
            let (g, f) = try await c.read(into: m.state.tv)
            check(g.on == m.state.tv.on && f == m.state.flow && (!g.on || f || g == m.state.tv), "mood \(m.id) reads back from the TV")
        }
        try await y.stopFlow()
        for i in 0..<70 { try await y.setTop(Glow(hue: Double(i), sat: 50, bright: 50)) }
        check(try await y.read(into: s).top.hue == 69, "over 200 commands pass the quota")
        await y.startLive()
        check(await y.isLive, "lamp connected back for live dragging")
        var old: Glow?
        for i in 0..<100 {
            let g = Glow(hue: Double(i * 3), sat: 90, bright: 70)
            try await y.step(top: g, from: old)
            old = g
        }
        try await Task.sleep(nanoseconds: 300_000_000)
        check(try await y.read(into: s).top.hue == 297, "last live step arrived")
        await y.stopLive()
        try await y.setTop(Glow(hue: 10, sat: 10, bright: 10))
        check(try await y.read(into: s).top.hue == 10, "ordinary commands after live")
        check(await Scanner.probe("127.0.0.1", .lamp) != nil, "scanner recognises the lamp")
        check(await Scanner.probe("127.0.0.1", .strip) != nil, "scanner recognises the strip")
        let t = Date()
        check(await Scanner.probe("127.0.0.2", .lamp) == nil && Date().timeIntervalSince(t) < 2, "empty address gives up")
        do { try await Yeelight(host: "127.0.0.1", port: 9).stopFlow(); check(false, "dead lamp") } catch { check(true, "dead lamp reports: \(error.localizedDescription)") }
    }
}
