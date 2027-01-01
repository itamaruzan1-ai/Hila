import SwiftUI

@main struct Draw {
    @MainActor static func main() {
        _ = NSApplication.shared
        let out = CommandLine.arguments[1]
        func shot(_ name: String, _ size: CGSize, _ model: RoomModel, _ part: Part = .top) {
            print("drawing", name); fflush(stdout)
            model.select(part)
            let r = ImageRenderer(content: RoomView(model: model, still: true)
                .frame(width: size.width, height: size.height).background(Color.ink).environment(\.colorScheme, .dark))
            r.scale = 2
            guard let i = r.cgImage else { print("no image", name); return }
            try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
        }
        // Inside the safe area of an iPhone 16 Pro and of an iPhone SE
        let big = CGSize(width: 402, height: 781), small = CGSize(width: 375, height: 647)
        for m in Mood.builtIn { shot("mood-\(m.id)", big, RoomModel(preview: m.state)) }
        shot("tv", big, RoomModel(preview: Mood.builtIn[2].state), .tv)
        shot("main", big, RoomModel(preview: Mood.builtIn[3].state), .main)
        shot("small", small, RoomModel(preview: Mood.builtIn[0].state))
        var off = RoomState(); off.main.on = false; off.top.on = false; off.tv.on = false
        shot("off", big, RoomModel(preview: off))
    }
}
