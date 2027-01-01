import SwiftUI

@main struct Draw {
    @MainActor static func main() {
        _ = NSApplication.shared
        let out = CommandLine.arguments[1]
        func shot(_ name: String, _ size: CGSize, _ v: some View) {
            let r = ImageRenderer(content: v.frame(width: size.width, height: size.height).background(Color.ink).environment(\.colorScheme, .dark))
            print("drawing", name); fflush(stdout)
            r.scale = 2
            guard let i = r.cgImage else { print("no image", name); return }
            try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
        }
        // Inside the safe area of an iPhone 16 Pro and of an iPhone SE
        let big = CGSize(width: 402, height: 781), small = CGSize(width: 375, height: 647)
        for m in Mood.builtIn {
            let model = RoomModel(preview: m.state)
            shot("mood-\(m.id)", big, RoomView(model: model, still: true))
        }
        let main = RoomModel(preview: Mood.builtIn[2].state)
        main.part = .main
        shot("part-main", big, RoomView(model: main, still: true))
        shot("small", small, RoomView(model: RoomModel(preview: Mood.builtIn[0].state), still: true))
        var off = RoomState(); off.main.on = false; off.top.on = false; off.tv.on = false
        shot("off", big, RoomView(model: RoomModel(preview: off), still: true))
    }
}
