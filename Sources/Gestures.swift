import SwiftUI
import AppKit

// ---- what each gesture on the notch does (Settings > Gestures) ----

struct GestureAction: Identifiable {
    let id: String
    let name: String
    let icon: String
}
let gestureActions = [GestureAction(id: "next", name: "Next song", icon: "forward.fill"),
                      GestureAction(id: "prev", name: "Previous song", icon: "backward.fill"),
                      GestureAction(id: "playpause", name: "Play / pause", icon: "playpause.fill"),
                      GestureAction(id: "volup", name: "Volume up", icon: "speaker.wave.3.fill"),
                      GestureAction(id: "voldown", name: "Volume down", icon: "speaker.wave.1.fill"),
                      GestureAction(id: "mute", name: "Mute / unmute", icon: "speaker.slash.fill"),
                      GestureAction(id: "none", name: "Nothing", icon: "nosign")]

func actionInfo(_ id: String) -> GestureAction {
    return gestureActions.first { $0.id == id } ?? gestureActions[gestureActions.count - 1]
}

func gestSetting(_ key: String, _ def: String) -> String {
    return UserDefaults.standard.string(forKey: "gest." + key) ?? def
}
func gestNumber(_ key: String) -> Double {
    let v = UserDefaults.standard.double(forKey: "gest." + key)
    return v > 0 ? v : 1
}

func doGesture(_ action: String) {
    switch action {
    case "next", "prev": if !model.np.title.isEmpty { model.media(action) }
    case "playpause": model.media(model.np.title.isEmpty ? "resume" : "playpause")
    case "volup": island.nudgeVolume(4)
    case "voldown": island.nudgeVolume(-4)
    case "mute":
        if let (v, mute, dev) = macVolume() { setMacMute(dev, v < 0.005 || !mute); model.checkVolume() }
    default: break
    }
}

// ---- the settings page ----
struct GesturesPage: View {
    @AppStorage("gest.left") var left = "next"
    @AppStorage("gest.right") var right = "prev"
    @AppStorage("gest.vertical") var vertical = "volume"
    @AppStorage("gest.up") var up = "playpause"
    @AppStorage("gest.down") var down = "none"
    @AppStorage("gest.wheel") var wheel = "volume"
    @AppStorage("gest.swipeSens") var sens = 1.0
    @AppStorage("gest.volSpeed") var volSpeed = 1.0
    @AppStorage("gest.invert") var invert = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    GestureRow(symbol: "arrow.left", title: "Swipe left", detail: "Two fingers, sideways, on the notch", selection: $left)
                    GestureRow(symbol: "arrow.right", title: "Swipe right", detail: "Two fingers, sideways, on the notch", selection: $right)
                } header: {
                    SectionTitle("Sideways")
                }
                Section {
                    Picker(selection: $vertical) {
                        Text("Changes the volume").tag("volume")
                        Text("Does an action").tag("actions")
                        Text("Nothing").tag("none")
                    } label: {
                        GestureLabel(symbol: "arrow.up.arrow.down", title: "Swipe up or down", detail: "Two fingers, up or down, on the notch")
                    }
                    if vertical == "volume" {
                        SpeedSlider(title: "Volume speed", value: $volSpeed, low: "Slow", high: "Fast")
                        Toggle("Reverse up and down", isOn: $invert)
                    }
                    if vertical == "actions" {
                        GestureRow(symbol: "arrow.up", title: "Swipe up", detail: "", selection: $up)
                        GestureRow(symbol: "arrow.down", title: "Swipe down", detail: "", selection: $down)
                    }
                } header: {
                    SectionTitle("Up and down")
                }
                Section {
                    Picker(selection: $wheel) {
                        Text("Changes the volume").tag("volume")
                        Text("Nothing").tag("none")
                    } label: {
                        GestureLabel(symbol: "computermouse.fill", title: "Mouse scroll wheel", detail: "Scrolling with the pointer on the notch")
                    }
                } header: {
                    SectionTitle("Mouse")
                }
                Section {
                    SpeedSlider(title: "Swipe distance", value: $sens, low: "Longer", high: "Shorter")
                } header: {
                    SectionTitle("Feel")
                } footer: {
                    Text("Gestures only work while the pointer is on the notch. Each swipe does one job: a slightly diagonal swipe never changes the volume by mistake.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
    }
}

struct GestureLabel: View {
    let symbol: String
    let title: String
    let detail: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.purple.gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

struct GestureRow: View {
    let symbol: String
    let title: String
    let detail: String
    @Binding var selection: String
    var body: some View {
        Picker(selection: $selection) {
            ForEach(gestureActions) { a in Label(a.name, systemImage: a.icon).tag(a.id) }
        } label: {
            GestureLabel(symbol: symbol, title: title, detail: detail)
        }
    }
}

struct SpeedSlider: View {
    let title: String
    @Binding var value: Double
    let low: String
    let high: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Button(action: { value = 1 }) { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.borderless).help("Back to normal")
                    .opacity(abs(value - 1) > 0.01 ? 1 : 0)
            }
            HStack(spacing: 10) {
                Text(low).font(.caption).foregroundStyle(.secondary).frame(width: 48, alignment: .leading)
                Slider(value: $value, in: 0.5...2)
                Text(high).font(.caption).foregroundStyle(.secondary).frame(width: 48, alignment: .trailing)
            }
        }
    }
}

// ---- preview: fingers swiping under a notch, and what happens ----
struct GesturePreview: View {
    @AppStorage("gest.left") var left = "next"
    @AppStorage("gest.right") var right = "prev"
    @AppStorage("gest.vertical") var vertical = "volume"
    @AppStorage("gest.up") var up = "playpause"
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 7.5)
            let seg = min(2, Int(t / 2.5))
            let local = t - Double(seg) * 2.5
            let p = smooth((local - 0.3) / 0.9)                       // how far the fingers have moved
            let fade = min(smooth((local - 0.05) / 0.25), 1 - smooth((local - 1.7) / 0.4))
            let dir: (CGFloat, CGFloat) = seg == 0 ? (-1, 0) : (seg == 1 ? (1, 0) : (0, -1))
            let gestureName = seg == 0 ? "Swipe left" : (seg == 1 ? "Swipe right" : "Swipe up")
            let action: GestureAction = seg == 0 ? actionInfo(left) : (seg == 1 ? actionInfo(right) :
                (vertical == "volume" ? GestureAction(id: "vol", name: "Volume up", icon: "speaker.wave.3.fill")
                 : (vertical == "actions" ? actionInfo(up) : actionInfo("none"))))
            let done = local > 1.15 && local < 2.3
            VStack(spacing: 10) {
                // the notch, showing the result once the swipe has gone far enough
                HStack(spacing: 0) {
                    HStack {
                        Spacer(minLength: 0)
                        Image(systemName: done ? action.icon : "music.note")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(done ? Color.black.opacity(0.85) : amber)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(done ? amber : Color.clear))
                    }
                    .frame(width: 90)
                    .padding(.trailing, 6)
                    Color.clear.frame(width: 150)
                    HStack {
                        if done { Text(action.name).font(mono(12.5, .semibold)).foregroundColor(.white).lineLimit(1) }
                        else { Waveform(hex: accentHex, live: false).frame(width: 22, height: 16) }
                        Spacer(minLength: 0)
                    }
                    .frame(width: 130)
                    .padding(.leading, 6)
                }
                .frame(height: 32)
                .padding(.horizontal, 8)
                .background(IslandShape(bottom: 10).fill(Color.black))
                .animation(.easeOut(duration: 0.2), value: done)
                // two fingers
                ZStack {
                    HStack(spacing: 14) {
                        Circle().fill(Color.white.opacity(0.85)).frame(width: 18, height: 18)
                        Circle().fill(Color.white.opacity(0.85)).frame(width: 18, height: 18)
                    }
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                    .offset(x: dir.0 * 70 * CGFloat(p), y: dir.1 * 22 * CGFloat(p))
                    .opacity(fade)
                }
                .frame(height: 46)
                Text(gestureName + "  \u{2192}  " + action.name)
                    .font(.system(size: 11, weight: .semibold)).foregroundColor(Color.white.opacity(0.85))
            }
        }
    }
    func smooth(_ x: Double) -> Double {
        let c = min(max(x, 0), 1)
        return c * c * (3 - 2 * c)
    }
}
