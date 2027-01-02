import AppIntents
import Foundation

struct RoomError: Error, CustomLocalizedStringResourceConvertible {
    var text: String
    var localizedStringResource: LocalizedStringResource { "\(text)" }
}

private func run(_ s: RoomState, mood: String?, parts: Set<Part> = Set(Part.allCases)) async throws {
    let r = await RoomControl.apply(s, mood: mood, parts: parts)
    if r.allFailed || (parts == [.top] && r.lampError != nil) { throw RoomError(text: "לא הצלחתי להגיע לאורות. האייפון מחובר לרשת של הבית?") }
}

struct MoodEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "מצב"
    static var defaultQuery = MoodQuery()
    var id: String
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct MoodQuery: EntityStringQuery {
    private var all: [MoodEntity] { RoomStore.shared.moods.map { MoodEntity(id: $0.id, name: $0.name) } }
    func entities(for ids: [String]) async throws -> [MoodEntity] { all.filter { ids.contains($0.id) } }
    func entities(matching s: String) async throws -> [MoodEntity] { all.filter { $0.name.contains(s) } }
    func suggestedEntities() async throws -> [MoodEntity] { all }
}

struct SetMoodIntent: AppIntent {
    static var title: LocalizedStringResource = "הפעלת מצב"
    static var description = IntentDescription("משנה את כל האורות בחדר למצב שבחרת")
    @Parameter(title: "מצב") var mood: MoodEntity
    static var parameterSummary: some ParameterSummary { Summary("הפעל מצב \(\.$mood)") }

    init() {}
    init(_ m: Mood) { mood = MoodEntity(id: m.id, name: m.name) }

    func perform() async throws -> some IntentResult {
        guard let m = RoomStore.shared.moods.first(where: { $0.id == mood.id }) else {
            throw RoomError(text: "המצב הזה כבר לא קיים")
        }
        try await run(m.state, mood: m.id)
        return .result()
    }
}

/// A mood's tile in the widget: a second tap on the mood that is lit puts everything out.
/// Siri and Shortcuts use SetMoodIntent, where asking twice must not do that.
struct ToggleMoodIntent: AppIntent {
    static var title: LocalizedStringResource = "מצב מהווידג'ט"
    static var isDiscoverable = false
    @Parameter(title: "מצב") var id: String
    init() {}
    init(_ m: Mood) { id = m.id }

    func perform() async throws -> some IntentResult {
        let store = RoomStore.shared
        var s = store.state
        if store.currentMood == id, s.main.on || s.top.on || s.tv.on {
            s.main.on = false; s.top.on = false; s.tv.on = false; s.flow = false
            try await run(s, mood: nil)
        } else if let m = store.moods.first(where: { $0.id == id }) {
            try await run(m.state, mood: m.id)
        }
        return .result()
    }
}

enum NamedColor: String, AppEnum, CaseIterable {
    case red, orange, yellow, green, turquoise, blue, purple, pink, white
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "צבע"
    static var caseDisplayRepresentations: [NamedColor: DisplayRepresentation] = [
        .red: "אדום", .orange: "כתום", .yellow: "צהוב", .green: "ירוק", .turquoise: "טורקיז",
        .blue: "כחול", .purple: "סגול", .pink: "ורוד", .white: "לבן",
    ]
    var hueSat: (Double, Double) {
        switch self {
        case .red: return (0, 100)
        case .orange: return (22, 100)
        case .yellow: return (48, 95)
        case .green: return (120, 95)
        case .turquoise: return (172, 90)
        case .blue: return (228, 95)
        case .purple: return (272, 90)
        case .pink: return (325, 75)
        case .white: return (40, 8)
        }
    }
}

enum LightTarget: String, AppEnum {
    case both, top, tv
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "איפה"
    static var caseDisplayRepresentations: [LightTarget: DisplayRepresentation] = [
        .both: "תקרה וטלוויזיה", .top: "תקרה", .tv: "טלוויזיה",
    ]
}

struct SetColorIntent: AppIntent {
    static var title: LocalizedStringResource = "שינוי צבע"
    static var description = IntentDescription("משנה את הצבע העליון, את הטלוויזיה, או את שניהם")
    @Parameter(title: "צבע") var color: NamedColor
    @Parameter(title: "איפה", default: .both) var target: LightTarget
    static var parameterSummary: some ParameterSummary { Summary("צבע \(\.$color) ב\(\.$target)") }

    init() {}
    init(_ c: NamedColor, _ t: LightTarget = .both) { color = c; target = t }

    func perform() async throws -> some IntentResult {
        var s = RoomStore.shared.state
        let (h, sa) = color.hueSat
        let wasFlowing = s.flow
        s.flow = false
        let w: Double? = color == .white ? 4000 : nil
        if target != .tv { s.top = Glow(on: true, hue: h, sat: sa, bright: max(20, s.top.bright), white: w) }
        if target != .top { s.tv = Glow(on: true, hue: h, sat: sa, bright: max(20, s.tv.bright), white: w) }
        // The main light is left as it is; someone may have changed it from HomeKit
        try await run(s, mood: nil, parts: wasFlowing || target == .both ? [.top, .tv] : target == .top ? [.top] : [.tv])
        return .result()
    }
}

struct AllOffIntent: AppIntent {
    static var title: LocalizedStringResource = "כיבוי הכול"
    static var description = IntentDescription("מכבה את המנורה, את הצבע העליון ואת הטלוויזיה")
    func perform() async throws -> some IntentResult {
        var s = RoomStore.shared.state
        s.main.on = false; s.top.on = false; s.tv.on = false; s.flow = false
        try await run(s, mood: nil)
        return .result()
    }
}

/// Control Center switch for the ceiling lamp's coloured ring
struct ToggleTopIntent: SetValueIntent {
    static var title: LocalizedStringResource = "צבע עליון"
    @Parameter(title: "דולק") var value: Bool
    func perform() async throws -> some IntentResult {
        var s = RoomStore.shared.state
        s.top.on = value
        let parts: Set<Part> = s.flow ? [.top, .tv] : [.top]
        s.flow = false
        try await run(s, mood: nil, parts: parts)
        return .result()
    }
}

/// One of the user's own colours, from the widget
struct SetPaintIntent: AppIntent {
    static var title: LocalizedStringResource = "צבע מהשורה שלי"
    static var isDiscoverable = false
    @Parameter(title: "מספר") var index: Int
    init() {}
    init(_ i: Int) { index = i }

    func perform() async throws -> some IntentResult {
        let p = RoomStore.shared.paints
        guard p.indices.contains(index) else { return .result() }
        var s = RoomStore.shared.state
        s.flow = false
        s.top = Glow(on: true, hue: p[index].hue, sat: p[index].sat, bright: max(20, s.top.bright), white: p[index].white)
        s.tv = Glow(on: true, hue: p[index].hue, sat: p[index].sat, bright: max(20, s.tv.bright), white: p[index].white)
        try await run(s, mood: nil, parts: [.top, .tv])
        return .result()
    }
}

struct SunriseIntent: AppIntent {
    static var title: LocalizedStringResource = "זריחה"
    static var description = IntentDescription("אור שמתחזק לאט מאור ירח ועד אור בוקר. מתאים לאוטומציה של השעון המעורר.")
    @Parameter(title: "משך בדקות", description: "ריק: לפי ההגדרות באפליקציה", inclusiveRange: (1, 60)) var minutes: Int?
    static var parameterSummary: some ParameterSummary { Summary("זריחה") { \.$minutes } }

    func perform() async throws -> some IntentResult {
        do { try await RoomControl.sunrise(minutes: minutes.map(Double.init)) }
        catch { throw RoomError(text: "לא הצלחתי להגיע למנורה. האייפון מחובר לרשת של הבית?") }
        return .result()
    }
}

struct FallAsleepIntent: AppIntent {
    static var title: LocalizedStringResource = "טיימר שינה"
    static var description = IntentDescription("האור בתקרה יורד לאט ונכבה. הטלוויזיה נכבית מיד.")
    @Parameter(title: "משך בדקות", description: "ריק: לפי ההגדרות באפליקציה", inclusiveRange: (1, 120)) var minutes: Int?
    static var parameterSummary: some ParameterSummary { Summary("טיימר שינה") { \.$minutes } }

    func perform() async throws -> some IntentResult {
        do { try await RoomControl.fallAsleep(minutes: minutes.map(Double.init)) }
        catch { throw RoomError(text: "לא הצלחתי להגיע למנורה. האייפון מחובר לרשת של הבית?") }
        return .result()
    }
}
