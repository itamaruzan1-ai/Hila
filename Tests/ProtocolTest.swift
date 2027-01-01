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
            try await y.apply(m.state)
            if !m.state.flow { await y.settle(main: m.state.main, top: m.state.top) }
            s = try await y.read(into: m.state)
            check(s.main.on == m.state.main.on && (!s.main.on || s.main == m.state.main) && s.top == m.state.top && s.flow == m.state.flow, "mood \(m.id) reads back from the lamp")
            try await c.apply(m.state.tv, flow: m.state.flow ? .beat : nil)
            let (g, f) = try await c.read(into: m.state.tv)
            check(g.on == m.state.tv.on && f == m.state.flow && (!g.on || f || g == m.state.tv), "mood \(m.id) reads back from the TV")
        }
        try await y.stopFlow()
        try await y.setTop(Glow(hue: 5, sat: 50, bright: 50))
        let before = WireLog.shared.sent
        try await y.setTop(Glow(hue: 200, sat: 70, bright: 20))
        check(WireLog.shared.sent == before + 1, "colour and brightness change in one command")
        let pink = Glow(hue: 312, sat: 80, bright: 33), warm = Glow(bright: 44, white: 2700)
        for g in [pink, warm] {
            try await y.setTop(g)
            await y.settle(main: nil, top: g)
            check(try await y.read(into: RoomState(top: g)).top == g, "ring reads back \(g.white == nil ? "colour" : "white")")
            try await c.apply(g)
            check(try await c.read(into: g).0 == g, "strip reads back \(g.white == nil ? "colour" : "white")")
        }
        for t in Tempo.allCases {
            var p = Mood.builtIn[4].state
            p.tempo = t
            try await y.apply(p)
            try await c.apply(p.tv, flow: t)
            check(try await c.read(into: p.tv).flowing, "party at tempo \(t)")
        }
        for k in [2700.0, 4000, 6500] {
            try await c.apply(Glow(bright: 60, white: k))
            check(try await c.read(into: Glow()).0.white == nil, "white \(Int(k)) is mixed from colours on the strip")
        }
        async let older: Void = y.settle(main: nil, top: pink)
        try await Task.sleep(nanoseconds: 100_000_000)
        try await y.setTop(warm)
        await y.settle(main: nil, top: warm)
        await older
        check(try await y.read(into: s).top.white == 2700, "an older settle does not undo a newer colour")
        for i in 0..<200 { try await y.setTop(Glow(hue: Double(i), sat: 50, bright: 50)) }
        check(true, "200 commands pass the quota")
        await y.startLive()
        check(await y.isLive, "lamp connected back for live dragging")
        var old: Glow?
        for i in 0..<100 {
            let g = Glow(hue: Double(i * 3), sat: 100, bright: 70)
            try await y.step(top: g, from: old)
            old = g
        }
        try await Task.sleep(nanoseconds: 300_000_000)
        check(abs(try await y.read(into: s).top.hue - 297) < 1, "last live step arrived")
        await y.stopLive()
        let red = Glow(hue: 0, sat: 100, bright: 10)
        try await y.setTop(red)
        await y.settle(main: nil, top: red)
        check(try await y.read(into: RoomState(top: red)).top == red, "ordinary commands after live")
        check(await Scanner.probe("127.0.0.1", .lamp) != nil, "scanner recognises the lamp")
        check(await Scanner.probe("127.0.0.1", .strip) != nil, "scanner recognises the strip")
        let t = Date()
        check(await Scanner.probe("127.0.0.2", .lamp) == nil && Date().timeIntervalSince(t) < 2, "empty address gives up")
        do { try await Yeelight(host: "127.0.0.1", port: 9).stopFlow(); check(false, "dead lamp") } catch { check(true, "dead lamp reports: \(error.localizedDescription)") }
    }
}
