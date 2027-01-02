import Foundation

enum Part: String, CaseIterable { case top, main, tv }

/// A colour as the lamps understand it. hue 0-360, sat 0-100, bright 1-100.
struct Glow: Codable, Equatable, Hashable {
    var on = true
    var hue: Double = 250
    var sat: Double = 85
    var bright: Double = 80
    /// A true white in kelvin; nil means the colour above
    var white: Double?

    mutating func paint(hue h: Double, sat s: Double) { hue = h; sat = s; white = nil }

    /// Too light for white drawings on top of it
    var isPale: Bool {
        if white != nil { return true }
        let c = rgb
        let r = Double(c >> 16 & 255), g = Double(c >> 8 & 255), b = Double(c & 255)
        return 0.299 * r + 0.587 * g + 0.114 * b > 165
    }

    /// The pure colour at full value, as 0xRRGGBB
    var rgb: Int {
        func ch(_ n: Double) -> Int {
            let k: Double = (n + hue / 60).truncatingRemainder(dividingBy: 6)
            let dip: Double = max(0, min(k, min(4 - k, 1)))
            let v: Double = (1 - sat / 100 * dip) * 255
            return Int(v.rounded())
        }
        let r = ch(5), g = ch(3), b = ch(1)
        return (r << 16) | (g << 8) | b
    }
}

struct MainLight: Codable, Equatable, Hashable {
    var on = true
    var kelvin: Double = 4000
    var bright: Double = 100
    /// The lamp's separate moonlight mode, far weaker than 1% of the ordinary light. Its warmth is fixed.
    var moon: Bool?
    var isMoon: Bool { moon == true }
}

/// Everything about lights that change by the clock
struct Timers: Codable, Equatable {
    var sunMinutes = 10.0
    var sunBright = 60.0
    var sunKelvin = 4000.0
    var sleepMinutes = 20.0
    var autoOff = true
    var autoHours = 4.0
    /// Minutes until the lights go out by themselves; nil when that is switched off
    var untouched: Double? { autoOff ? autoHours * 60 : nil }
}

/// How fast the party's colours follow each other
enum Tempo: String, Codable, CaseIterable {
    case slow, beat, wild
    /// Not a party: a few warm colours that change hardly noticeably, and breathe
    case wine
    static let party: [Tempo] = [.slow, .beat, .wild]
    var title: String {
        switch self {
        case .slow: return "רגוע"
        case .beat: return "קצבי"
        case .wild: return "טירוף"
        case .wine: return "יין"
        }
    }
    /// Milliseconds from one colour to the next in the lamp. The light always glides and never
    /// goes dark in between, also at the fastest: flicker is unsafe for photosensitive people.
    var step: Int {
        switch self {
        case .slow: return 4500
        case .beat: return 1500
        case .wild: return 500
        case .wine: return 15000
        }
    }
    /// The strip's own speed setting, 0-1000
    var stripSpeed: Int {
        switch self {
        case .slow: return 250
        case .beat: return 550
        case .wild: return 850
        case .wine: return 80
        }
    }
    /// How many colours pass before the first one returns
    var colors: Int { self == .wine ? Wine.ceiling.count : 7 }
}

/// Where a run of changing colours is at any moment. It is kept with the room, so that a new
/// brightness, or opening the app again, carries on from the same colour.
struct Pace: Codable, Equatable {
    /// 0-360 is one whole round
    var base = 0.0
    var from: Date
    var speed: Double

    /// A new run. The wine mood first takes the usual fade to arrive at its first colour.
    init(_ t: Tempo, now: Date = Date()) {
        from = t == .wine ? now.addingTimeInterval(1.6) : now
        speed = Self.speed(t)
    }

    private static func speed(_ t: Tempo) -> Double { 360_000 / Double(t.step * t.colors) }

    func turn(_ now: Date) -> Double {
        (base + max(0, now.timeIntervalSince(from)) * speed).truncatingRemainder(dividingBy: 360)
    }

    /// The pace of `s` when it follows `old`: the same run goes on, also at another tempo
    static func next(_ s: RoomState, after old: RoomState, _ pace: Pace?, now: Date = Date()) -> Pace {
        let t = s.tempo ?? .beat
        guard let pace, old.flow, old.isWine == s.isWine else { return Pace(t, now: now) }
        if pace.speed == speed(t) { return pace }
        var p = Pace(t, now: now)
        p.base = pace.turn(now)
        p.from = now
        return p
    }
}

/// The colours of the wine mood
enum Wine {
    /// The ring: wine, deep red, amber, dark rose. Every second one is a little brighter: that is the breath.
    static let ceiling: [(hue: Double, sat: Double, breath: Double)] = [(346, 100, 0.75), (2, 100, 1.25), (28, 85, 0.75), (338, 80, 1.25)]
    /// The strip gets seven, all between red and amber. It isn't known which way around the wheel it fades,
    /// and from red to rose the long way would pass through green and blue.
    static let strip: [(hue: Int, sat: Int)] = [(28, 850), (14, 950), (2, 1000), (10, 1000), (24, 880), (6, 1000), (18, 920)]

    static func ring(_ i: Int, level: Double) -> Glow {
        let c = ceiling[i % ceiling.count]
        return Glow(hue: c.hue, sat: c.sat, bright: min(100, max(1, level * c.breath)))
    }

    /// `turn` is 0-360 for one whole round, as in the party
    static func ring(turn: Double, level: Double) -> Glow {
        let p = turn / 360 * Double(ceiling.count), i = Int(p)
        return blend(ring(i, level: level), ring(i + 1, level: level), p - Double(i))
    }
    static func tv(turn: Double, level: Double) -> Glow {
        let p = turn / 360 * Double(strip.count), i = Int(p), t = p - Double(i)
        let a = strip[i % strip.count], b = strip[(i + 1) % strip.count]
        return Glow(hue: Double(a.hue) * (1 - t) + Double(b.hue) * t,
                    sat: (Double(a.sat) * (1 - t) + Double(b.sat) * t) / 10, bright: level)
    }
    /// The short way around the wheel
    private static func blend(_ a: Glow, _ b: Glow, _ t: Double) -> Glow {
        var d = b.hue - a.hue
        if d > 180 { d -= 360 } else if d < -180 { d += 360 }
        return Glow(hue: (a.hue + d * t + 360).truncatingRemainder(dividingBy: 360),
                    sat: a.sat + (b.sat - a.sat) * t, bright: a.bright + (b.bright - a.bright) * t)
    }
}

/// One of the quick colours under the wheel
struct Paint: Codable, Hashable {
    var hue: Double
    var sat: Double
    var white: Double?

    func matches(_ g: Glow) -> Bool {
        guard g.on else { return false }
        if let w = white { return g.white.map { abs($0 - w) < 60 } == true }
        return g.white == nil && abs(g.hue - hue) < 1.5 && abs(g.sat - sat) < 1.5
    }
    var glow: Glow { Glow(hue: hue, sat: sat, white: white) }

    static let original: [Paint] = [
        Paint(hue: 30, sat: 66), // the owner's favourite amber
        Paint(hue: 30, sat: 20, white: 4000), Paint(hue: 220, sat: 12, white: 6500),
        Paint(hue: 0, sat: 100), Paint(hue: 28, sat: 100), Paint(hue: 150, sat: 90),
        Paint(hue: 228, sat: 95), Paint(hue: 285, sat: 85),
    ]
}

struct RoomState: Codable, Equatable, Hashable {
    var main = MainLight()
    var top = Glow()
    var tv = Glow(hue: 210, sat: 85, bright: 80)
    /// Colours drift slowly around the wheel (party)
    var flow = false
    var tempo: Tempo?

    var isWine: Bool { flow && tempo == .wine }
}

struct Mood: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var name: String
    /// Name of a 3D object from the art set; nil for the user's own moods
    var art: String?
    var state: RoomState

    var symbol: String {
        switch id {
        case "movie": return "movieclapper.fill"
        case "night": return "moon.stars.fill"
        case "sunset": return "sunset.fill"
        case "focus": return "book.fill"
        case "party": return "party.popper.fill"
        case "wine": return "wineglass.fill"
        case "calm": return "flame.fill"
        default: return "sparkles"
        }
    }

    static let builtIn: [Mood] = [
        Mood(id: "movie", name: "סרט", art: "movie", state: RoomState(
            main: MainLight(on: false, kelvin: 2700, bright: 20),
            top: Glow(hue: 232, sat: 92, bright: 25), tv: Glow(hue: 226, sat: 85, bright: 40))),
        Mood(id: "night", name: "לילה", art: "night", state: RoomState(
            main: MainLight(on: true, kelvin: 2700, bright: 20, moon: true),
            top: Glow(on: false, hue: 262, sat: 80, bright: 8), tv: Glow(on: false, hue: 262, sat: 80, bright: 10))),
        Mood(id: "sunset", name: "שקיעה", art: "sunset", state: RoomState(
            main: MainLight(on: true, kelvin: 2700, bright: 25),
            top: Glow(hue: 18, sat: 92, bright: 85), tv: Glow(hue: 335, sat: 80, bright: 75))),
        Mood(id: "focus", name: "ריכוז", art: "focus", state: RoomState(
            main: MainLight(on: true, kelvin: 5000, bright: 100),
            top: Glow(hue: 200, sat: 45, bright: 70), tv: Glow(hue: 200, sat: 45, bright: 50))),
        Mood(id: "party", name: "מסיבה", art: "party", state: RoomState(
            main: MainLight(on: false, kelvin: 4000, bright: 50),
            top: Glow(hue: 300, sat: 100, bright: 100), tv: Glow(hue: 190, sat: 100, bright: 100), flow: true)),
        Mood(id: "wine", name: "יין", art: "wine", state: RoomState(
            main: MainLight(on: false, kelvin: 2700, bright: 10),
            top: Glow(hue: 346, sat: 100, bright: 20), tv: Glow(hue: 28, sat: 85, bright: 30), flow: true, tempo: .wine)),
        Mood(id: "calm", name: "רגוע", art: "calm", state: RoomState(
            main: MainLight(on: true, kelvin: 2700, bright: 10),
            top: Glow(hue: 30, sat: 88, bright: 35), tv: Glow(hue: 24, sat: 88, bright: 30))),
    ]
}

/// Everything persistent lives in the App Group so the app, Siri and the widgets share it.
final class RoomStore {
    static let shared = RoomStore()
    private let d = UserDefaults(suiteName: AppGroup.name) ?? .standard

    private func get<T: Decodable>(_ k: String) -> T? {
        d.data(forKey: k).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    private func put<T: Encodable>(_ v: T, _ k: String) {
        d.set(try? JSONEncoder().encode(v), forKey: k)
    }

    var state: RoomState {
        get { get("state") ?? RoomState() }
        set { put(newValue, "state") }
    }
    var lampHost: String {
        get { d.string(forKey: "lampHost") ?? "10.0.0.18" }
        set { d.set(newValue, forKey: "lampHost") }
    }
    /// Empty until the LED is found on the network
    var tvHost: String {
        get { d.string(forKey: "tvHost") ?? "" }
        set { d.set(newValue, forKey: "tvHost") }
    }
    var linked: Bool {
        get { d.bool(forKey: "linked") }
        set { d.set(newValue, forKey: "linked") }
    }
    var currentMood: String? {
        get { d.string(forKey: "mood") }
        set { d.set(newValue, forKey: "mood") }
    }
    var timers: Timers {
        get { get("timers") ?? Timers() }
        set { put(newValue, "timers") }
    }
    /// When the running sunrise began, so that a snoozed alarm doesn't start it again
    var sunriseAt: Date? {
        get { d.object(forKey: "sunriseAt") as? Date }
        set { d.set(newValue, forKey: "sunriseAt") }
    }
    var sleepUntil: Date? {
        get { d.object(forKey: "sleepUntil") as? Date }
        set { d.set(newValue, forKey: "sleepUntil") }
    }
    var paints: [Paint] {
        get { get("paints") ?? Paint.original }
        set { put(newValue, "paints") }
    }
    /// What the room looked like before the party, to go back to
    var beforeParty: RoomState? {
        get { get("beforeParty") }
        set { put(newValue, "beforeParty") }
    }
    var pace: Pace? {
        get { get("pace") }
        set { put(newValue, "pace") }
    }
    /// The user's own order of the moods, by id
    var moodOrder: [String] {
        get { get("moodOrder") ?? [] }
        set { put(newValue, "moodOrder") }
    }
    var shakeOff: Bool {
        get { d.object(forKey: "shakeOff") as? Bool ?? true }
        set { d.set(newValue, forKey: "shakeOff") }
    }
    var customMoods: [Mood] {
        get { get("custom") ?? [] }
        set { put(newValue, "custom") }
    }
    /// Built-in moods the user re-tuned
    var overrides: [String: RoomState] {
        get { get("overrides") ?? [:] }
        set { put(newValue, "overrides") }
    }
    var moods: [Mood] {
        let o = overrides
        let all = Mood.builtIn.map { m in
            var m = m
            if let s = o[m.id] { m.state = s }
            return m
        } + customMoods
        let order = moodOrder
        // Whatever the order doesn't know yet comes last, as it was
        return order.compactMap { id in all.first { $0.id == id } } + all.filter { !order.contains($0.id) }
    }
}
