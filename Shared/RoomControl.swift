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

    /// Sets the whole room; both lights change at the same time
    @discardableResult
    static func apply(_ s: RoomState, mood: String?) async -> Outcome {
        await syncHosts()
        let was = RoomStore.shared.state.flow
        RoomStore.shared.state = s
        RoomStore.shared.currentMood = mood
        async let a = attempt { try await lamp.apply(s, wasFlowing: was) }
        async let b = attempt { try await tv.apply(s.tv, flow: s.flow) }
        let r = await Outcome(lampError: a, tvError: b)
        reloadWidgets()
        return r
    }

    static func reloadWidgets() {
        #if os(iOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
