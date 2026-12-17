import SwiftUI
import AppKit
import AVFoundation
import ServiceManagement

// ======================= the welcome tour (first launch, or MyNotch menu > Welcome Tour…) =======================
final class WelcomeWindow: NSObject, NSWindowDelegate {
    static let shared = WelcomeWindow()
    var win: NSWindow? = nil

    static func showIfFirstTime() {
        if !UserDefaults.standard.bool(forKey: "welcome.done") {
            // "Open MyNotch when I log in" starts switched on, so a quick click through the tour doesn't leave
            // MyNotch gone after a restart. Only done once: if you turn it off, it stays off.
            if !UserDefaults.standard.bool(forKey: "login.autoOn") {
                UserDefaults.standard.set(true, forKey: "login.autoOn")
                if SMAppService.mainApp.status != .enabled { try? SMAppService.mainApp.register() }
                WelcomeStore.shared.login = SMAppService.mainApp.status == .enabled
                SettingsForm.shared.login = SMAppService.mainApp.status == .enabled
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { shared.open() }
        }
    }
    func open() {
        if win == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: WelcomeView()))
            w.title = "Welcome to MyNotch"
            w.styleMask = [.titled, .closable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.setContentSize(NSSize(width: 660, height: 680))
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            win = w
        }
        WelcomeStore.shared.page = 0
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        win?.makeKeyAndOrderFront(nil)
    }
    func close() { win?.close() }
    func windowWillClose(_ notification: Notification) {
        UserDefaults.standard.set(true, forKey: "welcome.done")
        DispatchQueue.main.async { updateMyNotchWindowActivationPolicy() }
    }

    func windowDidMiniaturize(_ notification: Notification) {
        updateMyNotchWindowActivationPolicy()
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        updateMyNotchWindowActivationPolicy()
    }
}

final class WelcomeStore: ObservableObject {
    static let shared = WelcomeStore()
    @Published var page = 0
    @Published var login = SMAppService.mainApp.status == .enabled
    let pages = 5
}

final class GuideWindow: NSObject, NSWindowDelegate {
    static let shared = GuideWindow()
    var win: NSWindow?
    func open() {
        if win == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: MyNotchGuideView()))
            w.title = "MyNotch Guide"
            w.styleMask = [.titled, .closable, .resizable, .fullSizeContentView]
            w.setContentSize(NSSize(width: 760, height: 680)); w.minSize = NSSize(width: 620, height: 500)
            w.isReleasedWhenClosed = false; w.delegate = self; w.center(); win = w
        }
        NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true); win?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        DispatchQueue.main.async { updateMyNotchWindowActivationPolicy() }
    }

    func windowDidMiniaturize(_ notification: Notification) {
        updateMyNotchWindowActivationPolicy()
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        updateMyNotchWindowActivationPolicy()
    }
}

struct WelcomeView: View {
    @ObservedObject var w = WelcomeStore.shared
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                Group {
                switch w.page {
                case 0: WelcomeHello()
                case 1: WelcomePermissions()
                case 2: WelcomeLook()
                case 3: WelcomeGuideChoice()
                default: WelcomeDone()
                }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 30)), removal: .opacity.combined(with: .offset(x: -30))))
            .id(w.page)
            // page dots and buttons
            HStack {
                if w.page > 0 && w.page < w.pages - 1 {
                    Button("Back") { withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { w.page -= 1 } }
                        .controlSize(.large)
                } else {
                    Color.clear.frame(width: 60, height: 1)
                }
                Spacer()
                HStack(spacing: 7) {
                    ForEach(0..<w.pages, id: \.self) { i in
                        Capsule().fill(i == w.page ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: i == w.page ? 18 : 7, height: 7)
                    }
                }
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: w.page)
                Spacer()
                if w.page < w.pages - 1 {
                    Button(w.page == 0 ? "Get Started" : "Continue") { withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { w.page += 1 } }
                        .keyboardShortcut(.defaultAction).controlSize(.large).buttonStyle(.borderedProminent)
                } else {
                    Button("Done") { WelcomeWindow.shared.close() }
                        .keyboardShortcut(.defaultAction).controlSize(.large).buttonStyle(.borderedProminent)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
            .background(.bar)
        }
        .frame(width: 660, height: 680)
    }
}

// A big title with a line under it, used on each page
struct WelcomeTitle: View {
    let symbol: String
    let colour: Color
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing: 10) {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 60, height: 60)
                .background(shape.fill(colour.gradient))
                .overlay(shape.fill(LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0)], startPoint: .top, endPoint: .center)))
                .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
            Text(title).font(.system(size: 24, weight: .bold))
            Text(detail).font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440)
        }
        .padding(.top, 26)
    }
}

// ---- page 1: hello ----
struct WelcomeHello: View {
    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
                    .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
                Text("Welcome to MyNotch").font(.system(size: 28, weight: .bold))
                Text("Your notch, made useful and a lot more fun.").font(.system(size: 14)).foregroundStyle(.secondary)
            }
            .padding(.top, 36)
            VStack(alignment: .leading, spacing: 14) {
                WelcomeRow(symbol: "music.note", colour: .pink, title: "Music at a glance", detail: "Album art, lyrics, controls and a volume for every app.")
                WelcomeRow(symbol: "calendar", colour: .red, title: "Your day", detail: "Events, reminders, a to-do list and timers.")
                WelcomeRow(symbol: "tray.full.fill", colour: .teal, title: "A shelf for files", detail: "Drop files on the notch, AirDrop them, zip or shrink them.")
                WelcomeRow(symbol: "sparkles", colour: .purple, title: "Make it yours", detail: "Themes, glass, a notch pet, sounds and confetti.")
            }
            .frame(maxWidth: 420)
            Spacer(minLength: 0)
        }
    }
}

struct WelcomeRow: View {
    let symbol: String
    let colour: Color
    let title: String
    let detail: String
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(colour.gradient))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13.5, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }
}

// ---- page 2: permissions ----
struct WelcomePermissions: View {
    var body: some View {
        VStack(spacing: 18) {
            WelcomeTitle(symbol: "hand.raised.fill", colour: .blue, title: "A few permissions",
                         detail: "Each one only switches on the feature next to it. They're all optional, and you can change them any time in Settings > General.")
            VStack(spacing: 0) {
                WelcomePermission(symbol: "accessibility", colour: .blue, title: "\(accessName)",
                                  detail: "Volume and brightness keys in the notch, emoji typing",
                                  granted: { AXIsProcessTrusted() },
                                  ask: { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary); openPrivacyPane("Privacy_Accessibility") })
                Divider().padding(.leading, 52)
                WelcomePermission(symbol: "calendar", colour: .red, title: "Calendar and Reminders",
                                  detail: "Your events and reminders in the Today tab",
                                  granted: { Agenda.shared.calOK },
                                  ask: { Agenda.shared.ask() })
                Divider().padding(.leading, 52)
                WelcomePermission(symbol: "rectangle.dashed.badge.record", colour: .pink, title: "Screen Recording",
                                  detail: "Copy text from the screen, waveform that follows the music",
                                  granted: { CGPreflightScreenCaptureAccess() },
                                  ask: { if !CGRequestScreenCaptureAccess() { openPrivacyPane("Privacy_ScreenCapture") } })
                Divider().padding(.leading, 52)
                WelcomePermission(symbol: "lock.shield.fill", colour: .gray, title: "Full Disk Access",
                                  detail: "Shows which Focus is on (you add MyNotch with the + button)",
                                  granted: { currentFocus() != nil },
                                  ask: { openPrivacyPane("Privacy_AllFiles") })
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.quinary))
            .frame(maxWidth: 520)
            Text("Camera, Bluetooth and Automation are asked the first time you use the feature that needs them.")
                .font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }
}

struct WelcomePermission: View {
    let symbol: String
    let colour: Color
    let title: String
    let detail: String
    let granted: () -> Bool
    let ask: () -> Void
    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1.5)) { _ in      // ticks over to "Allowed" by itself
            let ok = granted()
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(colour.gradient))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                Spacer()
                if ok {
                    Label("Allowed", systemImage: "checkmark.circle.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(.green)
                } else {
                    Button("Allow") { ask() }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 52)
        }
    }
}

// ---- page 3: the look ----
struct WelcomeLook: View {
    @ObservedObject var store = ThemeStore.shared
    @ObservedObject var w = WelcomeStore.shared
    @AppStorage("layout.tabBar") var tabBar = "top"
    @AppStorage("layout.compact") var compact = false
    @AppStorage("reducedBackground") var reducedBackground = false
    @AppStorage("simpleMode") var simpleMode = false
    var body: some View {
        VStack(spacing: 16) {
            WelcomeTitle(symbol: "paintpalette.fill", colour: .orange, title: "Make it yours",
                         detail: "Pick a theme to start with. There's lots more in Settings.")
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(124), spacing: 10), count: 4), spacing: 10) {
                ForEach(themePresets.prefix(8), id: \.name) { t in
                    ThemeCard(t: t, selected: store.active.name == t.name) { store.apply(t) }
                }
            }
            VStack(spacing: 0) {
                WelcomeSettingRow(title: "Glass") { Toggle("", isOn: glassBinding()).labelsHidden().toggleStyle(.switch) }
                Divider().padding(.leading, 14)
                WelcomeSettingRow(title: "Tabs") {
                    Picker("", selection: $tabBar) {
                        Text("Beside the camera").tag("top")
                        Text("Floating at the bottom").tag("bottom")
                    }
                    .labelsHidden().fixedSize()
                }
                Divider().padding(.leading, 14)
                WelcomeSettingRow(title: "Size") {
                    Picker("", selection: $compact) {
                        Text("Regular").tag(false)
                        Text("Compact").tag(true)
                    }
                    .labelsHidden().fixedSize()
                }
                Divider().padding(.leading, 14)
                WelcomeSettingRow(title: "Open MyNotch when I log in") {
                    Toggle("", isOn: Binding(get: { w.login }, set: { on in
                        w.login = on
                        if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                        SettingsForm.shared.login = SMAppService.mainApp.status == .enabled
                    }))
                    .labelsHidden().toggleStyle(.switch)
                }
                Divider().padding(.leading, 14)
                WelcomeSettingRow(title: "Performance") {
                    Picker("", selection: Binding(get: {
                        simpleMode ? "simple" : (reducedBackground ? "reduced" : "original")
                    }, set: { value in
                        reducedBackground = value == "reduced"
                        simpleMode = value == "simple"
                        if simpleMode { model.islandTab = "music" }
                        Modules.sync()
                    })) {
                        Text("Original").tag("original")
                        Text("Reduced CPU").tag("reduced")
                        Text("Simple Mode").tag("simple")
                    }
                    .labelsHidden().fixedSize()
                }
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.quinary))
            .frame(maxWidth: 540)
            Spacer(minLength: 0)
        }
    }
}

struct WelcomeSettingRow<C: View>: View {
    let title: String
    @ViewBuilder let control: () -> C
    var body: some View {
        HStack {
            Text(title).font(.system(size: 13))
            Spacer()
            control()
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
    }
}

struct WelcomeGuideChoice: View {
    var body: some View {
        VStack(spacing: 18) {
            WelcomeTitle(symbol: "book.closed.fill", colour: .blue, title: "How would you like to use MyNotch?", detail: "You can read the full guide now or discover features naturally as you use the app.")
            VStack(spacing: 12) {
                Button(action: { GuideWindow.shared.open() }) {
                    Label("Read the detailed guide", systemImage: "book.closed.fill").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).controlSize(.large)
                Button("Learn as you go") { } .buttonStyle(.bordered).controlSize(.large)
            }.frame(maxWidth: 360)
            Text("The guide is always available from Settings > General.").font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
    }
}

struct GuideSection: View {
    let symbol: String; let title: String; let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.accentColor).frame(width: 28)
            VStack(alignment: .leading, spacing: 5) { Text(title).font(.headline); Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }.padding(14).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.quinary))
    }
}

struct MyNotchGuideView: View {
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 14) {
            Text("MyNotch Guide").font(.system(size: 30, weight: .bold))
            Text("A complete reference for setup, customisation and everyday use.").foregroundStyle(.secondary)
            GuideSection(symbol: "hand.draw.fill", title: "Opening and controlling the notch", text: "Point at the notch to open it, or choose click-to-open in Settings > Layout. Swipe sideways over Music to change tracks and swipe vertically to adjust volume. Right-click files and shelf items for actions without closing the notch.")
            GuideSection(symbol: "music.note", title: "Music", text: "Choose Automatic, Spotify or Apple Music in Settings > Music. Automatic prefers Spotify when it is installed. The music card supports play, skip, like, lyrics, album art and playlists. Connect Spotify again if playlist or liked-song actions need permission.")
            GuideSection(symbol: "rectangle.topthird.inset.filled", title: "Notch and Pill modes", text: "Notch mode follows the built-in camera area. Pill mode is designed for OLED Macs and can also be used on external displays. In Settings > Layout, choose a display, then tune the experimental width, height and position controls. Settings are saved separately for each display.")
            GuideSection(symbol: "display.2", title: "External displays", text: "Choose Automatic, the built-in Mac display, or an external display. On screens without a physical notch, enable Drawn notch on screens without one. Use the white alignment preview to see exactly where the closed shape sits, then switch it off when finished.")
            GuideSection(symbol: "tray.full.fill", title: "Shelf and files", text: "Drag files onto the notch to keep them on the shelf. Screenshots are watched from the macOS screenshot folder; Desktop is the default, but a changed screenshot location is followed automatically. Shelf items can be opened, revealed in Finder, shared, converted, compressed, renamed, pinned or removed.")
            GuideSection(symbol: "gauge.with.dots.needle.67percent", title: "Performance", text: "Original mode keeps background checks most responsive. Reduced CPU mode spaces out non-urgent checks. Simple Mode keeps Music, Shelf and your customisation while hiding the other tabs and heavily reducing background work. Menu bar controls remain available.")
            GuideSection(symbol: "lock.shield.fill", title: "Permissions", text: "Permissions are optional and are requested only by the features that need them: Accessibility for volume and shortcuts, Automation for music control, Calendars and Reminders for Today, Screen Recording for waveform and text capture, Camera for Mirror, and Full Disk Access for Focus information.")
            GuideSection(symbol: "paintpalette.fill", title: "Appearance", text: "Themes, accent colours, glass, corner roundness, album-art lighting, pets, sounds and popup styles are all customisable. Album-art light can be increased without changing the Liquid Glass or Glass Bottom effects.")
            GuideSection(symbol: "video.fill", title: "Meetings", text: "Enable Meeting countdown in Today & Weather to see your next supported Zoom, Teams, Google Meet, Webex or FaceTime event beside the camera. When the calendar event contains a recognised link, the open notch shows a Join button. Choose how many minutes ahead it should appear.")
            GuideSection(symbol: "sparkles", title: "Popup icons", text: "In Pop-ups > Customise Icons, choose flat symbols, Fluent Emoji, Apple emoji, Apple 3D AirPods art or your own image where supported. Apple 3D is available for AirPods and Beats when macOS provides the matching animation; unsupported models safely fall back to the flat icon.")
            GuideSection(symbol: "questionmark.circle", title: "If something is not working", text: "First check that the relevant app is open and playing, then revisit its permission in Settings > General. For a display issue, use the white alignment preview and reset that display's Pill alignment. You can reopen this guide from General at any time.")
        }.padding(24) }.frame(minWidth: 620, minHeight: 500)
    }
}

// ---- page 4: all set ----
struct WelcomeDone: View {
    var body: some View {
        VStack(spacing: 20) {
            WelcomeTitle(symbol: "checkmark", colour: .green, title: "You're all set",
                         detail: "Move your pointer up to the notch to open it. A few things to try:")
            VStack(alignment: .leading, spacing: 14) {
                WelcomeRow(symbol: "hand.draw.fill", colour: .indigo, title: "Swipe on the notch", detail: "Sideways to skip songs, up and down for volume.")
                WelcomeRow(symbol: "doc.fill", colour: .teal, title: "Drag a file to the notch", detail: "It waits on the shelf until you need it.")
                WelcomeRow(symbol: "square.grid.2x2.fill", colour: .orange, title: "Open the Tools tab", detail: "Timers, Pomodoro, the calculator, emoji and a game.")
                WelcomeRow(symbol: "mic.slash.fill", colour: .red, title: "Control-Option-A", detail: "Mutes your microphone from anywhere.")
            }
            .frame(maxWidth: 420)
            HStack(spacing: 20) {
                Button("Open Settings") {
                    WelcomeWindow.shared.close()
                    SettingsWindow.show()
                }
                .buttonStyle(.link)
                Link("Join the Discord", destination: URL(string: discordURL)!)
            }
            Spacer(minLength: 0)
        }
    }
}
