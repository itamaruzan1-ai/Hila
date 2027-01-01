import SwiftUI

/// Shows each screen in a real window and photographs it; works on machines without Metal
final class Shooter: NSObject, NSApplicationDelegate {
    @MainActor func applicationDidFinishLaunching(_: Notification) {
        Task { @MainActor in
            let out = CommandLine.arguments[1]
            func shot(_ name: String, _ size: CGSize, _ model: RoomModel) async {
                print("drawing", name); fflush(stdout)
                let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: 40, y: 0), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
                w.contentView = NSHostingView(rootView: RoomView(model: model, still: true)
                    .frame(width: size.width, height: size.height).background(Color.ink).environment(\.colorScheme, .dark))
                w.level = .floating
                w.makeKeyAndOrderFront(nil)
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                p.arguments = ["-x", "-o", "-l\(w.windowNumber)", "\(out)/\(name).png"]
                try? p.run(); p.waitUntilExit()
                w.orderOut(nil)
            }
            let big = CGSize(width: 402, height: 781), small = CGSize(width: 375, height: 647)
            for m in Mood.builtIn { await shot("mood-\(m.id)", big, RoomModel(preview: m.state)) }
            let main = RoomModel(preview: Mood.builtIn[2].state)
            main.part = .main
            await shot("part-main", big, main)
            await shot("small", small, RoomModel(preview: Mood.builtIn[0].state))
            var off = RoomState(); off.main.on = false; off.top.on = false; off.tv.on = false
            await shot("off", big, RoomModel(preview: off))
            exit(0)
        }
    }
}

@main struct Draw {
    @MainActor static func main() {
        let app = NSApplication.shared, d = Shooter()
        app.delegate = d
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
