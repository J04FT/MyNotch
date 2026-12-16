import SwiftUI
import AppKit
import Vision
import PDFKit
import Quartz

// Extras: battery warnings and saver, Pomodoro, system stats, calculator, emoji, teleprompter,
// copy text from the screen, the mini player, shelf file actions and folder watching.

func startExtras() {
    NotificationCenter.default.addObserver(forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { _ in Saver.check() }
    Saver.check()
    FolderWatch.shared.restart()
}

// ======================= Apple's Liquid Glass (the same glass as MyDock) =======================
// macOS 26 and later get the real Liquid Glass; older Macs get a frosted blur.
struct LiquidGlass: NSViewRepresentable {
    var cornerRadius: CGFloat = 0
    var clear = false
    func makeNSView(context: Context) -> NSView {
        if #available(macOS 26.0, *) {
            let g = NSGlassEffectView()
            g.cornerRadius = cornerRadius
            if clear { g.style = .clear }
            g.appearance = NSAppearance(named: .darkAqua)       // dark glass (the light look paints it whitish)
            return g
        }
        let b = NSVisualEffectView()
        b.material = .hudWindow
        b.blendingMode = .behindWindow
        b.state = .active
        b.appearance = NSAppearance(named: .darkAqua)
        b.wantsLayer = true
        b.layer?.cornerCurve = .continuous
        b.layer?.masksToBounds = true
        b.layer?.cornerRadius = cornerRadius
        return b
    }
    func updateNSView(_ v: NSView, context: Context) {
        if #available(macOS 26.0, *), let g = v as? NSGlassEffectView {
            if g.cornerRadius != cornerRadius { g.cornerRadius = cornerRadius }
        } else if v.layer?.cornerRadius != cornerRadius {
            v.layer?.cornerRadius = cornerRadius
        }
    }
}

// MyDock's glass, exactly as MyDock draws its Tahoe-style bar:
//  - macOS's glass is made a little bigger than the shape and trimmed to it, so the glowing rim macOS
//    adds (brightest at the rounded ends) is cut off
//  - a soft light just inside the top and bottom edges
//  - a thin grey glossy rim, about 36% white, like the real Dock
struct DockGlass<S: Shape>: View {
    let shape: S
    var cornerRadius: CGFloat = 16
    var rimTop = true            // the notch's top sits against the screen edge, so no rim there
    var body: some View {
        LiquidGlass(cornerRadius: cornerRadius + 4)
            .padding(-4)
            .clipShape(shape)
            .overlay(
                shape.fill(LinearGradient(stops: [
                    .init(color: Color.white.opacity(rimTop ? 0.09 : 0), location: 0),
                    .init(color: Color.white.opacity(0), location: 0.14),
                    .init(color: Color.white.opacity(0), location: 0.86),
                    .init(color: Color.white.opacity(0.10), location: 1),
                ], startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false)
            )
            .overlay(
                shape.stroke(LinearGradient(stops: [
                    .init(color: Color.white.opacity(rimTop ? 0.36 : 0), location: 0),
                    .init(color: Color.white.opacity(rimTop ? 0.18 : 0), location: 0.12),
                    .init(color: Color.white.opacity(0.06), location: 0.5),
                    .init(color: Color.white.opacity(0.18), location: 0.88),
                    .init(color: Color.white.opacity(0.36), location: 1),
                ], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .allowsHitTesting(false)
            )
    }
}

// ======================= low battery and battery saver =======================
var warnedAt = 101
var fullShown = true        // don't announce "fully charged" just because MyNotch started on a full battery
func lowBatteryCheck(_ p: (ac: Bool, pct: Int)) {
    if p.pct < 95 { fullShown = false }
    if p.ac && p.pct >= 100 && !fullShown && feature("battery") {
        fullShown = true
        model.toast("battery.100percent.bolt", "Fully charged", "You can unplug")
    }
    if p.ac { warnedAt = 101; return }
    guard feature("lowBattery") else { return }
    for lvl in [5, 10, 20] where p.pct <= lvl && warnedAt > lvl {
        warnedAt = lvl
        model.toast(lvl <= 10 ? "battery.0percent" : "battery.25percent", lvl <= 5 ? "Battery very low" : "Low battery", "\(p.pct)% left")
        model.toastTint = Color(red: 1, green: 0.35, blue: 0.35)
        break
    }
}

enum Saver {
    // On when Low Power Mode is on, or the Mac is on battery at 20% or less (Settings > Extras)
    static func check() {
        let auto = UserDefaults.standard.object(forKey: "saver.auto") as? Bool ?? true
        var low = ProcessInfo.processInfo.isLowPowerModeEnabled
        if let p = powerNow(), !p.ac, p.pct <= 20 { low = true }
        let on = auto && low
        if on != model.saving {
            model.saving = on
            if on { model.toast("leaf.fill", "Battery saver on", "live audio, pet and confetti paused") }
        }
    }
}

// ======================= Pomodoro =======================
final class Pomo {
    static let shared = Pomo()
    var round = 1
    func setting(_ k: String, _ d: Int) -> Int {
        let v = UserDefaults.standard.integer(forKey: k)
        return v > 0 ? v : d
    }
    func toggle() {
        if model.pomoOn { stop() } else {
            model.pomoOn = true
            round = 1
            model.pomoBreak = false
            startPhase()
        }
    }
    func startPhase() {
        let rounds = setting("pomo.rounds", 4)
        if model.pomoBreak {
            let long = round >= rounds
            model.startTimer(long ? setting("pomo.long", 15) : setting("pomo.short", 5), name: long ? "Long break" : "Break")
        } else {
            model.startTimer(setting("pomo.work", 25), name: "Focus \(round)/\(rounds)")
        }
        model.pomoOn = true       // startTimer leaves this alone, but be sure
    }
    // called when a timer finishes
    func finished() {
        guard model.pomoOn else { return }
        if model.pomoBreak {
            model.pomoBreak = false
            round = round >= setting("pomo.rounds", 4) ? 1 : round + 1
        } else {
            model.pomoBreak = true
            UserDefaults.standard.set(UserDefaults.standard.integer(forKey: "pomo.count") + 1, forKey: "pomo.count")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if model.pomoOn { self.startPhase() } }
    }
    func stop() {
        model.pomoOn = false
        model.pomoBreak = false
        if model.timerEnd != nil { model.cancelTimer() }
    }
}

// ======================= system stats tab =======================
final class Stats: ObservableObject {
    static let shared = Stats()
    @Published var cpu = 0.0
    @Published var memUsed = 0.0
    @Published var memTotal = Double(ProcessInfo.processInfo.physicalMemory)
    @Published var diskFree = 0.0
    @Published var diskTotal = 0.0
    var prev: [UInt32] = []
    var timer: Timer? = nil
    @Published var down = 0.0          // network, bytes a second
    @Published var up = 0.0
    var lastIn: UInt64 = 0, lastOut: UInt64 = 0, lastAt = Date()

    // Network speed: bytes in and out on Wi-Fi and Ethernet since last time
    func readNetwork() {
        var ifa: UnsafeMutablePointer<ifaddrs>? = nil
        guard getifaddrs(&ifa) == 0 else { return }
        var inB: UInt64 = 0, outB: UInt64 = 0
        var p = ifa
        while let a = p {
            let name = String(cString: a.pointee.ifa_name)
            if let addr = a.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK), name.hasPrefix("en"), let raw = a.pointee.ifa_data {
                let d = raw.assumingMemoryBound(to: if_data.self).pointee
                inB += UInt64(d.ifi_ibytes)
                outB += UInt64(d.ifi_obytes)
            }
            p = a.pointee.ifa_next
        }
        freeifaddrs(ifa)
        let secs = max(0.5, Date().timeIntervalSince(lastAt))
        if lastIn > 0 && inB >= lastIn && outB >= lastOut {
            down = Double(inB - lastIn) / secs
            up = Double(outB - lastOut) / secs
        }
        lastIn = inB; lastOut = outB; lastAt = Date()
    }

    func start() {
        refresh()
        timer?.invalidate()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    func stop() { timer?.invalidate(); timer = nil }

    func refresh() {
        if model.paused { return }
        readNetwork()
        // processor: how busy every core has been since last time
        var cpuCount: natural_t = 0
        var info: processor_info_array_t? = nil
        var infoCount: mach_msg_type_number_t = 0
        if host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS, let info = info {
            var ticks: [UInt32] = []
            for i in 0..<Int(infoCount) { ticks.append(UInt32(bitPattern: info[i])) }
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
            if prev.count == ticks.count {
                var used: UInt64 = 0, total: UInt64 = 0
                for c in 0..<Int(cpuCount) {
                    let b = c * Int(CPU_STATE_MAX)
                    let u = UInt64(ticks[b + Int(CPU_STATE_USER)] &- prev[b + Int(CPU_STATE_USER)])
                    let s = UInt64(ticks[b + Int(CPU_STATE_SYSTEM)] &- prev[b + Int(CPU_STATE_SYSTEM)])
                    let n = UInt64(ticks[b + Int(CPU_STATE_NICE)] &- prev[b + Int(CPU_STATE_NICE)])
                    let idle = UInt64(ticks[b + Int(CPU_STATE_IDLE)] &- prev[b + Int(CPU_STATE_IDLE)])
                    used += u + s + n
                    total += u + s + n + idle
                }
                cpu = total > 0 ? Double(used) / Double(total) : 0
            }
            prev = ticks
        }
        // memory: apps + wired + compressed, like Activity Monitor's "Memory Used"
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &vm) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        if r == KERN_SUCCESS {
            let page = Double(vm_kernel_page_size)
            let app = Double(vm.internal_page_count) - Double(vm.purgeable_count)
            memUsed = (app + Double(vm.wire_count) + Double(vm.compressor_page_count)) * page
        }
        // disk
        if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) {
            diskFree = Double(v.volumeAvailableCapacityForImportantUsage ?? 0)
            diskTotal = Double(v.volumeTotalCapacity ?? 0)
        }
    }
}

func speed(_ b: Double) -> String {
    if b >= 1_000_000 { return String(format: "%.1f MB/s", b / 1_000_000) }
    if b >= 1_000 { return "\(Int(b / 1_000)) KB/s" }
    return "\(Int(b)) B/s"
}
func thermalWords() -> (String, Color) {
    switch ProcessInfo.processInfo.thermalState {
    case .nominal: return ("Cool", .green)
    case .fair: return ("Warm", .yellow)
    case .serious: return ("Hot", .orange)
    default: return ("Very hot", .red)
    }
}
// Low Power Mode needs your password (macOS asks)
func toggleLowPower() {
    let on = !ProcessInfo.processInfo.isLowPowerModeEnabled
    DispatchQueue.global().async {
        _ = runTool("/usr/bin/osascript", ["-e", "do shell script \"pmset -a lowpowermode \(on ? 1 : 0)\" with administrator privileges"])
        DispatchQueue.main.async { Saver.check(); model.toast("leaf.fill", ProcessInfo.processInfo.isLowPowerModeEnabled ? "Low Power Mode on" : "Low Power Mode off") }
    }
}

func gb(_ bytes: Double) -> String {
    let g = bytes / 1_000_000_000
    return g >= 100 ? "\(Int(g.rounded())) GB" : String(format: "%.1f GB", g)
}

struct StatRing: View {
    let label: String
    let value: Double          // 0...1
    let detail: String
    let colour: Color
    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.1), lineWidth: 5)
                Circle().trim(from: 0, to: CGFloat(max(0.01, min(1, value))))
                    .stroke(colour, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.6), value: value)
                Text("\(Int((value * 100).rounded()))%").font(mono(11, .bold)).foregroundColor(.white).monospacedDigit()
            }
            .frame(width: 46, height: 46)
            Text(label).font(mono(10.5, .semibold)).foregroundColor(.white)
            Text(detail).font(mono(9.5)).foregroundColor(dim).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

struct StatsView: View {
    @ObservedObject var s = Stats.shared
    var body: some View {
        let mac = powerNow()
        let up = Int(ProcessInfo.processInfo.systemUptime)
        let upText = up >= 86400 ? "\(up / 86400)d \((up % 86400) / 3600)h" : "\(up / 3600)h \((up % 3600) / 60)m"
        VStack(spacing: 6) {
        HStack(spacing: 6) {
            StatRing(label: "Processor", value: s.cpu, detail: "all cores", colour: Color(red: 0.4, green: 0.75, blue: 1))
            StatRing(label: "Memory", value: s.memTotal > 0 ? s.memUsed / s.memTotal : 0, detail: "\(gb(s.memUsed)) of \(gb(s.memTotal))", colour: .purple)
            StatRing(label: "Disk", value: s.diskTotal > 0 ? 1 - s.diskFree / s.diskTotal : 0, detail: "\(gb(s.diskFree)) free", colour: .orange)
            if let p = mac {
                StatRing(label: "Battery", value: Double(p.pct) / 100, detail: p.ac ? "plugged in" : "up \(upText)", colour: p.pct <= 20 && !p.ac ? .red : .green)
            }
        }
        .frame(height: 96)
        // network, temperature and Low Power Mode
        let heat = thermalWords()
        HStack(spacing: 12) {
            Label(speed(s.down), systemImage: "arrow.down").font(mono(10.5, .semibold)).foregroundColor(.white).monospacedDigit()
            Label(speed(s.up), systemImage: "arrow.up").font(mono(10.5, .semibold)).foregroundColor(dim).monospacedDigit()
            Label(heat.0, systemImage: "thermometer.medium").font(mono(10.5, .semibold)).foregroundColor(heat.1)
            Spacer(minLength: 0)
            if mac != nil {
                Button(action: toggleLowPower) {
                    Label(ProcessInfo.processInfo.isLowPowerModeEnabled ? "Low Power on" : "Low Power Mode", systemImage: "leaf.fill")
                        .font(mono(10.5, .semibold)).foregroundColor(ProcessInfo.processInfo.isLowPowerModeEnabled ? .black : .green)
                        .padding(.horizontal, 9).frame(height: 22)
                        .background(Capsule().fill(ProcessInfo.processInfo.isLowPowerModeEnabled ? Color.green : Color.green.opacity(0.15)))
                }
                .buttonStyle(Press())
            }
        }
        .frame(height: 24)
        }
        .padding(.horizontal, 18)
        .onAppear { s.start() }
        .onDisappear { s.stop() }
    }
}

// ======================= calculator =======================
struct CalcParser {
    var s: [Character]
    var i = 0
    static func eval(_ text: String) -> Double? {
        let clean = text.lowercased().replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "x", with: "*")
            .replacingOccurrences(of: "÷", with: "/").replacingOccurrences(of: ",", with: "")
        var p = CalcParser(s: Array(clean))
        guard let v = p.expr() else { return nil }
        p.skip()
        return p.i == p.s.count && v.isFinite ? v : nil
    }
    mutating func skip() { while i < s.count && s[i] == " " { i += 1 } }
    mutating func peek() -> Character? { skip(); return i < s.count ? s[i] : nil }
    mutating func expr() -> Double? {
        guard var v = term() else { return nil }
        while let c = peek(), c == "+" || c == "-" {
            i += 1
            guard let r = term() else { return nil }
            v = c == "+" ? v + r : v - r
        }
        return v
    }
    mutating func term() -> Double? {
        guard var v = power() else { return nil }
        while let c = peek(), c == "*" || c == "/" {
            i += 1
            guard let r = power() else { return nil }
            v = c == "*" ? v * r : v / r
        }
        return v
    }
    mutating func power() -> Double? {
        guard let b = unary() else { return nil }
        if peek() == "^" {
            i += 1
            guard let e = power() else { return nil }
            return pow(b, e)
        }
        return b
    }
    mutating func unary() -> Double? {
        if peek() == "-" { i += 1; return unary().map { -$0 } }
        if peek() == "+" { i += 1; return unary() }
        guard var v = atom() else { return nil }
        if peek() == "%" { i += 1; v /= 100 }          // 15% = 0.15
        return v
    }
    mutating func atom() -> Double? {
        guard let c = peek() else { return nil }
        if c == "(" {
            i += 1
            guard let v = expr(), peek() == ")" else { return nil }
            i += 1
            return v
        }
        if c.isLetter {
            var name = ""
            while i < s.count && s[i].isLetter { name.append(s[i]); i += 1 }
            if name == "pi" { return .pi }
            if name == "e" { return M_E }
            guard peek() == "(" else { return nil }
            i += 1
            guard let a = expr(), peek() == ")" else { return nil }
            i += 1
            switch name {
            case "sqrt": return sqrt(a)
            case "sin": return sin(a * .pi / 180)
            case "cos": return cos(a * .pi / 180)
            case "tan": return tan(a * .pi / 180)
            case "ln": return log(a)
            case "log": return log10(a)
            case "abs": return abs(a)
            default: return nil
            }
        }
        var num = ""
        while i < s.count && (s[i].isNumber || s[i] == ".") { num.append(s[i]); i += 1 }
        return Double(num)
    }
}

func calcText(_ v: Double) -> String {
    if abs(v) < 1e15 && v == v.rounded() { return String(Int64(v)) }
    return String(format: "%.10g", v)
}

final class CalcStore: ObservableObject {
    static let shared = CalcStore()
    @Published var input = ""
    @Published var history: [String] = []
    var result: String? {
        let t = input.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return nil }
        return CalcParser.eval(t).map { calcText($0) }
    }
    func submit() {
        guard let r = result else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(r, forType: .string)
        history.insert("\(input) = \(r)", at: 0)
        if history.count > 3 { history.removeLast() }
        input = r
        model.toast("equal.circle.fill", "Copied", r)
    }
}

struct CalcView: View {
    @ObservedObject var m: Model
    @ObservedObject var c = CalcStore.shared
    @FocusState var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                BackToTools(m: m)
                Spacer()
                Text("Enter copies the answer").font(mono(9.5)).foregroundColor(dim)
            }
            HStack(spacing: 10) {
                TextField("", text: $c.input, prompt: Text("12 * 4 + 15%").foregroundColor(dim))
                    .textFieldStyle(.plain)
                    .font(mono(17, .semibold)).foregroundColor(.white)
                    .focused($focused)
                    .onSubmit { c.submit() }
                Text(c.result.map { "= " + $0 } ?? "").font(mono(17, .bold)).foregroundColor(amber).lineLimit(1).monospacedDigit()
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.07)))
            ForEach(c.history, id: \.self) { h in
                Text(h).font(mono(10.5)).foregroundColor(dim).lineLimit(1)
                    .onTapGesture { c.input = h.components(separatedBy: " = ").last ?? "" }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .frame(height: 104)
        .onAppear {
            island.win?.makeKey()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = true }
        }
    }
}

struct BackToTools: View {
    @ObservedObject var m: Model
    var body: some View {
        Button(action: { withAnimation(contentAnimation()) { m.islandTab = "tools" } }) {
            HStack(spacing: 3) {
                Image(systemName: "chevron.left").font(.system(size: 9, weight: .bold))
                Text("Tools").font(mono(11, .semibold))
            }
            .foregroundColor(dim)
        }
        .buttonStyle(Press())
    }
}

// ======================= emoji picker =======================
let emojiSets: [(String, String, String)] = [
    ("Smileys", "face.smiling", "😀😃😄😁😆😅🤣😂🙂😉😊😇🥰😍🤩😘😋😛😜🤪😎🥳🤗🤔🫡🤨😐😑😶🙄😏😬😮‍💨😌😔😪😴😷🤒🥵🥶🤯😵‍💫🤠😕😟🙁😮😲🥺😢😭😤😡🤬💀👻👽🤖💩😺😸😹😻"),
    ("Gestures", "hand.wave.fill", "👍👎👌✌️🤞🤟🤘🤙👈👉👆👇☝️✋🤚🖐️🖖👋🤝🙏✍️💪🫶👏🙌👐🤲🫰🫵👀🧠🫀🦾"),
    ("Hearts", "heart.fill", "❤️🧡💛💚🩵💙💜🖤🩶🤍🤎💔❣️💕💞💓💗💖💘💝✨⭐️🌟💫🔥💥💯✅❌⚠️❓❗️💤💬🎉🎊"),
    ("Animals", "pawprint.fill", "🐶🐱🐭🐹🐰🦊🐻🐼🐨🐯🦁🐮🐷🐸🐵🐔🐧🐦🐤🦆🦅🦉🐴🦄🐝🦋🐌🐞🐢🐍🐙🦑🦀🐠🐬🐳🦈🐊🦒🐘🌵🌲🌴🌱🍀🌸🌻🌈☀️🌙⚡️❄️☃️🌊"),
    ("Food", "fork.knife", "🍏🍎🍐🍊🍋🍌🍉🍇🍓🫐🍒🍑🥭🍍🥥🥝🍅🥑🌽🥕🥔🍞🧀🥚🍳🥓🍔🍟🍕🌭🥪🌮🌯🍝🍜🍣🍤🍩🍪🎂🍰🧁🍫🍿☕️🍵🧃🥤🍺🍷"),
    ("Things", "gift.fill", "⚽️🏀🏈⚾️🎾🏐🎮🕹️🎲🎯🎸🎧🎤🎬📸💻⌨️🖥️📱⌚️💡🔋🔌📚✏️📝📌📎✂️🔒🔑🛠️⚙️🧪🚗🏎️✈️🚀🏠🏫⏰📅🎁💰🏆🎈")
]

final class EmojiStore: ObservableObject {
    static let shared = EmojiStore()
    @Published var group = UserDefaults.standard.stringArray(forKey: "emoji.recent")?.isEmpty == false ? "Recent" : "Smileys"
    @Published var recent = UserDefaults.standard.stringArray(forKey: "emoji.recent") ?? []
    func list(_ name: String) -> [String] {
        if name == "Recent" { return recent }
        return (emojiSets.first { $0.0 == name }?.2 ?? "").map { String($0) }
    }
    func pick(_ e: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(e, forType: .string)
        recent.removeAll { $0 == e }
        recent.insert(e, at: 0)
        if recent.count > 24 { recent.removeLast() }
        UserDefaults.standard.set(recent, forKey: "emoji.recent")
        // type it straight into the app you're using (the notch never takes the focus away from it)
        if UserDefaults.standard.object(forKey: "emoji.paste") as? Bool ?? true && AXIsProcessTrusted() {
            let src = CGEventSource(stateID: .combinedSessionState)
            let down = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: true)     // V
            let up = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: false)
            down?.flags = .maskCommand
            up?.flags = .maskCommand
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
            model.toast("face.smiling", "Typed " + e, sound: "none")
        } else {
            model.toast("face.smiling", "Copied " + e, sound: "none")
        }
    }
}

func emojiTabs(_ noRecent: Bool) -> [(String, String)] {
    var t: [(String, String)] = noRecent ? [] : [("Recent", "clock.fill")]
    for s in emojiSets { t.append((s.0, s.1)) }
    return t
}

struct EmojiView: View {
    @ObservedObject var m: Model
    @ObservedObject var e = EmojiStore.shared
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                BackToTools(m: m)
                Spacer()
                ForEach(emojiTabs(e.recent.isEmpty), id: \.0) { s in
                    Button(action: { e.group = s.0 }) {
                        Image(systemName: s.1).font(.system(size: 11, weight: .semibold))
                            .foregroundColor(e.group == s.0 ? .black : dim)
                            .frame(width: 26, height: 22)
                            .background(Capsule().fill(e.group == s.0 ? amber : Color.clear))
                    }
                    .buttonStyle(Press())
                    .help(s.0)
                }
                Button(action: { NSApp.orderFrontCharacterPalette(nil) }) {
                    Image(systemName: "ellipsis").font(.system(size: 11, weight: .bold)).foregroundColor(dim).frame(width: 26, height: 22)
                }
                .buttonStyle(Press())
                .help("Every emoji (the macOS picker)")
            }
            .frame(height: 22)
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 2), count: 12), spacing: 2) {
                    ForEach(e.list(e.group), id: \.self) { x in
                        Button(action: { e.pick(x) }) {
                            Text(x).font(.system(size: 20)).frame(width: 30, height: 30).contentShape(Rectangle())
                        }
                        .buttonStyle(Press())
                    }
                }
            }
            .frame(height: 96)
        }
        .padding(.horizontal, 18)
    }
}

// ======================= teleprompter =======================
final class Prompter: ObservableObject {
    static let shared = Prompter()
    @Published var playing = true
    @Published var offset: CGFloat = 0
    @Published var textH: CGFloat = 0
    var timer: Timer? = nil
    var text: String { return UserDefaults.standard.string(forKey: "prompter.text") ?? "" }
    var speed: Double {
        get { let v = UserDefaults.standard.double(forKey: "prompter.speed"); return v > 0 ? v : 28 }
        set { UserDefaults.standard.set(newValue, forKey: "prompter.speed"); objectWillChange.send() }
    }
    func start() {
        // No script: don't start (a blank strip you can't read or understand would just sit there)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            model.toast("text.alignleft", "Add a script first", "Copy your text, then press Paste in the Prompter tab", sound: "none")
            return
        }
        offset = 0
        playing = true
        withAnimation(notchAnimation()) { model.prompterOn = true }
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let s = self, s.playing else { return }
            s.offset += CGFloat(s.speed / 30)
            if s.textH > 0 && s.offset > s.textH + 30 {                     // the end: the last line has scrolled away
                s.playing = false
                // close the prompter by itself a moment later (unless you pressed Restart)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if !s.playing && s.timer != nil { s.stop() } }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    func stop() {
        timer?.invalidate()
        timer = nil
        withAnimation(notchAnimation()) { model.prompterOn = false }
    }
    func restart() { offset = 0; playing = true }
    func pasteScript() {
        if let s = NSPasteboard.general.string(forType: .string), !s.isEmpty {
            UserDefaults.standard.set(s, forKey: "prompter.text")
            restart()
            objectWillChange.send()
        }
    }
}

struct PrompterStrip: View {
    @ObservedObject var p = Prompter.shared
    @AppStorage("prompter.size") var size = 15.0
    @AppStorage("prompter.text") var script = ""
    let height: CGFloat
    var body: some View {
        GeometryReader { g in
            Text(script.isEmpty ? "No script yet. Copy your text, then press the clipboard button below." : script)
                .font(.system(size: CGFloat(size), weight: .semibold, design: .rounded))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .frame(width: g.size.width)
                .fixedSize(horizontal: false, vertical: true)
                .background(GeometryReader { t in
                    Color.clear
                        .onAppear { p.textH = t.size.height }
                        .onChange(of: t.size.height) { _, v in p.textH = v }
                })
                .offset(y: height * 0.35 - p.offset)
        }
        .frame(height: height)
        .clipped()
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.25),
                                     .init(color: .black, location: 0.75), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
    }
}

struct PrompterView: View {
    @ObservedObject var m: Model
    @ObservedObject var p = Prompter.shared
    var body: some View {
        VStack(spacing: 6) {
            PrompterStrip(height: 70)
            HStack(spacing: 8) {
                BackToTools(m: m)
                Spacer()
                SmallToggle(icon: "tortoise.fill", on: false, tint: amber, help: "Slower") { p.speed = max(8, p.speed - 6) }
                IslandButton(icon: (m.prompterOn && p.playing) ? "pause.fill" : "play.fill", tint: amber) {
                    if m.prompterOn { p.playing.toggle() } else { p.start() }
                }
                SmallToggle(icon: "hare.fill", on: false, tint: amber, help: "Faster") { p.speed = min(120, p.speed + 6) }
                SmallToggle(icon: "arrow.counterclockwise", on: false, tint: amber, help: "Back to the start") { p.restart() }
                SmallToggle(icon: "doc.on.clipboard", on: false, tint: amber, help: "Paste a script from the clipboard") { p.pasteScript() }
                Spacer()
                Button(action: { p.stop(); withAnimation(contentAnimation()) { m.islandTab = "tools" } }) {
                    HStack(spacing: 4) {
                        Image(systemName: m.prompterOn ? "stop.fill" : "xmark").font(.system(size: 9, weight: .bold))
                        Text(m.prompterOn ? "Stop prompter" : "Close").font(mono(11, .semibold))
                    }
                    .foregroundColor(m.prompterOn ? Color.red : dim)
                }
                .buttonStyle(Press())
                .help(m.prompterOn ? "Stop the teleprompter and close it" : "Back to Tools")
            }
            .frame(height: 30)
        }
        .padding(.horizontal, 18)
    }
}

// ======================= copy text from the screen =======================
func grabText() {
    withAnimation(notchAnimation()) { model.islandHover = false }
    let path = NSTemporaryDirectory() + "mynotch-text.png"
    try? FileManager.default.removeItem(atPath: path)
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) {
        _ = runTool("/usr/sbin/screencapture", ["-i", "-x", path])      // drag a box (Esc cancels)
        guard let img = NSImage(contentsOfFile: path), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
        let text = (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        try? FileManager.default.removeItem(atPath: path)
        DispatchQueue.main.async {
            if text.isEmpty { model.toast("text.viewfinder", "No text found"); return }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            model.toast("text.viewfinder", "Text copied", String(text.prefix(28)))
        }
    }
}

// ======================= mini player =======================
// Three sizes (right-click it, or Settings): Mini, Player and Expanded. Swipe sideways on it to skip.
func miniSize() -> String { return UserDefaults.standard.string(forKey: "mini.size") ?? "player" }
func miniDimensions(_ s: String) -> NSSize {
    switch s {
    case "mini": return NSSize(width: 210, height: 60)
    case "expanded": return NSSize(width: 300, height: 380)
    default: return NSSize(width: 320, height: 92)
    }
}

final class MiniPlayer {
    static let shared = MiniPlayer()
    var panel: NSPanel? = nil
    var scrollMonitor: Any? = nil
    var swipe: CGFloat = 0
    func toggle() {
        if let p = panel {
            p.orderOut(nil)
            panel = nil
            if let mon = scrollMonitor { NSEvent.removeMonitor(mon) }
            scrollMonitor = nil
            model.miniOn = false
            return
        }
        let size = miniDimensions(miniSize())
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: MiniPlayerView(m: model))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        p.contentView = host
        let d = UserDefaults.standard
        if d.object(forKey: "mini.x") != nil {
            p.setFrameOrigin(NSPoint(x: d.double(forKey: "mini.x"), y: d.double(forKey: "mini.y")))
        } else if let s = NSScreen.main?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: s.maxX - size.width - 24, y: s.minY + 24))
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: p, queue: .main) { _ in
            d.set(p.frame.origin.x, forKey: "mini.x")
            d.set(p.frame.origin.y, forKey: "mini.y")
        }
        // swipe sideways with two fingers to skip songs
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { [weak self] e in
            guard let me = self, e.window === me.panel, e.hasPreciseScrollingDeltas, e.momentumPhase.isEmpty else { return e }
            if e.phase == .began { me.swipe = 0 }
            me.swipe += e.scrollingDeltaX
            if abs(me.swipe) > 60 {
                model.media(me.swipe < 0 ? "next" : "prev")
                me.swipe = -10000 * (me.swipe < 0 ? -1 : 1)        // once per swipe
            }
            if e.phase == .ended { me.swipe = 0 }
            return e
        }
        p.orderFrontRegardless()
        panel = p
        model.miniOn = true
    }
    func setSize(_ s: String) {
        UserDefaults.standard.set(s, forKey: "mini.size")
        guard let p = panel else { return }
        let size = miniDimensions(s)
        var f = p.frame
        f.origin.y += f.height - size.height          // keep the top edge where it was
        f.size = size
        p.setFrame(f, display: true, animate: true)
        p.contentView?.frame = NSRect(origin: .zero, size: size)
    }
}

// Lets you drag the mini player around by its background
struct DragArea: NSViewRepresentable {
    final class V: NSView { override func mouseDown(with e: NSEvent) { window?.performDrag(with: e) } }
    func makeNSView(context: Context) -> NSView { return V() }
    func updateNSView(_ v: NSView, context: Context) {}
}

struct MiniPlayerView: View {
    @ObservedObject var m: Model
    @AppStorage("mini.size") var size = "player"
    func art(_ s: CGFloat) -> some View {
        Group {
            if let img = m.cardArt { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
            else { Image(systemName: "music.note").font(.system(size: s * 0.3)).foregroundColor(.white).frame(maxWidth: .infinity, maxHeight: .infinity).background(m.tint) }
        }
        .frame(width: s, height: s)
        .clipShape(RoundedRectangle(cornerRadius: s * 0.18, style: .continuous))
    }
    var controls: some View {
        let playing = m.np.state == "playing"
        return HStack(spacing: 2) {
            IslandButton(icon: "backward.fill", tint: m.tint) { m.media("prev") }
            IslandButton(icon: playing ? "pause.fill" : "play.fill", big: size == "expanded", tint: m.tint) { m.media(m.np.title.isEmpty ? "resume" : "playpause") }
            IslandButton(icon: "forward.fill", tint: m.tint) { m.media("next") }
        }
    }
    var titles: some View {
        VStack(alignment: size == "expanded" ? .center : .leading, spacing: 2) {
            Text(m.np.title.isEmpty ? "Nothing playing" : m.cardTitle).font(mono(13, .semibold)).foregroundColor(.white).lineLimit(1)
            Text(m.cardArtist).font(mono(11)).foregroundColor(dim).lineLimit(1)
        }
    }
    var body: some View {
        let dims = miniDimensions(size)
        let radius: CGFloat = size == "mini" ? 18 : 24
        Group {
            switch size {
            case "mini":
                HStack(spacing: 8) {
                    art(40)
                    Text(m.np.title.isEmpty ? "Nothing playing" : m.cardTitle).font(mono(11.5, .semibold)).foregroundColor(.white).lineLimit(1)
                    Spacer(minLength: 0)
                    IslandButton(icon: m.np.state == "playing" ? "pause.fill" : "play.fill", tint: m.tint) { m.media(m.np.title.isEmpty ? "resume" : "playpause") }
                }
                .padding(10)
            case "expanded":
                VStack(spacing: 10) {
                    art(220)
                    titles
                    if !m.lyrics.isEmpty {
                        TimelineView(.periodic(from: Date(), by: 0.5)) { ctx in
                            let t = m.np.pos + (m.np.state == "playing" ? ctx.date.timeIntervalSince(m.npStamp) : 0)
                            Text(m.lyricLine(at: t)).font(mono(11.5, .semibold)).foregroundColor(m.tint).lineLimit(1)
                        }
                    }
                    controls
                }
                .padding(.top, 22)
                .padding(.horizontal, 16)
                .frame(maxHeight: .infinity, alignment: .top)
            default:
                HStack(spacing: 12) {
                    art(64)
                    VStack(alignment: .leading, spacing: 2) {
                        titles
                        controls
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
            }
        }
        .frame(width: dims.width, height: dims.height)
        .background(DragArea())
        .background(ZStack { LiquidGlass(cornerRadius: radius, clear: true); Color.black.opacity(0.35) })
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            Button(action: { MiniPlayer.shared.toggle() }) {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundColor(dim)
                    .frame(width: 18, height: 18).background(Circle().fill(Color.white.opacity(0.1)))
            }
            .buttonStyle(Press())
            .padding(8)
        }
        .contextMenu {
            Button("Mini") { MiniPlayer.shared.setSize("mini") }
            Button("Player") { MiniPlayer.shared.setSize("player") }
            Button("Expanded") { MiniPlayer.shared.setSize("expanded") }
            Divider()
            Button("Close") { MiniPlayer.shared.toggle() }
        }
        .environment(\.colorScheme, .dark)
    }
}

// ======================= shelf file actions =======================
let imageExts = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "gif", "webp", "bmp"]

func freeURL(_ dir: URL, _ name: String, _ ext: String) -> URL {
    var u = dir.appendingPathComponent(name).appendingPathExtension(ext)
    var n = 2
    while FileManager.default.fileExists(atPath: u.path) {
        u = dir.appendingPathComponent("\(name) \(n)").appendingPathExtension(ext)
        n += 1
    }
    return u
}
func outFolder(_ src: URL) -> URL {
    let d = src.deletingLastPathComponent()
    if FileManager.default.isWritableFile(atPath: d.path) { return d }
    return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
}

func shelfAction(_ doing: String, _ work: @escaping () -> URL?) {
    model.toast("gearshape.2.fill", doing, sound: "none")
    DispatchQueue.global().async {
        let r = work()
        DispatchQueue.main.async {
            if let r = r, FileManager.default.fileExists(atPath: r.path) {
                withAnimation { model.addToShelf(r) }
                model.toast("checkmark.circle.fill", "Done", r.lastPathComponent)
            } else {
                model.toast("exclamationmark.triangle.fill", "That didn't work")
            }
        }
    }
}

func zipFiles(_ urls: [URL]) {
    guard let first = urls.first else { return }
    shelfAction("Zipping…") {
        let dir = outFolder(first)
        if urls.count == 1 {
            let out = freeURL(dir, first.deletingPathExtension().lastPathComponent, "zip")
            _ = runTool("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", first.path, out.path])
            return out
        }
        // several files: gather them in a folder first, then zip the folder
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("MyNotch-zip-\(UUID().uuidString)")
        let folder = tmp.appendingPathComponent("Shelf Files")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for u in urls { try? FileManager.default.copyItem(at: u, to: folder.appendingPathComponent(u.lastPathComponent)) }
        let out = freeURL(dir, "Shelf Files", "zip")
        _ = runTool("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", folder.path, out.path])
        try? FileManager.default.removeItem(at: tmp)
        return out
    }
}
func unzipFile(_ u: URL) {
    shelfAction("Unzipping…") {
        let dir = outFolder(u)
        let base = u.deletingPathExtension().lastPathComponent
        var folder = dir.appendingPathComponent(base)
        var n = 2
        while FileManager.default.fileExists(atPath: folder.path) { folder = dir.appendingPathComponent("\(base) \(n)"); n += 1 }
        _ = runTool("/usr/bin/ditto", ["-x", "-k", u.path, folder.path])
        return folder
    }
}
func convertImage(_ u: URL, to fmt: String, shrink: Bool = false) {
    shelfAction(shrink ? "Shrinking…" : "Converting…") {
        let ext = fmt == "jpeg" ? "jpg" : fmt
        let name = u.deletingPathExtension().lastPathComponent + (shrink ? " (small)" : "")
        let out = freeURL(outFolder(u), name, ext)
        var args = ["-s", "format", fmt]
        if shrink { args = ["-Z", "1600"] + args + ["-s", "formatOptions", "70"] }
        _ = runTool("/usr/bin/sips", args + [u.path, "--out", out.path])
        return out
    }
}
func shrinkPDF(_ u: URL) {
    shelfAction("Shrinking…") {
        guard let doc = PDFDocument(url: u),
              let filter = QuartzFilter(url: URL(fileURLWithPath: "/System/Library/Filters/Reduce File Size.qfilter")) else { return nil }
        let out = freeURL(outFolder(u), u.deletingPathExtension().lastPathComponent + " (small)", "pdf")
        let ok = doc.write(to: out, withOptions: [PDFDocumentWriteOption(rawValue: "QuartzFilter"): filter])
        return ok ? out : nil
    }
}

// ======================= watch a folder =======================
// New files in the folder you pick (Downloads to start with) land on the shelf by themselves.
final class FolderWatch {
    static let shared = FolderWatch()
    var known = Set<String>()
    var sizes: [String: Int64] = [:]
    var source: DispatchSourceFileSystemObject? = nil
    var fd: Int32 = -1
    var pendingPoll = false
    var folder = ""
    static var path: String {
        let p = UserDefaults.standard.string(forKey: "watch.folder") ?? ""
        return p.isEmpty ? NSHomeDirectory() + "/Downloads" : p
    }
    func restart() {
        source?.cancel()
        source = nil
        // The dispatch source owns the descriptor and closes it in its cancel
        // handler. Closing it here can race with a queued filesystem event.
        fd = -1
        known = []
        sizes = [:]
        guard UserDefaults.standard.bool(forKey: "watch.on") else { return }
        folder = FolderWatch.path
        known = Set(list())
        let watchFD = open(folder, O_EVTONLY)
        guard watchFD >= 0 else { return }
        fd = watchFD
        let s = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: watchFD,
            eventMask: [.write, .extend, .attrib, .rename],
            queue: DispatchQueue.global(qos: .utility))
        s.setEventHandler { [weak self] in
            guard let self else { return }
            // Coalesce bursts while a download is being written.
            DispatchQueue.main.async {
                guard !self.pendingPoll else { return }
                self.pendingPoll = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    self.pendingPoll = false
                    self.poll()
                }
            }
        }
        s.setCancelHandler { [weak self] in
            close(watchFD)
            if let self, self.fd == watchFD { self.fd = -1 }
        }
        source = s
        s.resume()
    }
    func list() -> [String] {
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { !$0.hasPrefix(".") }
    }
    func poll() {
        if model.paused { return }
        let now = list()
        let partial = ["download", "crdownload", "part", "partial", "tmp", "opdownload"]
        for n in now where !known.contains(n) {
            if partial.contains((n as NSString).pathExtension.lowercased()) { continue }
            let p = folder + "/" + n
            let size = (try? FileManager.default.attributesOfItem(atPath: p)[.size] as? Int64) ?? 0
            if let before = sizes[n], before == size {          // finished: the size stopped changing
                known.insert(n)
                sizes[n] = nil
                let u = URL(fileURLWithPath: p)
                withAnimation { model.addToShelf(u) }
                model.toast("folder.fill", "New in " + (folder as NSString).lastPathComponent, n)
            } else {
                sizes[n] = size
            }
        }
        known = known.intersection(now)
    }
}

// ======================= Settings > Extras =======================
struct ExtrasPage: View {
    @ObservedObject var m: Model
    @ObservedObject var p = Prompter.shared
    @AppStorage("feat.lowBattery") var lowBattery = true
    @AppStorage("saver.auto") var saverAuto = true
    @AppStorage("pomo.work") var work = 25
    @AppStorage("pomo.short") var short = 5
    @AppStorage("pomo.long") var long = 15
    @AppStorage("pomo.rounds") var rounds = 4
    @AppStorage("prompter.text") var script = ""
    @AppStorage("prompter.size") var size = 15.0
    @AppStorage("watch.on") var watchOn = false
    @AppStorage("watch.folder") var watchFolder = ""
    @AppStorage("emoji.paste") var emojiPaste = true
    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Toggle("Warn me at 20%, 10% and 5%", isOn: $lowBattery)
                    Toggle("Battery saver", isOn: Binding(get: { saverAuto }, set: { saverAuto = $0; Saver.check() }))
                } header: {
                    SectionTitle("Battery")
                } footer: {
                    Text("Battery saver turns on in Low Power Mode or when you're on battery at 20% or less. It pauses live audio capture, the pet and confetti, while keeping album colours and animated bars visible." + (m.saving ? " It's on right now." : ""))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Toggle("Pomodoro button in the Tools tab", isOn: toolShown("pomodoro"))
                    Stepper("Focus: \(work) min", value: $work, in: 5...90, step: 5)
                    Stepper("Short break: \(short) min", value: $short, in: 1...30)
                    Stepper("Long break: \(long) min", value: $long, in: 5...60, step: 5)
                    Stepper("Long break after \(rounds) rounds", value: $rounds, in: 2...8)
                } header: {
                    SectionTitle("Pomodoro")
                } footer: {
                    Text("Focus, short break, focus… then a long break. It keeps going until you click Pomodoro again or cancel the timer.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Toggle("Prompter button in the Tools tab", isOn: toolShown("prompter"))
                    TextEditor(text: $script)
                        .font(.system(size: 13))
                        .frame(height: 120)
                        .overlay(alignment: .topLeading) {
                            if script.isEmpty { Text("Type or paste your script here").foregroundStyle(.tertiary).padding(.top, 1).padding(.leading, 5).allowsHitTesting(false) }
                        }
                    HStack {
                        Text("Speed")
                        Slider(value: Binding(get: { p.speed }, set: { p.speed = $0 }), in: 8...120)
                    }
                    HStack {
                        Text("Text size")
                        Slider(value: $size, in: 11...24)
                    }
                    HStack { Spacer(); Button(m.prompterOn ? "Stop" : "Start Now") { if m.prompterOn { p.stop() } else { p.start() } } }
                } header: {
                    SectionTitle("Teleprompter")
                } footer: {
                    Text("Your script scrolls just under the camera, so your eyes stay near it on video calls. Open the notch for pause, speed and Stop.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Toggle("Put new files on the shelf", isOn: Binding(get: { watchOn }, set: { watchOn = $0; FolderWatch.shared.restart() }))
                    HStack {
                        Text("Folder")
                        Spacer()
                        Text((FolderWatch.path as NSString).abbreviatingWithTildeInPath).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        Button("Choose…") {
                            let o = NSOpenPanel()
                            o.canChooseDirectories = true
                            o.canChooseFiles = false
                            NSApp.activate(ignoringOtherApps: true)
                            if o.runModal() == .OK, let u = o.url { watchFolder = u.path; FolderWatch.shared.restart() }
                        }
                    }
                } header: {
                    SectionTitle("Watch a folder")
                } footer: {
                    Text("Finished downloads (or anything new in the folder) land on the shelf by themselves.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Toggle("Emoji button", isOn: toolShown("emoji"))
                    Toggle("Type the emoji straight into the app you're using", isOn: $emojiPaste)
                    Toggle("Calculator button", isOn: toolShown("calc"))
                    Toggle("Copy Text button", isOn: toolShown("text"))
                    Toggle("Mini player button", isOn: toolShown("mini"))
                    HStack { Spacer(); Button(m.miniOn ? "Close Mini Player" : "Open Mini Player") { MiniPlayer.shared.toggle() } }
                } header: {
                    SectionTitle("More tools")
                } footer: {
                    Text("Emoji typing needs \(accessName) (General > Permissions); without it the emoji is just copied. Copy Text asks for Screen Recording the first time: drag a box over any text and it's copied.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
    }
}
