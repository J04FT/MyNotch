import SwiftUI
import AppKit
import Translation

// More from Droppy: keyboard shortcuts, call timer, weather, translate, text actions,
// the Action Ring, app icons, wallpaper-aware glass and resting while the Mac is locked.

// ======================= keyboard shortcuts =======================
func hotkeyPressed(_ id: UInt32) {
    switch id {
    case 1: model.toggleMicMute()                                                     // Ctrl+Opt+A
    case 2: if feature("clipHotkey") { island.openNotch(tab: "shelf", keep: true) }   // Ctrl+Opt+V
    case 3: if feature("textActions") { grabSelection() }                             // Ctrl+Opt+C
    case 4: if feature("actionRing") { ActionRing.shared.toggle() }                   // Ctrl+Opt+Space
    case 5: MenuBarHider.shared.toggle()                                              // Ctrl+Opt+M
    case 6: if feature("likeHotkey") { likeFromKeyboard() }                           // Ctrl+Opt+L
    case 7: if feature("playlistHotkey") { playlistFromKeyboard() }                   // Ctrl+Opt+P
    default: break
    }
}

// Ctrl+Opt+L: like (or unlike) the song playing, with a pop-up so you know it worked
func likeFromKeyboard() {
    let m = model
    if !m.canLike { m.toast("music.note", "Nothing playing", "Play a song in Spotify or Music", sound: "none"); return }
    let before = m.liked
    m.toggleLike()
    if m.liked == before { return }        // it couldn't (toggleLike already said why)
    let place = m.np.app == "Music" ? "Favourites" : "Liked Songs"
    m.toast(m.likeIcon, m.liked ? "Added to " + place : "Removed from " + place, m.np.title)
}

// Ctrl+Opt+P: open the notch on Music with the playlist list showing
func playlistFromKeyboard() {
    let m = model
    if !m.canPlaylist { m.toast("music.note", "Nothing playing", "Play a song in Spotify or Music", sound: "none"); return }
    island.openNotch(tab: "music", keep: true)
    if !m.playlistPanel { m.togglePlaylistPanel() }
}

func startBatch2() {
    let t = Timer(timeInterval: 2, repeats: true) { _ in checkCall() }
    RunLoop.main.add(t, forMode: .common)
    // rest while the Mac is locked or asleep (the lock screen widgets keep going)
    let dnc = DistributedNotificationCenter.default()
    dnc.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in setPaused(true) }
    dnc.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in setPaused(false) }
    let wnc = NSWorkspace.shared.notificationCenter
    wnc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in setPaused(true) }
    wnc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in setPaused(false) }
    wnc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in checkWallpaper() }
    checkWallpaper()
    WeatherStore.shared.refresh()
    let slow = Timer(timeInterval: 600, repeats: true) { _ in checkWallpaper(); WeatherStore.shared.refresh() }
    RunLoop.main.add(slow, forMode: .common)
    AppIcons.applySaved()
    MenuBarHider.shared.start()          // Settings > Menu Bar
    UpdateAlert.shared.start()           // a pop-up when a new version is on GitHub
}

func setPaused(_ on: Bool) {
    if on && !feature("rest") { return }
    if model.paused != on { model.paused = on }
    if !on { checkWallpaper(); WeatherStore.shared.refreshIfOld() }
}

// ======================= call timer =======================
let callApps = ["com.apple.FaceTime", "us.zoom.xos", "com.microsoft.teams2", "com.microsoft.teams", "com.hnc.Discord",
                "com.tinyspeck.slackmacgap", "Cisco-Systems.Spark", "com.cisco.webexmeetingsapp", "com.skype.skype", "com.google.Chrome.app.kjgfgldnnfoeklkmfkjfagphfepbbdan"]
func checkCall() {
    guard feature("callTimer"), !model.paused else {
        if model.callStart != nil { model.callStart = nil }
        return
    }
    // a call app is open and the microphone is in use
    let app = NSWorkspace.shared.runningApplications.contains { callApps.contains($0.bundleIdentifier ?? "") }
    let on = app && model.micOn
    if on && model.callStart == nil { withAnimation(notchAnimation()) { model.callStart = Date() } }
    else if !on && model.callStart != nil {
        let mins = Int(Date().timeIntervalSince(model.callStart!) / 60)
        withAnimation(notchAnimation()) { model.callStart = nil }
        if mins >= 1 { model.toast("phone.down.fill", "Call ended", "\(mins) min") }
    }
}

// ======================= glass that suits your wallpaper =======================
// How bright the wallpaper is where the notch opens (top middle). Bright wallpapers make clear glass hard to read,
// so the glass gets a little darker on them (Settings > Appearance).
func checkWallpaper() {
    guard let sc = island.screen ?? NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: sc) else { return }
    DispatchQueue.global().async {
        guard let img = NSImage(contentsOf: url), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let w = cg.width, h = cg.height
        guard let part = cg.cropping(to: CGRect(x: Int(Double(w) * 0.3), y: 0, width: Int(Double(w) * 0.4), height: Int(Double(h) * 0.35))),
              let ctx = CGContext(data: nil, width: 16, height: 8, bitsPerComponent: 8, bytesPerRow: 64, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.draw(part, in: CGRect(x: 0, y: 0, width: 16, height: 8))
        guard let raw = ctx.data else { return }
        let px = raw.assumingMemoryBound(to: UInt8.self)
        var sum = 0.0
        for i in 0..<(16 * 8) {
            sum += (0.299 * Double(px[i * 4]) + 0.587 * Double(px[i * 4 + 1]) + 0.114 * Double(px[i * 4 + 2])) / 255
        }
        let v = sum / 128
        DispatchQueue.main.async { if abs(model.wallBright - v) > 0.02 { model.wallBright = v } }
    }
}
// extra darkness for the bottom of the glass on bright wallpapers
func adaptiveGlass() -> Double {
    guard UserDefaults.standard.object(forKey: "look.glassAdapt") as? Bool ?? true else { return 0 }
    return max(0, model.wallBright - 0.5) * 0.9
}

// ======================= weather tab =======================
struct HourW: Identifiable { let id: Int; let time: Date; let temp: Double; let code: Int }
struct DayW: Identifiable { let id: Int; let date: Date; let hi: Double; let lo: Double; let code: Int }

final class WeatherStore: ObservableObject {
    static let shared = WeatherStore()
    @Published var temp: Double? = nil
    @Published var feels: Double? = nil
    @Published var code = 3
    @Published var wind = 0.0
    @Published var hours: [HourW] = []
    @Published var days: [DayW] = []
    var updated: Date? = nil

    func refreshIfOld() {
        if updated == nil || Date().timeIntervalSince(updated!) > 20 * 60 { refresh() }
    }
    func refresh() {
        if Rain.town.isEmpty || model.paused { return }
        let lat = UserDefaults.standard.double(forKey: "lat"), lon = UserDefaults.standard.double(forKey: "lon")
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,apparent_temperature,weather_code,wind_speed_10m&hourly=temperature_2m,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=5&timeformat=unixtime") else { return }
        Rain.json(url) { j in
            guard let j = j else { return }
            func num(_ a: Any?) -> Double? { return (a as? Double) ?? (a as? Int).map(Double.init) }
            let c = j["current"] as? [String: Any] ?? [:]
            var hours: [HourW] = []
            if let h = j["hourly"] as? [String: Any], let t = h["time"] as? [Any], let temps = h["temperature_2m"] as? [Any], let codes = h["weather_code"] as? [Any] {
                let now = Date().timeIntervalSince1970
                for i in 0..<min(t.count, temps.count, codes.count) {
                    guard let ts = num(t[i]), ts >= now - 1800, let tv = num(temps[i]) else { continue }
                    hours.append(HourW(id: i, time: Date(timeIntervalSince1970: ts), temp: tv, code: Int(num(codes[i]) ?? 3)))
                    if hours.count >= 6 { break }
                }
            }
            var days: [DayW] = []
            if let d = j["daily"] as? [String: Any], let t = d["time"] as? [Any], let hi = d["temperature_2m_max"] as? [Any],
               let lo = d["temperature_2m_min"] as? [Any], let codes = d["weather_code"] as? [Any] {
                for i in 0..<min(t.count, hi.count, lo.count, codes.count) {
                    guard let ts = num(t[i]), let a = num(hi[i]), let b = num(lo[i]) else { continue }
                    days.append(DayW(id: i, date: Date(timeIntervalSince1970: ts), hi: a, lo: b, code: Int(num(codes[i]) ?? 3)))
                }
            }
            DispatchQueue.main.async {
                self.temp = num(c["temperature_2m"])
                self.feels = num(c["apparent_temperature"])
                self.code = Int(num(c["weather_code"]) ?? 3)
                self.wind = num(c["wind_speed_10m"]) ?? 0
                self.hours = hours
                self.days = days
                self.updated = Date()
            }
        }
    }
}

func deg(_ v: Double?) -> String { return v.map { "\(Int($0.rounded()))°" } ?? "--°" }
func weatherHeight() -> CGFloat { return Rain.town.isEmpty ? 70 : 132 }

struct WeatherView: View {
    @ObservedObject var w = WeatherStore.shared
    var body: some View {
        Group {
            if Rain.town.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor).font(.system(size: 22))
                    Text("Set your town in Settings > Today & Weather").font(mono(12, .semibold)).foregroundColor(.white)
                }
                .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 8) {
                    HStack(alignment: .center, spacing: 12) {
                        Image(systemName: weatherSymbol(w.code)).symbolRenderingMode(.multicolor).font(.system(size: 30))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(deg(w.temp)).font(mono(26, .bold)).foregroundColor(.white)
                            Text(weatherName(w.code)).font(mono(11, .semibold)).foregroundColor(dim).lineLimit(1)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            if let d = w.days.first { Text("H \(deg(d.hi))  L \(deg(d.lo))").font(mono(10.5, .semibold)).foregroundColor(.white) }
                            Text("Feels \(deg(w.feels)) · \(Int(w.wind.rounded())) km/h").font(mono(10.5)).foregroundColor(dim)
                            Text(Rain.town).font(mono(10.5)).foregroundColor(dim).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        HStack(spacing: 10) {
                            ForEach(w.hours) { h in
                                VStack(spacing: 3) {
                                    Text(h.id == w.hours.first?.id ? "Now" : clockString(h.time, "HH")).font(mono(9.5, .semibold)).foregroundColor(dim)
                                    Image(systemName: weatherSymbol(h.code)).symbolRenderingMode(.multicolor).font(.system(size: 13)).frame(height: 16)
                                    Text(deg(h.temp)).font(mono(10.5, .semibold)).foregroundColor(.white)
                                }
                            }
                        }
                    }
                    .frame(height: 62)
                    HStack(spacing: 6) {
                        ForEach(w.days.dropFirst().prefix(4)) { d in
                            HStack(spacing: 6) {
                                Text(clockString(d.date, "EEE")).font(mono(10.5, .semibold)).foregroundColor(dim)
                                Image(systemName: weatherSymbol(d.code)).symbolRenderingMode(.multicolor).font(.system(size: 12))
                                Text("\(deg(d.hi)) \(deg(d.lo))").font(mono(10.5, .semibold)).foregroundColor(.white)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.06)))
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .onAppear { w.refreshIfOld() }
    }
}

// ======================= translate =======================
let translateLanguages: [(String, String)] = [("en", "English"), ("es", "Spanish"), ("fr", "French"), ("de", "German"), ("it", "Italian"),
                                              ("pt", "Portuguese"), ("nl", "Dutch"), ("pl", "Polish"), ("ja", "Japanese"), ("ko", "Korean"),
                                              ("zh", "Chinese"), ("ar", "Arabic"), ("hi", "Hindi"), ("tr", "Turkish"), ("uk", "Ukrainian")]

final class TranslateStore: ObservableObject {
    static let shared = TranslateStore()
    @Published var input = ""
    @Published var output = ""
    @Published var busy = false
    @Published var target = UserDefaults.standard.string(forKey: "tr.target") ?? "es" {
        didSet { UserDefaults.standard.set(target, forKey: "tr.target") }
    }
    @Published var config: Any? = nil       // TranslationSession.Configuration (macOS 15 and later)

    func go() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return }
        guard #available(macOS 15.0, *) else { output = "Translating needs macOS 15 or newer."; return }
        busy = true
        let lang = Locale.Language(identifier: target)
        if var c = config as? TranslationSession.Configuration, c.target == lang {
            c.invalidate()               // same language again: run it again
            config = c
        } else {
            config = TranslationSession.Configuration(source: nil, target: lang)
        }
    }
}

// Apple's on-device translation (nothing is sent online)
@available(macOS 15.0, *)
struct TranslateTask: ViewModifier {
    @ObservedObject var t = TranslateStore.shared
    func body(content: Content) -> some View {
        content.translationTask(t.config as? TranslationSession.Configuration) { session in
            let text = await MainActor.run { TranslateStore.shared.input }
            do {
                let r = try await session.translate(text)
                await MainActor.run { TranslateStore.shared.output = r.targetText; TranslateStore.shared.busy = false }
            } catch {
                await MainActor.run {
                    TranslateStore.shared.output = "Couldn't translate that. The language may need downloading: System Settings > General > Language & Region > Translation Languages."
                    TranslateStore.shared.busy = false
                }
            }
        }
    }
}
struct TranslateIfAvailable: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) { content.modifier(TranslateTask()) } else { content }
    }
}

struct TranslateView: View {
    @ObservedObject var m: Model
    @ObservedObject var t = TranslateStore.shared
    @FocusState var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                BackToTools(m: m)
                Spacer()
                Text("To").font(mono(10.5)).foregroundColor(dim)
                Menu {
                    ForEach(translateLanguages, id: \.0) { l in Button(l.1) { t.target = l.0; t.go() } }
                } label: {
                    Text(translateLanguages.first { $0.0 == t.target }?.1 ?? t.target).font(mono(11, .semibold))
                }
                .menuStyle(.borderlessButton).fixedSize()
            }
            .frame(height: 22)
            TextField("", text: $t.input, prompt: Text("Type something, then press Return").foregroundColor(dim))
                .textFieldStyle(.plain).font(mono(13, .medium)).foregroundColor(.white)
                .focused($focused)
                .onSubmit { t.go() }
                .padding(.horizontal, 10).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.07)))
            HStack(alignment: .top) {
                Text(t.busy ? "Translating…" : (t.output.isEmpty ? " " : t.output))
                    .font(mono(13, .semibold)).foregroundColor(t.busy ? dim : amber).lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !t.output.isEmpty && !t.busy {
                    SmallToggle(icon: "doc.on.doc", on: false, tint: amber, help: "Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(t.output, forType: .string)
                        model.toast("doc.on.clipboard.fill", "Copied")
                    }
                }
            }
            .frame(height: 50, alignment: .top)
        }
        .padding(.horizontal, 18)
        .modifier(TranslateIfAvailable())
        .onAppear {
            island.win?.makeKey()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = true }
        }
    }
}

// ======================= actions for the text you've selected (Ctrl+Opt+C) =======================
func postKey(_ code: CGKeyCode, _ flags: CGEventFlags) {
    // a private source, so keys you're still holding (like Ctrl and Option from the shortcut) aren't mixed in
    let src = CGEventSource(stateID: .privateState)
    let d = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true)
    let u = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false)
    d?.flags = flags
    u?.flags = flags
    d?.post(tap: .cgSessionEventTap)
    u?.post(tap: .cgSessionEventTap)
}

func grabSelection() {
    guard AXIsProcessTrusted() else {
        model.toast("exclamationmark.triangle.fill", "Needs Accessibility", "Settings > General")
        return
    }
    // 1. ask macOS for the selected text directly (works in most apps, and leaves your clipboard alone)
    if let s = selectedTextAX(), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        model.selText = s
        island.openNotch(tab: "textactions", keep: true)
        return
    }
    // 2. otherwise copy it
    let pb = NSPasteboard.general
    let before = pb.changeCount
    // wait until you've let go of Ctrl and Option (up to a second), then press Cmd-C in the app you're using
    var tries = 0
    func copyWhenReleased() {
        let held = NSEvent.modifierFlags.intersection([.control, .option, .shift])
        if !held.isEmpty && tries < 60 {
            tries += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { copyWhenReleased() }
            return
        }
        postKey(8, .maskCommand)
        readCopied(before)
    }
    copyWhenReleased()
}

// The selected text in the app you're using, read through Accessibility
func selectedTextAX() -> String? {
    let sys = AXUIElementCreateSystemWide()
    var focused: CFTypeRef? = nil
    guard AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
          let f = focused, CFGetTypeID(f) == AXUIElementGetTypeID() else { return nil }
    let el = f as! AXUIElement
    var sel: CFTypeRef? = nil
    if AXUIElementCopyAttributeValue(el, kAXSelectedTextAttribute as CFString, &sel) == .success,
       let s = sel as? String, !s.isEmpty { return s }
    // web pages (Safari and other WebKit apps) keep their selection as a "text marker range"
    var range: CFTypeRef? = nil
    if AXUIElementCopyAttributeValue(el, "AXSelectedTextMarkerRange" as CFString, &range) == .success, let r = range {
        var text: CFTypeRef? = nil
        if AXUIElementCopyParameterizedAttributeValue(el, "AXStringForTextMarkerRange" as CFString, r, &text) == .success,
           let s = text as? String, !s.isEmpty { return s }
    }
    return nil
}

func readCopied(_ before: Int, secondTry: Bool = false) {
    let pb = NSPasteboard.general
    DispatchQueue.main.asyncAfter(deadline: .now() + (secondTry ? 0.6 : 0.35)) {
        guard pb.changeCount != before, let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            if !secondTry {
                // some apps ignore a pressed key that comes from another app, so ask macOS's
                // System Events to press Cmd-C instead (macOS may ask once to allow this)
                DispatchQueue.global().async {
                    _ = runTool("/usr/bin/osascript", ["-e", "tell application \"System Events\" to keystroke \"c\" using command down"])
                    DispatchQueue.main.async { readCopied(before, secondTry: true) }
                }
                return
            }
            let app = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
            model.toast("text.cursor", "Select some text first", app.isEmpty ? "" : "in " + app)
            return
        }
        model.selText = s
        island.openNotch(tab: "textactions", keep: true)
    }
}

// change the selected text and put it back in place of the selection
func replaceSelection(_ text: String) {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(text, forType: .string)
    model.pbCount = pb.changeCount
    model.keepOpen = false
    withAnimation(notchAnimation()) { model.islandHover = false }       // hands the keyboard back first
    island.win?.ignoresMouseEvents = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { postKey(9, .maskCommand) }     // Cmd-V
}

struct TextActionsView: View {
    @ObservedObject var m: Model
    var body: some View {
        let s = m.selText
        let words = s.split { $0 == " " || $0 == "\n" }.count
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\u{201C}" + s.trimmingCharacters(in: .whitespacesAndNewlines) + "\u{201D}")
                    .font(mono(12, .medium)).foregroundColor(.white).lineLimit(2)
                Spacer(minLength: 8)
                Text("\(words) words · \(s.count) letters").font(mono(10)).foregroundColor(dim).fixedSize()
            }
            .frame(height: 34, alignment: .top)
            HStack(spacing: 6) {
                QuickToggle(icon: "magnifyingglass", label: "Search", on: false, colour: .blue) {
                    let q = s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                    if let u = URL(string: "https://www.google.com/search?q=" + q) { NSWorkspace.shared.open(u) }
                }
                QuickToggle(icon: "character.bubble.fill", label: "Translate", on: false, colour: .teal) {
                    TranslateStore.shared.input = s
                    withAnimation(contentAnimation()) { m.islandTab = "translate" }
                    TranslateStore.shared.go()
                }
                QuickToggle(icon: "book.fill", label: "Define", on: false, colour: .brown) {
                    let q = s.trimmingCharacters(in: .whitespacesAndNewlines).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                    if let u = URL(string: "dict://" + q) { NSWorkspace.shared.open(u) }
                }
                QuickToggle(icon: "textformat", label: "Plain", on: false, colour: .gray) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(s, forType: .string)
                    model.toast("doc.on.clipboard.fill", "Copied as plain text")
                }
                QuickToggle(icon: "textformat.size.larger", label: "UPPER", on: false, colour: .orange) { replaceSelection(s.uppercased()) }
                QuickToggle(icon: "textformat.size.smaller", label: "lower", on: false, colour: .orange) { replaceSelection(s.lowercased()) }
                QuickToggle(icon: "textformat.alt", label: "Title", on: false, colour: .orange) { replaceSelection(s.capitalized) }
            }
            .frame(height: 54)
            Text("UPPER, lower and Title change the text where you selected it.").font(mono(9.5)).foregroundColor(dim)
        }
        .padding(.horizontal, 18)
    }
}

// ======================= the Action Ring (Ctrl+Opt+Space) =======================
final class RingPanel: NSPanel {
    override var canBecomeKey: Bool { return true }
    override func keyDown(with e: NSEvent) { if e.keyCode == 53 { ActionRing.shared.close() } else { super.keyDown(with: e) } }   // Esc
}

final class ActionRing {
    static let shared = ActionRing()
    var panel: NSPanel? = nil
    var monitor: Any? = nil
    let size: CGFloat = 300

    func toggle() { if panel != nil { close() } else { open() } }
    func open() {
        let p = NSEvent.mouseLocation
        let r = NSRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size)
        let w = RingPanel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.level = .popUpMenu
        w.backgroundColor = .clear
        w.isOpaque = false
        w.hasShadow = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: RingView())
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: r.size)
        w.contentView = host
        w.acceptsMouseMovedEvents = true
        w.makeKeyAndOrderFront(nil)
        panel = w
        // a click anywhere else closes it
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.close() }
        playSound("open")
    }
    func close() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        panel?.orderOut(nil)
        panel = nil
    }
    func run(_ action: @escaping () -> Void) {
        close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: action)
    }
}

struct RingAction: Identifiable {
    let id: String          // saved in Settings
    let label: String
    let icon: String
    let colour: Color
    let action: () -> Void
}

// Everything the Action Ring can do (Settings > Shortcuts picks 8 of them)
func ringCatalog() -> [RingAction] {
    return [
        RingAction(id: "text", label: "Copy Text", icon: "text.viewfinder", colour: .teal) { grabText() },
        RingAction(id: "colour", label: "Colour", icon: "eyedropper", colour: .pink) { model.pickColour() },
        RingAction(id: "emoji", label: "Emoji", icon: "face.smiling.inverse", colour: .yellow) { island.openNotch(tab: "emoji", keep: true) },
        RingAction(id: "timer", label: "Timer", icon: "timer", colour: .orange) { model.startTimer(25) },
        RingAction(id: "pomodoro", label: "Pomodoro", icon: "leaf.fill", colour: Color(red: 1, green: 0.4, blue: 0.35)) { Pomo.shared.toggle() },
        RingAction(id: "mic", label: model.micMuted ? "Unmute" : "Mute Mic", icon: model.micMuted ? "mic.fill" : "mic.slash.fill", colour: .red) { model.toggleMicMute() },
        RingAction(id: "awake", label: model.awake ? "Let Sleep" : "Awake", icon: "cup.and.saucer.fill", colour: .brown) { model.toggleAwake() },
        RingAction(id: "dark", label: "Dark", icon: "circle.lefthalf.filled", colour: Color(white: 0.8)) { model.toggleDark() },
        RingAction(id: "playpause", label: model.np.state == "playing" ? "Pause" : "Play", icon: model.np.state == "playing" ? "pause.fill" : "play.fill", colour: .pink) {
            model.media(model.np.title.isEmpty ? "resume" : "playpause")
        },
        RingAction(id: "next", label: "Next Song", icon: "forward.fill", colour: .pink) { model.media("next") },
        RingAction(id: "calc", label: "Calculator", icon: "plus.forwardslash.minus", colour: .orange) { island.openNotch(tab: "calc", keep: true) },
        RingAction(id: "translate", label: "Translate", icon: "character.bubble.fill", colour: .blue) { island.openNotch(tab: "translate", keep: true) },
        RingAction(id: "clipboard", label: "Clipboard", icon: "doc.on.clipboard.fill", colour: .teal) { island.openNotch(tab: "shelf", keep: true) },
        RingAction(id: "weather", label: "Weather", icon: "cloud.sun.fill", colour: .cyan) { island.openNotch(tab: "weather", keep: true) },
        RingAction(id: "mini", label: "Mini Player", icon: "pip.fill", colour: .purple) { MiniPlayer.shared.toggle() },
        RingAction(id: "screenshot", label: "Screenshot", icon: "camera.viewfinder", colour: .gray) {
            _ = try? NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app"), configuration: NSWorkspace.OpenConfiguration())
        },
        RingAction(id: "lock", label: "Lock Mac", icon: "lock.fill", colour: .indigo) { postKey(12, [.maskCommand, .maskControl]) },   // Ctrl-Cmd-Q
        RingAction(id: "settings", label: "Settings", icon: "gearshape.fill", colour: Color(white: 0.55)) { SettingsWindow.show() },
    ]
}
let ringDefault = ["text", "colour", "emoji", "timer", "pomodoro", "mic", "awake", "dark"]
func ringChosen() -> [String] {
    let saved = UserDefaults.standard.stringArray(forKey: "ring.actions") ?? ringDefault
    return saved.count == 8 ? saved : ringDefault
}

struct RingView: View {
    @ObservedObject var shown = RingAppear()
    @AppStorage("ring.magnify") var magnify = true
    var actions: [RingAction] {
        let all = ringCatalog()
        return ringChosen().compactMap { id in all.first { $0.id == id } }
    }
    var body: some View {
        let list = actions
        ZStack {
            Circle().fill(Color.black.opacity(0.001)).frame(width: 290, height: 290)     // catches clicks between buttons
            ForEach(Array(list.enumerated()), id: \.offset) { i, a in
                let angle = Double(i) / Double(list.count) * 2 * .pi - .pi / 2
                let x = CGFloat(cos(angle)) * 100, y = CGFloat(sin(angle)) * 100
                // like the Dock's magnification: buttons near your pointer grow
                let grow: CGFloat = {
                    guard magnify, let h = shown.hover else { return 1 }
                    let d = hypot(h.x - (150 + x), h.y - (150 + y))
                    return 1 + 0.5 * max(0, 1 - d / 80)
                }()
                Button(action: { ActionRing.shared.run(a.action) }) {
                    VStack(spacing: 3) {
                        Image(systemName: a.icon).font(.system(size: 17, weight: .semibold))
                            .foregroundColor(isLight(a.colour) ? .black : .white)
                            .frame(width: 50, height: 50)
                            .background(Circle().fill(a.colour.gradient))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 0.5))
                            .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                        Text(a.label).font(.system(size: 10, weight: .semibold)).foregroundColor(.white)
                            .shadow(color: .black.opacity(0.8), radius: 2)
                    }
                }
                .buttonStyle(Press())
                .scaleEffect(shown.on ? grow : 0.3)
                .offset(x: shown.on ? x : 0, y: shown.on ? y : 0)
                .opacity(shown.on ? 1 : 0)
                .animation(.spring(response: 0.35, dampingFraction: 0.72).delay(shown.hover == nil ? Double(i) * 0.02 : 0), value: shown.on)
                .animation(.spring(response: 0.22, dampingFraction: 0.75), value: grow)
                .zIndex(Double(grow))
            }
            Button(action: { ActionRing.shared.close() }) {
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.black.opacity(0.6)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5))
            }
            .buttonStyle(Press())
        }
        .frame(width: 300, height: 300)
        .contentShape(Rectangle())
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let p): shown.hover = p
            case .ended: shown.hover = nil
            }
        }
        .onAppear { DispatchQueue.main.async { shown.on = true } }
    }
}
final class RingAppear: ObservableObject {
    @Published var on = false
    @Published var hover: CGPoint? = nil     // where your pointer is, for the magnify effect
}

// ======================= app icons (Settings > Toys) =======================
struct IconStyle: Identifiable {
    let id: String
    let name: String
    let top: Color
    let bottom: Color
    let mark: Color
    let secret: String      // how to unlock it ("" = always there)
}
enum AppIcons {
    static let styles: [IconStyle] = [
        IconStyle(id: "default", name: "Navy", top: Color(red: 0.12, green: 0.17, blue: 0.33), bottom: Color(red: 0.05, green: 0.08, blue: 0.18), mark: .white, secret: ""),
        IconStyle(id: "midnight", name: "Midnight", top: Color(white: 0.16), bottom: Color(white: 0.02), mark: .white, secret: ""),
        IconStyle(id: "sunset", name: "Sunset", top: Color(red: 1, green: 0.55, blue: 0.35), bottom: Color(red: 0.75, green: 0.2, blue: 0.45), mark: .white, secret: ""),
        IconStyle(id: "ocean", name: "Ocean", top: Color(red: 0.3, green: 0.7, blue: 1), bottom: Color(red: 0.05, green: 0.3, blue: 0.7), mark: .white, secret: ""),
        IconStyle(id: "mint", name: "Mint", top: Color(red: 0.55, green: 0.95, blue: 0.75), bottom: Color(red: 0.1, green: 0.6, blue: 0.5), mark: Color(white: 0.1), secret: ""),
        IconStyle(id: "gold", name: "Gold", top: Color(red: 1, green: 0.88, blue: 0.5), bottom: Color(red: 0.75, green: 0.5, blue: 0.1), mark: Color(white: 0.1), secret: "Score 60 in Bubble Pop"),
        IconStyle(id: "ruby", name: "Ruby", top: Color(red: 1, green: 0.35, blue: 0.4), bottom: Color(red: 0.5, green: 0.02, blue: 0.1), mark: .white, secret: "Finish 10 Pomodoro focus sessions"),
    ]
    static var current: String { return UserDefaults.standard.string(forKey: "icon.style") ?? "default" }
    static func unlocked(_ id: String) -> Bool {
        switch id {
        case "gold": return UserDefaults.standard.integer(forKey: "game.best") >= 60
        case "ruby": return UserDefaults.standard.integer(forKey: "pomo.count") >= 10
        default: return true
        }
    }
    static func image(_ s: IconStyle, size: CGFloat = 512) -> NSImage? {
        return MainActor.assumeIsolated {
            let r = ImageRenderer(content: IconArt(s: s).frame(width: size, height: size))
            r.scale = 1
            return r.nsImage
        }
    }
    // Changes the icon MyNotch shows (Settings, the welcome tour, Cmd-Tab). The icon in Finder stays the
    // same, because changing the app itself would break its signature and reset your permissions.
    static func apply(_ id: String) {
        UserDefaults.standard.set(id, forKey: "icon.style")
        if id == "default" { NSApp.applicationIconImage = nil; return }
        if let s = styles.first(where: { $0.id == id }), let img = image(s) { NSApp.applicationIconImage = img }
    }
    static func applySaved() { if current != "default" && unlocked(current) { apply(current) } }
}

struct IconArt: View {
    let s: IconStyle
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let tile = w * 0.8
            ZStack {
                RoundedRectangle(cornerRadius: tile * 0.225, style: .continuous)
                    .fill(LinearGradient(colors: [s.top, s.bottom], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: tile * 0.225, style: .continuous)
                        .fill(LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0)], startPoint: .top, endPoint: .center)))
                    .frame(width: tile, height: tile)
                    .shadow(color: .black.opacity(0.3), radius: w * 0.02, y: w * 0.01)
                // the notch: a dark pill with a square and three bars
                Capsule().fill(Color.black.opacity(0.85))
                    .frame(width: tile * 0.62, height: tile * 0.22)
                    .overlay(
                        HStack(spacing: tile * 0.06) {
                            RoundedRectangle(cornerRadius: tile * 0.02).fill(s.mark).frame(width: tile * 0.08, height: tile * 0.08)
                            Spacer(minLength: 0)
                            HStack(spacing: tile * 0.018) {
                                ForEach(0..<3, id: \.self) { i in
                                    Capsule().fill(s.mark).frame(width: tile * 0.022, height: tile * [0.06, 0.1, 0.075][i])
                                }
                            }
                        }
                        .padding(.horizontal, tile * 0.08)
                    )
                    .offset(y: -tile * 0.08)
            }
            .frame(width: w, height: w)
        }
    }
}

struct AppIconPicker: View {
    @AppStorage("icon.style") var current = "default"
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 10)], spacing: 10) {
            ForEach(AppIcons.styles) { s in
                let open = AppIcons.unlocked(s.id)
                Button(action: { if open { AppIcons.apply(s.id) } }) {
                    VStack(spacing: 4) {
                        ZStack {
                            IconArt(s: s).frame(width: 60, height: 60)
                                .opacity(open ? 1 : 0.25)
                            if !open { Image(systemName: "lock.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(.secondary) }
                        }
                        Text(s.name).font(.caption.weight(current == s.id ? .bold : .regular))
                    }
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(current == s.id ? Color.accentColor.opacity(0.18) : Color.clear))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(current == s.id ? Color.accentColor : Color.clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .help(open ? s.name : "Secret: " + s.secret)
            }
        }
    }
}

// ======================= shelf extras =======================
func shelfGrid() -> Bool { return UserDefaults.standard.bool(forKey: "shelf.grid") }
func shelfPinned() -> [String] { return UserDefaults.standard.stringArray(forKey: "shelf.pinned") ?? [] }
func togglePinned(_ u: URL) {
    var p = shelfPinned()
    if p.contains(u.path) { p.removeAll { $0 == u.path } } else { p.append(u.path) }
    UserDefaults.standard.set(p, forKey: "shelf.pinned")
    model.objectWillChange.send()
}
func renameShelfFile(_ u: URL) {
    let a = NSAlert()
    a.messageText = "Rename"
    a.informativeText = "A new name for \u{201C}\(u.lastPathComponent)\u{201D}"
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
    field.stringValue = u.lastPathComponent
    a.accessoryView = field
    a.addButton(withTitle: "Rename")
    a.addButton(withTitle: "Cancel")
    NSApp.activate(ignoringOtherApps: true)
    a.window.initialFirstResponder = field
    guard a.runModal() == .alertFirstButtonReturn else { return }
    let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    if name.isEmpty || name == u.lastPathComponent || name.contains("/") { return }
    let dest = u.deletingLastPathComponent().appendingPathComponent(name)
    do {
        try FileManager.default.moveItem(at: u, to: dest)
        if let i = model.shelf.firstIndex(of: u) { model.shelf[i] = dest; model.saveShelf(); model.loadThumb(dest) }
        if shelfPinned().contains(u.path) { togglePinned(u); togglePinned(dest) }
    } catch {
        model.toast("exclamationmark.triangle.fill", "Couldn't rename it", error.localizedDescription)
    }
}
