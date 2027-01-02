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
        let pace = s.flow ? Pace.next(s, after: old, RoomStore.shared.pace) : nil
        let goOn = s.flow && old.flow && s.tempo == old.tempo && old.tv.on
        RoomStore.shared.pace = pace
        RoomStore.shared.state = s
        RoomStore.shared.sleepUntil = nil
        let hold = RoomStore.shared.timers.untouched
        RoomStore.shared.currentMood = mood
        async let a = attempt { 
            guard parts != [.tv] else { return }
            try await lamp.apply(s, hold: hold, pace: pace, parts: parts)
            if !s.flow { await lamp.settle(main: parts.contains(.main) ? s.main : nil, top: parts.contains(.top) ? s.top : nil, hold: hold) }
        }
        async let b = attempt { if parts.contains(.tv) { try await tv.apply(s.tv, flow: s.flow ? s.tempo ?? .beat : nil, goOn: goOn) } }
        let r = await Outcome(lampError: a, tvError: b)
        if r.lampError == nil { remind(s) }
        reloadWidgets()
        return r
    }

    /// Only the ceiling can switch itself off, so only it is announced
    static func remind(_ s: RoomState) {
        // The wine mood isn't interrupted; the light still goes out by itself
        Reminder.set(minutes: !s.isWine && (s.main.on || s.top.on) ? RoomStore.shared.timers.untouched : nil)
    }

    /// "Leave it on": the count starts again
    static func keepOn() async {
        await syncHosts()
        let s = RoomStore.shared.state
        if s.flow { await apply(s, mood: RoomStore.shared.currentMood); return }
        guard let now = try? await lamp.read(into: s) else { return }
        await lamp.settle(main: now.main, top: now.top, hold: RoomStore.shared.timers.untouched)
        remind(now)
    }

    static func allOff() async {
        var s = RoomStore.shared.state
        s.main.on = false; s.top.on = false; s.tv.on = false; s.flow = false
        await apply(s, mood: nil)
    }

    static let amber = Glow(hue: 30, sat: 66, bright: 60)

    /// A slow morning light. `minutes` nil takes the length from the settings.
    static func sunrise(minutes: Double? = nil, trial: Bool = false) async throws {
        await syncHosts()
        let store = RoomStore.shared, t = store.timers
        let length = minutes ?? t.sunMinutes
        if !trial {
            // An alarm that rings again after a snooze must not start over, and a room that
            // is already lit must not go dark
            let now = try await lamp.read(into: store.state)
            let starting = store.sunriseAt.map { Date().timeIntervalSince($0) < 60 } ?? false
            if now.main.on && (!now.main.isMoon || starting) { return }
        }
        var s = store.state
        s.flow = false
        s.main = MainLight(on: true, kelvin: t.sunKelvin, bright: t.sunBright)
        s.top = amber
        s.tv = amber
        s.tv.bright = 4
        store.state = s
        store.currentMood = nil
        store.sleepUntil = nil
        store.sunriseAt = trial ? nil : Date()
        let weak = s.tv
        Task { try? await tv.apply(weak) }
        guard try await lamp.dawn() else { return }
        try await lamp.rise(minutes: trial ? 0.35 : length, bright: t.sunBright, kelvin: t.sunKelvin, amber: amber, hold: t.untouched)
        Reminder.set(minutes: t.untouched.map { $0 + length })
        reloadWidgets()
    }

    /// The ceiling fades out by itself. The strip has no slow fade and no timer, so it goes first.
    static func fallAsleep(minutes: Double? = nil) async throws {
        await syncHosts()
        let store = RoomStore.shared
        let length = minutes ?? store.timers.sleepMinutes
        var s = (try? await lamp.read(into: store.state)) ?? store.state
        let wasFlow = store.state.flow
        s.flow = wasFlow
        var dark = s.tv
        dark.on = false
        let strip = dark
        Task { try? await tv.apply(strip) }
        try await lamp.sink(minutes: length, from: s, amber: amber)
        s.tv = dark
        s.flow = false
        store.state = s
        store.currentMood = nil
        store.sunriseAt = nil
        store.sleepUntil = Date().addingTimeInterval(length * 60)
        Reminder.set(minutes: nil)
        reloadWidgets()
    }

    static func reloadWidgets() {
        #if os(iOS)
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
        #endif
    }
}
