import SwiftUI
import AppKit
import AVFoundation
import IOBluetooth
import UniformTypeIdentifiers

// ---- helpers ----

// Runs a command-line tool and returns what it prints.
func runTool(_ path: String, _ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return "" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(data: data, encoding: .utf8) ?? ""
}

// Bluetooth on/off (the same switch Control Centre uses)
@_silgen_name("IOBluetoothPreferenceGetControllerPowerState") func btPowerGet() -> Int32
@_silgen_name("IOBluetoothPreferenceSetControllerPowerState") func btPowerSet(_ state: Int32)

var caffeinateProcess: Process? = nil
var timerWork: DispatchWorkItem? = nil
let dndShortcut = "Toggle Do Not Disturb"

func shortLeft(_ s: Double) -> String {
    let secs = max(0, Int(s.rounded(.up)))
    return secs < 60 ? "\(secs)s" : "\((secs + 59) / 60)m"
}

// ---- AirDrop and Share ----
func airDrop(_ urls: [URL]) {
    guard !urls.isEmpty else { return }
    guard let s = NSSharingService(named: .sendViaAirDrop), s.canPerform(withItems: urls) else {
        model.toast("exclamationmark.triangle.fill", "AirDrop isn't available")
        return
    }
    NSApp.activate(ignoringOtherApps: true)
    s.perform(withItems: urls)
}

func share(_ urls: [URL]) {
    guard let w = island.win, let v = w.contentView else { return }
    let p = w.mouseLocationOutsideOfEventStream
    NSApp.activate(ignoringOtherApps: true)
    NSSharingServicePicker(items: urls).show(relativeTo: NSRect(x: p.x, y: p.y, width: 1, height: 1), of: v, preferredEdge: .minY)
}

// Round button on the shelf: click to AirDrop everything on it, or drop files on it
struct AirDropButton: View {
    @ObservedObject var m: Model
    var body: some View {
        let blue = Color(red: 0.35, green: 0.65, blue: 1)
        Button(action: { airDrop(m.shelf) }) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(m.airdropTarget ? .black : blue)
                .frame(width: 30, height: 30)
                .background(Circle().fill(m.airdropTarget ? blue : Color.white.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(Press())
        .help("AirDrop everything on the shelf, or drop files here to AirDrop them")
        .onDrop(of: [UTType.fileURL], isTargeted: Binding(get: { m.airdropTarget }, set: { m.airdropTarget = $0 })) { providers in
            var urls: [URL] = []
            let lock = NSLock()
            let group = DispatchGroup()
            for p in providers {
                group.enter()
                _ = p.loadObject(ofClass: URL.self) { u, _ in
                    if let u = u { lock.lock(); urls.append(u); lock.unlock() }
                    group.leave()
                }
            }
            group.notify(queue: .main) { airDrop(urls) }
            return true
        }
    }
}

// ---- batteries of everything connected ----
struct DeviceBattery: Identifiable {
    let id: String
    let level: Int
    let icon: String
    let charging: Bool
}

func readDeviceBatteries() -> [DeviceBattery] {
    var out: [DeviceBattery] = []
    if let p = powerNow() { out.append(DeviceBattery(id: "This Mac", level: p.pct, icon: "laptopcomputer", charging: p.ac)) }
    let data = runTool("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"]).data(using: .utf8) ?? Data()
    guard let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let top = (j["SPBluetoothDataType"] as? [[String: Any]])?.first,
          let list = top["device_connected"] as? [[String: Any]] else { return out }
    for entry in list {
        for (name, value) in entry {
            guard let info = value as? [String: Any] else { continue }
            let levels = ["device_batteryLevelMain", "device_batteryLevelLeft", "device_batteryLevelRight"].compactMap { k -> Int? in
                guard let s = info[k] as? String else { return nil }
                return Int(s.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces))
            }
            guard let level = levels.min() else { continue }
            let type = (info["device_minorType"] as? String ?? "").lowercased()
            let low = name.lowercased()
            var icon = "dot.radiowaves.left.and.right"
            if low.contains("airpods") { icon = low.contains("max") ? "airpodsmax" : (low.contains("pro") ? "airpodspro" : "airpods") }
            else if type.contains("mouse") || low.contains("mouse") { icon = "computermouse.fill" }
            else if type.contains("keyboard") || low.contains("keyboard") { icon = "keyboard.fill" }
            else if type.contains("trackpad") { icon = "hand.point.up.left.fill" }
            else if type.contains("headphone") || type.contains("headset") { icon = "headphones" }
            out.append(DeviceBattery(id: name, level: level, icon: icon, charging: false))
        }
    }
    return out
}

// ---- webcam mirror ----
final class Mirror {
    static let shared = Mirror()
    let session = AVCaptureSession()
    var ready = false
    func start() {
        AVCaptureDevice.requestAccess(for: .video) { ok in
            guard ok else {
                DispatchQueue.main.async {
                    model.mirrorOn = false
                    model.toast("video.slash.fill", "Camera not allowed", "System Settings > Privacy")
                }
                return
            }
            DispatchQueue.global().async {
                if !self.ready, let dev = AVCaptureDevice.default(for: .video),
                   let input = try? AVCaptureDeviceInput(device: dev), self.session.canAddInput(input) {
                    self.session.sessionPreset = .medium
                    self.session.addInput(input)
                    self.ready = true
                }
                if !self.session.isRunning { self.session.startRunning() }
            }
        }
    }
    func stop() {
        DispatchQueue.global().async { if self.session.isRunning { self.session.stopRunning() } }
    }
}

final class MirrorNSView: NSView {
    let preview = AVCaptureVideoPreviewLayer(session: Mirror.shared.session)
    override init(frame: NSRect) {
        super.init(frame: frame)
        preview.videoGravity = .resizeAspectFill
        preview.backgroundColor = NSColor.black.cgColor
        // The camera picture IS this view's layer, so it always fills the box (a sublayer stayed at size zero).
        layer = preview
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError("not used") }
}

struct MirrorView: NSViewRepresentable {
    func makeNSView(context: Context) -> MirrorNSView { return MirrorNSView(frame: .zero) }
    func updateNSView(_ v: MirrorNSView, context: Context) {}
}

// ---- lyrics (LRCLIB, free, no account) ----
struct LyricLine {
    let t: Double
    let text: String
}

func parseLRC(_ s: String) -> [LyricLine] {
    var out: [LyricLine] = []
    for raw in s.components(separatedBy: "\n") {
        guard raw.hasPrefix("["), let close = raw.firstIndex(of: "]") else { continue }
        let stamp = raw[raw.index(after: raw.startIndex)..<close].split(separator: ":")
        guard stamp.count == 2, let mins = Double(stamp[0]), let secs = Double(stamp[1]) else { continue }
        let text = raw[raw.index(after: close)...].trimmingCharacters(in: .whitespaces)
        out.append(LyricLine(t: mins * 60 + secs, text: text))
    }
    return out.sorted { $0.t < $1.t }
}

extension Model {
    // ---- study timer ----
    func startTimer(_ mins: Int, name: String = "") {
        timerName = name
        timerWork?.cancel()
        timerTotal = Double(mins * 60)
        timerEnd = Date().addingTimeInterval(timerTotal)
        let w = DispatchWorkItem { [weak self] in
            guard let me = self else { return }
            me.timerEnd = nil
            me.toast("timer", name.isEmpty ? "Time's up" : "\(name) is done", "\(mins) min", sound: "none")
            celebrate("confetti.timer")
            Pomo.shared.finished()          // Pomodoro: on to the next part
            // the timer's sound, or a chime even with sounds off if you've asked for that
            if !playSound("timer") && UserDefaults.standard.bool(forKey: "sound.timerAlways") {
                NSSound(named: NSSound.Name("Glass"))?.play()
            }
        }
        timerWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + timerTotal, execute: w)
        toast("timer", name.isEmpty ? "Timer started" : name, "\(mins) min")
    }
    func cancelTimer() {
        timerWork?.cancel()
        timerEnd = nil
        let wasPomo = pomoOn
        pomoOn = false
        pomoBreak = false
        toast("timer", wasPomo ? "Pomodoro stopped" : "Timer cancelled")
    }

    // ---- quick toggles ----
    func refreshToggles() {
        DispatchQueue.global().async {
            let bt = btPowerGet() != 0
            let dk = runTool("/usr/bin/defaults", ["read", "-g", "AppleInterfaceStyle"]).contains("Dark")
            DispatchQueue.main.async {
                if self.btOn != bt { self.btOn = bt }
                if self.dark != dk { self.dark = dk }
            }
        }
    }
    func toggleDND() {
        DispatchQueue.global().async {
            let list = runTool("/usr/bin/shortcuts", ["list"]).components(separatedBy: "\n")
            if list.contains(dndShortcut) {
                _ = runTool("/usr/bin/shortcuts", ["run", dndShortcut])
            } else {
                DispatchQueue.main.async { self.toast("moon.fill", "Make the Shortcut first", "see Settings") }
            }
        }
    }
    func toggleBluetooth() {
        let on = btPowerGet() != 0
        btPowerSet(on ? 0 : 1)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            self.btOn = btPowerGet() != 0
            self.toast("dot.radiowaves.left.and.right", self.btOn ? "Bluetooth on" : "Bluetooth off")
        }
    }
    func toggleAwake() {
        if let p = caffeinateProcess {
            p.terminate()
            caffeinateProcess = nil
            awake = false
            toast("cup.and.saucer", "Mac can sleep again")
        } else {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
            p.arguments = ["-di", "-w", String(ProcessInfo.processInfo.processIdentifier)]   // stops by itself if MyNotch quits
            if (try? p.run()) != nil {
                caffeinateProcess = p
                awake = true
                toast("cup.and.saucer.fill", "Keeping your Mac awake")
            }
        }
    }
    func toggleDark() {
        DispatchQueue.global().async {
            _ = runTool("/usr/bin/osascript", ["-e", "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.refreshToggles() }
        }
    }

    // ---- battery glance ----
    func refreshDeviceBatteries() {
        if !devBatteries.isEmpty && Date().timeIntervalSince(batteriesAt) < 30 { return }
        batteriesAt = Date()
        DispatchQueue.global().async {
            let b = readDeviceBatteries()
            DispatchQueue.main.async { self.devBatteries = b }
        }
    }

    // ---- lyrics ----
    func loadLyrics(_ n: NowPlaying) {
        guard feature("lyrics") else { return }
        let key = n.title + "|" + n.artist
        if key == lyricsFor { return }
        lyricsFor = key
        lyrics = []
        guard !n.title.isEmpty else { return }
        var c = URLComponents(string: "https://lrclib.net/api/get")!
        var q = [URLQueryItem(name: "artist_name", value: n.artist), URLQueryItem(name: "track_name", value: n.title)]
        if n.dur > 0 { q.append(URLQueryItem(name: "duration", value: String(Int(n.dur.rounded())))) }
        c.queryItems = q
        var r = URLRequest(url: c.url!)
        r.setValue("MyNotch (https://github.com/J04FT/MyNotch)", forHTTPHeaderField: "User-Agent")
        r.timeoutInterval = 8
        URLSession.shared.dataTask(with: r) { data, _, _ in
            guard let d = data, let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                  let synced = j["syncedLyrics"] as? String else { return }
            let lines = parseLRC(synced)
            DispatchQueue.main.async { if self.lyricsFor == key { self.lyrics = lines } }
        }.resume()
    }
    func lyricLine(at t: Double) -> String {
        var line = ""
        for l in lyrics where l.t <= t + 0.3 { line = l.text }
        return line
    }
}

// ---- the Tools tab ----
struct ToolsView: View {
    @ObservedObject var m: Model
    var body: some View {
        let shown = LayoutStore.shared.shownTools
        let launch = layoutOn("tools.launch") && !Launcher.shared.items.isEmpty
        let batt = feature("battGlance") && !m.devBatteries.isEmpty
        VStack(spacing: 10) {
            // the timer in its own soft card
            if layoutOn("tools.timer") {
                TimerRow(m: m)
                    .padding(.horizontal, 10)
                    .frame(height: 48)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.05)))
            }
            // the buttons on an even grid, 7 to a row, so a second row lines up under the first
            if !shown.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), alignment: .center, spacing: 8) {
                    ForEach(shown, id: \.self) { id in toolButton(id) }
                }
                .frame(height: CGFloat(toolRows(shown).count) * 54 + CGFloat(toolRows(shown).count - 1) * 8, alignment: .top)
            }
            if m.mirrorOn {
                MirrorView()
                    .scaleEffect(x: -1, y: 1)        // flipped, like a real mirror
                    .frame(width: 180, height: 135)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
            }
            // Quick Launch on the left, batteries on the right, in one tidy row
            if launch || batt {
                HStack(spacing: 10) {
                    if launch { LaunchRow() }
                    Spacer(minLength: 8)
                    if batt {
                        HStack(spacing: 6) {
                            ForEach(m.devBatteries.prefix(launch ? 2 : 4)) { b in BatteryChip(b: b) }
                        }
                    }
                }
                .frame(height: 34)
            }
        }
        .padding(.horizontal, 18)
        .onAppear {
            m.refreshToggles()
            if feature("battGlance") { m.refreshDeviceBatteries() }
        }
    }

    @ViewBuilder
    func toolButton(_ id: String) -> some View {
        switch id {
        case "focus": QuickToggle(icon: "moon.fill", label: "Focus", on: !m.focusMode.isEmpty, colour: Color(red: 0.45, green: 0.58, blue: 1)) { m.toggleDND() }
        case "bluetooth": QuickToggle(icon: "dot.radiowaves.left.and.right", label: "Bluetooth", on: m.btOn, colour: Color(red: 0.35, green: 0.65, blue: 1)) { m.toggleBluetooth() }
        case "awake": QuickToggle(icon: "cup.and.saucer.fill", label: "Awake", on: m.awake, colour: Color.orange) { m.toggleAwake() }
        case "dark": QuickToggle(icon: "circle.lefthalf.filled", label: "Dark", on: m.dark, colour: Color(white: 0.85)) { m.toggleDark() }
        case "colour": QuickToggle(icon: "eyedropper", label: "Colour", on: false, colour: Color.pink) { m.pickColour() }
        case "game": QuickToggle(icon: "gamecontroller.fill", label: "Game", on: false, colour: Color.purple) {
            withAnimation(contentAnimation()) { m.islandTab = "game" }
        }
        case "pomodoro": QuickToggle(icon: "leaf.fill", label: "Pomodoro", on: m.pomoOn, colour: Color(red: 1, green: 0.4, blue: 0.35)) { Pomo.shared.toggle() }
        case "text": QuickToggle(icon: "text.viewfinder", label: "Copy Text", on: false, colour: Color.teal) { grabText() }
        case "calc": QuickToggle(icon: "plus.forwardslash.minus", label: "Calc", on: false, colour: Color.orange) {
            withAnimation(contentAnimation()) { m.islandTab = "calc" }
        }
        case "emoji": QuickToggle(icon: "face.smiling.inverse", label: "Emoji", on: false, colour: Color.yellow) {
            withAnimation(contentAnimation()) { m.islandTab = "emoji" }
        }
        case "prompter": QuickToggle(icon: "text.alignleft", label: "Prompter", on: m.prompterOn, colour: Color.mint) {
            if !m.prompterOn { Prompter.shared.start() }
            withAnimation(contentAnimation()) { m.islandTab = "prompter" }
        }
        case "mini": QuickToggle(icon: "pip.fill", label: "Mini", on: m.miniOn, colour: Color.pink) { MiniPlayer.shared.toggle() }
        case "translate": QuickToggle(icon: "character.bubble.fill", label: "Translate", on: false, colour: Color.blue) {
            withAnimation(contentAnimation()) { m.islandTab = "translate" }
        }
        default:
            QuickToggle(icon: "camera.fill", label: "Mirror", on: m.mirrorOn, colour: Color(red: 0.25, green: 0.85, blue: 0.45)) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { m.mirrorOn.toggle() }
            }
        }
    }
}

func toolRows(_ ids: [String]) -> [[String]] {
    return stride(from: 0, to: ids.count, by: 7).map { Array(ids[$0..<min($0 + 7, ids.count)]) }
}

struct TimerRow: View {
    @ObservedObject var m: Model
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "timer")
                .font(.system(size: 14, weight: .semibold)).foregroundColor(amber)
                .frame(width: 30, height: 30)
                .background(Circle().fill(amber.opacity(0.15)))
            if let end = m.timerEnd {
                TimelineView(.periodic(from: Date(), by: 1)) { ctx in
                    let left = max(0, end.timeIntervalSince(ctx.date))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(m.timerName.isEmpty ? mmss(left) : m.timerName + "  " + mmss(left)).font(mono(15, .bold)).foregroundColor(.white).monospacedDigit().lineLimit(1)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.15))
                                Capsule().fill(amber).frame(width: max(4, g.size.width * CGFloat(1 - left / max(m.timerTotal, 1))))
                            }
                        }
                        .frame(height: 4)
                    }
                }
                Button(action: { m.cancelTimer() }) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundColor(dim)
                        .frame(width: 26, height: 26).background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(Press())
                .help("Cancel the timer")
            } else if m.customTimer {
                CustomTimerRow(m: m)
            } else {
                Text("Timer").font(mono(12, .semibold)).foregroundColor(.white)
                Spacer(minLength: 4)
                ForEach(TimerPresets.shared.items) { p in
                    Button(action: { m.startTimer(p.minutes, name: p.name) }) {
                        Text(presetLabel(p)).font(mono(11.5, .semibold)).foregroundColor(.white).lineLimit(1)
                            .padding(.horizontal, 11).frame(height: 26)
                            .background(Capsule().fill(Color.white.opacity(0.1)))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
                    }
                    .buttonStyle(Press())
                }
                Button(action: { withAnimation(contentAnimation()) { m.customTimer = true } }) {
                    Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundColor(amber)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(amber.opacity(0.15)))
                }
                .buttonStyle(Press())
                .help("Any length you like")
            }
        }
        .frame(height: 40)
    }
}

// pale colours (yellow, white) need a dark icon on top
func isLight(_ c: Color) -> Bool {
    guard let n = NSColor(c).usingColorSpace(.sRGB) else { return false }
    return 0.299 * n.redComponent + 0.587 * n.greenComponent + 0.114 * n.blueComponent > 0.68
}

struct QuickToggle: View {
    let icon: String
    let label: String
    let on: Bool
    let colour: Color
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                // like Control Centre: a glassy circle, filled with colour when it's on
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(on ? (isLight(colour) ? .black : .white) : Color.white.opacity(0.9))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(on ? AnyShapeStyle(colour.gradient) : AnyShapeStyle(Color.white.opacity(0.1))))
                    .overlay(Circle().strokeBorder(Color.white.opacity(on ? 0.25 : 0.08), lineWidth: 0.5))
                    .shadow(color: on ? colour.opacity(0.45) : .clear, radius: 6)
                Text(label).font(mono(9.5, .medium)).foregroundColor(on ? .white : Color.white.opacity(0.62)).lineLimit(1)
            }
            .frame(width: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
    }
}

struct BatteryChip: View {
    let b: DeviceBattery
    var body: some View {
        let low = b.level <= 20 && !b.charging
        HStack(spacing: 4) {
            Image(systemName: b.icon).font(.system(size: 10, weight: .semibold))
            Text("\(b.level)%").font(mono(10.5, .semibold))
            if b.charging { Image(systemName: "bolt.fill").font(.system(size: 8, weight: .bold)).foregroundColor(Color.green) }
        }
        .foregroundColor(low ? Color(red: 1, green: 0.4, blue: 0.4) : Color.white.opacity(0.85))
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(Capsule().fill(Color.white.opacity(0.08)))
        .help(b.id)
    }
}
