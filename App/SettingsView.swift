import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: RoomModel
    @Environment(\.dismiss) private var dismiss
    @State private var lamp = RoomStore.shared.lampHost
    @State private var tv = RoomStore.shared.tvHost
    @State private var report = ""
    @State private var testing = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    row("מנורה", $lamp, model.lampLink)
                    row("טלוויזיה", $tv, model.tvLink)
                    Button {
                        model.setHosts(lamp: lamp, tv: tv)
                        Task {
                            await model.search()
                            lamp = RoomStore.shared.lampHost
                            tv = RoomStore.shared.tvHost
                        }
                    } label: {
                        HStack {
                            Text(model.scanning ? "מחפש ברשת..." : "חיפוש ברשת")
                            if model.scanning { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(model.scanning)
                } header: { Text("כתובות") } footer: {
                    Text("האפליקציה מוצאת את האורות לבד. אפשר גם להקליד כתובת ולסגור את המסך.")
                }

                if !model.found.isEmpty {
                    Section("נמצאו ברשת") {
                        ForEach(model.found) { d in
                            Button {
                                model.use(d)
                                if d.kind == .lamp { lamp = d.host } else { tv = d.host }
                            } label: {
                                HStack {
                                    Image(systemName: d.kind == .lamp ? "lamp.ceiling.fill" : "tv.fill")
                                    Text(d.detail)
                                    Spacer()
                                    Text(d.host).monospacedDigit().foregroundStyle(.secondary)
                                    if d.host == (d.kind == .lamp ? lamp : tv) { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    }
                }

                Section {
                    Button {
                        testing = true
                        Task { report = await model.report(); testing = false; copied = false }
                    } label: {
                        HStack { Text("בדיקת חיבור"); if testing { Spacer(); ProgressView() } }
                    }
                    .disabled(testing)
                    if !report.isEmpty {
                        Text(report).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                        #if os(iOS)
                        Button(copied ? "הועתק" : "העתקת התוצאה") { UIPasteboard.general.string = report; copied = true }
                        #endif
                    }
                } footer: {
                    Text("אם משהו לא מגיב, אפשר להעתיק את התוצאה ולשלוח. המנורה צריכה LAN Control דלוק באפליקציית Yeelight, ולאפליקציה הזו צריכה להיות הרשאת רשת מקומית בהגדרות האייפון.")
                }

                Section { } footer: {
                    Text("אווירה \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                        .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("הגדרות")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("סיום") { dismiss() } } }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
        .onDisappear {
            if lamp != RoomStore.shared.lampHost || tv != RoomStore.shared.tvHost { model.setHosts(lamp: lamp, tv: tv) }
        }
    }

    private func row(_ title: String, _ text: Binding<String>, _ l: Link) -> some View {
        HStack {
            Circle().fill(l == .ok ? .green : l == .searching ? .yellow : .red).frame(width: 8, height: 8)
            Text(title)
            Spacer()
            TextField("10.0.0.", text: text)
                .multilineTextAlignment(.trailing)
                .environment(\.layoutDirection, .leftToRight)
                .monospacedDigit()
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
                .frame(maxWidth: 150)
        }
    }
}
