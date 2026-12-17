import SwiftUI
import AppKit

// ======================= the menu bar: hide icons, and reach the ones behind the notch =======================
// Like Ice / Bartender / Hidden Bar.
//  1. Hiding: MyNotch puts a thin divider and an arrow in your menu bar. Icons you Cmd-drag to the LEFT
//     of the divider are hidden (the divider stretches very wide and pushes them off the edge of the
//     screen) until you click the arrow or press Control-Option-M.
//  2. The Menu Bar tab in the notch lists every app's menu bar icon, including the ones the notch covers,
//     and clicking one opens its menu.

final class MenuBarHider: NSObject {
    static let shared = MenuBarHider()
    var arrow: NSStatusItem? = nil
    var divider: NSStatusItem? = nil
    var collapsed = true
    var autoWork: DispatchWorkItem? = nil
    var hoverTimer: Timer? = nil
    var pushFailed = false          // pushing off the screen didn't work on this Mac, so don't keep trying
    var watching = false
    var screenTimer: Timer? = nil   // notices when you move to another screen
    var lastScreen = NSRect.zero    // the screen the divider was last sized for
    var arrowGap: CGFloat = 0       // arrow's left edge to the right edge of the menu bar (the same on every screen)

    var enabled: Bool { return UserDefaults.standard.bool(forKey: "mbar.hide") }

    func start() {
        guard enabled else { stop(); return }
        if arrow == nil {
            // the arrow is made first so it sits to the right of the divider
            let a = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            a.autosaveName = "MyNotchMenuBarArrow"
            a.button?.target = self
            a.button?.action = #selector(toggle)
            arrow = a
            let d = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            d.autosaveName = "MyNotchMenuBarDivider"
            divider = d
        }
        if !watching {
            watching = true
            // restyle straight away when something changes in Settings > Menu Bar
            NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.applyLook() }
        }
        collapse()
        screenTimer?.invalidate()
        screenTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self, self.collapsed, let s = self.pointerScreen(), s.frame != self.lastScreen else { return }
            self.collapse()
        }
        // right at launch the arrow hasn't been placed yet, so measure again once it has
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            if let self = self, self.collapsed { self.collapse() }
        }
        startHover()
    }

    // ---- the look (Settings > Menu Bar > Customise) ----
    func applyLook() {
        guard let a = arrow?.button, let d = divider?.button else { return }
        let ud = UserDefaults.standard
        let style = ud.string(forKey: "mbar.style") ?? "chevron"
        let tinted = ud.bool(forKey: "mbar.tintOn")
        a.contentTintColor = tinted ? nsColour(ud.string(forKey: "mbar.tint") ?? "FFB833") : nil
        if style == "emoji" {
            a.image = nil
            a.title = collapsed ? (ud.string(forKey: "mbar.emoji") ?? "🙈") : (ud.string(forKey: "mbar.emoji2") ?? "🐵")
        } else {
            a.title = ""
            let pair = mbarSymbols(style)
            a.image = mbarImage(collapsed ? pair.0 : pair.1, size: 13)
        }
        // the divider only shows while the hidden icons are out
        d.contentTintColor = a.contentTintColor
        if collapsed { d.image = nil; d.title = ""; return }
        switch ud.string(forKey: "mbar.divider") ?? "slash" {
        case "line": d.image = nil; d.title = "│"
        case "dots": d.title = ""; d.image = mbarImage("ellipsis", size: 11)
        case "none": d.title = ""; d.image = nil
        default: d.title = ""; d.image = mbarImage("line.diagonal", size: 12)
        }
    }

    // show the hidden icons when the pointer rests on the arrow
    func startHover() {
        hoverTimer?.invalidate()
        hoverTimer = nil
        guard UserDefaults.standard.bool(forKey: "mbar.hover") else { return }
        var restSince: Date? = nil
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            guard let self = self, let w = self.arrow?.button?.window else { return }
            if w.frame.contains(NSEvent.mouseLocation) {
                if restSince == nil { restSince = Date() }
                if self.collapsed, let s = restSince, Date().timeIntervalSince(s) > 0.3 {
                    self.expand()
                    restSince = Date.distantFuture        // don't pop open again until the pointer leaves
                }
            } else { restSince = nil }
        }
    }
    func stop() {
        if let a = arrow { NSStatusBar.system.removeStatusItem(a) }
        if let d = divider { NSStatusBar.system.removeStatusItem(d) }
        hoverTimer?.invalidate()
        hoverTimer = nil
        screenTimer?.invalidate()
        screenTimer = nil
        arrow = nil
        divider = nil
    }

    @objc func toggle() { if collapsed { expand() } else { collapse() } }

    func expand() {
        guard let d = divider else { return }
        collapsed = false
        d.length = (UserDefaults.standard.string(forKey: "mbar.divider") ?? "slash") == "none" ? 8 : NSStatusItem.variableLength
        applyLook()
        // hide again by itself (Settings > Menu Bar)
        autoWork?.cancel()
        let secs = UserDefaults.standard.object(forKey: "mbar.autoHide") as? Double ?? 10
        if secs > 0 {
            let w = DispatchWorkItem { [weak self] in self?.collapse() }
            autoWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + secs, execute: w)
        }
    }
    func collapse() {
        guard let d = divider else { return }
        collapsed = true
        autoWork?.cancel()
        applyLook()
        // Push everything on the divider's left out of the menu bar by making the divider very wide.
        // On a Mac with a notch, newer macOS just drops a divider that's too wide to fit (and nothing hides),
        // so there it's made exactly wide enough to reach the notch: the icons on its left then have no room
        // and macOS hides them, the same way the notch hides icons when the menu bar is full.
        lastScreen = pointerScreen()?.frame ?? .zero
        let gap = measureArrowGap()
        let room = roomToNotch()
        // On a notch screen macOS lays the menu bar out from the notch rightwards, so a divider long enough
        // to reach off the left edge pushes the arrow off the right instead and your icons come back.
        // So there it always fills up to the notch. Screens without a notch push the icons off the left.
        let push = room <= 40
        // "push" (like Ice): reach right off the left of the screen, so the icons go off-screen instead of
        // into macOS's « overflow. Not 10,000 wide: macOS caps very wide items and then drops them.
        let toLeftEdge = lastScreen.width - gap + 60
        d.length = push ? (toLeftEdge > 100 ? toLeftEdge : 10_000) : room
        mbarLog("collapse: push \(push), room to notch \(Int(room)), length \(Int(d.length))")
        // check it worked; if the divider got dropped, fall back to the other way
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self = self, self.collapsed, let d = self.divider else { return }
            let w = d.button?.window
            // macOS "drops" an item it won't show by moving its window below the menu bar
            let top = (w?.screen ?? NSScreen.main)?.frame.maxY ?? 0
            let inBar = (w?.frame.maxY ?? 0) > top - 5
            let ok = (w?.isVisible ?? false) && (w?.frame.width ?? 0) > 30 && inBar
            mbarLog("check: divider window \(String(describing: w?.frame)), visible \(w?.isVisible ?? false), ok \(ok)")
            if !ok {
                // pushing didn't work on this Mac: fill up to the notch instead (macOS then shows its «)
                let r = self.roomToNotch()
                if r > 40 { self.pushFailed = true }
                d.length = r > 40 ? r : 10_000
                mbarLog("retry with length \(Int(d.length))")
            }
        }
    }

    // the screen you're using (the pointer is on it)
    func pointerScreen() -> NSScreen? {
        return NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
    }

    // How far the arrow sits from the right-hand end of its menu bar. macOS lines icons up from the right,
    // so this is the same on every screen, which lets us size the divider for whichever screen you're on.
    func measureArrowGap() -> CGFloat {
        if let w = arrow?.button?.window, let s = w.screen {
            let gap = s.frame.maxX - w.frame.minX
            if gap > 0 && gap < s.frame.width / 2 { arrowGap = gap }    // ignore it if the arrow has been pushed away
        }
        return arrowGap
    }

    // the space between the notch and the arrow, which the divider fills to hide everything on its left
    func roomToNotch() -> CGFloat {
        let gap = measureArrowGap()
        guard gap > 0, let s = pointerScreen(), s.safeAreaInsets.top > 0, let right = s.auxiliaryTopRightArea else { return 0 }   // no notch on this screen
        return right.width - gap - 6
    }
}

func mbarLog(_ s: String) {
    let url = diagnosticLog("menubar-log.txt")
    let line = "\(Date()): \(s)\n"
    if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
    else { try? line.write(to: url, atomically: true, encoding: .utf8) }
}

// arrow styles: (picture while hidden, picture while shown)
let mbarStyles: [(id: String, name: String)] = [
    ("chevron", "Arrow"), ("caret", "Triangle"), ("eye", "Eye"), ("dot", "Dot"),
    ("sparkle", "Sparkles"), ("notch", "Notch"), ("star", "Star"), ("moon", "Moon"), ("emoji", "Emoji or text")
]
func mbarSymbols(_ style: String) -> (String, String) {
    switch style {
    case "caret": return ("arrowtriangle.left.fill", "arrowtriangle.right.fill")
    case "eye": return ("eye.slash", "eye")
    case "dot": return ("circle.fill", "circle")
    case "sparkle": return ("sparkles", "sparkle")
    case "notch": return ("rectangle.topthird.inset.filled", "rectangle")
    case "star": return ("star.fill", "star")
    case "moon": return ("moon.fill", "sun.max.fill")
    default: return ("chevron.left", "chevron.right")
    }
}
func mbarImage(_ name: String, size: CGFloat) -> NSImage? {
    let img = NSImage(systemSymbolName: name, accessibilityDescription: "MyNotch menu bar")?
        .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: name == "circle.fill" || name == "circle" ? size - 5 : size, weight: .semibold))
    img?.isTemplate = true
    return img
}

// ---- every app's menu bar icon, found through Accessibility ----
struct MBItem: Identifiable {
    let id: String
    let name: String
    let icon: NSImage?
    let el: AXUIElement
    let x: CGFloat
    let behindNotch: Bool
    let offScreen: Bool
}

final class MenuBarItems: ObservableObject {
    static let shared = MenuBarItems()
    @Published var items: [MBItem] = []
    @Published var allowed = AXIsProcessTrusted()

    func refresh() {
        allowed = AXIsProcessTrusted()
        guard allowed else { items = []; return }
        let me = ProcessInfo.processInfo.processIdentifier
        let notch = island.notchRect()
        let screenW = NSScreen.main?.frame.width ?? 3000
        DispatchQueue.global(qos: .userInitiated).async {
            var found: [MBItem] = []
            for app in NSWorkspace.shared.runningApplications where app.processIdentifier != me {
                let el = AXUIElementCreateApplication(app.processIdentifier)
                var bar: CFTypeRef? = nil
                guard AXUIElementCopyAttributeValue(el, "AXExtrasMenuBar" as CFString, &bar) == .success, let b = bar else { continue }
                var kids: CFTypeRef? = nil
                guard AXUIElementCopyAttributeValue(b as! AXUIElement, kAXChildrenAttribute as CFString, &kids) == .success,
                      let list = kids as? [AXUIElement] else { continue }
                for (i, item) in list.enumerated() {
                    var pos = CGPoint.zero, size = CGSize.zero
                    var v: CFTypeRef? = nil
                    if AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &v) == .success, let p = v { AXValueGetValue(p as! AXValue, .cgPoint, &pos) }
                    if AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &v) == .success, let s = v { AXValueGetValue(s as! AXValue, .cgSize, &size) }
                    let name = MenuBarItems.label(item) ?? app.localizedName ?? "Menu"
                    let mid = pos.x + size.width / 2
                    found.append(MBItem(id: "\(app.processIdentifier)-\(i)", name: name, icon: app.icon, el: item, x: pos.x,
                                        behindNotch: notch.width > 0 && mid > notch.minX && mid < notch.maxX,
                                        offScreen: pos.x < 0 || pos.x > screenW))
                }
            }
            let sorted = found.sorted { $0.x > $1.x }        // right to left, like the menu bar
            DispatchQueue.main.async { self.items = sorted }
        }
    }

    static func label(_ el: AXUIElement) -> String? {
        for key in [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute] {
            var v: CFTypeRef? = nil
            if AXUIElementCopyAttributeValue(el, key as CFString, &v) == .success, let s = v as? String, !s.isEmpty { return s }
        }
        return nil
    }

    // open its menu: close the notch, show hidden icons if it's one of them, then press it
    func open(_ item: MBItem) {
        model.keepOpen = false
        withAnimation(notchAnimation()) { model.islandHover = false }
        island.win?.ignoresMouseEvents = true
        let wasHidden = item.offScreen && MenuBarHider.shared.collapsed && MenuBarHider.shared.divider != nil
        if wasHidden { MenuBarHider.shared.expand() }
        DispatchQueue.main.asyncAfter(deadline: .now() + (wasHidden ? 0.35 : 0.15)) {
            if AXUIElementPerformAction(item.el, kAXPressAction as CFString) != .success {
                _ = AXUIElementPerformAction(item.el, "AXShowMenu" as CFString)
            }
        }
    }
}

func menuBarHeight() -> CGFloat { return 4 + 22 + 8 + 116 + 8 }

struct MenuBarView: View {
    @ObservedObject var mb = MenuBarItems.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Menu bar").font(mono(12, .semibold)).foregroundColor(.white)
                Spacer()
                if MenuBarHider.shared.divider != nil {
                    Button(action: { MenuBarHider.shared.toggle() }) {
                        Label(MenuBarHider.shared.collapsed ? "Show hidden" : "Hide again", systemImage: MenuBarHider.shared.collapsed ? "eye" : "eye.slash")
                            .font(mono(10.5, .semibold)).foregroundColor(dim)
                    }
                    .buttonStyle(Press())
                }
            }
            .frame(height: 22)
            if !mb.allowed {
                Text("Needs \(accessName) (Settings > General) to see your menu bar icons.").font(mono(11)).foregroundColor(dim)
                    .frame(maxWidth: .infinity, minHeight: 116, alignment: .center)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 6)], spacing: 6) {
                        ForEach(mb.items) { it in
                            Button(action: { mb.open(it) }) {
                                HStack(spacing: 7) {
                                    if let i = it.icon { Image(nsImage: i).resizable().frame(width: 18, height: 18) }
                                    Text(it.name).font(mono(11, .medium)).foregroundColor(.white).lineLimit(1)
                                    Spacer(minLength: 0)
                                    if it.behindNotch {
                                        Image(systemName: "rectangle.topthird.inset.filled").font(.system(size: 8)).foregroundColor(amber)
                                            .help("Behind the notch")
                                    } else if it.offScreen {
                                        Image(systemName: "eye.slash").font(.system(size: 8)).foregroundColor(dim)
                                            .help("Hidden")
                                    }
                                }
                                .padding(.horizontal, 8)
                                .frame(height: 28)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(it.behindNotch ? amber.opacity(0.14) : Color.white.opacity(0.07)))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(Press())
                            .help(it.name)
                        }
                    }
                }
                .frame(height: 116)
            }
        }
        .padding(.horizontal, 18)
        .onAppear { mb.refresh() }
    }
}

// ---- Settings > Menu Bar ----
struct MenuBarPage: View {
    @AppStorage("mbar.hide") var hide = false
    @AppStorage("mbar.autoHide") var autoHide = 10.0
    @AppStorage("mbar.style") var style = "chevron"
    @AppStorage("mbar.emoji") var emoji = "🙈"
    @AppStorage("mbar.emoji2") var emoji2 = "🐵"
    @AppStorage("mbar.tintOn") var tintOn = false
    @AppStorage("mbar.tint") var tint = "FFB833"
    @AppStorage("mbar.divider") var divider = "slash"
    @AppStorage("mbar.hover") var hover = false
    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { hide }, set: { hide = $0; MenuBarHider.shared.start() })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hide menu bar icons")
                        Text("Adds a divider and an arrow to your menu bar. Icons on the left of the divider stay hidden until you click the arrow.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                if hide {
                    StepRow(number: 1, text: "Click the arrow in your menu bar to show the divider ( / )")
                    StepRow(number: 2, text: "Hold Command and drag icons to the left of the divider")
                    StepRow(number: 3, text: "Click the arrow again (or press Control-Option-M) to hide them")
                    Picker("Hide them again by themselves", selection: $autoHide) {
                        Text("After 5 seconds").tag(5.0)
                        Text("After 10 seconds").tag(10.0)
                        Text("After 30 seconds").tag(30.0)
                        Text("Never").tag(0.0)
                    }
                }
            } header: {
                SectionTitle("Hiding")
            }
            if hide {
                Section {
                    HStack(spacing: 14) {
                        MenuBarPreview(shown: false)
                        MenuBarPreview(shown: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                        ForEach(mbarStyles, id: \.id) { s in
                            Button(action: { style = s.id }) {
                                VStack(spacing: 5) {
                                    if s.id == "emoji" { Text(emoji + emoji2).font(.system(size: 15)) }
                                    else {
                                        HStack(spacing: 6) {
                                            Image(systemName: mbarSymbols(s.id).0)
                                            Image(systemName: mbarSymbols(s.id).1)
                                        }
                                        .font(.system(size: 13, weight: .semibold))
                                    }
                                    Text(s.name).font(.caption)
                                }
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(style == s.id ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.05)))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(style == s.id ? Color.accentColor : Color.clear, lineWidth: 1.5))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if style == "emoji" {
                        TextField("While hidden", text: $emoji)
                        TextField("While shown", text: $emoji2)
                        Text("Any emoji or short word works, like 🙈 🐵, 👻 😮, or \"more\".").font(.caption).foregroundStyle(.secondary)
                    }
                    Toggle("Colour the arrow", isOn: $tintOn)
                    if tintOn { NotchColourPicker(title: "Arrow colour", id: "mbarTint", hex: $tint) }
                    Picker("Divider", selection: $divider) {
                        Text("Slash  /").tag("slash")
                        Text("Line  │").tag("line")
                        Text("Dots  …").tag("dots")
                        Text("Invisible").tag("none")
                    }
                    Toggle(isOn: Binding(get: { hover }, set: { hover = $0; MenuBarHider.shared.startHover() })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Show them when you point at the arrow")
                            Text("No click needed. Rest the pointer on it for a moment.").font(.caption).foregroundColor(.secondary)
                        }
                    }
                } header: {
                    SectionTitle("Customise")
                }
            }
            Section {
                Toggle("Menu Bar tab in the notch", isOn: tabShown("menubar"))
                Text("Lists every app's menu bar icon, including the ones behind the notch (marked in orange). Click one to open its menu.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                SectionTitle("Behind the notch")
            } footer: {
                Text("Needs \(accessName) (General > Permissions).").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// what your menu bar will look like, hidden and shown
struct MenuBarPreview: View {
    let shown: Bool
    @AppStorage("mbar.style") var style = "chevron"
    @AppStorage("mbar.emoji") var emoji = "🙈"
    @AppStorage("mbar.emoji2") var emoji2 = "🐵"
    @AppStorage("mbar.tintOn") var tintOn = false
    @AppStorage("mbar.tint") var tint = "FFB833"
    @AppStorage("mbar.divider") var divider = "slash"
    var body: some View {
        let col: Color = tintOn ? hexColor(tint) : .white
        VStack(spacing: 6) {
            HStack(spacing: 11) {
                if shown {
                    Image(systemName: "cloud.sun.fill")
                    Image(systemName: "music.note")
                    Image(systemName: "bolt.horizontal.circle")
                    Group {
                        if divider == "slash" { Image(systemName: "line.diagonal") }
                        else if divider == "line" { Text("│") }
                        else if divider == "dots" { Image(systemName: "ellipsis") }
                    }
                    .foregroundColor(col)
                }
                Group {
                    if style == "emoji" { Text(shown ? emoji2 : emoji).font(.system(size: 12)) }
                    else { Image(systemName: shown ? mbarSymbols(style).1 : mbarSymbols(style).0) }
                }
                .foregroundColor(col)
                Image(systemName: "wifi")
                Image(systemName: "battery.75percent")
                Text("12:30").font(.system(size: 11, weight: .medium))
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .frame(height: 24)
            .background(Capsule().fill(Color.black.opacity(0.85)))
            Text(shown ? "Shown" : "Hidden").font(.caption2).foregroundStyle(.secondary)
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: style)
    }
}
