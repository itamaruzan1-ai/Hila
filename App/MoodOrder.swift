import SwiftUI

/// The moods as a list, to drag into another order
struct MoodOrder: View {
    @ObservedObject var model: RoomModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.moods) { m in
                        HStack(spacing: 14) {
                            MoodArt(mood: m).frame(width: 40, height: 40)
                            Text(m.name).font(.system(size: 17, weight: .medium, design: .rounded))
                        }
                    }
                    .onMove { model.reorder($0, $1) }
                } footer: { Text("גוררים לפי הידית. שמונת הראשונים מופיעים בווידג'ט.") }
            }
            #if os(iOS)
            .environment(\.editMode, .constant(.active))
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationTitle("סדר המצבים")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("סיום") { dismiss() } } }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
    }
}

extension Notification.Name { static let shaken = Notification.Name("shaken") }

#if os(iOS)
extension UIWindow {
    /// Whatever the views don't use of a shake arrives at the window. Only while the app is on the screen.
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake { NotificationCenter.default.post(name: .shaken, object: nil) }
        super.motionEnded(motion, with: event)
    }
}
#endif
