import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// The two lights, and the operations the app, Siri and the widgets have in common
enum RoomControl {
    static let lamp = Yeelight(host: RoomStore.shared.lampHost)
    static let tv = CozyLife(host: RoomStore.shared.tvHost)

    struct Outcome {
        var lampError: Error?
        var tvError: Error?
        var allFailed: Bool { lampError != nil && tvError != nil }
    }

    private static func attempt(_ f: () async throws -> Void) async -> Error? {
        do { try await f(); return nil } catch { return error }
    }

    static func syncHosts() async {
        await lamp.setHost(RoomStore.shared.lampHost)
        await tv.setHost(RoomStore.shared.tvHost)
    }

    /// Sets the room, or only some of its lights; all change at the same time
    @discardableResult
    static func apply(_ s: RoomState, mood: String?, parts: Set<Part> = Set(Part.allCases)) async -> Outcome {
        await syncHosts()
        let old = RoomStore.shared.state
        if s.flow && !old.flow { RoomStore.shared.beforeParty = old }
        RoomStore.shared.state = s
        RoomStore.shared.currentMood = mood
        async let a = attempt { 
            guard parts != [.tv] else { return }
            try await lamp.apply(s, parts: parts)
            if !s.flow { await lamp.settle(main: parts.contains(.main) ? s.main : nil, top: parts.contains(.top) ? s.top : nil) }
        }
        async let b = attempt { if parts.contains(.tv) { try await tv.apply(s.tv, flow: s.flow ? s.tempo ?? .beat : nil) } }
        let r = await Outcome(lampError: a, tvError: b)
        reloadWidgets()
        return r
    }

    static func reloadWidgets() {
        #if os(iOS)
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
        #endif
    }
}
