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
            check(s.main.on == m.state.main.on && (!s.main.on || s.main == m.state.main) && s.top.on == m.state.top.on && (!s.top.on || s.top == m.state.top) && s.flow == m.state.flow, "mood \(m.id) reads back from the lamp")
            try await c.apply(m.state.tv, flow: m.state.flow ? m.state.tempo ?? .beat : nil)
            let (g, f) = try await c.read(into: m.state.tv)
            check(g.on == m.state.tv.on && f == m.state.flow && (!g.on || f || g == m.state.tv), "mood \(m.id) reads back from the TV")
        }
        // A round that begins in the middle is as long as a whole one and goes on to the right colour
        let four = [(rgb: 0xFF0000, bright: 10), (rgb: 0x00FF00, bright: 20), (rgb: 0x0000FF, bright: 30), (rgb: 0xFFFFFF, bright: 40)]
        for turn in [0.0, 0.3, 45, 89.9, 90, 200, 359.9] {
            let v = Yeelight.round(four, at: turn, ms: 15000).map { $0.split(separator: ",").compactMap { Int($0) } }
            let next = four[(Int((turn / 90).rounded(turn.truncatingRemainder(dividingBy: 90) > 89 ? .up : .down)) + 1) % 4]
            check(v.map { $0[0] }.reduce(0, +) == 60000 && v[0][2] == next.rgb && v.allSatisfy { $0[0] >= 50 }, "round from \(turn)")
        }
        // The same run goes on when only the brightness changes, and starts over from another mood
        var wine = Mood.builtIn[5].state
        let t0 = Date(), first = Pace.next(wine, after: RoomState(), nil, now: t0), calmer = wine
        wine.top.bright = 50
        check(wine.isWine && first.turn(t0) == 0 && Pace.next(wine, after: calmer, first, now: t0 + 20) == first, "wine goes on at another brightness")
        check(Pace.next(Mood.builtIn[4].state, after: wine, first, now: t0 + 20).turn(t0 + 20) == 0, "the party starts anew after wine")
        try await c.apply(calmer.tv, flow: .wine)
        var dim = calmer.tv
        dim.bright = 12
        try await c.apply(dim, flow: .wine, goOn: true)
        let running = try await c.read(into: dim)
        check(running.flowing && running.0.bright == 12, "strip goes on at another brightness")

        // The colours of the wine mood stay between rose and amber all the way round
        for t in stride(from: 0.0, to: 360, by: 1) {
            let a = Wine.ring(turn: t, level: 20), b = Wine.tv(turn: t, level: 30)
            guard a.hue >= 330 || a.hue <= 32, b.hue <= 32, a.bright >= 14.9, a.bright <= 25.1 else { check(false, "wine at \(t): \(a) \(b)"); break }
        }
        check(true, "wine stays between rose and amber and breathes 15-25%")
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
        // Moonlight, in and out of it
        var room = RoomState()
        room.main = MainLight(on: true, kelvin: 3000, bright: 80)
        try await y.apply(room)
        await y.settle(main: room.main, top: room.top)
        room.main = MainLight(on: true, kelvin: 3000, bright: 25, moon: true)
        try await y.setMain(room.main, topStays: nil)
        check(try await y.read(into: RoomState()).main.isMoon, "moonlight is on")
        check(try await y.read(into: RoomState()).main.bright == 25, "moonlight has its own brightness")
        try await y.step(main: MainLight(on: true, bright: 60, moon: true), from: room.main)
        check(try await y.read(into: RoomState()).main.bright == 60, "moonlight follows the slider")
        room.main = MainLight(on: true, kelvin: 3000, bright: 40)
        try await y.setMain(room.main, topStays: nil)
        await y.settle(main: room.main, top: nil)
        let back = try await y.read(into: RoomState()).main
        check(!back.isMoon && back.bright == 40 && back.kelvin == 3000, "back to the ordinary light")

        // Going out by itself
        try await y.setTop(Glow(hue: 5, sat: 50, bright: 50))
        await y.settle(main: room.main, top: Glow(hue: 5, sat: 50, bright: 50), hold: 0.02)
        check(try await y.read(into: room).top.on, "ring is still on while it waits")
        check(try await y.call("get_prop", ["cron"]).first as? String == "1", "the lamp's own timer is set")
        try await Task.sleep(nanoseconds: 1_800_000_000)
        check(try await !y.read(into: room).top.on, "ring went out by itself")

        // Sunrise and falling asleep
        check(try await y.dawn(), "dawn ran undisturbed")
        check(try await y.read(into: RoomState()).main.bright == 100, "dawn is moonlight")
        try await y.rise(minutes: 0.02, bright: 60, kelvin: 4000, amber: Glow(hue: 30, sat: 66, bright: 60), hold: nil)
        try await Task.sleep(nanoseconds: 1_800_000_000)
        let up = try await y.read(into: RoomState())
        check(!up.main.isMoon && up.main.bright == 60 && up.main.kelvin == 4000 && up.top.on, "sunrise reached the morning light")
        try await y.sink(minutes: 0.02, from: up, amber: Glow(hue: 30, sat: 66))
        try await Task.sleep(nanoseconds: 1_800_000_000)
        let down = try await y.read(into: RoomState())
        check(!down.main.on && !down.top.on, "asleep: everything on the ceiling is out")
        async let older: Void = y.settle(main: nil, top: pink)
        try await Task.sleep(nanoseconds: 100_000_000)
        try await y.setTop(warm)
        await y.settle(main: nil, top: warm)
        await older
        check(try await y.read(into: s).top.white == 2700, "an older settle does not undo a newer colour")
        for i in 0..<200 { try await y.setTop(Glow(hue: Double(i), sat: 50, bright: 50)) }
        check(true, "200 commands pass the quota")
        await y.startLive(wait: true)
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
