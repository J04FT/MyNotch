import SwiftUI
import AppKit
import UniformTypeIdentifiers

// ---- themes: a whole look in one click (Settings > Themes) ----
struct Theme: Codable, Equatable {
    var name: String
    var emoji: String
    var accent: String
    var body = "black"        // black, glassBottom (dark fading into glass), glass (all over), gradient
    var top = "1B1F3B"        // gradient colours
    var bottom = "000000"
    var edge = "subtle"       // none, subtle, neon
    var corner: Double = 22   // how round the open notch's bottom corners are
    var font = "default"      // default, rounded, mono, serif
    var artColours = true
    var glow: Double = 1
    var popup = "small"       // small, medium, large
    var closedWave = false
}

let themePresets: [Theme] = [
    Theme(name: "Classic", emoji: "🌙", accent: "FFB833"),
    Theme(name: "Liquid", emoji: "💧", accent: "FFFFFF", body: "glassBottom", corner: 26, font: "rounded", glow: 1, popup: "medium"),
    Theme(name: "Clear Glass", emoji: "🫧", accent: "9FD8FF", body: "glass", corner: 28, font: "rounded", glow: 0.8, popup: "large"),
    Theme(name: "Neon", emoji: "⚡️", accent: "FF2BD6", edge: "neon", corner: 26, font: "rounded", glow: 1.6, popup: "medium", closedWave: true),
    Theme(name: "Retro", emoji: "👾", accent: "3DDC84", edge: "neon", corner: 10, font: "mono", artColours: false, glow: 0),
    Theme(name: "Minimal", emoji: "◻️", accent: "FFFFFF", edge: "none", corner: 18, artColours: false, glow: 0),
    Theme(name: "Simple", emoji: "▫️", accent: "D9E2EA", edge: "none", corner: 14, font: "rounded", artColours: false, glow: 0, popup: "small"),
    Theme(name: "Sunset", emoji: "🌅", accent: "FF8A5C", body: "gradient", top: "3A1C4A", bottom: "120812", corner: 26, font: "rounded", glow: 1.3, popup: "large"),
    Theme(name: "Ocean", emoji: "🌊", accent: "4DA3FF", body: "glassBottom", corner: 24, glow: 1.2, popup: "medium"),
    Theme(name: "Forest", emoji: "🌲", accent: "7BD88F", body: "gradient", top: "10291A", bottom: "030805", corner: 22, font: "serif", glow: 1),
    Theme(name: "Candy", emoji: "🍬", accent: "FF6FA8", body: "gradient", top: "3B1230", bottom: "0E0410", edge: "neon", corner: 30, font: "rounded", glow: 1.5, popup: "large", closedWave: true),
]

final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()
    @Published var active: Theme = ThemeStore.load("theme.active") ?? themePresets[0]
    @Published var custom: [Theme] = ThemeStore.loadList()
    @Published var draftName = ""
    @Published var importCode = ""
    @Published var note = ""

    init() {
        // Glass used to be a separate switch on top of every black theme; it's now part of the theme.
        // Anyone who had it on keeps the same look.
        let d = UserDefaults.standard
        if !d.bool(forKey: "theme.glassMoved") {
            d.set(true, forKey: "theme.glassMoved")
            if (d.object(forKey: "look.glassBottom") as? Bool ?? true) && active.body == "black" {
                active.body = "glassBottom"
                persist()
            }
        }
    }

    static func load(_ key: String) -> Theme? {
        guard let d = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Theme.self, from: d)
    }
    static func loadList() -> [Theme] {
        guard let d = UserDefaults.standard.data(forKey: "theme.custom") else { return [] }
        return (try? JSONDecoder().decode([Theme].self, from: d)) ?? []
    }
    func persist() {
        if let d = try? JSONEncoder().encode(active) { UserDefaults.standard.set(d, forKey: "theme.active") }
        if let d = try? JSONEncoder().encode(custom) { UserDefaults.standard.set(d, forKey: "theme.custom") }
    }

    // Use a theme: it sets the colour, light, pop-up size and more
    func apply(_ t: Theme) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { active = t }
        model.setAccent(t.accent)
        model.glow = t.glow
        let d = UserDefaults.standard
        d.set(t.artColours, forKey: "feat.artColours")
        d.set(t.popup, forKey: "popupStyle")
        d.set(t.closedWave, forKey: "closedWaveAnim")
        persist()
        model.objectWillChange.send()
    }

    // Change one part of the current look
    func update(_ f: (inout Theme) -> Void) {
        var t = captureCurrent(active.name)
        f(&t)
        apply(t)
    }

    // The look you have right now (including colour and pop-up changes made elsewhere)
    func captureCurrent(_ name: String) -> Theme {
        var t = active
        t.name = name
        t.accent = model.accent
        t.artColours = feature("artColours")
        t.glow = model.glow
        t.popup = UserDefaults.standard.string(forKey: "popupStyle") ?? "small"
        t.closedWave = UserDefaults.standard.bool(forKey: "closedWaveAnim")
        return t
    }

    func saveCurrent() {
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return }
        var t = captureCurrent(name)
        t.emoji = "⭐️"
        custom.removeAll { $0.name == name }
        custom.append(t)
        active = t
        draftName = ""
        persist()
        note = "Saved \u{201C}\(name)\u{201D}."
    }

    // A theme as a short code you can send to a friend
    func code(_ t: Theme) -> String {
        let d = (try? JSONEncoder().encode(t)) ?? Data()
        return "MYNOTCH-THEME:" + d.base64EncodedString()
    }
    func copyCode(_ t: Theme) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code(t), forType: .string)
        model.pbCount = NSPasteboard.general.changeCount
        note = "Code for \u{201C}\(t.name)\u{201D} copied. Send it to a friend to paste into their MyNotch."
    }
    func importFromCode() {
        let raw = importCode.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "MYNOTCH-THEME:", with: "")
        guard let d = Data(base64Encoded: raw), let t = try? JSONDecoder().decode(Theme.self, from: d) else {
            note = "That doesn't look like a MyNotch theme code."
            return
        }
        add(t)
        importCode = ""
    }
    func add(_ t: Theme) {
        custom.removeAll { $0.name == t.name }
        custom.append(t)
        apply(t)
        note = "Added and switched to \u{201C}\(t.name)\u{201D}."
    }
    static let fileType = UTType(filenameExtension: "mynotchtheme") ?? .json
    func exportFile(_ t: Theme) {
        let p = NSSavePanel()
        p.nameFieldStringValue = t.name + ".mynotchtheme"
        p.allowedContentTypes = [ThemeStore.fileType]
        NSApp.activate(ignoringOtherApps: true)
        guard p.runModal() == .OK, let u = p.url, let d = try? JSONEncoder().encode(t) else { return }
        try? d.write(to: u)
        note = "Saved \u{201C}\(u.lastPathComponent)\u{201D}."
    }
    func importFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [ThemeStore.fileType, .json]
        NSApp.activate(ignoringOtherApps: true)
        guard p.runModal() == .OK, let u = p.url, let d = try? Data(contentsOf: u),
              let t = try? JSONDecoder().decode(Theme.self, from: d) else { return }
        add(t)
    }
}

func themeFontDesign() -> Font.Design {
    switch ThemeStore.shared.active.font {
    case "rounded": return .rounded
    case "mono": return .monospaced
    case "serif": return .serif
    default: return .default
    }
}

func hexString(_ c: Color) -> String {
    guard let n = NSColor(c).usingColorSpace(.sRGB) else { return "000000" }
    return String(format: "%02X%02X%02X", Int((n.redComponent * 255).rounded()), Int((n.greenComponent * 255).rounded()), Int((n.blueComponent * 255).rounded()))
}

// ---- drawing the notch in the current theme ----

// The glow round the album cover. On black it's a coloured shadow. Over glass a shadow comes out as
// streaks, so there it's a soft, blurred copy of the cover itself behind it, which blends into the glass.
struct CoverGlow: ViewModifier {
    let img: NSImage?
    let tint: Color
    let glow: Double
    let on: Bool
    func body(content: Content) -> some View {
        if !on || glow < 0.01 {
            content
        } else if glassActive(), let img = img {
            // A tight halo of the cover's own colours, like Apple Music: a blurred copy just behind it,
            // only a little bigger than the cover, so it stays a glow and never spreads into a blob.
            // It follows the Album cover light slider: 100% is a clear glow, 200% a strong one.
            let k = min(0.45, 0.25 * glow)          // kept gentle: the wash over the island does most of the colour
            content.background(
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .scaleEffect(1.1 + 0.08 * min(glow, 2))
                    .blur(radius: 10 + 4 * min(glow, 2))
                    .saturation(1.4)
                    .brightness(0.08)
                    .opacity(k)
                    .allowsHitTesting(false)
            )
        } else {
            content.shadow(color: tint.opacity(min(1, 0.55 * glow)), radius: 14)
        }
    }
}

// The light from the album cover, used by the notch and the Settings preview so they always match.
//  On black: light is added on top, with a blurred copy of the cover glowing behind the real one.
//  On glass: there's no black to add light to (that came out as a pale, patchy blob), so it's a soft
//  wash of the album's colour through the glass instead, and no blurred cover.
struct AlbumLight: View {
    let img: NSImage
    let tint: Color
    let glow: Double
    let centre: CGPoint
    let size: CGSize
    let fadeTo: CGFloat           // fades in from the top, so there's no edge under the tabs
    var body: some View {
        let onGlass = glassActive()
        let k = glow
        let at = UnitPoint(x: centre.x / max(size.width, 1), y: centre.y / max(size.height, 1))
        Group {
            if onGlass {
                // the album's colour washed across most of the island, stronger as the slider goes up
                // This is the album-light overlay only; the Liquid Glass material remains unchanged.
                RadialGradient(colors: [tint.opacity(min(0.82, 0.42 * k)), tint.opacity(min(0.45, 0.20 * k)), tint.opacity(0)],
                               center: at, startRadius: 10, endRadius: size.width * (0.55 + 0.15 * min(k, 2)))
            } else {
                ZStack {
                    RadialGradient(colors: [tint.opacity(min(1, 0.42 * k)), tint.opacity(min(1, 0.14 * k)), tint.opacity(0)],
                                   center: at, startRadius: 20, endRadius: size.width * (0.5 + 0.3 * k))
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: 100 + 30 * k, height: 100 + 30 * k)
                        .clipped()                      // a "fill" picture spills out of its box: cut it first, or the blur streaks
                        .clipShape(Circle())
                        .blur(radius: 32)
                        .opacity(min(1, 0.75 * k))
                        .position(x: centre.x, y: centre.y)
                }
                .blendMode(.plusLighter)
            }
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: fadeTo)],
                             startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
    }
}
// Appearance and Themes: the glass bottom switch
// Medium and Large pop-ups (the ones that drop below the notch) get the glass too
func glassPopups() -> Bool {
    return glassActive() && (UserDefaults.standard.object(forKey: "look.glassPopups") as? Bool ?? true)
}

// The theme's background is glass: "glassBottom" (dark at the camera, fading into glass) or "glass" (glass all over)
func isGlassBody(_ b: String) -> Bool { return b == "glassBottom" || b == "glass" }
func glassActive() -> Bool { return isGlassBody(ThemeStore.shared.active.body) }
// a switch for "glass on" (the quick switch and the welcome tour): glass bottom on, plain black off
func glassBinding() -> Binding<Bool> {
    return Binding(get: { glassActive() },
                   set: { on in ThemeStore.shared.update { $0.body = on ? "glassBottom" : "black" } })
}

struct GlassBottomToggle: View {       // the glass's own settings (Appearance)
    @AppStorage("look.glassClick") var glassClick = true
    @AppStorage("look.glassAdapt") var glassAdapt = true
    @AppStorage("look.glassFade2") var glassFade = false
    @AppStorage("look.glassClear") var glassDark = 0.0
    @AppStorage("look.glassFrom") var glassStart = 0.5
    @ObservedObject var store = ThemeStore.shared
    var body: some View {
        if glassActive() {
            Toggle("Wake the glass as the notch opens (like clicking it)", isOn: $glassClick)
            Toggle("Fade the glass in as the notch opens", isOn: $glassFade)
            Toggle("Darken the glass a little on bright wallpapers", isOn: $glassAdapt)
            if store.active.body == "glassBottom" {
                HStack(spacing: 10) {
                    Text("Glass starts")
                    Text("Higher").font(.caption).foregroundStyle(.secondary)
                    Slider(value: $glassStart, in: 0.25...0.85)
                    Text("Lower").font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 10) {
                Text(store.active.body == "glassBottom" ? "Glass at the bottom" : "Glass tint")
                Text("Clear").font(.caption).foregroundStyle(.secondary)
                Slider(value: $glassDark, in: 0...0.6)
                Text("Dark").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct IslandFill: View {
    @ObservedObject var store = ThemeStore.shared
    var theme: Theme? = nil      // a specific theme (theme cards), or the current one
    var preview = false          // in Settings: real glass shows the Settings window, so blur the pretend desktop instead
    let open: Bool
    var hovering: Bool? = nil    // is this particular notch open? (nil: whatever the app says)
    var pill: Bool? = nil
    let notchH: CGFloat
    let corner: CGFloat
    @AppStorage("look.glassFade2") var glassFade = false         // the glass fades in as the notch opens
    @AppStorage("look.popupGlass2") var popupGlass = 0.8          // how glassy Medium and Large pop-ups are
    @AppStorage("look.glassClear") var glassDark = 0.0         // how dark the glass is at the very bottom
    @AppStorage("look.glassFrom") var glassStart = 0.5       // how far down it stays dark before turning to glass
    var body: some View {
        let t = theme ?? store.active
        let shape = IslandShape(pill: pill, bottom: corner)
        let style = t.body
        let glassOpen = open && isGlassBody(style)
        // a Medium or Large pop-up (never in Settings previews or theme cards, which always show the open notch)
        let popupMode = open && !(hovering ?? model.islandHover) && !preview && theme == nil
        ZStack(alignment: .top) {
            if isGlassBody(style) {
                // Apple's clear Liquid Glass, dark style. It's kept ready all the time, even while the notch is closed
                // (hidden under black), because macOS takes a moment to draw new glass: making it fresh on
                // every open is what showed plain black for the first instant.
                if preview {
                    // the pretend desktop behind the preview, blurred, so it looks like the real glass
                    shape.fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
                } else {
                    LiquidGlass(cornerRadius: corner, clear: true).padding(.horizontal, 8)
                }
                if popupMode {
                    // a Medium or Large pop-up: its own glass strength (Settings > Pop-ups)
                    shape.fill(Color.black.opacity(0.6 - popupGlass * 0.6))      // the same glass as the notch, just less tint
                } else if style == "glass" {
                    // Glass all over: just a light tint so white text stays readable
                    shape.fill(Color.black.opacity(0.12 + max(glassDark, adaptiveGlass())))
                } else {
                // Glass bottom, like Droppy: dark for the top part, then a gradient down into the glass
                shape.fill(LinearGradient(stops: [.init(color: .black, location: 0),
                                                  .init(color: .black.opacity(0.8), location: glassStart),
                                                  .init(color: .black.opacity(max(glassDark, adaptiveGlass())), location: 1)],
                                          startPoint: .top, endPoint: .bottom))
                }
                shape.stroke(LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(0.18)], startPoint: .top, endPoint: .bottom), lineWidth: 1)   // a fine glass edge
                shape.fill(Color.black).opacity(glassOpen ? 0 : 1)        // closed: plain black, fades away as it opens
                    // Fade in: the notch opens dark and the glass fades in, so the moment macOS takes to
                    // draw the glass happens inside the fade instead of looking like a glitch
                    .animation(glassOpen ? (glassFade ? .easeInOut(duration: 0.32).delay(0.12) : .easeOut(duration: 0.22))
                                         : .easeOut(duration: 0.15), value: glassOpen)
            } else {
                shape.fill(Color.black)
            }
            if open {
                switch style {
                case "glass", "glassBottom":
                    EmptyView()
                case "gradient":
                    shape.fill(LinearGradient(colors: [hexColor(t.top), hexColor(t.bottom)], startPoint: .top, endPoint: .bottom))
                default:
                    LinearGradient(colors: [Color.white.opacity(0.045), Color.white.opacity(0)], startPoint: .top, endPoint: .bottom)
                        .clipShape(shape)
                }
                // the strip beside the camera stays black, so it still blends into the real notch.
                // On a pop-up it's only the camera strip itself: a pop-up is short, and the longer fade
                // covered nearly all of it in black, which is why pop-ups didn't look like glass at all.
                let popupNow = popupMode
                let stripH = notchH + (popupNow ? 24 : 30)
                let b = notchH / stripH          // where the camera strip ends
                LinearGradient(stops: popupNow
                               // eased, so there's no visible line where black turns into glass
                               ? [.init(color: .black, location: 0), .init(color: .black, location: b),
                                  .init(color: .black.opacity(0.75), location: b + (1 - b) * 0.25),
                                  .init(color: .black.opacity(0.4), location: b + (1 - b) * 0.55),
                                  .init(color: .black.opacity(0.12), location: b + (1 - b) * 0.8),
                                  .init(color: .black.opacity(0), location: 1)]
                               : [.init(color: .black, location: 0), .init(color: .black, location: 0.55),
                                  .init(color: .black.opacity(0.6), location: 0.8), .init(color: .black.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: stripH)
            }
        }
    }
}

// The notch's outline without the top edge (the top sits against the top of the screen)
struct IslandOutline: Shape {
    var bottom: CGFloat
    var ears = earsOn()
    let ear: CGFloat = 8
    var animatableData: CGFloat {
        get { return bottom }
        set { bottom = newValue }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        let e = ear
        let b = min(bottom, (r.height - e) / 2)
        p.move(to: CGPoint(x: r.minX + e, y: ears ? r.minY + e : r.minY))
        p.addLine(to: CGPoint(x: r.minX + e, y: r.maxY - b))
        p.addQuadCurve(to: CGPoint(x: r.minX + e + b, y: r.maxY), control: CGPoint(x: r.minX + e, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - e - b, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - e, y: r.maxY - b), control: CGPoint(x: r.maxX - e, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - e, y: ears ? r.minY + e : r.minY))
        return p
    }
}

struct IslandEdge: View {
    @ObservedObject var store = ThemeStore.shared
    var theme: Theme? = nil
    let open: Bool
    let corner: CGFloat
    var body: some View {
        let t = theme ?? store.active
        let shape = IslandOutline(bottom: corner)     // sides and bottom only, no line along the top
        switch t.edge {
        case "neon":
            let c = hexColor(t.accent)
            // the colour fades in below the menu bar; the glow is a blurred copy of the line
            // (a shadow + mask was cut off in a straight line, which looked like a coloured box)
            let line = LinearGradient(stops: [.init(color: c.opacity(0), location: 0), .init(color: c, location: 0.3), .init(color: c, location: 1)],
                                      startPoint: .top, endPoint: .bottom)
            ZStack {
                shape.stroke(line, lineWidth: 7).blur(radius: 9).opacity(0.75)
                shape.stroke(line, lineWidth: 3).blur(radius: 3).opacity(0.8)
                shape.stroke(line, lineWidth: 1.5)
            }
                .opacity(open && !model.saving ? 1 : 0)        // only when open: on the closed notch it gave away that it isn't the real camera cutout
                .animation(.easeOut(duration: 0.25), value: open)
        case "none":
            EmptyView()
        default:
            shape.stroke(LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(open ? 0.16 : 0)],
                                        startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
    }
}

// ---- Settings > Themes ----
struct ThemesPage: View {
    @ObservedObject var m: Model
    @ObservedObject var store = ThemeStore.shared
    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    PreviewDesk(height: 236) { OpenNotchPreview(m: m) }
                }
                ThemeSections(m: m, part: "builtin")
                ThemeSections(m: m, part: "yours")
            }
            .formStyle(.grouped)
        }
    }
}

// A little picture of a theme: its notch on a desktop, with its colours
struct ThemeCard: View {
    let t: Theme
    let selected: Bool
    let action: () -> Void
    var body: some View {
        let c = hexColor(t.accent)
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(LinearGradient(colors: [Color(red: 0.20, green: 0.24, blue: 0.36), Color(red: 0.36, green: 0.26, blue: 0.40)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    ZStack {
                        IslandFill(theme: t, preview: true, open: true, notchH: 8, corner: CGFloat(t.corner) * 0.5)
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 3).fill(c.opacity(t.artColours ? 0.9 : 0.5)).frame(width: 16, height: 16)
                            VStack(alignment: .leading, spacing: 3) {
                                Capsule().fill(Color.white.opacity(0.85)).frame(width: 34, height: 3)
                                Capsule().fill(Color.white.opacity(0.4)).frame(width: 22, height: 3)
                            }
                            Spacer(minLength: 0)
                            HStack(spacing: 2) {
                                ForEach(0..<4) { i in Capsule().fill(c).frame(width: 2, height: [5, 9, 7, 10][i]) }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                    }
                    .frame(width: 104, height: 40)
                    .clipShape(IslandShape(bottom: CGFloat(t.corner) * 0.5))
                    .overlay(IslandEdge(theme: t, open: true, corner: CGFloat(t.corner) * 0.5))
                }
                .frame(height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                HStack(spacing: 4) {
                    Text(t.emoji)
                    Text(t.name).font(.system(size: 12, weight: .semibold, design: t.font == "mono" ? .monospaced : (t.font == "rounded" ? .rounded : (t.font == "serif" ? .serif : .default))))
                        .lineLimit(1)
                }
            }
            .padding(7)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? c.opacity(0.15) : Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(selected ? c : Color.primary.opacity(0.08), lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// 0 for grey, white or black, up to 1 for a strong colour: how much of a glow a colour should give
func colourfulness(_ c: Color) -> Double {
    guard let n = NSColor(c).usingColorSpace(.sRGB) else { return 1 }
    var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    n.getHue(&h, saturation: &sat, brightness: &b, alpha: &a)
    return Double(max(0.5, min(1, sat * 1.6)))
}

// The theme sections of Themes & Appearance: the built-in themes (at the top), and saving and sharing your own (at the bottom)
struct ThemeSections: View {
    @ObservedObject var m: Model
    @ObservedObject var store = ThemeStore.shared
    let part: String
    var body: some View {
        if part == "builtin" {
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 10)], spacing: 10) {
                        ForEach(themePresets, id: \.name) { t in
                            ThemeCard(t: t, selected: store.active.name == t.name) { store.apply(t) }
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    SectionTitle("Built-in themes")
                } footer: {
                    Text("A theme sets the colours, background, edge, corners, font, album light and pop-up size. Change any part of it below.")
                        .font(.caption).foregroundStyle(.secondary)
                }

        } else {
                Section {
                    HStack {
                        TextField("Name", text: $store.draftName, prompt: Text("Name this look, like Study Mode")).labelsHidden()
                        Button("Save") { store.saveCurrent() }
                            .disabled(store.draftName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if !store.custom.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 10)], spacing: 10) {
                            ForEach(store.custom, id: \.name) { t in
                                ThemeCard(t: t, selected: store.active.name == t.name) { store.apply(t) }
                                    .contextMenu {
                                        Button("Copy Share Code") { store.copyCode(t) }
                                        Button("Export File…") { store.exportFile(t) }
                                        Divider()
                                        Button("Delete") { store.custom.removeAll { $0.name == t.name }; store.persist() }
                                    }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    SectionTitle("Save this look as a theme")
                } footer: {
                    Text("Right-click one of your themes to copy a share code, export it as a file, or delete it.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section {
                    HStack {
                        TextField("Code", text: $store.importCode, prompt: Text("Paste a theme code from a friend")).labelsHidden()
                        Button("Add") { store.importFromCode() }
                            .disabled(store.importCode.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    HStack {
                        Button("Copy Code for This Look") { store.copyCode(store.captureCurrent(store.active.name)) }
                        Spacer()
                        Button("Open Theme File…") { store.importFile() }
                    }
                    if !store.note.isEmpty { Text(store.note).font(.caption).foregroundStyle(.secondary) }
                } header: {
                    SectionTitle("Add a friend's theme")
                }
        }
    }
}
