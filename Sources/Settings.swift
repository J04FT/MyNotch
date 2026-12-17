import SwiftUI
import AppKit
import ServiceManagement
import AVFoundation

// ---- settings shared by the whole app ----
struct AccentColour: Identifiable {
    let name: String
    let hex: String
    var id: String { return hex }
}
let accentColours = [AccentColour(name: "Amber", hex: "FFB833"), AccentColour(name: "Icon blue", hex: "93A8C8"),
                     AccentColour(name: "Blue", hex: "4DA3FF"), AccentColour(name: "Green", hex: "3DDC84"),
                     AccentColour(name: "Pink", hex: "FF6FA8"), AccentColour(name: "Purple", hex: "A78BFA"),
                     AccentColour(name: "Red", hex: "FF5C5C"), AccentColour(name: "White", hex: "FFFFFF")]

// Each feature can be switched off in Settings > Features. Everything starts switched on.
let offToStart: Set<String> = ["liveWave", "lockScreen"]
let simpleModeFeatures: Set<String> = ["screenshots", "clipboard", "downloads", "artColours"]
func feature(_ key: String) -> Bool {
    if UserDefaults.standard.bool(forKey: "simpleMode") && !simpleModeFeatures.contains(key) { return false }
    return UserDefaults.standard.object(forKey: "feat." + key) as? Bool ?? !offToStart.contains(key)
}

func openPrivacyPane(_ pane: String) {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
}

func openSettings() {
    withAnimation(notchAnimation()) { model.islandHover = false }
    island.win?.ignoresMouseEvents = true
    SettingsWindow.show()
}

var appVersion: String {
    return Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
}

// ---- the cog in the corner of the open notch ----
struct SettingsCog: View {
    var body: some View {
        Button(action: openSettings) {
            // a small round button, like the others in the notch, instead of a bare icon in the corner
            Image(systemName: "gearshape.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Color.white.opacity(0.75))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.white.opacity(0.1)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
                .contentShape(Circle())
        }
        .buttonStyle(Press())
        .help("MyNotch Settings")
    }
}

// ---- pages ----
enum NotchPage: String, CaseIterable, Identifiable {
    // in the order they show in the sidebar
    case general, appearance, layout, effects, popups, gestures, shortcuts, menubar, music, today, tools, shelf, lock, toys, about
    case themes, features, launch, extras      // old pages, now folded into the others (not shown)
    var id: String { return rawValue }
    var hidden: Bool { return [.themes, .launch, .extras].contains(self) }

    var group: String {
        switch self {
        case .general, .features: return "Start here"
        case .appearance, .themes, .layout, .effects, .popups: return "How it looks"
        case .gestures, .shortcuts, .menubar: return "How you use it"
        case .music, .today, .tools, .shelf: return "Inside the tabs"
        case .lock, .toys: return "Extras"
        default: return "MyNotch"
        }
    }
    static let groups = ["Start here", "How it looks", "How you use it", "Inside the tabs", "Extras", "MyNotch"]

    var title: String {
        switch self {
        case .general: return "General"
        case .layout: return "Layout"
        case .popups: return "Pop-ups"
        case .gestures: return "Gestures"
        case .shortcuts: return "Shortcuts"
        case .menubar: return "Menu Bar"
        case .music: return "Music"
        case .today: return "Today & Weather"
        case .tools: return "Tools"
        case .shelf: return "Shelf & Clipboard"
        case .themes: return "Themes"
        case .appearance: return "Themes & Appearance"
        case .effects: return "Animations & Sounds"
        case .toys: return "Notch Pet"
        case .lock: return "Lock Screen"
        case .about: return "About MyNotch"
        case .features: return "Features"
        case .launch: return "Tools Tab"
        case .extras: return "Extras"
        }
    }
    var subtitle: String {
        switch self {
        case .general: return "Turn MyNotch on, quick switches, battery saver, permissions and updates."
        case .features: return "Switch each extra on or off. Settings that depend on an off feature stay out of the way."
        case .layout: return "Which tabs show and where, the notch's size, how it opens, and other screens."
        case .popups: return "The little messages beside the camera: what shows up, their size, colours and glass."
        case .gestures: return "What swiping and scrolling on the notch does. The preview acts it out."
        case .shortcuts: return "Keyboard shortcuts that work in any app, and the Action Ring."
        case .menubar: return "Hide menu bar icons you don't need, and reach the ones the notch covers."
        case .music: return "The Music tab: colours, lyrics, Spotify's Up next, per-app volume and the mini player."
        case .today: return "Your calendar and the weather. Set your town once for both."
        case .tools: return "The buttons in the Tools tab, timers, Pomodoro, the teleprompter and Quick Launch."
        case .shelf: return "The file shelf, clipboard history, and the folder it watches."
        case .themes: return "A whole new look in one click. Save your own and share them with friends."
        case .appearance: return "Pick a theme, then change any part of it: glass, colours, shape, font and the app icon."
        case .effects: return "How the notch moves, how pop-ups arrive, and little sound effects."
        case .toys: return "A little creature beside the camera, confetti and the Bubble Pop game."
        case .lock: return "Widgets for your lock screen, their size and order. The preview shows how it looks."
        case .about: return "What MyNotch can do, and who made it."
        default: return ""
        }
    }
    var icon: String {
        switch self {
        case .general: return "gearshape.fill"
        case .features: return "switch.2"
        case .layout: return "rectangle.3.group.fill"
        case .popups: return "bell.badge.fill"
        case .gestures: return "hand.draw.fill"
        case .shortcuts: return "command"
        case .menubar: return "menubar.rectangle"
        case .music: return "music.note"
        case .today: return "calendar"
        case .tools: return "square.grid.2x2.fill"
        case .shelf: return "tray.full.fill"
        case .themes: return "paintbrush.pointed.fill"
        case .appearance: return "paintpalette.fill"
        case .effects: return "sparkles"
        case .toys: return "pawprint.fill"
        case .lock: return "lock.fill"
        case .about: return "info.circle.fill"
        default: return "circle"
        }
    }
    var tint: Color {
        switch self {
        case .general: return .gray
        case .features: return .mint
        case .layout: return .cyan
        case .popups: return .red
        case .gestures: return .purple
        case .shortcuts: return Color(white: 0.45)
        case .menubar: return .brown
        case .music: return .pink
        case .today: return .orange
        case .tools: return .blue
        case .shelf: return .teal
        case .themes: return .teal
        case .appearance: return .indigo
        case .effects: return .orange
        case .toys: return .yellow
        case .lock: return .indigo
        default: return .gray
        }
    }
    // Extra words the search box looks for
    var keywords: String {
        switch self {
        case .general: return "on off show hide login start open hover click delay pull battery low saver low power rest locked sleep screens external monitor full screen drawn notch width permissions accessibility full disk access automation camera calendar screen recording update updates version welcome tour"
        case .features: return "features on off switch enable disable music today tools shelf stats popups lyrics clipboard screenshots pet tabs"
        case .layout: return "layout tabs order hide show left right side tab bar bottom floating names icons compact regular size width open on cog closed notch album art waveform beside camera gap spacing room outside edge icons hidden under camera white test hover click delay screens external monitor full screen"
        case .popups: return "pop-ups popups notifications mac style apple native animated icons bounce battery level font sf pro small medium large size example colour coloured icons caps lock charging fully charged low battery downloads mic camera focus do not disturb bluetooth airpods brightness keyboard light volume keys call timer song changes rain glass customise icons 3d emoji apple microsoft own picture"
        case .gestures: return "gestures swipe trackpad two fingers scroll wheel mouse volume skip next previous song play pause mute sensitivity"
        case .menubar: return "menu bar icons hide hidden bartender ice hidden bar divider status items notch covers behind"
        case .shortcuts: return "shortcuts keyboard hotkey control option mute mic clipboard text selected actions action ring magnify radial menu"
        case .music: return "music album art colours cover light glow waveform live follows animated time left lyrics spotify up next queue client id shuffle repeat sound output volume per app apps mini player floating"
        case .today: return "today calendar events reminders week number weekends month weather town city forecast rain warnings meeting countdown join zoom teams google meet webex facetime"
        case .tools: return "tools buttons timer timers presets pomodoro focus break teleprompter prompter script emoji calculator calc translate copy text mirror colour picker game quick launch apps websites shortcuts battery glance"
        case .shelf: return "shelf files airdrop zip grid pin screenshots clipboard history copies pins watch folder downloads"
        case .themes: return "themes presets look neon glass retro minimal sunset ocean forest candy save share code import export"
        case .appearance: return "themes presets look neon retro minimal sunset ocean forest candy save share code import export appearance glass bottom liquid clear dark gradient accent colour color background edge neon corners curved top corners ears flush straight font rounded serif mono sf pro mac system app icon icons gold ruby secret"
        case .effects: return "animations animation bouncy jelly smooth snappy slow speed pop-ups slide fade zoom spin sounds sound effects 8-bit volume chime"
        case .toys: return "notch pet toys cat blob ghost robot dance sleep confetti celebrate game bubble pop score fun"
        case .lock: return "lock screen widgets clock weather photo text calendar reminders battery timer now playing lyrics album art pomodoro glass"
        case .about: return "about version github made by j04ft"
        default: return ""
        }
    }
}

// What's typed and picked in the settings window (a class, because @State doesn't build with Command Line Tools)
final class SettingsForm: ObservableObject {
    static let shared = SettingsForm()
    @Published var page: NotchPage? = .general
    @Published var search = ""
    @Published var featureFilter = 0          // Features page: 0 all, 1 on, 2 off
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var loginError = ""
    @Published var town = Rain.town
    @Published var townNote = ""
    @Published var clientID = ""
    @Published var spotifyNote = Spotify.connected ? "Connected." : ""
    @Published var waiting = false
    @Published var showReleaseNotes = false
}

// ---- the window ----
final class SettingsWindow: NSObject, NSWindowDelegate {
    static let shared = SettingsWindow()
    var win: NSWindow? = nil
    static func show() { shared.open() }

    func open() {
        if win == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(m: model)))
            w.title = "MyNotch"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.toolbar = NSToolbar(identifier: "MyNotchSettingsToolbar")
            w.toolbarStyle = .unified
            w.setContentSize(NSSize(width: 880, height: 720))
            w.minSize = NSSize(width: 740, height: 560)      // room for a page's preview and some settings under it
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.setFrameAutosaveName("MyNotchSettings")
            if !w.setFrameUsingName("MyNotchSettings") { w.center() }
            win = w
        }
        // While the window is open MyNotch acts like a normal app (Cmd-Tab, Cmd-Q)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        win?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // Wait until AppKit has finished closing the window before checking the other windows.
        DispatchQueue.main.async { updateMyNotchWindowActivationPolicy() }
    }

    func windowDidMiniaturize(_ notification: Notification) {
        // A minimised Settings window must not keep MyNotch behaving like a foreground app.
        updateMyNotchWindowActivationPolicy()
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        updateMyNotchWindowActivationPolicy()
    }
}

// Keep the menu-bar-only app policy whenever all of MyNotch's ordinary windows are
// closed or minimised. Restore the regular app policy only while one is actually visible.
func updateMyNotchWindowActivationPolicy() {
    let windows = [SettingsWindow.shared.win, WelcomeWindow.shared.win, GuideWindow.shared.win]
    let hasVisibleWindow = windows.compactMap { $0 }.contains { $0.isVisible && !$0.isMiniaturized }
    NSApp.setActivationPolicy(hasVisibleWindow ? .regular : .accessory)
}

struct SettingsView: View {
    @ObservedObject var m: Model
    @ObservedObject var f = SettingsForm.shared
    @ObservedObject var layout = LayoutStore.shared
    // watched so the sidebar updates as soon as these are switched
    @AppStorage("pet.on") var petSwitch = false
    @AppStorage("confetti.timer") var timerConfetti = true
    @AppStorage("confetti.done") var doneConfetti = true
    @AppStorage("confetti.game") var gameConfetti = true
    @AppStorage("feat.lockScreen") var lockSwitch = false
    @AppStorage("feat.rain") var rainSwitch = true

    var body: some View {
        NavigationSplitView {
            // like MyDock: the name stays pinned at the top, the list scrolls underneath it
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("MyNotch").font(.headline)
                        Text("Your notch, your way").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                Divider().opacity(0.5)
                List(selection: $f.page) {
                    ForEach(NotchPage.groups, id: \.self) { group in
                        let pages = shownPages.filter { $0.group == group }
                        if !pages.isEmpty {
                            Section(group) {
                                ForEach(pages) { p in
                                    Label { Text(p.title) } icon: { PageIcon(page: p) }
                                        .padding(.vertical, 2)
                                        .tag(p)
                                }
                            }
                        }
                    }
                    if shownPages.isEmpty {
                        Text("Nothing matches \u{201C}\(f.search)\u{201D}.").font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            .searchable(text: $f.search, placement: .sidebar, prompt: "Find a setting")
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 270)
        } detail: {
            VStack(spacing: 0) {
                if (f.page ?? .general) != .about { PageHeader(page: f.page ?? .general) }
                PinnedPreview(m: m, page: f.page ?? .general)
                detail
            }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .navigationTitle((f.page ?? .general).title)
        }
        .onChange(of: layout.visible) { _, _ in
            if let page = f.page, !pageIsUseful(page) { f.page = .features }
        }
    }

    var shownPages: [NotchPage] {
        let words = f.search.lowercased().split(separator: " ").map(String.init)
        let available = NotchPage.allCases.filter { !$0.hidden && pageIsUseful($0) }
        if words.isEmpty { return available }
        return available.filter { p in
            let text = (p.title + " " + p.subtitle + " " + p.keywords).lowercased()
            return words.allSatisfy { text.contains($0) }
        }
    }

    /// Keep pages whose main feature/tab is switched off out of the sidebar.
    /// The feature cards remain the single place to turn them back on.
    private func pageIsUseful(_ page: NotchPage) -> Bool {
        switch page {
        case .music: return layout.visible.contains("music")
        case .today: return layout.visible.contains("today") || layout.visible.contains("weather") || (rainSwitch && feature("rain"))   // the town lives here
        case .tools: return layout.visible.contains("tools")
        case .shelf: return layout.visible.contains("shelf")
        case .lock: return lockSwitch && feature("lockScreen")
        case .toys: return petSwitch || timerConfetti || doneConfetti || gameConfetti
        default: return true
        }
    }

    @ViewBuilder
    var detail: some View {
        switch f.page ?? .general {
        case .general, .extras: GeneralPage2(m: m)
        case .features: FeaturesPage(m: m)
        case .layout: LayoutPage(m: m)
        case .popups: PopupsPage(m: m)
        case .gestures: GesturesPage()
        case .shortcuts: ShortcutsPage()
        case .menubar: MenuBarPage()
        case .music: MusicPage2(m: m)
        case .today: TodayPage()
        case .tools, .launch: ToolsPage()
        case .shelf: ShelfPage()
        case .themes, .appearance: AppearancePage2(m: m)
        case .effects: EffectsPage(m: m)
        case .toys: ToysPage(m: m)
        case .lock: LockPage(m: m)
        case .about: AboutPage()
        }
    }
}

// ---- shared pieces ----

// Coloured rounded-square icon, like System Settings
struct PageIcon: View {
    let page: NotchPage
    var size: CGFloat = 22
    var body: some View {
        Image(systemName: page.icon)
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(page.tint.gradient))
            .shadow(color: .black.opacity(0.15), radius: 0.5, y: 0.5)
    }
}

// The top of every page, like System Settings: big icon, title and what the page is for
struct PageHero: View {      // (the title now sits in the bar at the top of the page, like MyDock)
    let page: NotchPage
    var body: some View { EmptyView() }
}

// Like MyDock: a page's preview sits under its title and stays in view while you scroll the settings,
// so you see each change straight away without scrolling back up
struct PinnedPreview: View {
    @ObservedObject var m: Model
    let page: NotchPage
    @AppStorage("popupStyle") var popupStyle = "small"      // Large and Medium pop-ups need more room
    var body: some View {
        Group {
            switch page {
            case .appearance, .themes, .music: PreviewDesk(height: 236) { OpenNotchPreview(m: m) }
            case .layout: PreviewDesk(height: 70) { TabStripPreview() }
            case .effects: PreviewDesk(height: 150) { AnimationPreview() }
            case .gestures: PreviewDesk(height: 150) { GesturePreview() }
            case .popups: PreviewDesk(height: popupStyle == "large" ? 130 : (popupStyle == "medium" ? 104 : 76)) { PopupPreview(m: m) }
            default: EmptyView()
            }
        }
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
    }
}

// Big icon, title and one line about the page
struct PageHeader: View {
    let page: NotchPage
    var body: some View {
        HStack(spacing: 12) {
            PageIcon(page: page, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(page.title).font(.title2.weight(.bold))
                Text(page.subtitle).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: 680)               // lines up with the settings below it, however wide the window is
        .frame(maxWidth: .infinity)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) { Divider().opacity(0.35) }
    }
}

// Rounded corners, a fine edge and a soft shadow, like a little window onto your desktop
struct PreviewFrame: ViewModifier {
    func body(content: Content) -> some View {
        content
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
    }
}

// A pretend desktop with a menu bar, for the notch previews
struct PreviewDesk<Content: View>: View {
    let height: CGFloat
    let content: () -> Content
    init(height: CGFloat, @ViewBuilder content: @escaping () -> Content) {
        self.height = height
        self.content = content
    }
    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.12, green: 0.17, blue: 0.27), Color(red: 0.27, green: 0.20, blue: 0.36)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(spacing: 14) {
                Image(systemName: "apple.logo")
                Text("Finder").fontWeight(.semibold)
                Text("File")
                Text("Edit")
                Spacer()
                Image(systemName: "wifi")
                Text(clockString(Date(), "EEE d MMM  HH:mm"))
            }
            .font(.system(size: 11))
            .foregroundColor(Color.white.opacity(0.75))
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(Color.white.opacity(0.07))
            content()
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .modifier(PreviewFrame())
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }
}

// ---- previews ----

// The open notch, drawn with your real song, colours and light
struct OpenNotchPreview: View {
    @ObservedObject var m: Model
    @ObservedObject var theme = ThemeStore.shared
    @AppStorage("feat.artColours") var artOn = true     // redraw when the switch changes
    var body: some View {
        let hasSong = !m.cardTitle.isEmpty
        let tint = m.tint
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                HStack(spacing: 5) {
                    Image(systemName: "music.note").font(.system(size: 10, weight: .bold))
                    Text("Music").font(mono(11, .semibold))
                }
                .foregroundColor(amber)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(Capsule().fill(amber.opacity(0.16)))
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: "tray.full.fill").font(.system(size: 10, weight: .bold))
                    Text("Shelf").font(mono(11, .semibold))
                }
                .foregroundColor(dim)
                Image(systemName: "gearshape.fill").font(.system(size: 11, weight: .semibold)).foregroundColor(dim)
                    .padding(.leading, 12)
            }
            .padding(.horizontal, 22)
            .frame(height: 30)
            HStack(spacing: 12) {
                Group {
                    if let img = m.cardArt {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: "music.note").font(.system(size: 20, weight: .bold))
                            .foregroundColor(Color.black.opacity(0.8))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(amber)
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .modifier(CoverGlow(img: m.cardArt, tint: tint, glow: m.glow, on: artOn))
                VStack(alignment: .leading, spacing: 2) {
                    Text(hasSong ? m.cardTitle : "Your song").font(mono(13, .semibold)).foregroundColor(.white).lineLimit(1)
                    Text(hasSong ? m.cardArtist : "Play something in Spotify or Music").font(mono(11.5)).foregroundColor(dim).lineLimit(1)
                }
                Spacer(minLength: 6)
                Waveform(hex: m.tintHex, live: false).frame(width: 22, height: 16)
            }
            .padding(.horizontal, 26)
            HStack(spacing: 8) {
                Text("1:12").font(mono(10.5)).foregroundColor(dim)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.15)).frame(height: 4)
                        Capsule().fill(tint).frame(width: g.size.width * 0.35, height: 4)
                        Circle().fill(Color.white).frame(width: 10, height: 10).offset(x: g.size.width * 0.35 - 5)
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 12)
                Text("3:34").font(mono(10.5)).foregroundColor(dim)
            }
            .padding(.horizontal, 26)
            HStack(spacing: 10) {           // these buttons really work
                IslandButton(icon: "backward.fill", tint: tint) { m.media("prev") }
                IslandButton(icon: m.np.state == "playing" ? "pause.fill" : "play.fill", big: true, tint: tint) {
                    m.media(m.np.title.isEmpty ? "resume" : "playpause")
                }
                IslandButton(icon: "forward.fill", tint: tint) { m.media("next") }
            }
        }
        .padding(.bottom, 14)
        .frame(width: 400)
        .background(GeometryReader { g in      // the album cover light, same as the real notch
            if artOn, m.glow > 0.01, let img = m.cardArt {
                AlbumLight(img: img, tint: tint, glow: m.glow, centre: CGPoint(x: 8 + 18 + 28, y: 30 + 10 + 28), size: g.size, fadeTo: 0.2)
            }
        })
        .background(IslandFill(preview: true, open: true, notchH: 30, corner: CGFloat(theme.active.corner)))
        .clipShape(IslandShape(bottom: CGFloat(theme.active.corner)))
        .overlay(IslandEdge(open: true, corner: CGFloat(theme.active.corner)))
        .shadow(color: Color.black.opacity(0.55), radius: 22, y: 10)
        .animation(.easeOut(duration: 0.4), value: m.artHex)
    }
}

// The closed notch playing example pop-ups, one after another
struct PopupPreview: View {
    @ObservedObject var m: Model
    @ObservedObject var iconStore = IconStore.shared
    @AppStorage("feat.colourPopups") var colours = true
    @AppStorage("popupStyle") var style = "small"            // Small, Medium or Large
    @AppStorage("popup.corner") var popupCorner = 10.0
    // redraw straight away when a Style option changes
    @AppStorage("popup.mac") var mac = false
    @AppStorage("popup.anim") var anim = false
    @AppStorage("popup.battLevel") var battLevel = false
    @AppStorage("popup.ownFont") var ownFont = false
    @AppStorage("popup.font") var popupFontName = "default"
    @ObservedObject var theme = ThemeStore.shared       // the font follows the theme
    let samples: [(String, String, String)] = [("bolt.fill", "Charging", "82%"), ("capslock.fill", "Caps Lock on", ""),
                                               ("cloud.rain.fill", "Rain in 20 min", ""), ("airpodspro", "AirPods Pro", "L 80%  R 75%"),
                                               ("moon.fill", "Do Not Disturb on", ""), ("battery.25", "Low battery", "18%"),
                                               ("mic.slash.fill", "Mic muted", ""), ("camera.viewfinder", "Screenshot", "on the shelf")]

    func sampleProduct() -> Int {
        let last = UserDefaults.standard.integer(forKey: "icons.lastProduct")
        if AppleArt.movie(last) != nil { return last }
        return [8230, 8231, 8217, 8212].first(where: { AppleArt.movie($0) != nil }) ?? 8217
    }

    // the sample's icon, drawn the same way as a real pop-up's (PopupIcon)
    @ViewBuilder
    func icon(_ s: (String, String, String), size: CGFloat, large: Bool) -> some View {
        let colour = colours ? popupColour(s.0, fallback: mac ? .white : amber) : (mac ? Color.white : amber)
        let sym = popupSymbol(s.0, s.2)
        let product = s.0 == "airpodspro" ? (sampleProduct()) : nil
        if PopupIcons.hasPicture(s.0, product) {
            PopupPicture(symbol: s.0, product: product, size: size + 4)
        } else if mac {
            Image(systemName: sym)
                .font(.system(size: large ? 22 : 14, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundColor(colour)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(Color.white.opacity(large ? 0.1 : 0)))
                .modifier(PopupSymbolFX(value: s.1))
        } else if large {
            Image(systemName: sym).font(.system(size: 17, weight: .bold)).foregroundColor(colour)
                .frame(width: size, height: size).background(Circle().fill(colour.opacity(0.2)))
                .modifier(PopupSymbolFX(value: s.1))
        } else {
            Image(systemName: sym)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(Color.black.opacity(0.85))
                .frame(width: 20, height: 20)
                .background(Circle().fill(colour))
                .modifier(PopupSymbolFX(value: s.1))
        }
    }

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 2.2)) { ctx in
            let i = Int(ctx.date.timeIntervalSince1970 / 2.2) % samples.count
            let s = samples[i]
            ZStack {
                if style == "small" {
                    // beside the camera
                    HStack(spacing: 0) {
                        HStack {
                            Spacer(minLength: 0)
                            icon(s, size: 20, large: false)
                        }
                        .frame(width: 70)
                        .padding(.trailing, 6)
                        Color.clear.frame(width: 160)            // where the camera is
                        HStack(spacing: 8) {
                            Text(s.1).font(pfont(13, .semibold)).foregroundColor(.white).lineLimit(1)
                            if !s.2.isEmpty { Text(s.2).font(pfont(12)).foregroundColor(popupDetailColour()).lineLimit(1) }
                            Spacer(minLength: 0)
                        }
                        .frame(width: 210)
                        .padding(.leading, 6)
                    }
                    .frame(height: 32)
                    .padding(.horizontal, 8)
                    .background(IslandShape(bottom: CGFloat(popupCorner)).fill(Color.black))
                    .id(anim ? 0 : i)          // with animated icons it stays the same pop-up, so the icon can bounce and morph
                    .transition(.opacity)
                } else {
                    // Medium and Large drop down below the camera
                    let large = style == "large"
                    VStack(spacing: 0) {
                        Color.clear.frame(height: 32)           // the camera
                        Group {
                            if large {
                                HStack(spacing: 12) {
                                    icon(s, size: 40, large: true)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(s.1).font(pfont(15, .semibold)).foregroundColor(.white).lineLimit(1)
                                        if !s.2.isEmpty {
                                            Text(s.2).font(pfont(12.5, mac ? .regular : .medium)).foregroundColor(popupDetailColour()).lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 8)
                                    if let pct = firstPercent(s.2) {
                                        let colour = colours ? popupColour(s.0, fallback: mac ? .white : amber) : (mac ? Color.white : amber)
                                        ZStack {
                                            Circle().stroke(Color.white.opacity(0.15), lineWidth: 3)
                                            Circle().trim(from: 0, to: CGFloat(pct) / 100).stroke(colour, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                                .rotationEffect(.degrees(-90))
                                        }
                                        .frame(width: 26, height: 26)
                                    }
                                }
                                .padding(.horizontal, 18)
                            } else {
                                HStack(spacing: 8) {
                                    icon(s, size: 22, large: false)
                                    Text(s.1).font(pfont(13, .semibold)).foregroundColor(.white).lineLimit(1)
                                    if !s.2.isEmpty { Text(s.2).font(pfont(12)).foregroundColor(popupDetailColour()).lineLimit(1) }
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                        .frame(height: large ? 56 : 30)
                        .padding(.bottom, large ? 6 : 4)
                    }
                    .frame(width: large ? 330 : 260)
                    .background(IslandShape(bottom: CGFloat(popupCorner)).fill(Color.black))
                    .id(anim ? 0 : i)
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.35), value: i)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: style)
        }
    }
}

// ---- General ----
struct GeneralPage: View {
    @ObservedObject var m: Model
    @ObservedObject var f = SettingsForm.shared
    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Circle().fill(m.islandOn ? Color.green : Color.secondary).frame(width: 8, height: 8)
                                Text(m.islandOn ? "MyNotch is on" : "MyNotch is hidden").font(.headline)
                            }
                            Text(m.islandOn ? "Point at the notch to open it. The cog in its corner opens these settings."
                                            : "Turn it on to bring the notch back.")
                                .font(.callout).foregroundStyle(.secondary)
                            Text("Version \(appVersion)").font(.caption).foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(get: { m.islandOn }, set: { m.setIsland($0) }))
                            .toggleStyle(.switch).controlSize(.large).labelsHidden()
                    }
                    .padding(.vertical, 6)
                }
                Section {
                    Toggle(isOn: $f.login) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Open at login")
                            Text("MyNotch starts by itself when you log in.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .onChange(of: f.login) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            f.loginError = ""
                        } catch { f.loginError = error.localizedDescription }
                    }
                    if !f.loginError.isEmpty { Text(f.loginError).font(.caption).foregroundColor(.red) }
                }
                Section {
                    PermissionRow(title: "\(accessName)", detail: "Volume keys in the notch", symbol: "accessibility", colour: .blue,
                                  pane: "Privacy_Accessibility", granted: { AXIsProcessTrusted() })
                    PermissionRow(title: "Full Disk Access", detail: "Focus / Do Not Disturb icon", symbol: "lock.shield.fill", colour: .gray,
                                  pane: "Privacy_AllFiles", granted: { currentFocus() != nil })
                    PermissionRow(title: "Automation", detail: "Controlling Spotify and Music", symbol: "gearshape.2.fill", colour: .purple,
                                  pane: "Privacy_Automation", granted: { nil })
                    PermissionRow(title: "Calendars and Reminders", detail: "The Today tab", symbol: "calendar", colour: .red,
                                  pane: "Privacy_Calendars", granted: { Agenda.shared.calOK })
                    PermissionRow(title: "Screen & System Audio Recording", detail: "Live waveform (experimental)", symbol: "waveform", colour: .pink,
                                  pane: "Privacy_ScreenCapture", granted: { CGPreflightScreenCaptureAccess() })
                    PermissionRow(title: "Camera", detail: "Mirror in the Tools tab", symbol: "camera.fill", colour: .green,
                                  pane: "Privacy_Camera", granted: { AVCaptureDevice.authorizationStatus(for: .video) == .authorized })
                } header: {
                    SectionTitle("Permissions")
                } footer: {
                    Text("Each one is only for the feature next to it. Everything else works without them.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                UpdateSection()
            }
            .formStyle(.grouped)
        }
    }
}

struct PermissionRow: View {
    let title: String
    let detail: String
    let symbol: String
    let colour: Color
    let pane: String
    let granted: () -> Bool?
    var body: some View {
        TimelineView(.periodic(from: Date(), by: 2)) { _ in      // re-checks while the window is open
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(colour.gradient))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                if let g = granted() {
                    Label(g ? "Allowed" : "Not yet", systemImage: g ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.caption)
                        .foregroundColor(g ? .green : .orange)
                }
                Button("Open") { openPrivacyPane(pane) }
            }
        }
    }
}

// ---- Features ----
struct FeaturesPage: View {
    @ObservedObject var m: Model
    @ObservedObject var f = SettingsForm.shared
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Show", selection: $f.featureFilter) {
                    Text("All").tag(0)
                    Text("On").tag(1)
                    Text("Off").tag(2)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 210)
                Spacer()
                Text("Click a switch to turn something on or off.").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    FeatureGroup("Pop-ups and icons", footer: "Pop-ups sit in the thin strip beside the camera, so they never cover your work.") {
                        FeatureCard("caps", "Caps Lock", "A pop-up when Caps Lock turns on or off.", "capslock.fill", .gray,
                                    ["Press Caps Lock to see it."])
                        FeatureCard("battery", "Charging and low battery", "When you plug in, unplug, or drop to 20%.", "bolt.fill", .green,
                                    ["Plug in your charger to see it."])
                        FeatureCard("downloads", "Downloads", "Progress beside the notch, and a pop-up when it's done.", "arrow.down.circle.fill", .blue,
                                    ["Download something in Safari, Chrome, Firefox or Arc."])
                        FeatureCard("micCam", "Mic and camera in use", "Orange mic and green camera icons while an app uses them.", "mic.fill", .orange,
                                    ["Join a call or open Photo Booth to see them."])
                        FeatureCard("focus", "Focus / Do Not Disturb", "Shows which Focus is on.", "moon.fill", .indigo,
                                    ["Needs Full Disk Access (General > Permissions).",
                                     "Or, without it: in Shortcuts, add automations \u{201C}When a Focus turns on\u{201D} > Open URL mynotch://focuson/Study, and \u{201C}turns off\u{201D} > mynotch://focusoff."])
                        FeatureCard("rain", "Rain warnings", "\"Rain in 20 min\" for your town.", "cloud.rain.fill", .cyan,
                                    ["Set your town in Music & Rain."])
                        FeatureCard("brightnessHUD", "Brightness and keyboard light", "The brightness keys show a bar in the notch instead of the macOS pop-up.",
                                    "sun.max.fill", .yellow, ["Press the brightness keys. Option-Shift for small steps."])
                        FeatureCard("btPopups", "Bluetooth devices", "A pop-up when a mouse, keyboard or controller connects or disconnects.",
                                    "dot.radiowaves.left.and.right", .blue, ["Turn a Bluetooth device on or off."])
                        FeatureCard("airpods", "AirPods battery", "Left, right and case battery when they connect.", "airpodspro", .gray,
                                    ["Connect your AirPods or headphones."])
                    } preview: {
                        PreviewDesk(height: 76) { PopupPreview(m: m) }.padding(.horizontal, -20)
                    }
                    FeatureGroup("Notch tabs", footer: "Arrange them, and pick which side of the camera they sit, in Notch Layout.") {
                        BoundFeatureCard(title: "Today", detail: "Your next events and today's reminders. Shows this month when nothing's coming up.",
                                         symbol: "calendar", colour: .red, steps: ["Needs Calendars and Reminders (General > Permissions)."], on: tabShown("today"))
                        BoundFeatureCard(title: "Notes", detail: "A to-do list that syncs with your Reminders, and a scratchpad.",
                                         symbol: "checklist", colour: .orange, steps: ["Pick the Reminders list from the menu at the top of the tab."], on: tabShown("notes"))
                        BoundFeatureCard(title: "Tools", detail: "Timers, quick switches, Quick Launch and battery glance.",
                                         symbol: "square.grid.2x2.fill", colour: .blue, steps: ["Choose what's in it in Notch Layout and Tools Tab."], on: tabShown("tools"))
                        BoundFeatureCard(title: "Shelf", detail: "Park files on the notch, AirDrop them, and see your clipboard history.",
                                         symbol: "tray.full.fill", colour: .teal, on: tabShown("shelf"))
                    }
                    FeatureGroup("Music") {
                        FeatureCard(setting: "layout.music.shuffle", "Shuffle and repeat", "Buttons either side of play. Click repeat twice in Music for one song.",
                                    "shuffle", .pink)
                        FeatureCard(setting: "layout.music.sound", "Sound panel", "Mac, Spotify and Music volume, and which speakers or headphones to use.",
                                    "hifispeaker.2.fill", .indigo, ["Click the speaker button on the right of the music controls."])
                        FeatureCard("artColours", "Album colours and light", "The controls take the cover's colour, and the cover lights up the notch.",
                                    "paintpalette.fill", .purple, ["Change how bright the light is in Appearance."])
                        FeatureCard("songPopup", "Song change pop-up", "Album art and the song name beside the camera.", "music.note", .pink,
                                    ["Skip a song in Spotify or Music."])
                        FeatureCard("lyrics", "Lyrics", "The current line of the song under its name, from LRCLIB (free). Not every song has them.",
                                    "quote.bubble.fill", .pink, ["Sends the song name and artist to lrclib.net to look them up."])
                    }
                    FeatureGroup("Tools tab", footer: "The Focus button runs a Shortcut called \u{201C}Toggle Do Not Disturb\u{201D}. Make it in the Shortcuts app with the Set Focus action. Mirror and Battery glance need the Camera and Bluetooth permissions.") {
                        FeatureCard(setting: "layout.tools.timer", "Timers", "25, 50 and 90 minutes, your own named timers, or any length with +.",
                                    "timer", .orange, ["Set up your timer buttons in Tools Tab."])
                        FeatureCard(setting: "layout.tools.launch", "Quick Launch", "Your favourite apps, websites and Shortcuts, one click away.",
                                    "square.grid.3x3.fill", .orange, ["Add them in Tools Tab."])
                        BoundFeatureCard(title: "Colour picker", detail: "Click anywhere on screen to copy its colour code.",
                                         symbol: "eyedropper", colour: .pink, on: toolShown("colour"))
                        BoundFeatureCard(title: "Mirror", detail: "A quick look at your camera before a call.",
                                         symbol: "camera.fill", colour: .green, steps: ["Needs Camera (General > Permissions)."], on: toolShown("mirror"))
                        BoundFeatureCard(title: "Focus, Bluetooth, Awake and Dark", detail: "Quick switches, like Control Centre.",
                                         symbol: "switch.2", colour: .blue, on: Binding(
                                            get: { ["focus", "bluetooth", "awake", "dark"].contains { toolShown($0).wrappedValue } },
                                            set: { v in for id in ["focus", "bluetooth", "awake", "dark"] { toolShown(id).wrappedValue = v } }))
                        FeatureCard("battGlance", "Battery glance", "Your Mac, AirPods, mouse and keyboard batteries in the Tools tab.", "battery.75", .green,
                                    ["Open the notch and click Tools."])
                    }
                    FeatureGroup("Fun", footer: "Themes, animation styles, sound packs and the lock screen each have their own page in the sidebar.") {
                        BoundFeatureCard(title: "Sound effects", detail: "Little sounds when the notch opens, pop-ups appear and timers end.",
                                         symbol: "speaker.wave.2.fill", colour: .orange, steps: ["Pick a pack and which moments make a sound in Animations & Sounds."],
                                         on: Binding(get: { (UserDefaults.standard.string(forKey: "sound.pack") ?? "off") != "off" },
                                                     set: { v in UserDefaults.standard.set(v ? "subtle" : "off", forKey: "sound.pack") }))
                        FeatureCard(setting: "pet.on", defaultOn: false, "Notch pet", "A little creature beside the camera that blinks, watches your pointer and dances to music.",
                                    "pawprint.fill", .yellow, ["Pick a blob, cat, ghost or robot in Toys."])
                        FeatureCard(setting: "confetti.timer", "Confetti", "Bursts out of the notch when a timer ends.", "party.popper.fill", .pink,
                                    ["More moments to celebrate in Toys."])
                        BoundFeatureCard(title: "Bubble Pop", detail: "A 30-second game in the Tools tab.", symbol: "gamecontroller.fill", colour: .purple,
                                         on: toolShown("game"))
                        FeatureCard(setting: "closedWaveAnim", defaultOn: false, "Bouncing waveform", "The bars beside the camera move while music plays.",
                                    "waveform", .pink, ["Pick Animated or Follows the music in Appearance."])
                    }
                    FeatureGroup("Volume") {
                        BoundFeatureCard(title: "Volume for each app", detail: "Turn any app playing sound up or down (up to 150%) in the Sound panel.",
                                         symbol: "slider.horizontal.3", colour: .orange,
                                         steps: ["Open the notch's Music tab and click the speaker button.", "Needs macOS 14.2 and System Audio Recording (asked the first time)."],
                                         on: .constant(true))
                        FeatureCard("volumeKeys", "Volume in the notch", "The volume keys show a bar in the notch instead of the macOS pop-up.",
                                    "speaker.wave.2.fill", .blue, ["Needs \(accessName) (General > Permissions).", "Option-Shift + volume keys for small steps."])
                    }
                    FeatureGroup("Shelf and clipboard") {
                        FeatureCard("screenshots", "Screenshots to the shelf", "New screenshots land on the shelf by themselves.", "camera.viewfinder", .teal,
                                    ["Press Cmd-Shift-4 and take a screenshot."])
                        FeatureCard("clipboard", "Clipboard history", "Your last 8 copies under the shelf, sorted into links, colours and pictures. Right-click to pin.", "doc.on.clipboard.fill", .orange,
                                    ["Open the notch and click Shelf.", "Password-manager copies are never kept."])
                    }
                    FeatureGroup("Extras", footer: "Set these up in Settings > Extras.") {
                        FeatureCard("lowBattery", "Low battery warnings", "A pop-up at 20%, 10% and 5%.", "battery.25percent", .red)
                        FeatureCard(setting: "saver.auto", "Battery saver", "Pauses live audio capture, pet and confetti in Low Power Mode or below 20%.", "leaf.fill", .green)
                        FeatureCard(setting: "watch.on", defaultOn: false, "Watch a folder", "New files in Downloads (or a folder you pick) land on the shelf.", "folder.fill", .blue)
                        BoundFeatureCard(title: "Stats tab", detail: "Processor, memory, disk and battery at a glance.", symbol: "gauge.with.dots.needle.50percent", colour: .purple, on: tabShown("stats"))
                        BoundFeatureCard(title: "Pomodoro", detail: "Focus and break timers that run one after another.", symbol: "leaf.fill", colour: .red, on: toolShown("pomodoro"))
                        BoundFeatureCard(title: "Copy text from the screen", detail: "Drag a box over any text, even in a picture, and it's copied.", symbol: "text.viewfinder", colour: .teal, on: toolShown("text"))
                        BoundFeatureCard(title: "Calculator", detail: "Type a sum in the notch. Enter copies the answer.", symbol: "plus.forwardslash.minus", colour: .orange, on: toolShown("calc"))
                        BoundFeatureCard(title: "Emoji", detail: "Pick one and it's typed into the app you're using.", symbol: "face.smiling.inverse", colour: .yellow, on: toolShown("emoji"))
                        BoundFeatureCard(title: "Teleprompter", detail: "Your script scrolls just under the camera.", symbol: "text.alignleft", colour: .mint, on: toolShown("prompter"))
                        BoundFeatureCard(title: "Mini player", detail: "A small floating music player you can drag anywhere.", symbol: "pip.fill", colour: .pink, on: toolShown("mini"))
                    }
                    FeatureGroup("Experimental", footer: "These start switched off. They use parts of macOS that Apple doesn't officially offer, so they might not work on every Mac.") {
                        FeatureCard("liveWave", "Waveform follows the music", "The bars move with the real sound instead of a set bounce. Also in Appearance.",
                                    "waveform", .pink, ["Needs Screen & System Audio Recording (General > Permissions).",
                                                        "Only listens while music is playing. Nothing is recorded or saved."])
                        FeatureCard("lockScreen", "Lock screen widgets", "Now Playing, clock, weather, calendar, your own text and photos on the lock screen.",
                                    "lock.fill", .indigo, ["Choose and arrange them in Settings > Lock Screen.", "Lock your Mac (Ctrl-Cmd-Q) to see them."])
                    }
                    FeatureGroup("Screens", footer: "Switching something off just hides it. Switch it back on any time.") {
                        FeatureCard("externalNotch", "Notch on other screens", "If the screen with the menu bar has no notch, MyNotch draws its own.",
                                    "display", .blue, ["Make your external monitor the main display to see it there."])
                        FeatureCard("hideFullscreen", "Hide in full screen", "Videos and games get the whole screen.", "arrow.up.left.and.arrow.down.right", .red,
                                    ["The normal macOS volume pop-up shows while it's hidden."])
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
            }
        }
    }
}

struct FeatureGroup<Content: View, Preview: View>: View {
    let title: String
    let footer: String
    let content: () -> Content
    let preview: () -> Preview
    init(_ title: String, footer: String = "", @ViewBuilder content: @escaping () -> Content,
         @ViewBuilder preview: @escaping () -> Preview) {
        self.title = title
        self.footer = footer
        self.content = content
        self.preview = preview
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).foregroundStyle(.secondary)
            preview()
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 10, alignment: .top)], alignment: .leading, spacing: 10) {
                content()
            }
            if !footer.isEmpty { Text(footer).font(.caption).foregroundStyle(.secondary) }
        }
    }
}
extension FeatureGroup where Preview == EmptyView {
    init(_ title: String, footer: String = "", @ViewBuilder content: @escaping () -> Content) {
        self.init(title, footer: footer, content: content, preview: { EmptyView() })
    }
}

// One feature: coloured icon, name, one line about it, and its switch.
// While it's on, the card takes on the feature's colour and shows a short how-to.
// A feature card switched by its own setting (feat.<key>), or any setting you name
struct FeatureCard: View {
    let title: String
    let detail: String
    let symbol: String
    let colour: Color
    let steps: [String]
    @AppStorage var on: Bool
    init(_ key: String, _ title: String, _ detail: String, _ symbol: String, _ colour: Color, _ steps: [String] = []) {
        self.title = title; self.detail = detail; self.symbol = symbol; self.colour = colour; self.steps = steps
        _on = AppStorage(wrappedValue: !offToStart.contains(key), "feat." + key)
    }
    init(setting: String, defaultOn: Bool = true, _ title: String, _ detail: String, _ symbol: String, _ colour: Color, _ steps: [String] = []) {
        self.title = title; self.detail = detail; self.symbol = symbol; self.colour = colour; self.steps = steps
        _on = AppStorage(wrappedValue: defaultOn, setting)
    }
    var body: some View {
        FeatureCardBody(title: title, detail: detail, symbol: symbol, colour: colour, steps: steps, on: $on)
    }
}

// A feature card for something that isn't a simple setting (a tab, a Tools button, sounds)
struct BoundFeatureCard: View {
    let title: String
    let detail: String
    let symbol: String
    let colour: Color
    var steps: [String] = []
    let on: Binding<Bool>
    var body: some View {
        FeatureCardBody(title: title, detail: detail, symbol: symbol, colour: colour, steps: steps, on: on)
    }
}

struct FeatureCardBody: View {
    let title: String
    let detail: String
    let symbol: String
    let colour: Color
    let steps: [String]
    @Binding var on: Bool
    @ObservedObject var f = SettingsForm.shared
    @ObservedObject var layout = LayoutStore.shared      // redraws when tabs, Tools buttons or sounds change elsewhere
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        if f.featureFilter == 0 || (f.featureFilter == 1) == on {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(colour.gradient))
                        .shadow(color: .black.opacity(0.15), radius: 0.5, y: 0.5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.callout.weight(.semibold))
                        Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Toggle(title, isOn: $on.animation(.easeInOut(duration: 0.2)))
                        .toggleStyle(.switch).controlSize(.small).labelsHidden()
                }
                if on && !steps.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(steps, id: \.self) { step in
                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                Image(systemName: "arrow.turn.down.right").font(.system(size: 8, weight: .semibold))
                                Text(step).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 42)
                    .transition(.opacity)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(shape.fill(on ? colour.opacity(0.10) : Color.primary.opacity(0.035)))
            .overlay(shape.strokeBorder(on ? colour.opacity(0.35) : Color.primary.opacity(0.08), lineWidth: 1))
        }
    }
}

// switches for tabs and Tools buttons (they live in Notch Layout)
func tabShown(_ id: String) -> Binding<Bool> {
    let l = LayoutStore.shared
    return Binding(get: { l.tabs.first { $0.id == id }?.shown ?? true },
                   set: { v in
                       if !v && l.visible.count <= 1 { return }          // keep at least one tab
                       if let i = l.tabs.firstIndex(where: { $0.id == id }) { l.tabs[i].shown = v }
                   })
}
func toolShown(_ id: String) -> Binding<Bool> {
    let l = LayoutStore.shared
    return Binding(get: { l.tools.first { $0.id == id }?.shown ?? true },
                   set: { v in if let i = l.tools.firstIndex(where: { $0.id == id }) { l.tools[i].shown = v } })
}

struct FeatureToggle: View {
    let title: String
    let detail: String
    @AppStorage var on: Bool
    init(_ key: String, _ title: String, _ detail: String = "") {
        self.title = title
        self.detail = detail
        _on = AppStorage(wrappedValue: true, "feat." + key)
    }
    var body: some View {
        Toggle(isOn: $on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundColor(.secondary) }
            }
        }
    }
}

// ---- Appearance ----
struct AppearancePage: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    PreviewDesk(height: 236) { OpenNotchPreview(m: m) }
                }
                Section {
                    GlassBottomToggle()
                }
                Section(header: SectionTitle("Accent colour")) {
                    HStack(spacing: 6) {
                        ForEach(accentColours) { c in
                            Button(action: { m.setAccent(c.hex) }) {
                                VStack(spacing: 5) {
                                    Circle().fill(hexColor(c.hex).gradient)
                                        .frame(width: 26, height: 26)
                                        .overlay(Circle().strokeBorder(Color.black.opacity(0.15), lineWidth: 1))
                                        .overlay(Circle().stroke(Color.primary, lineWidth: m.accent == c.hex ? 2 : 0).padding(-4))
                                    Text(c.name).font(.caption2)
                                        .foregroundStyle(m.accent == c.hex ? Color.primary : Color.secondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                    NotchColourPicker(title: "Any colour you like", id: "appearance.accent",
                                      hex: Binding(get: { m.accent }, set: { v in m.setAccent(v) }))
                }
                Section {
                    FeatureToggle("artColours", "Colours from the album art", "The slider, waveform, buttons and light take the cover's colour")
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Album cover light")
                        HStack(spacing: 10) {
                            Image(systemName: "sun.min").foregroundColor(.secondary)
                            Slider(value: Binding(get: { m.glow }, set: { m.glow = $0 }), in: 0...2)
                            Image(systemName: "sun.max.fill").foregroundColor(.secondary)
                            Text(m.glow < 0.01 ? "Off" : "\(Int((m.glow * 100).rounded()))%")
                                .font(.system(.body, design: .monospaced)).foregroundColor(.secondary)
                                .frame(width: 48, alignment: .trailing)
                            Button(action: { m.glow = 1 }) { Image(systemName: "arrow.counterclockwise") }
                                .buttonStyle(.borderless).help("Back to 100%")
                                .opacity(abs(m.glow - 1) > 0.01 ? 1 : 0)
                        }
                    }
                    FeatureToggle("colourPopups", "Coloured pop-up icons", "Green for charging, red for low battery and mic muted, blue for Focus")
                    Picker(selection: Binding(get: { feature("liveWave") },
                                              set: { UserDefaults.standard.set($0, forKey: "feat.liveWave"); m.objectWillChange.send() })) {
                        Text("Animated").tag(false)
                        Text("Follows the music").tag(true)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Waveform")
                            Text(feature("liveWave")
                                 ? "Moves with the real sound. Needs Screen & System Audio Recording; nothing is recorded. While it listens, macOS shows a purple sharing icon in the menu bar."
                                 : "A gentle bounce while music plays. No permission needed.")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                    Toggle(isOn: Binding(get: { UserDefaults.standard.object(forKey: "openWaveStatic") as? Bool ?? true },
                                         set: { UserDefaults.standard.set($0, forKey: "openWaveStatic"); m.objectWillChange.send() })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Keep the waveform static in the open notch")
                            Text("Uses no animation timer while the notch is open. The closed-notch waveform keeps its own setting.")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                    Toggle(isOn: Binding(get: { UserDefaults.standard.bool(forKey: "closedWaveAnim") },
                                         set: { UserDefaults.standard.set($0, forKey: "closedWaveAnim"); m.objectWillChange.send() })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Animate the waveform on the closed notch")
                            Text("The bars beside the camera move too (in the style above). Uses a tiny bit more battery.")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                    Toggle("Show time left instead of song length", isOn: Binding(
                        get: { UserDefaults.standard.bool(forKey: "showRemaining") },
                        set: { UserDefaults.standard.set($0, forKey: "showRemaining"); m.objectWillChange.send() }))
                } header: {
                    SectionTitle("Colours")
                } footer: {
                    Text("Play a song to see your real album art in the preview. The buttons in the preview work too.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    SizeSlider(title: "Open notch width", key: "open", range: 120...220, def: 150, low: "Narrow", high: "Wide")
                    Picker(selection: Binding(get: { UserDefaults.standard.string(forKey: "popupStyle") ?? "small" },
                                              set: { UserDefaults.standard.set($0, forKey: "popupStyle"); m.objectWillChange.send() })) {
                        Text("Small: beside the camera").tag("small")
                        Text("Medium: just below the notch").tag("medium")
                        Text("Large: drops down with details").tag("large")
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Pop-up size")
                            Text("Click Show Example to try it.").font(.caption).foregroundColor(.secondary)
                        }
                    }
                    HStack {
                        Spacer()
                        Button("Show Example") {
                            let examples = [("airpodspro", "AirPods Pro", "L 80%  R 78%  Case 100%"), ("bolt.fill", "Charging", "82%"),
                                            ("dot.radiowaves.left.and.right", "Magic Mouse", "Connected"), ("capslock.fill", "Caps Lock on", "")]
                            let e = examples[Int(Date().timeIntervalSince1970) % examples.count]
                            m.toast(e.0, e.1, e.2)
                        }
                    }
                    SizeSlider(title: "Drawn notch width (screens without a notch)", key: "fake", range: 140...260, def: 180, low: "Narrow", high: "Wide")
                } header: {
                    SectionTitle("Size")
                } footer: {
                    Text("Open the notch or wait for a pop-up to see the change.").font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
    }
}

// ---- Music & Rain ----
struct MusicPage: View {
    @ObservedObject var f = SettingsForm.shared
    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    HStack {
                        StatusDot(on: !Rain.town.isEmpty)
                        TextField("Town", text: $f.town, prompt: Text("Town or city")).labelsHidden()
                        Button("Set") {
                            Rain.setTown(f.town) { found in
                                f.townNote = found.map { "Rain warnings set for \($0)." } ?? "Couldn't find that town."
                                if found != nil { model.refreshRain() }
                            }
                        }
                        .disabled(f.town.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if !f.townNote.isEmpty { Text(f.townNote).font(.caption).foregroundColor(.secondary) }
                } header: {
                    SectionTitle("Rain warnings")
                } footer: {
                    Text("Uses Open-Meteo's free forecast. Nothing is sent until you set a town.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    StepRow(number: 1, text: "Create an app at developer.spotify.com/dashboard")
                    StepRow(number: 2, text: "Add this Redirect URI to it:")
                    HStack {
                        Text(Spotify.redirect).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        Spacer()
                        Button("Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(Spotify.redirect, forType: .string)
                        }
                    }
                    .padding(.leading, 30)
                    StepRow(number: 3, text: "Paste the app's Client ID here and press Connect")
                    HStack {
                        StatusDot(on: Spotify.connected)
                        TextField("Client ID", text: $f.clientID, prompt: Text("Client ID")).labelsHidden()
                        Button(f.waiting ? "Waiting…" : "Connect") {
                            f.waiting = true
                            f.spotifyNote = "Finish signing in in your browser."
                            Spotify.signIn(clientID: f.clientID.trimmingCharacters(in: .whitespacesAndNewlines)) { ok in
                                f.waiting = false
                                f.spotifyNote = ok ? "Connected." : "That didn't work. Check the Client ID and Redirect URI."
                            }
                        }
                        .disabled(f.waiting || f.clientID.trimmingCharacters(in: .whitespaces).count < 20)
                    }
                    if !f.spotifyNote.isEmpty { Text(f.spotifyNote).font(.caption).foregroundColor(.secondary) }
                } header: {
                    SectionTitle("Spotify \"Up next\" (optional)")
                } footer: {
                    Text("Hover the skip button in the notch to see the next song, and use the heart to like songs and the playlist button to add them to a playlist. If either asks you to reconnect, press Connect again. Your sign-in stays on this Mac.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
    }
}

struct StatusDot: View {
    let on: Bool
    var body: some View {
        Circle().fill(on ? Color.green : Color.secondary.opacity(0.5)).frame(width: 8, height: 8)
            .help(on ? "Set up" : "Not set up yet")
    }
}

struct StepRow: View {
    let number: Int
    let text: String
    var body: some View {
        HStack(spacing: 10) {
            Text("\(number)").font(.caption.weight(.bold)).foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.green.gradient))
            Text(text)
        }
    }
}

// ---- About ----
struct AboutPage: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // the app, big
                VStack(spacing: 8) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 104, height: 104)
                        .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
                    Text("MyNotch").font(.system(size: 30, weight: .bold))
                    Text("Your notch, made useful and a lot more fun.").foregroundStyle(.secondary)
                    Text("Version \(appVersion)  ·  Made by J04FT").font(.caption).foregroundStyle(.tertiary)
                    HStack(spacing: 10) {
                        Link(destination: URL(string: "https://github.com/J04FT/MyNotch")!) {
                            Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                        }
                        .buttonStyle(.bordered)
                        Link(destination: URL(string: discordURL)!) {
                            Label("Discord", systemImage: "bubble.left.and.bubble.right.fill")
                        }
                        .buttonStyle(.bordered)
                        .help("Join the MyApps Discord for help, ideas and to show your setup")
                        Link(destination: URL(string: "https://ko-fi.com/j04ft")!) {
                            Label("Support", systemImage: "heart.fill")
                        }
                        .buttonStyle(.bordered)
                        Button(action: reportBug) { Label("Report a Bug", systemImage: "ladybug.fill") }
                            .buttonStyle(.bordered)
                            .help("Opens a GitHub issue with your MyNotch and macOS versions filled in")
                    }
                    .padding(.top, 4)
                    HStack(spacing: 10) {
                        Button(action: { WelcomeWindow.shared.open() }) { Label("Welcome Tour", systemImage: "hand.wave.fill") }
                            .buttonStyle(.bordered)
                        Button(action: { GuideWindow.shared.open() }) { Label("Detailed Guide", systemImage: "book.closed.fill") }
                            .buttonStyle(.bordered)
                    }
                }
                .padding(.top, 18)
                // everything it does, in two columns
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), spacing: 12, alignment: .top)], spacing: 12) {
                    AboutCard(symbol: "music.note", colour: .pink, title: "Music",
                              detail: "Spotify and Apple Music with album art, lyrics, Up next, like and add-to-playlist buttons, a volume for every app and a mini player.")
                    AboutCard(symbol: "calendar", colour: .orange, title: "Today & Weather",
                              detail: "Your events and reminders as cards, the month, and the weather for the next hours and days.")
                    AboutCard(symbol: "square.grid.2x2.fill", colour: .blue, title: "Tools",
                              detail: "Timers, Pomodoro, a calculator, emoji, translate, a teleprompter, Copy Text and a game.")
                    AboutCard(symbol: "tray.full.fill", colour: .teal, title: "Shelf & Clipboard",
                              detail: "Park files, zip and shrink them, catch screenshots and downloads, and keep your last copies.")
                    AboutCard(symbol: "bell.badge.fill", colour: .red, title: "Pop-ups",
                              detail: "Volume, brightness, battery, downloads, calls, Focus, AirPods and rain, in three sizes, MyNotch or Mac style.")
                    AboutCard(symbol: "command", colour: .gray, title: "Shortcuts",
                              detail: "Mute your mic, like a song, add it to a playlist, open the clipboard, act on selected text, and the Action Ring.")
                    AboutCard(symbol: "menubar.rectangle", colour: .brown, title: "Menu bar",
                              detail: "Hide the icons you don't need, and reach the ones stuck behind the notch.")
                    AboutCard(symbol: "gauge.with.dots.needle.67percent", colour: .green, title: "Stats",
                              detail: "Processor, memory, disk, network speed and temperature, with Low Power Mode one click away.")
                    AboutCard(symbol: "drop.fill", colour: .cyan, title: "Glass & themes",
                              detail: "Liquid Glass, ten themes or your own, animations, sounds, a notch pet and confetti.")
                    AboutCard(symbol: "lock.fill", colour: .indigo, title: "Lock screen",
                              detail: "Now Playing, lyrics, the clock, weather, your day as a timeline and more, picked from a gallery.")
                }
                .frame(maxWidth: 620)
                Text("Built with SwiftUI. Tells you when a new version is out (General > Updates).").font(.caption).foregroundStyle(.tertiary)
                    .padding(.bottom, 16)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
        }
    }
}

struct AboutCard: View {
    let symbol: String
    let colour: Color
    let title: String
    let detail: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(colour.gradient))
            Text(title).font(.headline)
            Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}

struct AboutRow: View {
    let symbol: String
    let colour: Color
    let title: String
    let detail: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(colour.gradient))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SizeSlider: View {
    let title: String
    let key: String
    let range: ClosedRange<Double>
    let def: Double
    let low: String
    let high: String
    @AppStorage var value: Double
    init(title: String, key: String, range: ClosedRange<Double>, def: Double, low: String, high: String) {
        self.title = title; self.key = key; self.range = range; self.def = def; self.low = low; self.high = high
        _value = AppStorage(wrappedValue: def, "size." + key)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Button(action: { value = def }) { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.borderless).help("Back to normal")
                    .opacity(abs(value - def) > 0.001 ? 1 : 0)
            }
            HStack(spacing: 10) {
                Text(low).font(.caption).foregroundStyle(.secondary).frame(width: 48, alignment: .leading)
                Slider(value: $value, in: range)
                Text(high).font(.caption).foregroundStyle(.secondary).frame(width: 48, alignment: .trailing)
            }
        }
    }
}

// The MyApps Discord (help, ideas, show your setup)
let discordURL = "https://discord.gg/DHzJ6eA7z5"

// Opens a new GitHub issue with the app and Mac details already filled in
func reportBug() {
    var size = 0
    sysctlbyname("hw.model", nil, &size, nil, 0)
    var buf = [CChar](repeating: 0, count: max(size, 1))
    sysctlbyname("hw.model", &buf, &size, nil, 0)
    let mac = String(cString: buf)
    let body = """
    **What happened?**


    **What did you expect?**


    **Steps to make it happen again**
    1.

    ---
    MyNotch \(appVersion) · \(ProcessInfo.processInfo.operatingSystemVersionString) · \(mac)
    """
    var c = URLComponents(string: "https://github.com/J04FT/MyNotch/issues/new")!
    c.queryItems = [URLQueryItem(name: "labels", value: "bug"), URLQueryItem(name: "body", value: body)]
    if let u = c.url { NSWorkspace.shared.open(u) }
}
