import SwiftUI
import AppKit
import Combine

// ---- how the notch is laid out (Settings > Notch Layout) ----
struct TabConf: Codable, Identifiable {
    var id: String
    var shown = true
    var right = false        // which side of the camera
}
struct ToolConf: Codable, Identifiable {
    var id: String
    var shown = true
}

func tabIcon(_ id: String) -> String {
    switch id {
    case "today": return "calendar"
    case "notes": return "checklist"
    case "tools": return "square.grid.2x2.fill"
    case "shelf": return "tray.full.fill"
    case "stats": return "gauge.with.dots.needle.50percent"
    case "weather": return "cloud.sun.fill"
    case "menubar": return "menubar.rectangle"
    default: return "music.note"
    }
}
func tabName(_ id: String) -> String {
    switch id {
    case "today": return "Today"
    case "notes": return "Notes"
    case "tools": return "Tools"
    case "shelf": return "Shelf"
    case "stats": return "Stats"
    case "weather": return "Weather"
    case "menubar": return "Menu Bar"
    default: return "Music"
    }
}
func toolName(_ id: String) -> String {
    switch id {
    case "focus": return "Focus"
    case "bluetooth": return "Bluetooth"
    case "awake": return "Keep awake"
    case "dark": return "Dark mode"
    case "colour": return "Colour picker"
    case "game": return "Bubble Pop game"
    case "pomodoro": return "Pomodoro"
    case "text": return "Copy text from the screen"
    case "calc": return "Calculator"
    case "emoji": return "Emoji"
    case "prompter": return "Teleprompter"
    case "mini": return "Mini player"
    case "translate": return "Translate"
    default: return "Mirror"
    }
}
func toolIcon(_ id: String) -> String {
    switch id {
    case "focus": return "moon.fill"
    case "bluetooth": return "dot.radiowaves.left.and.right"
    case "awake": return "cup.and.saucer.fill"
    case "dark": return "circle.lefthalf.filled"
    case "colour": return "eyedropper"
    case "game": return "gamecontroller.fill"
    case "pomodoro": return "leaf.fill"
    case "text": return "text.viewfinder"
    case "calc": return "plus.forwardslash.minus"
    case "emoji": return "face.smiling.inverse"
    case "prompter": return "text.alignleft"
    case "mini": return "pip.fill"
    case "translate": return "character.bubble.fill"
    default: return "camera.fill"
    }
}

let allToolIDs = ["focus", "bluetooth", "awake", "dark", "colour", "mirror", "game", "pomodoro", "text", "calc", "emoji", "prompter", "mini", "translate"]

// on/off layout switches, all on to start with
func layoutOn(_ key: String) -> Bool {
    return UserDefaults.standard.object(forKey: "layout." + key) as? Bool ?? true
}

final class LayoutStore: ObservableObject {
    static let shared = LayoutStore()
    @Published var tabs: [TabConf] = {
        if let d = UserDefaults.standard.data(forKey: "layout.tabs"), let t = try? JSONDecoder().decode([TabConf].self, from: d) { return t }
        return [TabConf(id: "music"), TabConf(id: "today"), TabConf(id: "notes"), TabConf(id: "tools", right: true), TabConf(id: "shelf", right: true), TabConf(id: "stats", right: true)]
    }()
    @Published var tools: [ToolConf] = {
        if let d = UserDefaults.standard.data(forKey: "layout.tools"), let t = try? JSONDecoder().decode([ToolConf].self, from: d) { return t }
        return allToolIDs.map { ToolConf(id: $0) }
    }()
    var subs: [AnyCancellable] = []
    init() {
        for id in allToolIDs where !tools.contains(where: { $0.id == id }) { tools.append(ToolConf(id: id)) }     // new tools from updates
        if !tabs.contains(where: { $0.id == "stats" }) { tabs.append(TabConf(id: "stats", right: true)) }
        if !tabs.contains(where: { $0.id == "menubar" }) { tabs.append(TabConf(id: "menubar", right: true)) }
        tabs.removeAll { $0.id == "notifs" }           // the Notifications tab was taken out
        if !tabs.contains(where: { $0.id == "weather" }) { tabs.append(TabConf(id: "weather", shown: !Rain.town.isEmpty, right: false)) }
        subs.append($tabs.dropFirst().sink { t in
            if let d = try? JSONEncoder().encode(t) { UserDefaults.standard.set(d, forKey: "layout.tabs") }
        })
        subs.append($tools.dropFirst().sink { t in
            if let d = try? JSONEncoder().encode(t) { UserDefaults.standard.set(d, forKey: "layout.tools") }
        })
        // redraw the notch when any layout switch changes
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.async { self?.objectWillChange.send() }
        }
    }
    private var simpleTabs: [TabConf] { [TabConf(id: "music"), TabConf(id: "shelf", right: true)] }
    var left: [TabConf] {
        let source = UserDefaults.standard.bool(forKey: "simpleMode") ? simpleTabs : tabs
        return source.filter { $0.shown && !$0.right }
    }
    var right: [TabConf] {
        let source = UserDefaults.standard.bool(forKey: "simpleMode") ? simpleTabs : tabs
        return source.filter { $0.shown && $0.right }
    }
    var visible: [String] { (left + right).map { $0.id } }
    var shownTools: [String] {
        if UserDefaults.standard.bool(forKey: "simpleMode") { return [] }
        return tools.filter { $0.shown }.map { $0.id }
    }

    // Which tab to show as the notch opens
    func prepareOpen(_ m: Model) {
        let openOn = UserDefaults.standard.string(forKey: "layout.openOn") ?? "last"
        if openOn != "last" && visible.contains(openOn) { m.islandTab = openOn }
        else if !visible.contains(m.islandTab) { m.islandTab = visible.first ?? "music" }
    }
}

// How tall the Tools tab is, from what's switched on
func toolsHeight(_ m: Model) -> CGFloat {
    let l = LayoutStore.shared
    var parts: [CGFloat] = []
    if layoutOn("tools.timer") { parts.append(48) }
    if !l.shownTools.isEmpty {
        let rows = CGFloat((l.shownTools.count + 6) / 7)
        parts.append(rows * 54 + (rows - 1) * 8)
    }
    if m.mirrorOn && l.shownTools.contains("mirror") { parts.append(135) }
    // Quick Launch and batteries share one row
    if (layoutOn("tools.launch") && !Launcher.shared.items.isEmpty) || (feature("battGlance") && !m.devBatteries.isEmpty) { parts.append(34) }
    if parts.isEmpty { parts.append(30) }
    return parts.reduce(0, +) + CGFloat(parts.count - 1) * 10 + 16
}

// ---- Settings > Notch Layout ----
struct LayoutPage: View {
    @ObservedObject var m: Model
    @ObservedObject var l = LayoutStore.shared
    @AppStorage("layout.openOn") var openOn = "last"
    @AppStorage("layout.tabBar") var tabBar = "top"
    @AppStorage("layout.compact") var compact = false
    @AppStorage("layout.tabNames") var tabNames = "selected"
    @AppStorage("today.style") var todayStyle = "both"
    @AppStorage("today.week") var todayWeek = true
    @AppStorage("today.dimWeekend") var dimWeekend = true
    @AppStorage("layout.cog") var cog = true
    @AppStorage("layout.music.shuffle") var shuffle = true
    @AppStorage("layout.music.sound") var sound = true
    @AppStorage("layout.music.date") var date = true
    @AppStorage("layout.tools.timer") var toolsTimer = true
    @AppStorage("layout.tools.launch") var toolsLaunch = true
    @AppStorage("open.mode") var openMode = "hover"
    @AppStorage("open.delay") var openDelay = 0.0
    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    ForEach(l.tabs) { t in
                        HStack(spacing: 10) {
                            Image(systemName: tabIcon(t.id))
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                                .frame(width: 26, height: 26)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.cyan.gradient))
                                .opacity(t.shown ? 1 : 0.4)
                            Toggle(tabName(t.id), isOn: Binding(get: { t.shown }, set: { v in
                                // keep at least one tab
                                if !v && l.visible.count <= 1 { return }
                                setTab(t.id) { $0.shown = v }
                            }))
                            Spacer()
                            Picker("", selection: Binding(get: { t.right }, set: { v in setTab(t.id) { $0.right = v } })) {
                                Text("Left").tag(false)
                                Text("Right").tag(true)
                            }
                            .pickerStyle(.segmented).labelsHidden().frame(width: 120)
                            .disabled(!t.shown)
                            Button(action: { moveTab(t.id, -1) }) { Image(systemName: "chevron.up") }.buttonStyle(.borderless).help("Move earlier")
                            Button(action: { moveTab(t.id, 1) }) { Image(systemName: "chevron.down") }.buttonStyle(.borderless).help("Move later")
                        }
                    }
                    Picker("When the notch opens, show", selection: $openOn) {
                        Text("The last tab you used").tag("last")
                        ForEach(l.visible, id: \.self) { id in Text(tabName(id)).tag(id) }
                    }
                    Toggle("Settings cog in the notch", isOn: $cog)
                    Picker("Open notch size", selection: $compact) {
                        Text("Regular").tag(false)
                        Text("Compact").tag(true)
                    }
                    SizeSlider(title: "Open notch width", key: "open", range: 120...220, def: 150, low: "Narrow", high: "Wide")
                    Picker("Tab bar", selection: $tabBar) {
                        Text("Beside the camera").tag("top")
                        Text("Floating at the bottom").tag("bottom")
                    }
                    Picker("Tab names", selection: $tabNames) {
                        Text("Only the open tab").tag("selected")
                        Text("Always").tag("always")
                        Text("Icons only").tag("never")
                    }
                } header: {
                    SectionTitle("Tabs")
                } footer: {
                    Text("Left and right mean which side of the camera. What's inside each tab is set on its own page under Tabs.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Picker("Open the notch", selection: $openMode) {
                        Text("When I point at it").tag("hover")
                        Text("When I click or pull down on it").tag("click")
                    }
                    if openMode == "hover" {
                        HStack(spacing: 10) {
                            Text("Wait before opening")
                            Slider(value: $openDelay, in: 0...1, step: 0.1)
                            Text(openDelay < 0.05 ? "None" : String(format: "%.1f s", openDelay))
                                .font(.system(.body, design: .monospaced)).foregroundColor(.secondary).frame(width: 52, alignment: .trailing)
                        }
                    }
                } header: {
                    SectionTitle("Opening")
                } footer: {
                    Text("A short wait stops it opening when you're just reaching for the menu bar.").font(.caption).foregroundStyle(.secondary)
                }
                Section(header: SectionTitle("Beside the camera")) {
                    SizeSlider(title: "Gap by the camera", key: "camGap", range: 2...20, def: 6, low: "Close", high: "Far")
                    SizeSlider(title: "Room on the outside", key: "outGap", range: 2...30, def: 10, low: "Tight", high: "Roomy")
                }
                Section(header: SectionTitle("Other screens")) {
                    Toggle(isOn: Binding(get: { UserDefaults.standard.bool(forKey: "notch.allScreens") },
                                         set: { UserDefaults.standard.set($0, forKey: "notch.allScreens"); island.setup(); m.objectWillChange.send() })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Show on every screen")
                            Text("A separate notch or pill on each display, each opening on its own.").font(.caption).foregroundColor(.secondary)
                        }
                    }
                    Picker("Display", selection: Binding(get: { UserDefaults.standard.string(forKey: "display.target") ?? "automatic" }, set: { v in UserDefaults.standard.set(v, forKey: "display.target"); island.setup() })) {
                        Text("Automatic").tag("automatic")
                        Text("Built-in Mac display").tag("builtIn")
                        Text("External display").tag("external")
                    }
                    FeatureToggle("externalNotch", "Draw a notch on screens without one", "When the screen with the menu bar has no notch (like an external monitor)")
                    FeatureToggle("hideFullscreen", "Hide in full screen", "Videos and games get the whole screen")
                    ScreenStyleRows()
                    Toggle(isOn: Binding(get: { UserDefaults.standard.bool(forKey: "debug.white") },
                                         set: { UserDefaults.standard.set($0, forKey: "debug.white"); m.objectWillChange.send() })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Test: make the closed notch white")
                            Text("Shows exactly where MyNotch sits around your real camera. Switch it off when you're done.")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
                Section {
                    HStack {
                        Spacer()
                        Button("Put Everything Back") {
                            l.tabs = [TabConf(id: "music"), TabConf(id: "today"), TabConf(id: "notes"), TabConf(id: "tools", right: true), TabConf(id: "shelf", right: true)]
                            l.tools = allToolIDs.map { ToolConf(id: $0) }
                            for k in ["openOn", "compact", "tabBar", "tabNames", "cog", "music.shuffle", "music.sound", "music.date", "music.like", "music.playlist", "closed.art", "closed.wave", "tools.timer", "tools.launch"] {
                                UserDefaults.standard.removeObject(forKey: "layout." + k)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
    }
    func setTab(_ id: String, _ f: (inout TabConf) -> Void) {
        if let i = l.tabs.firstIndex(where: { $0.id == id }) { f(&l.tabs[i]) }
    }
    func moveTab(_ id: String, _ by: Int) {
        guard let a = l.tabs.firstIndex(where: { $0.id == id }) else { return }
        let b = a + by
        if b >= 0 && b < l.tabs.count { l.tabs.swapAt(a, b) }
    }
    func setTool(_ id: String, _ f: (inout ToolConf) -> Void) {
        if let i = l.tools.firstIndex(where: { $0.id == id }) { f(&l.tools[i]) }
    }
    func moveTool(_ id: String, _ by: Int) {
        guard let a = l.tools.firstIndex(where: { $0.id == id }) else { return }
        let b = a + by
        if b >= 0 && b < l.tools.count { l.tools.swapAt(a, b) }
    }
}

// The top of the open notch, showing where the tabs go
struct TabStripPreview: View {
    @ObservedObject var l = LayoutStore.shared
    @AppStorage("layout.cog") var cog = true
    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(l.left) { t in chip(t.id, first: t.id == l.visible.first) }
            }
            .frame(maxWidth: .infinity)
            Capsule().fill(Color(white: 0.12)).frame(width: 110, height: 6)       // the camera
            HStack(spacing: 6) {
                ForEach(l.right) { t in chip(t.id, first: t.id == l.visible.first) }
                if cog { Image(systemName: "gearshape.fill").font(.system(size: 11, weight: .semibold)).foregroundColor(dim) }
            }
            .frame(maxWidth: .infinity)
        }
        .frame(width: 460, height: 36)
        .background(IslandShape(bottom: 12).fill(Color.black))
    }
    func chip(_ id: String, first: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: tabIcon(id)).font(.system(size: 10, weight: .bold))
            if first { Text(tabName(id)).font(mono(11, .semibold)) }
        }
        .foregroundColor(first ? amber : dim)
        .padding(.horizontal, first ? 9 : 5)
        .frame(height: 22)
        .background(Capsule().fill(first ? amber.opacity(0.16) : Color.clear))
    }
}

// ---- each screen's own style (Settings > Notch Layout > Other screens) ----
final class ScreenPrefs: ObservableObject {
    static let shared = ScreenPrefs()
    func set(_ value: Any?, _ key: String) {
        objectWillChange.send()
        if let v = value { UserDefaults.standard.set(v, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        island.refreshPill()
    }
}

struct ScreenStyleRows: View {
    @ObservedObject var prefs = ScreenPrefs.shared
    var body: some View {
        ForEach(NSScreen.screens, id: \.self) { sc in row(sc) }
    }

    func slider(_ title: String, _ key: String, _ range: ClosedRange<Double>, _ value: Double) -> some View {
        HStack {
            Text(title).frame(width: 90, alignment: .leading)
            Slider(value: Binding(get: { value }, set: { prefs.set($0, key) }), in: range)
            Text("\(Int(value.rounded()))").font(.system(.body, design: .monospaced)).foregroundColor(.secondary).frame(width: 40, alignment: .trailing)
        }
    }

    func row(_ sc: NSScreen) -> some View {
        let id = screenID(sc)
        let pill = notchStyle(id) == "pill"
        let key = { (name: String) in island.pillSettingKey(name, id) }
        return VStack(alignment: .leading, spacing: 8) {
            Picker(sc.localizedName, selection: Binding(get: { notchStyle(id) }, set: { prefs.set($0, "notch.style.\(id)") })) {
                Text("Notch").tag("notch")
                Text("Pill / Dynamic Island").tag("pill")
            }
            if sc.safeAreaInsets.top == 0 && !pill {
                slider("Width", "size.fake.\(id)", 140...260, Double(fakeNotchWidth(id)))
            }
            if pill {
                slider("Width", key("width"), 140...360, Double(pillSetting("width", 180, id)))
                slider("Height", key("height"), 24...80, Double(pillSetting("height", 34, id)))
                slider("Sideways", key("offset.x"), -40...40, UserDefaults.standard.double(forKey: key("offset.x")))
                slider("Up / down", key("offset.y"), -20...20, UserDefaults.standard.double(forKey: key("offset.y")))
                Button("Reset this pill") {
                    for name in ["width", "height", "offset.x"] { UserDefaults.standard.removeObject(forKey: key(name)) }
                    prefs.set(nil, key("offset.y"))
                }
            }
        }
    }
}
