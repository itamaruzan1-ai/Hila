import SwiftUI

@main
struct AviraApp: App {
    @StateObject private var model = RoomModel()
    @Environment(\.scenePhase) private var phase

    init() { RoomShortcuts.updateAppShortcutParameters() }

    var body: some Scene {
        WindowGroup {
            RoomView(model: model)
                .preferredColorScheme(.dark)
                .onChange(of: phase, initial: true) { _, p in
                    if p == .active { model.activate() }
                    if p == .background { model.deactivate() }
                }
        }
    }
}
