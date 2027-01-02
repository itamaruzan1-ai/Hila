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
    var title: String {
        switch self {
        case .slow: return "רגוע"
        case .beat: return "קצבי"
        case .wild: return "טירוף"
        }
    }
    /// Milliseconds from one colour to the next in the lamp. The light always glides and never
    /// goes dark in between, also at the fastest: flicker is unsafe for photosensitive people.
    var step: Int {
        switch self {
        case .slow: return 4500
        case .beat: return 1500
        case .wild: return 500
        }
    }
    /// The strip's own speed setting, 0-1000
    var stripSpeed: Int {
        switch self {
        case .slow: return 250
        case .beat: return 550
        case .wild: return 850
        }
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
        return Mood.builtIn.map { m in
            var m = m
            if let s = o[m.id] { m.state = s }
            return m
        } + customMoods
    }
}
