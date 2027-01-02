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
                sunrise
                sleep
                untouched
                Section {
                    Toggle("שקשוק מכבה הכול", isOn: $model.shakeOff).tint(.orange)
                } footer: { Text("כשאווירה פתוחה על המסך. אחרי הכיבוי אפשר להחזיר את מה שדלק.") }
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

    // MARK: - By the clock

    private func head(_ art: String, _ title: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            Art.image(art).resizable().scaledToFit().frame(width: 50, height: 50)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 18, weight: .bold, design: .rounded))
                Text(text).font(.system(size: 14, design: .rounded)).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The light from beginning to end, as the room will see it
    private func course(_ stops: [Color], _ from: String, _ to: String) -> some View {
        VStack(spacing: 6) {
            LinearGradient(colors: stops, startPoint: .leading, endPoint: .trailing)
                .frame(height: 40).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            HStack { Text(from); Spacer(); Text(to) }
                .font(.system(size: 13, design: .rounded)).foregroundStyle(.secondary).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func amount(_ title: String, _ shown: String, _ v: Binding<Double>, _ r: ClosedRange<Double>, _ step: Double, _ tint: Color) -> some View {
        VStack(spacing: 6) {
            HStack { Text(title); Spacer(); Text(shown).fontWeight(.semibold).monospacedDigit() }
            Slider(value: v, in: r, step: step).tint(tint)
                .accessibilityLabel(title).accessibilityValue(shown)
        }
    }

    private static let night = Color(red: 0.07, green: 0.05, blue: 0.06)
    private static let ember = Color(red: 0.36, green: 0.19, blue: 0.08)
    private func lit(_ k: Double, _ bright: Double) -> Color {
        // Half brightness still looks bright to the eye
        MainLight.tint(k).opacity(0.25 + 0.75 * (bright / 100).squareRoot())
    }

    private var sunrise: some View {
        let t = model.timers
        return Section {
            head("sunrise", "זריחה", "אור שמתחזק לאט עם השעון המעורר")
            course([Self.night, Self.ember, MainLight.moonColor.opacity(0.75), lit((2700 + t.sunKelvin) / 2, t.sunBright * 0.5), lit(t.sunKelvin, t.sunBright)],
                   "צלצול: אור ירח", "אחרי \(Int(t.sunMinutes)) דק׳: \(Int(t.sunBright))%")
            amount("משך", "\(Int(t.sunMinutes)) דקות", $model.timers.sunMinutes, 5...45, 5, .orange)
            amount("עוצמה בסוף", "\(Int(t.sunBright))%", $model.timers.sunBright, 20...100, 10, .orange)
            Picker("גוון בסוף", selection: $model.timers.sunKelvin) {
                Text("חם").tag(2700.0)
                Text("טבעי").tag(4000.0)
                Text("אור יום").tag(6000.0)
            }
            .pickerStyle(.segmented)
            Button("נסה עכשיו, בחצי דקה") { model.trySunrise(); dismiss() }
                .frame(maxWidth: .infinity).tint(.orange)
        } footer: {
            Text("כדי לחבר לשעון המעורר: באפליקציית הקיצורים, באוטומציה של השעון המעורר, בוחרים את הפעולה \"זריחה\" של אווירה במקום הפעולה הקודמת.")
        }
    }

    private var sleep: some View {
        let t = model.timers, m = model.state.main
        let violet = Color(red: 0.66, green: 0.6, blue: 1)
        return Section {
            head("sleep", "טיימר שינה", "האור יורד לאט עד שהוא נכבה")
            course([lit(m.isMoon ? 2700 : m.kelvin, 70), MainLight.tint(2700).opacity(0.7), MainLight.moonColor.opacity(0.45), Self.ember, Self.night],
                   "עכשיו", "אחרי \(Int(t.sleepMinutes)) דק׳: כבוי")
            amount("משך", "\(Int(t.sleepMinutes)) דקות", $model.timers.sleepMinutes, 5...60, 5, violet)
            if model.sleepUntil != nil {
                Button("ביטול הטיימר") { model.cancelSleep() }.frame(maxWidth: .infinity).tint(violet)
            } else {
                Button("התחלה") { model.startSleep(); dismiss() }.frame(maxWidth: .infinity).tint(violet)
                    .disabled(!model.state.main.on && !model.state.top.on)
            }
        } footer: { Text("אפשר להפעיל גם בלחיצה ארוכה על \"כיבוי הכול\" במסך הראשי. התאורה של הטלוויזיה נכבית מיד.") }
    }

    private var untouched: some View {
        Section {
            Toggle(isOn: $model.timers.autoOff) { head("lamp-off", "כיבוי אוטומטי", "כששוכחים את אור התקרה דולק") }
                .tint(.orange)
                .onChange(of: model.timers.autoOff) { _, _ in model.retime() }
            if model.timers.autoOff {
                Picker("אחרי", selection: $model.timers.autoHours) {
                    ForEach([1.0, 2, 3, 4, 6, 8, 12], id: \.self) { h in
                        Text(h == 1 ? "שעה" : h == 2 ? "שעתיים" : "\(Int(h)) שעות").tag(h)
                    }
                }
                .onChange(of: model.timers.autoHours) { _, _ in model.retime() }
                LabeledContent("התראה לפני", value: "10 דקות")
            }
        } footer: { Text("הזמן נספר מהשינוי האחרון שנעשה באווירה. המנורה סופרת לבד, גם כשהאייפון לא בבית.") }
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
