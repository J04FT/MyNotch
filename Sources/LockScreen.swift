import SwiftUI
import AppKit
import Combine
import EventKit

// ---- lock screen widgets (experimental, off to start with) ----
// You pick the widgets, their size and order in Settings > Lock Screen.
// macOS has no public way to draw on the lock screen, so this uses the same hidden system calls
// as other notch apps. If they're ever missing, it simply does nothing.
typealias SLSMainConn = @convention(c) () -> Int32
typealias SLSSpaceCreateFn = @convention(c) (Int32, Int32, Int32) -> Int32
typealias SLSSpaceSetLevelFn = @convention(c) (Int32, Int32, Int32) -> Int32
typealias SLSShowSpacesFn = @convention(c) (Int32, CFArray) -> Int32
typealias SLSAddWindowsFn = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

// ---- what's on the lock screen ----
struct LockItem: Codable, Identifiable {
    var id = UUID()
    var kind: String          // nowPlaying, battery, timer, clock, weather, calendar, reminders, text, photo
    var size = "small"        // small, wide, big
    var text = ""             // Text widget
    var photo = ""            // Photo widget: a copy of the picture in Application Support
}

struct LockKind: Identifiable {
    let id: String
    let name: String
    let icon: String
}
let lockKinds = [LockKind(id: "nowPlaying", name: "Now Playing", icon: "music.note"),
                 LockKind(id: "battery", name: "Battery", icon: "battery.75"),
                 LockKind(id: "timer", name: "Timer", icon: "timer"),
                 LockKind(id: "clock", name: "Clock and date", icon: "clock.fill"),
                 LockKind(id: "weather", name: "Weather", icon: "cloud.sun.fill"),
                 LockKind(id: "calendar", name: "Calendar", icon: "calendar"),
                 LockKind(id: "reminders", name: "Reminders", icon: "checklist"),
                 LockKind(id: "text", name: "Your text", icon: "textformat"),
                 LockKind(id: "photo", name: "Photo", icon: "photo.fill"),
                 LockKind(id: "lyrics", name: "Lyrics", icon: "quote.bubble.fill"),
                 LockKind(id: "clockline", name: "Clock on one line", icon: "textformat.size"),
                 LockKind(id: "pomodoro", name: "Pomodoro", icon: "leaf.fill"),
                 LockKind(id: "awake", name: "Keep awake", icon: "cup.and.saucer.fill"),
                 LockKind(id: "timeline", name: "Day timeline", icon: "calendar.day.timeline.left")]
func lockKind(_ id: String) -> LockKind { return lockKinds.first { $0.id == id } ?? lockKinds[0] }

final class LockStore: ObservableObject {
    static let shared = LockStore()
    @Published var items: [LockItem] = {
        // "Album art and clock" was removed, so drop it if it was added before
        if let d = UserDefaults.standard.data(forKey: "lock.items"), let t = try? JSONDecoder().decode([LockItem].self, from: d) { return t.filter { $0.kind != "artclock" } }
        return [LockItem(kind: "nowPlaying", size: "wide"), LockItem(kind: "battery"), LockItem(kind: "timer")]
    }()
    @Published var position = UserDefaults.standard.string(forKey: "lock.position") ?? "upper"   // upper, middle, lower
    @Published var style = UserDefaults.standard.string(forKey: "lock.style") ?? "glass"          // glass, dark, clear, tinted
    @Published var clockStyle = UserDefaults.standard.string(forKey: "lock.clock") ?? "rounded"  // rounded, serif, mono, thin
    @Published var temp = ""
    @Published var weatherIcon = "cloud.sun.fill"
    @Published var weatherWords = ""
    var subs: [AnyCancellable] = []
    init() {
        subs.append($items.dropFirst().sink { t in
            if let d = try? JSONEncoder().encode(t) { UserDefaults.standard.set(d, forKey: "lock.items") }
        })
        subs.append($position.dropFirst().sink { UserDefaults.standard.set($0, forKey: "lock.position"); DispatchQueue.main.async { LockWidget.shared.place() } })
        subs.append($items.dropFirst().sink { _ in DispatchQueue.main.async { LockWidget.shared.place() } })
        subs.append($style.dropFirst().sink { UserDefaults.standard.set($0, forKey: "lock.style") })
        subs.append($clockStyle.dropFirst().sink { UserDefaults.standard.set($0, forKey: "lock.clock") })
    }
    func has(_ kind: String) -> Bool { return items.contains { $0.kind == kind } }

    func refreshWeather() {
        Rain.current { t, code in
            self.temp = "\(Int(t.rounded()))°"
            self.weatherIcon = weatherSymbol(code)
            self.weatherWords = weatherName(code)
        }
    }
    func choosePhoto(for id: UUID) {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image]
        NSApp.activate(ignoringOtherApps: true)
        guard p.runModal() == .OK, let u = p.url, let img = NSImage(contentsOf: u),
              let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else { return }
        let dir = NSHomeDirectory() + "/Library/Application Support/MyNotch"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let path = dir + "/lock-photo-\(id.uuidString).jpg"
        try? jpg.write(to: URL(fileURLWithPath: path))
        if let i = items.firstIndex(where: { $0.id == id }) { items[i].photo = path }
    }
}

func weatherSymbol(_ c: Int) -> String {
    switch c {
    case 0: return "sun.max.fill"
    case 1, 2, 3: return "cloud.sun.fill"
    case 45, 48: return "cloud.fog.fill"
    case 51...67: return "cloud.rain.fill"
    case 71...77, 85, 86: return "snowflake"
    case 80...82: return "cloud.heavyrain.fill"
    case 95...99: return "cloud.bolt.rain.fill"
    default: return "cloud.fill"
    }
}
func weatherName(_ c: Int) -> String {
    switch c {
    case 0: return "Clear"
    case 1, 2: return "Partly cloudy"
    case 3: return "Cloudy"
    case 45, 48: return "Foggy"
    case 51...67: return "Rain"
    case 71...77, 85, 86: return "Snow"
    case 80...82: return "Showers"
    case 95...99: return "Thunder"
    default: return "Cloudy"
    }
}

// ---- Day timeline: your whole day as one bar, with a glowing "now" line moving along it ----
struct DayTimeline: View {
    let big: Bool
    let wide: Bool
    // the line at the top right: what's on now, what's next and how long until it, or a clear day
    func summary(_ events: [EKEvent], _ now: Date, current: EKEvent?, next: EKEvent?) -> String {
        if !Agenda.shared.calOK { return "Allow Calendar in Settings" }
        if let e = current { return "Now: " + (e.title ?? "Event") }
        if let e = next {
            let mins = Int(e.startDate.timeIntervalSince(now) / 60)
            let wait = mins >= 60 ? "\(mins / 60)h \(mins % 60)m" : "\(mins) min"
            return (e.title ?? "Event") + " in " + wait
        }
        return events.isEmpty ? "A clear day" : "All done for today"
    }
    var body: some View {
        TimelineView(.periodic(from: Date(), by: 30)) { ctx in
            let now = ctx.date
            let cal = Calendar.current
            let events = Agenda.shared.todayEvents()
            let hour = { (d: Date) -> Double in
                Double(cal.component(.hour, from: d)) + Double(cal.component(.minute, from: d)) / 60
            }
            // the bar runs from 8am to 10pm, stretched to fit anything earlier or later
            let first = events.first.map { floor(hour($0.startDate)) } ?? 8
            let last = events.map { ceil(hour($0.endDate) == 0 ? 24 : hour($0.endDate)) }.max() ?? 22
            let from = min(8, first, floor(hour(now)))
            let to = max(22, last, ceil(hour(now)))
            let span = max(1, to - from)
            let next = events.first { $0.startDate > now }
            let current = events.first { $0.startDate <= now && $0.endDate > now }
            VStack(alignment: .leading, spacing: big ? 12 : 6) {      // fits the wide size's 64 points exactly
                HStack {
                    Text(clockString(now, "EEEE")).font(.system(size: 13, weight: .bold, design: .rounded)).foregroundColor(.white)
                    Spacer()
                    Text(summary(events, now, current: current, next: next))
                        .font(.system(size: 11, weight: .semibold)).foregroundColor(Color.white.opacity(0.75)).lineLimit(1)
                }
                GeometryReader { g in
                    let x = { (h: Double) -> CGFloat in CGFloat((h - from) / span) * g.size.width }
                    ZStack(alignment: .topLeading) {
                        // the day, with the part that's gone a little dimmer
                        Capsule().fill(Color.white.opacity(0.12)).frame(height: 6).offset(y: 9)
                        Capsule().fill(Color.white.opacity(0.35)).frame(width: max(6, x(hour(now))), height: 6).offset(y: 9)
                        // events as coloured blocks
                        ForEach(Array(events.enumerated()), id: \.offset) { _, e in
                            let a = x(hour(e.startDate)), b = x(hour(e.endDate) == 0 ? 24 : hour(e.endDate))
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color(cgColor: e.calendar.cgColor).opacity(e.endDate < now ? 0.45 : 0.95))
                                .frame(width: max(6, b - a - 2), height: 24)
                                .offset(x: a)
                        }
                        // now: a glowing line
                        Capsule().fill(Color.white).frame(width: 3, height: 34)
                            .shadow(color: .white.opacity(0.9), radius: 6)
                            .offset(x: x(hour(now)) - 1.5, y: -5)
                        // a few hours along the bottom
                        ForEach(Array(stride(from: Int(from), through: Int(to), by: span > 12 ? 4 : 2)), id: \.self) { h in
                            Text(h == 12 ? "12pm" : (h < 12 ? "\(h)am" : (h == 24 ? "12am" : "\(h - 12)pm")))
                                .font(.system(size: 9, weight: .medium)).foregroundColor(Color.white.opacity(0.5))
                                .fixedSize()
                                .offset(x: max(0, min(g.size.width - 24, x(Double(h)) - 10)), y: 30)
                        }
                    }
                }
                .frame(height: 42)
                // the big size lists the rest of the day underneath
                if big {
                    ForEach(Array(events.filter { $0.endDate > now }.prefix(3).enumerated()), id: \.offset) { _, e in
                        HStack(spacing: 8) {
                            Circle().fill(Color(cgColor: e.calendar.cgColor)).frame(width: 7, height: 7)
                            Text(e.title ?? "Event").font(.system(size: 12, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                            Spacer()
                            Text(clockString(e.startDate, "HH:mm")).font(.system(size: 11, weight: .medium)).foregroundColor(Color.white.opacity(0.65))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

// ---- the window on the lock screen ----
final class LockWidget {
    static let shared = LockWidget()
    var win: NSPanel? = nil
    var ready = false
    let W: CGFloat = 700
    // room round the widgets, so their soft shadow fades out instead of being cut off in a hard line
    static let margin: CGFloat = 44
    var H: CGFloat { return min(lockLayoutHeight(LockStore.shared.items) + 2 * LockWidget.margin, (NSScreen.screens.first?.frame.height ?? 900) * 0.7) }

    func setup() {
        let sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
        guard let c = dlsym(sky, "SLSMainConnectionID"), let sc = dlsym(sky, "SLSSpaceCreate"),
              let sl = dlsym(sky, "SLSSpaceSetAbsoluteLevel"), let ss = dlsym(sky, "SLSShowSpaces"),
              let aw = dlsym(sky, "SLSSpaceAddWindowsAndRemoveFromSpaces") else { return }
        let conn = unsafeBitCast(c, to: SLSMainConn.self)()
        let space = unsafeBitCast(sc, to: SLSSpaceCreateFn.self)(conn, 1, 0)
        _ = unsafeBitCast(sl, to: SLSSpaceSetLevelFn.self)(conn, space, 400)        // the level the lock screen uses
        _ = unsafeBitCast(ss, to: SLSShowSpacesFn.self)(conn, [NSNumber(value: space)] as CFArray)
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: W, height: H),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .screenSaver
        p.contentView = makeContent()
        win = p
        place()
        p.orderFrontRegardless()
        _ = unsafeBitCast(aw, to: SLSAddWindowsFn.self)(conn, space, [NSNumber(value: p.windowNumber)] as CFArray, 7)
        p.orderOut(nil)
        ready = true
    }

    // upper = under the big clock, middle, or lower = above the password box
    func place() {
        guard let w = win, let f = NSScreen.screens.first?.frame else { return }
        let pos = LockStore.shared.position
        let topY: CGFloat = pos == "upper" ? f.maxY - f.height * 0.30 : (pos == "middle" ? f.midY + H / 2 : f.minY + f.height * 0.30 + H)
        // the widgets start a margin below the window's top edge, so the window sits a margin higher
        w.setFrame(NSRect(x: f.midX - W / 2, y: topY + LockWidget.margin - H, width: W, height: H), display: false)
    }

    func locked() {
        guard feature("lockScreen") else { return }
        if !ready { setup() }
        if !(win?.contentView is NSHostingView<LockWidgetsView>) { win?.contentView = makeContent() }
        model.refreshNow()
        if LockStore.shared.has("weather") { LockStore.shared.refreshWeather() }
        if LockStore.shared.has("calendar") || LockStore.shared.has("reminders") { Agenda.shared.refresh() }
        if LockStore.shared.has("battery") { model.batteriesAt = .distantPast; model.refreshDeviceBatteries() }
        place()
        win?.orderFrontRegardless()
    }
    func unlocked() { win?.orderOut(nil) }
    func makeContent() -> NSView {
        let host = NSHostingView(rootView: LockWidgetsView(m: model, small: false))
        host.sizingOptions = []
        return host
    }
    // Switched off in Settings: throw the widgets away, so nothing in them keeps running
    func switchOff() {
        win?.orderOut(nil)
        win?.contentView = nil
    }
}

// ---- the widgets, laid out in rows (up to 620 points wide) ----
func lockRows(_ items: [LockItem]) -> [[LockItem]] {
    var rows: [[LockItem]] = [[]]
    var used: CGFloat = 0
    for it in items {
        let w = lockTileSize(it.size).width
        if used > 0 && used + 16 + w > 620 { rows.append([]); used = 0 }
        rows[rows.count - 1].append(it)
        used += (used > 0 ? 16 : 0) + w
    }
    return rows
}
func lockLayoutHeight(_ items: [LockItem]) -> CGFloat {
    let rows = lockRows(items).filter { !$0.isEmpty }
    if rows.isEmpty { return 92 }
    let h = rows.map { r in r.map { lockTileSize($0.size).height }.max() ?? 92 }.reduce(0, +)
    return h + CGFloat(rows.count - 1) * 16
}
func lockTileSize(_ s: String) -> CGSize {
    switch s {
    case "wide": return CGSize(width: 296, height: 92)
    case "big": return CGSize(width: 296, height: 200)
    default: return CGSize(width: 140, height: 92)
    }
}

struct LockWidgetsView: View {
    @ObservedObject var m: Model
    @ObservedObject var store = LockStore.shared
    @ObservedObject var agenda = Agenda.shared
    var small: Bool             // true in the Settings preview
    var body: some View {
        let rows = lockRows(store.items)
        return VStack(spacing: 16) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: 16) {
                    ForEach(row) { it in LockTile(m: m, item: it, preview: small) }
                }
            }
        }
        .padding(.top, small ? 0 : LockWidget.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }
}

struct LockTile: View {
    @ObservedObject var m: Model
    @ObservedObject var store = LockStore.shared
    @ObservedObject var agenda = Agenda.shared
    let item: LockItem
    var preview = false          // in Settings: real frosted glass doesn't draw when shrunk, so fake it
    var body: some View {
        let sz = lockTileSize(item.size)
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        content
            .padding(item.kind == "photo" || item.kind == "artclock" ? 0 : 14)
            .frame(width: sz.width, height: sz.height)
            .background(tileBackground(shape))
            .background(artGlow)                 // the album's colours, softly blurred behind the glass
            .clipShape(shape)          // no outline: the glass and the shadow give it its edge
            .shadow(color: .black.opacity(store.style == "clear" ? 0 : 0.3), radius: 16, y: 6)      // lifts it off the wallpaper (the window leaves room for it)
    }

    @AppStorage("lock.glassTint") var lockGlassDark = 0.0     // updates the widgets as you move the slider
    // Like Droppy's lock screen: music widgets (or every widget, with the Album colours style) glow with
    // the album's colours, blurred behind the glass
    @ViewBuilder
    var artGlow: some View {
        let music = ["nowPlaying", "lyrics"].contains(item.kind)
        if (music || store.style == "art"), let img = m.cardArt {
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                .blur(radius: 28)
                .scaleEffect(1.5)
                .saturation(1.4)
                .opacity(0.85)
        }
    }

    @ViewBuilder
    func tileBackground(_ shape: RoundedRectangle) -> some View {
        switch store.style {
        case "dark": shape.fill(Color.black.opacity(0.55))
        case "art":
            if preview { shape.fill(Color.black.opacity(0.25)) }
            else { ZStack { LiquidGlass(cornerRadius: 26, clear: true).padding(-4).clipShape(shape); shape.fill(Color.black.opacity(0.25)) } }
        case "clear": shape.fill(Color.clear)
        case "tinted":
            if preview { ZStack { shape.fill(Color.white.opacity(0.07)); shape.fill(m.tint.opacity(0.35)) } }
            else { ZStack { LiquidGlass(cornerRadius: 26, clear: true).padding(-4).clipShape(shape); shape.fill(m.tint.opacity(0.35)) } }
        default:
            // the same clear, dark glass as the notch, with its own darkness slider (Settings > Lock Screen)
            if preview {
                // Settings can't draw real glass at half size, so this copies its look: the wallpaper
                // showing through slightly lifted, the darkness from the slider, a soft shine and the same edge
                ZStack {
                    shape.fill(Color.white.opacity(0.07))
                    shape.fill(LinearGradient(colors: [Color.white.opacity(0.12), Color.white.opacity(0)], startPoint: .top, endPoint: .center))
                    shape.fill(Color.black.opacity(lockGlassDark))      // just glass: the slider can add a little darkness
                }
            } else {
                ZStack {
                    LiquidGlass(cornerRadius: 26, clear: true).padding(-4).clipShape(shape)
                    shape.fill(Color.black.opacity(lockGlassDark))      // just glass: the slider can add a little darkness
                }
            }
        }
    }

    var wide: Bool { return item.size != "small" }
    var big: Bool { return item.size == "big" }

    @ViewBuilder
    var content: some View {
        switch item.kind {
        case "nowPlaying": nowPlaying
        case "lyrics": lyrics
        case "clockline":
            TimelineView(.periodic(from: Date(), by: 1)) { ctx in
                Text(clockString(ctx.date, "EEE d MMM") + "  ·  " + clockString(ctx.date, "HH:mm"))
                    .font(.system(size: big ? 30 : (wide ? 24 : 16), weight: store.clockStyle == "thin" ? .light : .semibold, design: clockFont))
                    .foregroundColor(.white).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case "artclock": artClock
        case "pomodoro": pomodoroCard
        case "awake": awakeCard
        case "timeline": DayTimeline(big: big, wide: wide)
        case "battery": battery
        case "timer": timer
        case "clock": clock
        case "weather": weather
        case "calendar": calendar
        case "reminders": reminders
        case "text":
            Text(item.text.isEmpty ? "Type your text in Settings" : item.text)
                .font(.system(size: big ? 26 : (wide ? 18 : 14), weight: .semibold, design: .rounded))
                .foregroundColor(.white).multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case "photo":
            if let img = NSImage(contentsOfFile: item.photo) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: lockTileSize(item.size).width, height: lockTileSize(item.size).height).clipped()
            } else {
                Label("Choose a photo in Settings", systemImage: "photo").font(.caption).foregroundColor(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        default: EmptyView()
        }
    }

    func art(_ s: CGFloat) -> some View {
        Group {
            if let img = m.cardArt { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
            else { Image(systemName: "music.note").foregroundColor(.white).frame(maxWidth: .infinity, maxHeight: .infinity).background(m.tint) }
        }
        .frame(width: s, height: s)
        .clipShape(RoundedRectangle(cornerRadius: s * 0.2, style: .continuous))
    }

    var controls: some View {
        HStack(spacing: 6) {
            IslandButton(icon: "backward.fill", tint: .white) { m.media("prev") }
            IslandButton(icon: m.np.state == "playing" ? "pause.fill" : "play.fill", big: true, tint: .white) {
                m.media(m.np.title.isEmpty ? "resume" : "playpause")
            }
            IslandButton(icon: "forward.fill", tint: .white) { m.media("next") }
        }
    }

    @ViewBuilder
    var nowPlaying: some View {
        if big {
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    art(72)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(m.np.title.isEmpty ? "Nothing playing" : m.cardTitle).font(.system(size: 16, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                        Text(m.cardArtist).font(.system(size: 13)).foregroundColor(Color.white.opacity(0.7)).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                if m.np.dur > 0 { SongProgress(m: m) }
                controls
            }
        } else if wide {
            HStack(spacing: 10) {
                art(56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.np.title.isEmpty ? "Nothing playing" : m.cardTitle).font(.system(size: 14, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                    Text(m.cardArtist).font(.system(size: 12)).foregroundColor(Color.white.opacity(0.7)).lineLimit(1)
                }
                Spacer(minLength: 0)
                controls
            }
        } else {
            HStack(spacing: 10) {
                art(52)
                IslandButton(icon: m.np.state == "playing" ? "pause.fill" : "play.fill", big: true, tint: .white) {
                    m.media(m.np.title.isEmpty ? "resume" : "playpause")
                }
            }
        }
    }

    // the album art filling the widget, with a big clock over it
    var artClock: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { ctx in
            ZStack(alignment: .top) {
                if let img = m.cardArt {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                } else {
                    LinearGradient(colors: [m.tint, Color.black], startPoint: .top, endPoint: .bottom)
                }
                LinearGradient(colors: [Color.black.opacity(0.55), Color.clear, Color.black.opacity(0.5)], startPoint: .top, endPoint: .bottom)
                VStack(spacing: 0) {
                    Text(clockString(ctx.date, "HH:mm"))
                        .font(.system(size: big ? 64 : (wide ? 40 : 30), weight: store.clockStyle == "thin" ? .ultraLight : .bold, design: clockFont))
                        .foregroundColor(.white).monospacedDigit()
                        .shadow(color: .black.opacity(0.4), radius: 8, y: 2)
                    Text(clockString(ctx.date, "EEEE d MMMM")).font(.system(size: 12, weight: .semibold)).foregroundColor(Color.white.opacity(0.85))
                    Spacer(minLength: 0)
                    if !m.np.title.isEmpty && wide {
                        Text(m.cardTitle + "  ·  " + m.cardArtist).font(.system(size: 12, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                            .padding(.bottom, 12).padding(.horizontal, 12)
                    }
                }
                .padding(.top, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
    }

    var pomodoroCard: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { ctx in
            VStack(spacing: 4) {
                Image(systemName: m.pomoBreak ? "cup.and.saucer.fill" : "leaf.fill").font(.system(size: big ? 30 : 20))
                    .foregroundColor(Color(red: 1, green: 0.45, blue: 0.4))
                if m.pomoOn, let end = m.timerEnd {
                    Text(mmss(max(0, end.timeIntervalSince(ctx.date)))).font(.system(size: big ? 40 : 26, weight: .bold, design: .rounded))
                        .foregroundColor(.white).monospacedDigit()
                    Text(m.timerName).font(.system(size: 12, weight: .medium)).foregroundColor(Color.white.opacity(0.75)).lineLimit(1)
                } else {
                    Text("Pomodoro").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                    Text("Start it in the Tools tab").font(.system(size: 11)).foregroundColor(Color.white.opacity(0.65))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    var awakeCard: some View {
        VStack(spacing: 4) {
            Image(systemName: m.awake ? "cup.and.saucer.fill" : "moon.zzz.fill").font(.system(size: big ? 30 : 22))
                .foregroundColor(m.awake ? .orange : Color.white.opacity(0.7))
            Text(m.awake ? "Staying awake" : "Can sleep").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
            if wide { Text(m.awake ? "Your Mac won't go to sleep" : "Keep awake is off").font(.system(size: 11)).foregroundColor(Color.white.opacity(0.65)) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // the line being sung now, and the next one
    var lyrics: some View {
        TimelineView(.periodic(from: Date(), by: 0.5)) { ctx in
            let t = m.np.pos + (m.np.state == "playing" ? ctx.date.timeIntervalSince(m.npStamp) : 0)
            let now = m.lyrics.last { $0.t <= t + 0.3 }
            let next = m.lyrics.first { $0.t > t + 0.3 }
            VStack(spacing: big ? 10 : 4) {
                if m.np.title.isEmpty {
                    Text("Nothing playing").font(.system(size: 14, weight: .semibold)).foregroundColor(Color.white.opacity(0.7))
                } else if m.lyrics.isEmpty {
                    Image(systemName: "quote.bubble").font(.system(size: 16)).foregroundColor(Color.white.opacity(0.6))
                    Text("No lyrics for this song").font(.system(size: 12)).foregroundColor(Color.white.opacity(0.6))
                } else {
                    Text(now?.text ?? "♪").font(.system(size: big ? 22 : (wide ? 16 : 13), weight: .bold, design: .rounded))
                        .foregroundColor(.white).multilineTextAlignment(.center).lineLimit(big ? 3 : 2).minimumScaleFactor(0.7)
                        .id(now?.t ?? -1)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    if wide, let n = next {
                        Text(n.text).font(.system(size: big ? 15 : 12, weight: .semibold, design: .rounded))
                            .foregroundColor(Color.white.opacity(0.45)).multilineTextAlignment(.center).lineLimit(big ? 2 : 1)
                    }
                }
            }
            .animation(.easeOut(duration: 0.3), value: now?.t ?? -1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    var battery: some View {
        let mac = powerNow()
        if wide {
            VStack(alignment: .leading, spacing: 8) {
                ForEach((m.devBatteries.isEmpty ? [DeviceBattery(id: "This Mac", level: mac?.pct ?? 0, icon: "laptopcomputer", charging: mac?.ac ?? false)]
                         : m.devBatteries).prefix(big ? 6 : 2)) { b in
                    HStack(spacing: 8) {
                        Image(systemName: b.icon).font(.system(size: 13, weight: .semibold)).frame(width: 20)
                        Text(b.id).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        Spacer()
                        if b.charging { Image(systemName: "bolt.fill").font(.system(size: 10)).foregroundColor(.green) }
                        Text("\(b.level)%").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    }
                    .foregroundColor(b.level <= 20 && !b.charging ? Color(red: 1, green: 0.45, blue: 0.45) : .white)
                }
            }
        } else {
            ZStack {
                Circle().stroke(Color.white.opacity(0.2), lineWidth: 6)
                Circle().trim(from: 0, to: CGFloat(mac?.pct ?? 0) / 100)
                    .stroke((mac?.ac ?? false) ? Color.green : Color.white, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Image(systemName: (mac?.ac ?? false) ? "bolt.fill" : "laptopcomputer").font(.system(size: 11, weight: .semibold))
                    Text("\(mac?.pct ?? 0)%").font(.system(size: 13, weight: .bold)).monospacedDigit()
                }
                .foregroundColor(.white)
            }
            .frame(width: 60, height: 60)
        }
    }

    @ViewBuilder
    var timer: some View {
        if let end = m.timerEnd {
            TimelineView(.periodic(from: Date(), by: 1)) { ctx in
                let left = max(0, end.timeIntervalSince(ctx.date))
                VStack(spacing: 6) {
                    Label(m.timerName.isEmpty ? "Timer" : m.timerName, systemImage: "timer").font(.system(size: 11, weight: .semibold)).foregroundColor(Color.white.opacity(0.7))
                    Text(mmss(left)).font(.system(size: big ? 44 : (wide ? 30 : 24), weight: .bold, design: .rounded)).foregroundColor(.white).monospacedDigit()
                    if wide {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.2))
                                Capsule().fill(m.tint).frame(width: g.size.width * CGFloat(1 - left / max(m.timerTotal, 1)))
                            }
                        }
                        .frame(height: 5)
                    }
                }
            }
        } else {
            VStack(spacing: 4) {
                Image(systemName: "timer").font(.system(size: 20, weight: .semibold))
                Text("No timer").font(.system(size: 12, weight: .medium)).foregroundColor(Color.white.opacity(0.7))
            }
            .foregroundColor(.white)
        }
    }

    var clockFont: Font.Design {
        switch store.clockStyle {
        case "serif": return .serif
        case "mono": return .monospaced
        default: return .rounded
        }
    }

    var clock: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { ctx in
            VStack(spacing: 2) {
                Text(clockString(ctx.date, big ? "HH:mm:ss" : "HH:mm"))
                    .font(.system(size: big ? 56 : (wide ? 44 : 32), weight: store.clockStyle == "thin" ? .ultraLight : .bold, design: clockFont))
                    .foregroundColor(.white).monospacedDigit()
                Text(clockString(ctx.date, wide ? "EEEE d MMMM" : "EEE d MMM"))
                    .font(.system(size: 12, weight: .medium)).foregroundColor(Color.white.opacity(0.75))
            }
        }
    }

    var weather: some View {
        HStack(spacing: 10) {
            Image(systemName: store.weatherIcon).symbolRenderingMode(.multicolor).font(.system(size: big ? 46 : 30))
            VStack(alignment: wide ? .leading : .center, spacing: 2) {
                Text(store.temp.isEmpty ? "--°" : store.temp).font(.system(size: big ? 40 : 26, weight: .semibold, design: .rounded)).foregroundColor(.white)
                if wide {
                    Text(store.weatherWords.isEmpty ? "Set your town in Settings" : store.weatherWords).font(.system(size: 12, weight: .medium)).foregroundColor(Color.white.opacity(0.8))
                    if !Rain.town.isEmpty { Text(Rain.town).font(.system(size: 11)).foregroundColor(Color.white.opacity(0.6)) }
                }
            }
            if wide { Spacer(minLength: 0) }
        }
    }

    @ViewBuilder
    var calendar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Calendar", systemImage: "calendar").font(.system(size: 11, weight: .semibold)).foregroundColor(Color.white.opacity(0.7))
            if !agenda.calOK {
                Text("Allow Calendar in Settings").font(.system(size: 12)).foregroundColor(.white)
            } else if agenda.events.isEmpty {
                Text("Nothing coming up").font(.system(size: 13, weight: .medium)).foregroundColor(.white)
            } else {
                ForEach(Array(agenda.events.prefix(big ? 3 : 1).enumerated()), id: \.offset) { _, e in
                    HStack(spacing: 6) {
                        Capsule().fill(Color(cgColor: e.calendar.cgColor)).frame(width: 3, height: 16)
                        Text(e.title ?? "Event").font(.system(size: 13, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                        if wide { Spacer(minLength: 4); Text(eventTime(e)).font(.system(size: 12)).foregroundColor(Color.white.opacity(0.75)) }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    var reminders: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Reminders", systemImage: "checklist").font(.system(size: 11, weight: .semibold)).foregroundColor(Color.white.opacity(0.7))
            if !agenda.remOK {
                Text("Allow Reminders in Settings").font(.system(size: 12)).foregroundColor(.white)
            } else if agenda.reminders.isEmpty {
                Text("All done for today").font(.system(size: 13, weight: .medium)).foregroundColor(.white)
            } else {
                ForEach(Array(agenda.reminders.prefix(big ? 4 : (wide ? 2 : 1)).enumerated()), id: \.offset) { _, r in
                    HStack(spacing: 6) {
                        Image(systemName: "circle").font(.system(size: 11, weight: .semibold)).foregroundColor(m.tint)
                        Text(r.title ?? "Reminder").font(.system(size: 13)).foregroundColor(.white).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// ---- Settings > Lock Screen ----
struct LockPage: View {
    @ObservedObject var m: Model
    @ObservedObject var store = LockStore.shared
    @AppStorage("feat.lockScreen") var on = false
    @AppStorage("lock.glassTint") var lockGlassDark = 0.0      // the widgets' own glass slider
    @ObservedObject var gallery = LockGallery.shared

    // a pretend lock screen with your widgets, shown at half size, in the place you picked
    @ViewBuilder
    var lockPreview: some View {
            let wh = lockLayoutHeight(store.items) * 0.5
            let total = min(max(330, 200 + wh), 460)
            let top: CGFloat = store.position == "upper" ? 92 : (store.position == "middle" ? (total - wh) / 2 + 10 : total - wh - 74)
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.16, green: 0.20, blue: 0.36), Color(red: 0.42, green: 0.24, blue: 0.40)],
                               startPoint: .top, endPoint: .bottom)
                // macOS's own date and clock
                VStack(spacing: 2) {
                    Text(clockString(Date(), "EEEE d MMMM")).font(.system(size: 11, weight: .semibold)).foregroundColor(Color.white.opacity(0.8))
                    Text(clockString(Date(), "HH:mm")).font(.system(size: 44, weight: .bold, design: .rounded)).foregroundColor(.white)
                }
                .padding(.top, 18)
                // macOS's own login picture and password box
                VStack(spacing: 6) {
                    Circle().fill(Color.white.opacity(0.22)).frame(width: 28, height: 28)
                        .overlay(Image(systemName: "person.fill").font(.system(size: 13)).foregroundColor(Color.white.opacity(0.8)))
                    Capsule().fill(Color.white.opacity(0.16)).frame(width: 120, height: 20)
                        .overlay(Text("Enter Password").font(.system(size: 9)).foregroundColor(Color.white.opacity(0.6)))
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 14)
                // your widgets
                LockWidgetsView(m: m, small: true)
                    .frame(width: 700, height: lockLayoutHeight(store.items))
                    .scaleEffect(0.5, anchor: .top)
                    .frame(width: 350, height: wh, alignment: .top)
                    .padding(.top, max(top, 70))
                    .opacity(on ? 1 : 0.35)
                    .animation(.spring(response: 0.4, dampingFraction: 0.85), value: store.position)
            }
            .frame(maxWidth: .infinity)
            .frame(height: total)
            .clipped()
            .modifier(PreviewFrame())
    }
    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    lockPreview
                }
                Section {
                    Toggle(isOn: $on) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Show widgets on the lock screen")
                            Text("Experimental: uses parts of macOS Apple doesn't officially offer. Lock your Mac (Ctrl-Cmd-Q) to see it.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    ForEach(store.items) { it in LockItemRow(item: it) }
                    Button(action: { gallery.open = true }) {
                        Label("Add a Widget…", systemImage: "plus.circle.fill")
                    }
                } header: {
                    SectionTitle("Widgets")
                } footer: {
                    Text("They fill rows from left to right. Small widgets sit two to a row next to each other; wide and big ones take a whole row.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Picker("Where", selection: $store.position) {
                        Text("Under the clock").tag("upper")
                        Text("Middle").tag("middle")
                        Text("Lower down").tag("lower")
                    }
                    Picker("Style", selection: $store.style) {
                        Text("Glass").tag("glass")
                        Text("Dark").tag("dark")
                        Text("Tinted with your colour").tag("tinted")
                        Text("Album colours").tag("art")
                        Text("No background").tag("clear")
                    }
                    if store.style == "glass" {
                        HStack(spacing: 10) {
                            Text("Glass")
                            Text("Clear").font(.caption).foregroundStyle(.secondary)
                            Slider(value: $lockGlassDark, in: 0...0.7)
                            Text("Dark").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Picker("Clock widget style", selection: $store.clockStyle) {
                        Text("Rounded").tag("rounded")
                        Text("Thin").tag("thin")
                        Text("Serif").tag("serif")
                        Text("Digital").tag("mono")
                    }
                } header: {
                    SectionTitle("Look")
                } footer: {
                    Text("Clock widget style changes MyNotch's Clock widget. The big clock at the top belongs to macOS, so apps can't change it.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
        .sheet(isPresented: $gallery.open) { LockGalleryView(m: m) }
        .onAppear {
            if store.has("weather") { store.refreshWeather() }
            if store.has("calendar") || store.has("reminders") { Agenda.shared.refresh() }
            m.refreshDeviceBatteries()
        }
    }
}

struct LockItemRow: View {
    @ObservedObject var store = LockStore.shared
    let item: LockItem
    var body: some View {
        let k = lockKind(item.kind)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: k.icon)
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.indigo.gradient))
                Text(k.name)
                Spacer()
                Picker("", selection: Binding(get: { item.size }, set: { v in update { $0.size = v } })) {
                    Text("Small").tag("small")
                    Text("Wide").tag("wide")
                    Text("Big").tag("big")
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 170)
                Button(action: { move(-1) }) { Image(systemName: "chevron.up") }.buttonStyle(.borderless).help("Move earlier")
                Button(action: { move(1) }) { Image(systemName: "chevron.down") }.buttonStyle(.borderless).help("Move later")
                Button(action: { store.items.removeAll { $0.id == item.id } }) { Image(systemName: "trash") }.buttonStyle(.borderless).help("Remove")
            }
            if item.kind == "text" {
                TextField("Text", text: Binding(get: { item.text }, set: { v in update { $0.text = v } }),
                          prompt: Text("A message, a quote, your name…")).labelsHidden().padding(.leading, 36)
            }
            if item.kind == "photo" {
                HStack {
                    Text(item.photo.isEmpty ? "No photo yet" : "Photo chosen").font(.caption).foregroundStyle(.secondary)
                    Button(item.photo.isEmpty ? "Choose Photo…" : "Change…") { store.choosePhoto(for: item.id) }
                }
                .padding(.leading, 36)
            }
        }
    }
    func update(_ f: (inout LockItem) -> Void) {
        if let i = store.items.firstIndex(where: { $0.id == item.id }) { f(&store.items[i]) }
    }
    func move(_ by: Int) {
        guard let a = store.items.firstIndex(where: { $0.id == item.id }) else { return }
        let b = a + by
        if b < 0 || b >= store.items.count { return }
        store.items.swapAt(a, b)
    }
}

// ---- Add a Widget: a gallery of small live previews, like MyDock's widget picker ----
final class LockGallery: ObservableObject {
    static let shared = LockGallery()
    @Published var open = false
}

func lockDefaultSize(_ kind: String) -> String {
    if ["nowPlaying", "lyrics", "clockline", "timeline"].contains(kind) { return "wide" }
    return kind == "artclock" ? "big" : "small"
}

func addLockWidget(_ kind: String) {
    let store = LockStore.shared
    store.items.append(LockItem(kind: kind, size: lockDefaultSize(kind)))
    if kind == "weather" { store.refreshWeather() }
    if kind == "calendar" || kind == "reminders" || kind == "timeline" {
        if !Agenda.shared.calOK { Agenda.shared.ask() } else { Agenda.shared.refresh() }
    }
}

struct LockGalleryView: View {
    @ObservedObject var m: Model
    @ObservedObject var store = LockStore.shared
    @ObservedObject var gallery = LockGallery.shared
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.indigo.gradient))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add a Widget").font(.title3.weight(.semibold))
                    Text("Click one to put it on your lock screen. You can change its size afterwards.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { gallery.open = false }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
            .padding(20)
            Divider()
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 14)], spacing: 14) {
                    ForEach(lockKinds) { k in LockGalleryCard(m: m, kind: k) }
                }
                .padding(20)
            }
        }
        .frame(width: 660, height: 600)
        .onAppear {
            store.refreshWeather()
            if Agenda.shared.calOK { Agenda.shared.refresh() }
        }
    }
}

struct LockGalleryCard: View {
    @ObservedObject var m: Model
    @ObservedObject var store = LockStore.shared
    let kind: LockKind
    @ObservedObject var hover = HoverFlag()
    var body: some View {
        let size = lockDefaultSize(kind.id)
        let sz = lockTileSize(size)
        let scale: CGFloat = min(1, 150 / sz.width, 96 / sz.height)
        let count = store.items.filter { $0.kind == kind.id }.count
        return Button(action: { addLockWidget(kind.id) }) {
            VStack(spacing: 8) {
                ZStack {
                    // a bit of pretend wallpaper, so the glass has something to show
                    LinearGradient(colors: [Color(red: 0.16, green: 0.20, blue: 0.36), Color(red: 0.42, green: 0.24, blue: 0.40)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    LockTile(m: m, item: LockItem(kind: kind.id, size: size, text: "Your words here"), preview: true)
                        .scaleEffect(scale)
                        .frame(width: sz.width * scale, height: sz.height * scale)
                        .environment(\.colorScheme, .dark)
                        .allowsHitTesting(false)
                }
                .frame(height: 118)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text(count == 1 ? "Added" : "Added ×\(count)")
                            .font(.caption2.weight(.semibold)).foregroundColor(.white)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Capsule().fill(Color.green))
                            .padding(6)
                    }
                }
                HStack(spacing: 6) {
                    Image(systemName: kind.icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    Text(kind.name).font(.callout.weight(.medium)).foregroundColor(.primary)
                    Spacer(minLength: 0)
                    Image(systemName: "plus.circle.fill").foregroundColor(.accentColor)
                        .opacity(hover.on ? 1 : 0.5)
                }
                .padding(.horizontal, 4)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(hover.on ? 0.09 : 0.05)))
            .scaleEffect(hover.on ? 1.02 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: hover.on)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.on = $0 }
    }
}

final class HoverFlag: ObservableObject { @Published var on = false }
