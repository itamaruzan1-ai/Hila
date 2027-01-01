import AppIntents
import Foundation

struct RoomError: Error, CustomLocalizedStringResourceConvertible {
    var text: String
    var localizedStringResource: LocalizedStringResource { "\(text)" }
}

private func run(_ s: RoomState, mood: String?) async throws {
    let r = await RoomControl.apply(s, mood: mood)
    if r.allFailed { throw RoomError(text: "לא הצלחתי להגיע לאורות. האייפון מחובר לרשת של הבית?") }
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
        s.flow = false
        if target != .tv { s.top = Glow(on: true, hue: h, sat: sa, bright: max(20, s.top.bright)) }
        if target != .top { s.tv = Glow(on: true, hue: h, sat: sa, bright: max(20, s.tv.bright)) }
        try await run(s, mood: nil)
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
