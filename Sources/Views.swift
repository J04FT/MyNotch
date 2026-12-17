import SwiftUI
import AppKit
import UniformTypeIdentifiers

// ---- look ----
var accentHex: String = UserDefaults.standard.string(forKey: "accent") ?? "FFB833"
var amber: Color { return hexColor(accentHex) }
func hexColor(_ h: String) -> Color {
    let v = UInt32(h, radix: 16) ?? 0xFFB833
    return Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
}
let dim = Color.white.opacity(0.55)      // easier to read on black (Apple's secondary text is about this)

func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    return .system(size: size, weight: weight, design: themeFontDesign())   // the theme's font
}

struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .opacity(configuration.isPressed ? 0.7 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// Little bouncing bars. Drawn with Core Animation, so the graphics chip does the work, not the CPU.
struct Waveform: NSViewRepresentable {
    let hex: String
    var live: Bool = true   // false = still bars
    var follow: Bool = feature("liveWave")   // true = bars follow real audio
    func makeNSView(context: Context) -> NSView {
        let lw = live && follow                 // moves with the real sound
        let v: NSView = lw ? LiveWaveView(frame: NSRect(x: 0, y: 0, width: 22, height: 16)) : NSView(frame: NSRect(x: 0, y: 0, width: 22, height: 16))
        v.wantsLayer = true
        let durations: [CFTimeInterval] = [1.3, 1.7, 1.1, 1.5]
        for i in 0..<4 {
            let bar = CALayer()
            bar.frame = CGRect(x: CGFloat(i) * 5.5, y: 0, width: 3, height: 16)
            bar.cornerRadius = 1.5
            bar.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            bar.position = CGPoint(x: CGFloat(i) * 5.5 + 1.5, y: 8)
            if !live || lw {
                bar.transform = CATransform3DMakeScale(1, [0.45, 1.0, 0.7, 0.9][i], 1)
                v.layer?.addSublayer(bar)
                continue
            }
            let a = CABasicAnimation(keyPath: "transform.scale.y")
            a.fromValue = 0.25
            a.toValue = 1.0
            a.duration = durations[i]
            a.autoreverses = true
            a.repeatCount = .infinity
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 24, preferred: 20)
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            a.beginTime = CACurrentMediaTime() + Double(i) * 0.09
            bar.add(a, forKey: "bounce")
            v.layer?.addSublayer(bar)
        }
        color(v)
        return v
    }
    func updateNSView(_ v: NSView, context: Context) { color(v) }
    func color(_ v: NSView) {
        let n = UInt32(hex, radix: 16) ?? 0xFFB833
        let c = NSColor(red: CGFloat((n >> 16) & 0xFF) / 255, green: CGFloat((n >> 8) & 0xFF) / 255, blue: CGFloat(n & 0xFF) / 255, alpha: 1)
        v.layer?.sublayers?.forEach { $0.backgroundColor = c.cgColor }
    }
}

// The island's outline: flat top that curves out into the menu bar ("ears"), rounded bottom.
// Themes & Appearance > Curved top corners: off draws the notch straight down from the top, flush with the camera.
// (The ears only change the outline, not the layout, so the icons stay exactly where they are.)
func earsOn() -> Bool { return UserDefaults.standard.object(forKey: "look.ears") as? Bool ?? true }

struct IslandShape: Shape {
    var pill: Bool? = nil       // nil: follow the notch in use (previews in Settings)
    var bottom: CGFloat
    var ears = earsOn()
    let ear: CGFloat = 8
    var animatableData: CGFloat {
        get { return bottom }
        set { bottom = newValue }
    }
    func path(in r: CGRect) -> Path {
        if pill ?? (notchStyle() == "pill") {
            return RoundedRectangle(cornerRadius: min(r.height / 2, 22), style: .continuous).path(in: r)
        }
        var p = Path()
        let e = ear
        let b = min(bottom, (r.height - e) / 2)
        if ears {
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.minX + e, y: r.minY + e), control: CGPoint(x: r.minX + e, y: r.minY))
        } else {
            p.move(to: CGPoint(x: r.minX + e, y: r.minY))
        }
        p.addLine(to: CGPoint(x: r.minX + e, y: r.maxY - b))
        p.addQuadCurve(to: CGPoint(x: r.minX + e + b, y: r.maxY), control: CGPoint(x: r.minX + e, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - e - b, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - e, y: r.maxY - b), control: CGPoint(x: r.maxX - e, y: r.maxY))
        if ears {
            p.addLine(to: CGPoint(x: r.maxX - e, y: r.minY + e))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - e, y: r.minY))
        } else {
            p.addLine(to: CGPoint(x: r.maxX - e, y: r.minY))
        }
        p.closeSubpath()
        return p
    }
}

func focusIcon(_ n: String) -> String {
    if n.contains("study") { return "book.fill" }
    if n.contains("sleep") { return "bed.double.fill" }
    if n.contains("work") { return "briefcase.fill" }
    if n.contains("game") || n.contains("gaming") { return "gamecontroller.fill" }
    if n.contains("personal") { return "person.fill" }
    return "moon.fill"
}
func focusTitle(_ n: String) -> String {
    if n == "dnd" || n.contains("disturb") { return "Do Not Disturb" }
    return n.prefix(1).uppercased() + n.dropFirst()
}

func mmss(_ t: Double) -> String {
    let s = max(0, Int(t))
    return String(format: "%d:%02d", s / 60, s % 60)
}

// Song progress: time played, a slider you can drag to scrub, total length. Ticks once a second.
struct SongProgress: View {
    @ObservedObject var m: Model
    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { ctx in
            let dur = max(m.np.dur, 1)
            let live = min(dur, m.np.pos + (m.np.state == "playing" ? ctx.date.timeIntervalSince(m.npStamp) : 0))
            let cur = m.scrub ?? live            // while dragging, follow the finger
            let dragging = m.scrub != nil
            HStack(spacing: 8) {
                Text(mmss(cur)).font(mono(10.5)).foregroundColor(dragging ? .white : dim).frame(width: 34, alignment: .trailing)
                GeometryReader { g in
                    let x = g.size.width * CGFloat(cur / dur)
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.15)).frame(height: dragging ? 6 : 4)
                        Capsule().fill(m.tint).frame(width: max(4, x), height: dragging ? 6 : 4)
                        Circle().fill(Color.white)
                            .frame(width: dragging ? 13 : 10, height: dragging ? 13 : 10)
                            .shadow(color: Color.black.opacity(0.4), radius: 2)
                            .offset(x: min(max(x - (dragging ? 6.5 : 5), 0), g.size.width - (dragging ? 13 : 10)))
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            let f = min(max(Double(v.location.x / g.size.width), 0), 1)
                            withAnimation(.easeOut(duration: 0.12)) { m.scrub = f * dur }
                        }
                        .onEnded { v in
                            let f = min(max(Double(v.location.x / g.size.width), 0), 1)
                            m.seek(f * dur)
                            withAnimation(.easeOut(duration: 0.15)) { m.scrub = nil }
                        })
                }
                .frame(height: 16)
                let left = UserDefaults.standard.bool(forKey: "showRemaining")
                Text(left ? "-" + mmss(max(0, dur - cur)) : mmss(dur))
                    .font(mono(10.5)).foregroundColor(dim).frame(width: 38, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { UserDefaults.standard.set(!left, forKey: "showRemaining") }
                    .help("Click to switch between song length and time left")
            }
        }
    }
}

// Thin line along the bottom of the closed notch: song progress, or download progress while something downloads.
struct EdgeLine: View {
    @ObservedObject var m: Model
    var body: some View {
        if m.dlActive {
            if m.dlFrac >= 0 {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule().fill(amber).frame(width: max(3, g.size.width * CGFloat(m.dlFrac)))
                            .shadow(color: amber.opacity(0.7), radius: 3)
                            .animation(.easeOut(duration: 0.5), value: m.dlFrac)
                    }
                }
                .frame(height: 2)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { ctx in
                    GeometryReader { g in
                        let t = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                        let seg = g.size.width * 0.3
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.12))
                            Capsule().fill(amber).frame(width: seg)
                                .shadow(color: amber.opacity(0.7), radius: 3)
                                .offset(x: CGFloat(t) * (g.size.width + seg) - seg)
                        }
                        .clipShape(Capsule())
                    }
                }
                .frame(height: 2)
            }
        } else if m.np.state == "playing" && m.np.dur > 0 {
            TimelineView(.periodic(from: Date(), by: 1)) { ctx in
                let dur = max(m.np.dur, 1)
                let cur = min(dur, m.np.pos + ctx.date.timeIntervalSince(m.npStamp))
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule().fill(m.tint).frame(width: max(3, g.size.width * CGFloat(cur / dur)))
                            .shadow(color: m.tint.opacity(0.7), radius: 3)
                    }
                }
                .frame(height: 2)
            }
        }
    }
}

func openCalendar() {
    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
}

func clockString(_ d: Date, _ f: String) -> String {
    let df = DateFormatter()
    df.dateFormat = f
    return df.string(from: d)
}

// The tabs that sit either side of the real notch when it's open: Music (left) / Shelf (right)
struct IslandTab: View {
    @ObservedObject var m: Model
    let id: String
    let icon: String
    let label: String
    var ns: Namespace.ID? = nil
    var body: some View {
        let on = m.islandTab == id
        let names = UserDefaults.standard.string(forKey: "layout.tabNames") ?? "selected"
        let showName = names == "always" || (names == "selected" && on)
        return Button(action: { withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { m.islandTab = id } }) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(on ? amber : Color.white.opacity(0.6))
                if showName {
                    Text(label).font(mono(11.5, .semibold)).foregroundColor(on ? .white : Color.white.opacity(0.6)).fixedSize()
                }
            }
            .padding(.horizontal, on ? 10 : 8)
            .frame(height: 24)
            .background {
                // like a segmented control: a soft pill that slides to the tab you pick
                if on {
                    let pill = Capsule()
                        .fill(Color.white.opacity(0.13))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 0.5))
                    if let ns = ns { pill.matchedGeometryEffect(id: "tab", in: ns) } else { pill }
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(Press())
        .help(label)
    }
}

// File shelf: drop files on the notch to park them, drag them back out where you need them.
struct ShelfView: View {
    @ObservedObject var m: Model
    var body: some View {
        Group {
            if m.shelf.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 20, weight: .semibold)).foregroundColor(amber)
                    Text("Drop files here").font(mono(12, .semibold)).foregroundColor(.white)
                    Text("drag them back out when you need them").font(mono(10)).foregroundColor(dim)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    if shelfGrid() {
                        // bigger grid (Settings > Shelf)
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(64), spacing: 8), count: 5), spacing: 6) {
                                ForEach(m.shelf, id: \.self) { u in ShelfItem(m: m, url: u) }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                        }
                    } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(m.shelf, id: \.self) { u in ShelfItem(m: m, url: u) }
                        }
                        .padding(.horizontal, 14)
                    }
                    }
                    if m.shelf.count > 1 {
                        Button(action: { zipFiles(m.shelf) }) {
                            Image(systemName: "archivebox.fill").font(.system(size: 12, weight: .semibold)).foregroundColor(amber)
                                .frame(width: 30, height: 30).background(Circle().fill(Color.white.opacity(0.08))).contentShape(Circle())
                        }
                        .buttonStyle(Press())
                        .help("Zip everything on the shelf")
                        .padding(.trailing, 6)
                    }
                    AirDropButton(m: m)
                    Button(action: { let keep = shelfPinned(); m.shelf.removeAll { !keep.contains($0.path) }; m.saveShelf() }) {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 14)).foregroundColor(dim)
                            .frame(width: 28, height: 28).contentShape(Rectangle())
                    }
                    .buttonStyle(Press())
                    .help("Clear shelf")
                    .padding(.trailing, 10)
                }
            }
        }
        .frame(height: shelfGrid() ? 160 : 84)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(m.shelfTarget ? amber : Color.white.opacity(0.12), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(m.shelfTarget ? amber.opacity(0.08) : Color.clear))
        )
        .padding(.horizontal, 14)
        .onDrop(of: [UTType.fileURL], isTargeted: Binding(get: { m.shelfTarget }, set: { m.shelfTarget = $0 })) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { u, _ in
                    if let u = u { DispatchQueue.main.async { withAnimation { m.addToShelf(u) } } }
                }
            }
            return true
        }
    }
}

struct ShelfItem: View {
    @ObservedObject var m: Model
    let url: URL
    var body: some View {
        VStack(spacing: 4) {
            Group {
                if let t = m.thumbs[url] {
                    Image(nsImage: t).resizable().aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .shadow(color: Color.black.opacity(0.5), radius: 2, y: 1)
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().aspectRatio(contentMode: .fit)
                }
            }
            .frame(width: 44, height: 44)
            .overlay(alignment: .topTrailing) {
                if shelfPinned().contains(url.path) {
                    Image(systemName: "pin.fill").font(.system(size: 8, weight: .bold)).foregroundColor(amber)
                        .padding(3).background(Circle().fill(Color.black.opacity(0.7))).offset(x: 6, y: -4)
                }
            }
            .onAppear { m.loadThumb(url) }
            Text(url.lastPathComponent).font(mono(9.5)).foregroundColor(Color.white.opacity(0.85))
                .lineLimit(1).truncationMode(.middle)
                .frame(width: 62)
        }
        .frame(width: 64, height: 70)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag {
            // hand over the real file (not a copy of its data), so it keeps its name
            let p = NSItemProvider(object: url as NSURL)
            p.suggestedName = url.lastPathComponent
            return p
        }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("AirDrop") { airDrop([url]) }
            Button("Share…") { share([url]) }
            Divider()
            let ext = url.pathExtension.lowercased()
            if imageExts.contains(ext) {
                Button("Shrink Image") { convertImage(url, to: "jpeg", shrink: true) }
                if ext != "jpg" && ext != "jpeg" { Button("Convert to JPEG") { convertImage(url, to: "jpeg") } }
                if ext != "png" { Button("Convert to PNG") { convertImage(url, to: "png") } }
            }
            if ext == "pdf" { Button("Shrink PDF") { shrinkPDF(url) } }
            if ext == "zip" { Button("Unzip") { unzipFile(url) } } else { Button("Compress to Zip") { zipFiles([url]) } }
            Divider()
            Button("Rename…") { renameShelfFile(url) }
            Button(shelfPinned().contains(url.path) ? "Unpin" : "Pin to Shelf (stays when you clear it)") { togglePinned(url) }
            Button("Remove from shelf") { withAnimation { m.removeFromShelf(url) } }
        }
    }
}

struct IslandButton: View {
    let icon: String
    var big = false
    var tint: Color? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: big ? 18 : 14, weight: .semibold))
                .foregroundColor(tint ?? amber)
                .frame(width: big ? 38 : 30, height: big ? 38 : 30)
                .background(Circle().fill((tint ?? amber).opacity(big ? 0.18 : 0.0)))
                .contentShape(Circle())
        }
        .buttonStyle(Press())
    }
}

struct Clip: Identifiable {
    let id = UUID()
    let text: String?
    let image: URL?
    var pinned = false
    // what kind of thing it is, for the clipboard groups
    var kind: String {
        if image != nil { return "images" }
        let t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if t.range(of: "^#?[0-9A-Fa-f]{6}$", options: .regularExpression) != nil || t.lowercased().hasPrefix("rgb(") { return "colours" }
        if t.range(of: "^(https?://|www\\.)\\S+$", options: .regularExpression) != nil { return "links" }
        return "text"
    }
}

struct ClipChip: View {
    @ObservedObject var m: Model
    let c: Clip
    var body: some View {
        Button(action: { m.copyClip(c) }) {
            Group {
                if let u = c.image, let img = NSImage(contentsOf: u) {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: 84, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else if c.kind == "colours" {
                    let t = (c.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    HStack(spacing: 6) {
                        Circle().fill(hexColor(t.replacingOccurrences(of: "#", with: ""))).frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
                        Text(t.uppercased()).font(mono(10, .semibold)).foregroundColor(.white).lineLimit(1)
                    }
                    .frame(width: 76, height: 32)
                    .padding(4)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.07)))
                } else if c.kind == "links" {
                    let t = (c.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    VStack(alignment: .leading, spacing: 2) {
                        Image(systemName: "link").font(.system(size: 9, weight: .bold)).foregroundColor(Color(red: 0.4, green: 0.7, blue: 1))
                        Text(URL(string: t)?.host ?? t).font(mono(10)).foregroundColor(Color.white.opacity(0.85)).lineLimit(1)
                    }
                    .frame(width: 76, height: 32, alignment: .topLeading)
                    .padding(4)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.07)))
                } else {
                    Text((c.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
                        .font(mono(10)).foregroundColor(Color.white.opacity(0.85))
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .frame(width: 76, height: 32, alignment: .topLeading)
                        .padding(4)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.07)))
                }
            }
            .overlay(alignment: .topTrailing) {
                if c.pinned {
                    Image(systemName: "pin.fill").font(.system(size: 7, weight: .bold)).foregroundColor(amber).padding(3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .help("Click to copy again")
        .contextMenu {
            Button("Copy") { m.copyClip(c) }
            if c.text != nil { Button(c.pinned ? "Unpin" : "Pin (keeps it after restarting)") { m.togglePin(c) } }
            if c.kind == "links", let u = URL(string: (c.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("www.") ? "https://" + (c.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : (c.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) {
                Button("Open Link") { NSWorkspace.shared.open(u) }
            }
            Button("Remove") { m.removeClip(c) }
        }
    }
}

struct ClipRow: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: "doc.on.clipboard").font(.system(size: 9, weight: .bold)).foregroundColor(amber)
                // groups: only the ones that have something in them
                ForEach([("all", "All"), ("pinned", "Pinned"), ("links", "Links"), ("colours", "Colours"), ("images", "Images")], id: \.0) { g in
                    if g.0 == "all" || m.clips.contains(where: { g.0 == "pinned" ? $0.pinned : $0.kind == g.0 }) {
                        Button(action: { withAnimation(.easeOut(duration: 0.15)) { m.clipFilter = g.0 } }) {
                            Text(g.1).font(mono(10, .semibold)).foregroundColor(m.clipFilter == g.0 ? .black : dim)
                                .padding(.horizontal, 7).frame(height: 18)
                                .background(Capsule().fill(m.clipFilter == g.0 ? amber : Color.clear))
                        }
                        .buttonStyle(Press())
                    }
                }
                Spacer()
                Button(action: { for c in m.clips where !c.pinned { m.removeClip(c) } }) {
                    Text("Clear").font(mono(10)).foregroundColor(dim)
                }
                .buttonStyle(Press())
                .help("Clear everything except pinned")
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(m.clips.filter { c in
                        m.clipFilter == "all" || (m.clipFilter == "pinned" ? c.pinned : c.kind == m.clipFilter)
                    }) { c in ClipChip(m: m, c: c) }
                }
                .padding(.horizontal, 14)
            }
        }
    }
}
