import SwiftUI
import AppKit
import AVFoundation
import ServiceManagement

// The reorganised Settings: every setting lives on exactly one page.
//   General · Notch (Layout, Pop-ups, Gestures, Shortcuts) · Tabs (Music, Today & Weather, Tools, Shelf & Clipboard)
//   · Look and Feel (Themes, Appearance, Animations & Sounds, Toys, Lock Screen)

// A switch for any setting, with a line underneath
struct SettingToggle: View {
    let title: String
    let detail: String
    @AppStorage var on: Bool
    init(_ key: String, _ title: String, _ detail: String = "", def: Bool = true) {
        self.title = title
        self.detail = detail
        _on = AppStorage(wrappedValue: def, key)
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

struct PopupGlassSlider: View {
    @AppStorage("look.popupGlass2") var strength = 0.8
    var body: some View {
        HStack(spacing: 10) {
            Text("Pop-up glass")
            Text("Darker").font(.caption).foregroundStyle(.secondary)
            Slider(value: $strength, in: 0...1)
            Text("Clearer").font(.caption).foregroundStyle(.secondary)
        }
    }
}

// a switch for a setting, for the tiles
func boolSetting(_ key: String, def: Bool = true) -> Binding<Bool> {
    return Binding(get: { UserDefaults.standard.object(forKey: key) as? Bool ?? def },
                   set: { UserDefaults.standard.set($0, forKey: key) })
}

// A Control Centre style tile, like MyDock's: click to switch something on or off
struct QuickTile: View {
    let title: String
    let symbol: String
    let colour: Color
    let isOn: Binding<Bool>
    var body: some View {
        let on = isOn.wrappedValue
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { isOn.wrappedValue.toggle(); model.objectWillChange.send() }
            SettingsForm.shared.objectWillChange.send()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(on ? Color.white : Color.primary.opacity(0.7))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(on ? AnyShapeStyle(colour.gradient) : AnyShapeStyle(Color.primary.opacity(0.1))))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.callout.weight(.medium)).lineLimit(1)
                    Text(on ? "On" : "Off").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(on ? 0.08 : 0.04)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(on ? "Turn \(title) off" : "Turn \(title) on")
    }
}

struct WhatsNewRow: View {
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
        .padding(.vertical, 2)
    }
}

// A section's title, the same as MyDock's: the system's own heading above each box
struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text) }
}

// A small grey line that points you to another page
struct SeeAlso: View {
    let text: String
    let page: NotchPage
    var body: some View {
        Button(action: { SettingsForm.shared.page = page }) {
            HStack(spacing: 6) {
                PageIcon(page: page, size: 18)
                Text(text).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// ======================= General =======================
struct GeneralPage2: View {
    @ObservedObject var m: Model
    @ObservedObject var f = SettingsForm.shared
    @AppStorage("saver.auto") var saverAuto = true
    @AppStorage("reducedBackground") var reducedBackground = false
    @AppStorage("simpleMode") var simpleMode = false
    var body: some View {
        Form {
            Section {
                Button(action: { GuideWindow.shared.open() }) {
                    Label("Open the detailed MyNotch guide", systemImage: "book.closed.fill")
                }
            } header: {
                SectionTitle("Guide")
            } footer: {
                Text("Read about music, the shelf, displays, Pill alignment, performance, permissions and troubleshooting.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                HStack(spacing: 12) {
                    Circle().fill(m.islandOn ? Color.green : Color.secondary).frame(width: 9, height: 9)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.islandOn ? "MyNotch is on" : "MyNotch is hidden").font(.headline)
                        Text(m.islandOn ? "Point at the notch to open it." : "Turn it on to bring the notch back.").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(get: { m.islandOn }, set: { m.setIsland($0) })).toggleStyle(.switch).labelsHidden()
                }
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
                Toggle(isOn: Binding(get: { reducedBackground }, set: { reducedBackground = $0; Modules.sync() })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Reduced background activity")
                        Text("Slows nonessential background checks to reduce CPU usage. Turn it off for the original fastest response times.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: Binding(get: { simpleMode }, set: { simpleMode = $0; if $0 { m.islandTab = "music" }; Modules.sync() })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Simple Mode")
                        Text("Shows only Music and Shelf, while keeping your customisation and heavily reducing CPU usage.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                SectionTitle("Status and performance")
            }
            // Quick switches are shortcuts to the full controls on their dedicated pages.
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 8)], spacing: 8) {
                    QuickTile(title: "Glass", symbol: "drop.fill", colour: .cyan, isOn: glassBinding())
                    QuickTile(title: "Compact", symbol: "arrow.down.right.and.arrow.up.left", colour: .indigo, isOn: boolSetting("layout.compact", def: false))
                    QuickTile(title: "Floating tabs", symbol: "capsule.bottomhalf.filled", colour: .blue,
                              isOn: Binding(get: { UserDefaults.standard.string(forKey: "layout.tabBar") == "bottom" },
                                            set: { UserDefaults.standard.set($0 ? "bottom" : "top", forKey: "layout.tabBar") }))
                    QuickTile(title: "Notch pet", symbol: "pawprint.fill", colour: .yellow, isOn: boolSetting("pet.on", def: false))
                    QuickTile(title: "Sounds", symbol: "speaker.wave.2.fill", colour: .orange,
                              isOn: Binding(get: { (UserDefaults.standard.string(forKey: "sound.pack") ?? "off") != "off" },
                                            set: { UserDefaults.standard.set($0 ? "subtle" : "off", forKey: "sound.pack") }))
                    QuickTile(title: "Lyrics", symbol: "quote.bubble.fill", colour: .pink, isOn: boolSetting("feat.lyrics"))
                    QuickTile(title: "Clipboard", symbol: "doc.on.clipboard.fill", colour: .teal, isOn: boolSetting("feat.clipboard"))
                    QuickTile(title: "Action Ring", symbol: "circle.circle.fill", colour: .purple, isOn: boolSetting("feat.actionRing"))
                    QuickTile(title: "Confetti", symbol: "party.popper.fill", colour: .red, isOn: boolSetting("confetti.timer"))
                    QuickTile(title: "Battery saver", symbol: "leaf.fill", colour: .green, isOn: boolSetting("saver.auto"))
                }
                .padding(.vertical, 4)
            } header: {
                SectionTitle("Quick switches")
            } footer: {
                Text("Fast on/off controls for common features. Their full options are on the matching settings pages.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                if f.showReleaseNotes {
                    VStack(alignment: .leading, spacing: 12) {
                WhatsNewRow(symbol: "arrow.down.circle.fill", colour: .blue, title: "Update pop-ups", detail: "A pop-up in the notch when a new version is out. Switch it off in General > Updates.")
                WhatsNewRow(symbol: "gauge.with.dots.needle.67percent", colour: .green, title: "Lower CPU usage", detail: "Reduced background activity and Simple Mode keep MyNotch responsive while reducing nonessential checks.")
                WhatsNewRow(symbol: "rectangle.topthird.inset.filled", colour: .indigo, title: "Pill / Dynamic Island mode", detail: "Choose Notch or Pill mode, select a display, and tune each display's width, height and alignment in Layout.")
                WhatsNewRow(symbol: "display.2", colour: .teal, title: "External display support", detail: "Place MyNotch on the built-in display or an external monitor, with a white alignment preview for precise positioning.")
                WhatsNewRow(symbol: "heart.fill", colour: .pink, title: "Playlist membership ticks", detail: "Spotify and Apple Music show an accent-colour tick beside playlists that already contain the current song, updating after you add it.")
                WhatsNewRow(symbol: "book.closed.fill", colour: .blue, title: "Detailed guide", detail: "Read the full in-app guide from Welcome or Settings > General, covering setup, music, shelf, displays, permissions and performance.")
                WhatsNewRow(symbol: "video.fill", colour: .green, title: "Meeting countdown and Join", detail: "Your next Zoom, Teams, Google Meet, Webex or FaceTime event shows its countdown and a Join button when a link is available.")
                WhatsNewRow(symbol: "sparkles", colour: .orange, title: "Custom pop-up icons", detail: "Choose flat symbols, Fluent Emoji, Apple emoji, Apple 3D AirPods art or your own pictures for supported pop-ups.")
                WhatsNewRow(symbol: "keyboard", colour: .gray, title: "Music shortcuts", detail: "Control-Option-L likes the song, Control-Option-P adds it to a playlist. Change the keys of any shortcut in Shortcuts.")
                WhatsNewRow(symbol: "heart.fill", colour: .pink, title: "Like and playlist buttons", detail: "A heart (Spotify) or star (Apple Music) beside repeat, and add-to-playlist beside shuffle. Hide either in Music. For Spotify, press Connect again in Music once.")
                WhatsNewRow(symbol: "text.alignleft", colour: .orange, title: "Easier teleprompter", detail: "It closes by itself when your script ends. Stop it any time with Stop prompter, or from the menu bar icon.")
                WhatsNewRow(symbol: "camera.metering.center.weighted", colour: .indigo, title: "Hides fully behind the camera", detail: "With nothing showing, the closed notch now sits right inside the real one, curved corners and all.")
                WhatsNewRow(symbol: "bubble.left.and.bubble.right.fill", colour: .purple, title: "Join the Discord", detail: "Get help, suggest ideas and show off your setup. The link is in About.")
                    }
                    .padding(.vertical, 6)
                }
            } header: {
                Button { withAnimation(.easeInOut(duration: 0.2)) { f.showReleaseNotes.toggle() } } label: {
                    HStack {
                        SectionTitle("What's new in version \(appVersion)")
                        Spacer()
                        Image(systemName: f.showReleaseNotes ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Section(header: SectionTitle("Battery and sleep")) {
                Toggle(isOn: Binding(get: { saverAuto }, set: { saverAuto = $0; Saver.check() })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Battery saver")
                        Text("In Low Power Mode or below 20% on battery: pauses live audio capture, pet and confetti. Album colours and animated bars stay visible." + (m.saving ? " On right now." : ""))
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                FeatureToggle("rest", "Rest while the Mac is locked or asleep", "Pauses background work. Lock screen widgets keep going.")
            }
            Section {
                PermissionRow(title: "\(accessName)", detail: "Volume and brightness keys, shortcuts, emoji typing", symbol: "accessibility", colour: .blue,
                              pane: "Privacy_Accessibility", granted: { AXIsProcessTrusted() })
                PermissionRow(title: "Calendars and Reminders", detail: "The Today tab and to-do list", symbol: "calendar", colour: .red,
                              pane: "Privacy_Calendars", granted: { Agenda.shared.calOK })
                PermissionRow(title: "Screen & System Audio Recording", detail: "Copy Text, live waveform, per-app volume", symbol: "waveform", colour: .pink,
                              pane: "Privacy_ScreenCapture", granted: { CGPreflightScreenCaptureAccess() })
                PermissionRow(title: "Full Disk Access", detail: "Showing which Focus is on", symbol: "lock.shield.fill", colour: .gray,
                              pane: "Privacy_AllFiles", granted: { currentFocus() != nil })
                PermissionRow(title: "Automation", detail: "Controlling Spotify, Music and System Events", symbol: "gearshape.2.fill", colour: .purple,
                              pane: "Privacy_Automation", granted: { nil })
                PermissionRow(title: "Camera", detail: "The mirror in Tools", symbol: "camera.fill", colour: .green,
                              pane: "Privacy_Camera", granted: { AVCaptureDevice.authorizationStatus(for: .video) == .authorized })
            } header: {
                SectionTitle("Permissions")
            } footer: {
                Text("Each one is only for the features next to it. Everything else works without them.").font(.caption).foregroundStyle(.secondary)
            }
            UpdateSection()
            Section {
                HStack {
                    Button("Show the Welcome Tour") { WelcomeWindow.shared.open() }
                    Spacer()
                    Link("Join the Discord", destination: URL(string: discordURL)!)
                    Button("Report a Bug…") { reportBug() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// ======================= Pop-ups =======================
struct PopupsPage: View {
    @ObservedObject var m: Model
    @AppStorage("popupStyle") var style = "small"
    @AppStorage("popup.corner") var popupCornerSetting = 10.0
    @AppStorage("popup.mac") var mac = false
    @AppStorage("popup.anim") var anim = false
    @AppStorage("popup.battLevel") var battLevel = false
    @AppStorage("popup.ownFont") var ownFont = false
    @AppStorage("popup.font") var popupFontName = "default"
    func setAll(_ on: Bool) {
        withAnimation(.easeInOut(duration: 0.2)) {
            mac = on; anim = on; battLevel = on
            ownFont = on
            if on { popupFontName = "default" }        // Apple's own font
        }
    }
    var body: some View {
        Form {
            Section {
                Picker("Size", selection: $style) {
                    Text("Small: beside the camera").tag("small")
                    Text("Medium: just below the notch").tag("medium")
                    Text("Large: drops down with details").tag("large")
                }
                FeatureToggle("colourPopups", "Coloured icons", "Green for charging, red for low battery and mic muted, blue for Focus")
                SettingToggle("look.glassPopups", "Glass on Medium and Large pop-ups", "When your theme's background is glass")
                PopupGlassSlider()
                HStack(spacing: 10) {
                    Text("Pop-up corner roundness")
                    Slider(value: $popupCornerSetting, in: 0...28, step: 1)
                    Text("\(Int(popupCornerSetting))")
                        .font(.system(.body, design: .monospaced)).foregroundStyle(.secondary).frame(width: 28, alignment: .trailing)
                }
                SettingToggle("look.popupWake", "Make the pop-up glass look its best",
                              "Does the same \u{201C}click\u{201D} as the open notch. Skipped if you've just been typing, so it never takes your keystrokes.")
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pop-up icons")
                        Text("Flat, emoji, Apple's spinning AirPods or your own picture, chosen for each pop-up.").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Customise Icons\u{2026}") { IconsWindow.shared.open() }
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
            } header: {
                SectionTitle("Size, shape and glass")
            }
            Section {
                Picker("Style", selection: $mac) {
                    Text("MyNotch").tag(false)
                    Text("Mac").tag(true)
                }
                .pickerStyle(.segmented)
                Text(mac ? "Like macOS's own pop-ups: a clean icon, soft white text and white Control Center style bars."
                         : "MyNotch's look: icons in coloured circles and bars in your accent colour.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle(isOn: $anim) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Animated icons")
                        Text("Apple's moving icons: they bounce in, morph when they change, and the speaker's waves fill with the volume.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $battLevel) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Real battery level")
                        Text("The battery icon fills to your actual charge.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $ownFont) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pop-ups use their own font")
                        Text("Otherwise they use the notch's font, from Themes & Appearance.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if ownFont {
                    Picker("Pop-up font", selection: $popupFontName) {
                        Text("Mac (SF Pro)").tag("default")
                        Text("Rounded").tag("rounded")
                        Text("Monospaced").tag("mono")
                        Text("Serif").tag("serif")
                    }
                }
                HStack {
                    Button("Make It All Mac Style") { setAll(true) }
                    Spacer()
                    Button("Back to MyNotch Style") { setAll(false) }
                }
            } header: {
                SectionTitle("Icon and text style")
            } footer: {
                Text("Each one works on its own, so you can mix them, like the MyNotch look with Apple's animated icons.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                FeatureToggle("songPopup", "Song changes", "The new song's art and name")
                FeatureToggle("volumeKeys", "Volume", "The volume keys show a bar in the notch instead of the macOS pop-up (needs \(accessName))")
                FeatureToggle("brightnessHUD", "Brightness and keyboard light", "Option-Shift with the keys for small steps")
                FeatureToggle("battery", "Charging", "Plugging in, unplugging and fully charged")
                FeatureToggle("lowBattery", "Low battery", "A warning at 20%, 10% and 5%")
                FeatureToggle("caps", "Caps Lock")
                FeatureToggle("downloads", "Downloads", "Progress beside the notch, and a pop-up when it's done")
                FeatureToggle("btPopups", "Bluetooth devices", "Mice, keyboards and controllers connecting")
                FeatureToggle("airpods", "AirPods battery", "When they connect")
                FeatureToggle("micCam", "Mic and camera in use", "Orange mic and green camera beside the notch")
                FeatureToggle("callTimer", "Call timer", "How long you've been on FaceTime, Zoom, Teams, Discord, Slack or Webex")
                FeatureToggle("focus", "Focus / Do Not Disturb", "Needs Full Disk Access, or a Shortcuts automation that opens mynotch://focuson/Name")
            } header: {
                SectionTitle("What pops up")
            } footer: {
                Text("Rain warnings are with your town, in Today & Weather.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// ======================= Shortcuts and the Action Ring =======================
final class RingConfig: ObservableObject {
    static let shared = RingConfig()
    @Published var ids: [String] = ringChosen() {
        didSet { UserDefaults.standard.set(ids, forKey: "ring.actions") }
    }
}

struct ShortcutsPage: View {
    @ObservedObject var rc = RingConfig.shared
    @AppStorage("ring.magnify") var magnify = true
    var body: some View {
        Form {
            Section {
                ShortcutRow(id: 1, title: "Mute or unmute your mic", key: "", detail: "Always on")
                ShortcutRow(id: 2, title: "Open your clipboard history", key: "clipHotkey")
                ShortcutRow(id: 3, title: "Actions for the text you've selected", key: "textActions",
                            detail: "Search, translate, define, copy as plain text, or change it to UPPER, lower or Title case")
                ShortcutRow(id: 4, title: "The Action Ring", key: "actionRing", detail: "Buttons that pop up around your pointer")
                ShortcutRow(id: 5, title: "Show or hide your hidden menu bar icons", key: "", detail: "When hiding is on in Menu Bar")
                ShortcutRow(id: 6, title: "Like the song playing", key: "likeHotkey", detail: "Spotify's Liked Songs, or an Apple Music favourite. Press again to undo")
                ShortcutRow(id: 7, title: "Add the song playing to a playlist", key: "playlistHotkey", detail: "Opens the notch with your playlists")
            } header: {
                SectionTitle("Keyboard shortcuts")
            } footer: {
                Text("They work in any app. Click a shortcut to change its keys, or the arrow to put it back. Switching one off frees its keys for your other apps.").font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle(isOn: $magnify) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Magnify")
                        Text("Buttons grow as your pointer gets near, like the Dock").font(.caption).foregroundColor(.secondary)
                    }
                }
                let all = ringCatalog()
                let slots = rc.ids.count == 8 ? rc.ids : ringDefault
                ForEach(0..<8, id: \.self) { i in
                    let cur = all.first { $0.id == slots[i] }
                    HStack(spacing: 10) {
                        Image(systemName: cur?.icon ?? "circle")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill((cur?.colour ?? .gray).gradient))
                        Picker(["Top", "Top right", "Right", "Bottom right", "Bottom", "Bottom left", "Left", "Top left"][i],
                               selection: Binding(get: { slots[i] }, set: { v in var n = slots; n[i] = v; rc.ids = n })) {
                            ForEach(all) { a in Text(a.label).tag(a.id) }
                        }
                    }
                }
                HStack {
                    Button("Try It") { ActionRing.shared.open() }
                    Spacer()
                    Button("Reset") { rc.ids = ringDefault }
                }
            } header: {
                SectionTitle("Action Ring")
            } footer: {
                Text("Pick what goes in each of the 8 places around your pointer.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct ShortcutRow: View {
    let id: UInt32            // which shortcut (Hotkeys.swift)
    let title: String
    let key: String           // "" = can't be switched off
    var detail: String = ""
    @AppStorage var on: Bool
    init(id: UInt32, title: String, key: String, detail: String = "") {
        self.id = id; self.title = title; self.key = key; self.detail = detail
        _on = AppStorage(wrappedValue: true, "feat." + (key.isEmpty ? "micHotkey" : key))
    }
    var body: some View {
        HStack(spacing: 12) {
            HotkeyRecorder(id: id)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundColor(.secondary) }
            }
            Spacer()
            if !key.isEmpty {
                Toggle("", isOn: $on).toggleStyle(.switch).labelsHidden()
            }
        }
    }
}

// ======================= Music =======================
struct MusicPage2: View {
    @ObservedObject var m: Model
    @ObservedObject var f = SettingsForm.shared
    @AppStorage("layout.music.shuffle") var shuffle = true
    @AppStorage("layout.music.sound") var sound = true
    @AppStorage("layout.music.date") var date = true
    @AppStorage("layout.music.like") var likeBtn = true
    @AppStorage("layout.music.playlist") var playlistBtn = true
    @AppStorage("mini.size") var miniSize = "player"
    @AppStorage("music.preferredPlayer") var preferredPlayer = "auto"
    @AppStorage("layout.closed.art") var closedArt = true
    @AppStorage("layout.closed.wave") var closedWave = true
    @AppStorage("closedWaveAnim") var closedWaveAnim = false
    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { feature("artColours") }, set: { on in
                    UserDefaults.standard.set(on, forKey: "feat.artColours")
                    m.objectWillChange.send()
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Colours from the album art")
                        Text("The slider, waveform, buttons and light take the cover's colour.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Album cover light")
                    HStack(spacing: 10) {
                        Image(systemName: "sun.min").foregroundColor(.secondary)
                        Slider(value: Binding(get: { m.glow }, set: { m.glow = $0 }), in: 0...2)
                        Image(systemName: "sun.max.fill").foregroundColor(.secondary)
                        Text(m.glow < 0.01 ? "Off" : "\(Int((m.glow * 100).rounded()))%")
                            .font(.system(.body, design: .monospaced)).foregroundColor(.secondary).frame(width: 48, alignment: .trailing)
                    }
                }
                Picker(selection: Binding(get: { feature("liveWave") },
                                          set: { UserDefaults.standard.set($0, forKey: "feat.liveWave"); Modules.sync(); m.objectWillChange.send() })) {
                    Text("Animated bars").tag(false)
                    Text("Follow live audio").tag(true)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Waveform style")
                        Text(feature("liveWave") ? "Follows your Mac's sound. Requires Screen & System Audio Recording permission."
                                                 : "Animated bars with a gentle bounce. Doesn't need extra permission.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                Toggle(isOn: Binding(get: { !(UserDefaults.standard.object(forKey: "openWaveStatic") as? Bool ?? true) },
                                     set: { UserDefaults.standard.set(!$0, forKey: "openWaveStatic"); Modules.sync(); m.objectWillChange.send() })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Animate waveform when the notch is open")
                        Text("Off by default. Turn this on to show the animated bars while the Music tab is open.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle("Album art beside the camera while music plays", isOn: $closedArt)
                Toggle("Waveform beside the camera while music plays", isOn: $closedWave)
                Toggle(isOn: $closedWaveAnim) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Animate the closed waveform")
                        Text("Adds a gentle bounce; live sound following is controlled by the Waveform option above.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle("Show time left instead of song length", isOn: Binding(
                    get: { UserDefaults.standard.bool(forKey: "showRemaining") },
                    set: { UserDefaults.standard.set($0, forKey: "showRemaining"); m.objectWillChange.send() }))
            } header: {
                SectionTitle("Music appearance")
            }
            Section(header: SectionTitle("Buttons in the Music tab")) {
                Toggle("Shuffle and repeat", isOn: $shuffle)
                Toggle("Volume and sound output (with a volume for every app)", isOn: $sound)
                Toggle("Today's date (opens Calendar)", isOn: $date)
                Toggle("Like (a heart for Spotify, a star for Apple Music)", isOn: $likeBtn)
                Toggle("Add to playlist", isOn: $playlistBtn)
            }
            Section {
                Picker("Player to start", selection: $preferredPlayer) {
                    Text("Automatic (Spotify by default)").tag("auto")
                    Text("Spotify").tag("Spotify")
                    Text("Apple Music").tag("Music")
                }
            } header: {
                SectionTitle("Playback")
            } footer: {
                Text("When a player is already open, MyNotch always controls that player. With Apple Music selected, Play starts Recently Played when nothing is selected.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                FeatureToggle("lyrics", "Lyrics", "The current line under the song (from LRCLIB)")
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
                SectionTitle("Lyrics and Spotify \u{201C}Up next\u{201D}")
            } footer: {
                Text("Spotify is optional: hover the skip button to see the next song, and use the heart to like songs and the playlist button to add them to a playlist. If either asks you to reconnect, press Connect again.").font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Picker("Size", selection: Binding(get: { miniSize }, set: { MiniPlayer.shared.setSize($0); miniSize = $0 })) {
                    Text("Mini").tag("mini")
                    Text("Player").tag("player")
                    Text("Expanded").tag("expanded")
                }
                HStack { Spacer(); Button(m.miniOn ? "Close Mini Player" : "Open Mini Player") { MiniPlayer.shared.toggle() } }
            } header: {
                SectionTitle("Mini player")
            } footer: {
                Text("A floating player you can drag anywhere. Swipe sideways on it to skip.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// ======================= Today & Weather =======================
struct TodayPage: View {
    @ObservedObject var f = SettingsForm.shared
    @AppStorage("today.style") var todayStyle = "both"
    @AppStorage("today.week") var todayWeek = true
    @AppStorage("today.dimWeekend") var dimWeekend = true
    @AppStorage("meeting.lead") var meetingLead = 10
    var body: some View {
        Form {
            Section {
                HStack {
                    StatusDot(on: !Rain.town.isEmpty)
                    TextField("Town", text: $f.town, prompt: Text("Town or city")).labelsHidden()
                    Button("Set") {
                        Rain.setTown(f.town) { found in
                            f.townNote = found.map { "Set to \($0)." } ?? "Couldn't find that town."
                            if found != nil { model.refreshRain(); WeatherStore.shared.refresh() }
                        }
                    }
                    .disabled(f.town.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if !f.townNote.isEmpty { Text(f.townNote).font(.caption).foregroundColor(.secondary) }
            } header: {
                SectionTitle("Your town")
            } footer: {
                Text("For the Weather tab, rain warnings and the lock screen weather. Uses Open-Meteo's free forecast; nothing is sent until you set a town.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(header: SectionTitle("Today tab")) {
                Picker("Show", selection: $todayStyle) {
                    Text("Day and month").tag("both")
                    Text("Just the day").tag("list")
                    Text("Just the month").tag("month")
                }
                Toggle("Week number", isOn: $todayWeek)
                Toggle("Dim weekends in the month", isOn: $dimWeekend)
                PermissionRow(title: "Calendars and Reminders", detail: "Needed for your events", symbol: "calendar", colour: .red,
                              pane: "Privacy_Calendars", granted: { Agenda.shared.calOK })
            }
            Section {
                FeatureToggle("meeting", "Meeting countdown", "Before a meeting, the minutes left show beside the camera. Point at the notch for its Join button.")
                Picker(selection: $meetingLead) {
                    Text("5 minutes before").tag(5)
                    Text("10 minutes before").tag(10)
                    Text("15 minutes before").tag(15)
                    Text("30 minutes before").tag(30)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Start counting")
                        Text("It goes away when you press Join, or 5 minutes after the start.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !Agenda.shared.calOK {
                    Button("Allow Calendar") { Agenda.shared.ask() }
                }
            } header: {
                SectionTitle("Meetings")
            } footer: {
                Text("Uses the calendars in the Mac's Calendar app and never changes them. Join works with Zoom, Teams, Google Meet, Webex and FaceTime links. All-day events and declined invites are skipped.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(header: SectionTitle("Weather")) {
                Toggle("Weather tab", isOn: tabShown("weather"))
                FeatureToggle("rain", "Rain warnings", "\u{201C}Rain in 20 min\u{201D} beside the camera")
            }
        }
        .formStyle(.grouped)
    }
}

// ======================= Tools =======================
struct ToolsPage: View {
    @ObservedObject var l = LayoutStore.shared
    @ObservedObject var launcher = Launcher.shared
    @ObservedObject var p = Prompter.shared
    @AppStorage("layout.tools.timer") var toolsTimer = true
    @AppStorage("layout.tools.launch") var toolsLaunch = true
    @AppStorage("pomo.work") var work = 25
    @AppStorage("pomo.short") var short = 5
    @AppStorage("pomo.long") var long = 15
    @AppStorage("pomo.rounds") var rounds = 4
    @AppStorage("prompter.text") var script = ""
    @AppStorage("prompter.size") var size = 15.0
    @AppStorage("emoji.paste") var emojiPaste = true
    @ObservedObject var tr = TranslateStore.shared
    var body: some View {
        Form {
            Section {
                Toggle("Timer row", isOn: $toolsTimer)
                ForEach(l.tools) { t in
                    HStack(spacing: 10) {
                        Image(systemName: toolIcon(t.id)).frame(width: 20).foregroundStyle(.secondary)
                        Toggle(toolName(t.id), isOn: Binding(get: { t.shown }, set: { v in
                            if let i = l.tools.firstIndex(where: { $0.id == t.id }) { l.tools[i].shown = v }
                        }))
                        Spacer()
                        Button(action: { moveTool(t.id, -1) }) { Image(systemName: "chevron.up") }.buttonStyle(.borderless).help("Move earlier")
                        Button(action: { moveTool(t.id, 1) }) { Image(systemName: "chevron.down") }.buttonStyle(.borderless).help("Move later")
                    }
                }
                Toggle("Quick Launch row", isOn: $toolsLaunch)
                FeatureToggle("battGlance", "Battery glance", "Your Mac, AirPods, mouse and keyboard")
            } header: {
                SectionTitle("What's in the Tools tab")
            } footer: {
                Text("Seven buttons fit on a row. Use the arrows to change the order.").font(.caption).foregroundStyle(.secondary)
            }
            TimerPresetsSection()
            Section {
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
                TextEditor(text: $script)
                    .font(.system(size: 13))
                    .frame(height: 110)
                    .overlay(alignment: .topLeading) {
                        if script.isEmpty { Text("Type or paste your script here").foregroundStyle(.tertiary).padding(.top, 1).padding(.leading, 5).allowsHitTesting(false) }
                    }
                HStack { Text("Speed"); Slider(value: Binding(get: { p.speed }, set: { p.speed = $0 }), in: 8...120) }
                HStack { Text("Text size"); Slider(value: $size, in: 11...24) }
            } header: {
                SectionTitle("Teleprompter")
            } footer: {
                Text("Your script scrolls just under the camera, so your eyes stay near it on video calls.").font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle(isOn: $emojiPaste) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Type emoji straight into the app you're using")
                        Text("Needs \(accessName). Without it, the emoji is just copied.").font(.caption).foregroundColor(.secondary)
                    }
                }
                Picker("Translate into", selection: $tr.target) {
                    ForEach(translateLanguages, id: \.0) { lang in Text(lang.1).tag(lang.0) }
                }
            } header: {
                SectionTitle("Emoji and Translate")
            }
            Section {
                if launcher.items.isEmpty {
                    Text("Nothing yet. Add apps, websites or Shortcuts below.").foregroundStyle(.secondary)
                }
                ForEach(launcher.items) { i in
                    HStack(spacing: 10) {
                        LaunchIcon(item: i, size: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(i.name)
                            Text(i.kind == "app" ? "App" : (i.kind == "web" ? i.value : "Shortcut")).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(action: { moveLaunch(i, -1) }) { Image(systemName: "chevron.up") }.buttonStyle(.borderless)
                        Button(action: { moveLaunch(i, 1) }) { Image(systemName: "chevron.down") }.buttonStyle(.borderless)
                        Button(action: { launcher.items.removeAll { $0.id == i.id } }) { Image(systemName: "trash") }.buttonStyle(.borderless)
                    }
                }
                HStack {
                    Button("Add App…") { launcher.addApp() }
                    Spacer()
                    Menu("Add Shortcut") {
                        if launcher.shortcuts.isEmpty { Text("No shortcuts found") }
                        ForEach(launcher.shortcuts, id: \.self) { s in
                            Button(s) { launcher.items.append(LaunchItem(kind: "shortcut", name: s, value: s)) }
                        }
                    }
                    .fixedSize()
                }
                HStack {
                    TextField("Website", text: $launcher.webDraft, prompt: Text("Website, like github.com")).labelsHidden()
                    Button("Add") { launcher.addWeb() }.disabled(launcher.webDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                SectionTitle("Quick Launch")
            } footer: {
                Text("The first 9 show in the Tools tab. Click one to open it.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { launcher.loadShortcuts() }
    }
    func moveTool(_ id: String, _ by: Int) {
        guard let a = l.tools.firstIndex(where: { $0.id == id }) else { return }
        let b = a + by
        if b >= 0 && b < l.tools.count { l.tools.swapAt(a, b) }
    }
    func moveLaunch(_ i: LaunchItem, _ by: Int) {
        guard let a = launcher.items.firstIndex(where: { $0.id == i.id }) else { return }
        let b = a + by
        if b >= 0 && b < launcher.items.count { launcher.items.swapAt(a, b) }
    }
}

// ======================= Shelf & Clipboard =======================
struct ShelfPage: View {
    @AppStorage("watch.on") var watchOn = false
    @AppStorage("watch.folder") var watchFolder = ""
    @AppStorage("shelf.grid") var grid = false
    var body: some View {
        Form {
            Section {
                Picker("Layout", selection: $grid) {
                    Text("One row").tag(false)
                    Text("Bigger grid").tag(true)
                }
                FeatureToggle("screenshots", "New screenshots land on the shelf", "Press Cmd-Shift-4 and take one")
                HStack {
                    Label("Screenshot folder", systemImage: "folder")
                    Spacer()
                    Text((screenshotFolder() as NSString).abbreviatingWithTildeInPath)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } header: {
                SectionTitle("Shelf")
            } footer: {
                Text("Screenshots follow the location set in macOS. If none is set, Desktop is used. Drop files on the notch to park them. Right-click one to rename, pin, zip, shrink or convert it.").font(.caption).foregroundStyle(.secondary)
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
                Text("Finished downloads (or anything new in the folder) land on the shelf by themselves.").font(.caption).foregroundStyle(.secondary)
            }
            Section {
                FeatureToggle("clipboard", "Clipboard history", "Your last 8 copies, under the shelf, sorted into links, colours and pictures")
                Text("Open it from any app with Control-Option-V.").font(.caption).foregroundStyle(.secondary)
            } header: {
                SectionTitle("Clipboard")
            } footer: {
                Text("Right-click a copy to pin it; pinned text stays after a restart. Copies from password managers are never kept.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// ======================= Appearance =======================
struct AppearancePage2: View {
    @ObservedObject var m: Model
    @ObservedObject var store = ThemeStore.shared
    var body: some View {
        Form {
            ThemeSections(m: m, part: "builtin")
            Section {
                Picker("Background", selection: Binding(get: { store.active.body }, set: { v in store.update { $0.body = v } })) {
                    Text("Black").tag("black")
                    Text("Glass at the bottom").tag("glassBottom")
                    Text("Glass all over").tag("glass")
                    Text("Gradient").tag("gradient")
                }
                if store.active.body == "gradient" {
                    NotchColourPicker(title: "Gradient top", id: "theme.top",
                                      hex: Binding(get: { store.active.top }, set: { v in store.update { $0.top = v } }))
                    NotchColourPicker(title: "Gradient bottom", id: "theme.bottom",
                                      hex: Binding(get: { store.active.bottom }, set: { v in store.update { $0.bottom = v } }))
                }
                GlassBottomToggle()
            } header: {
                SectionTitle("Background and glass")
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
                                Text(c.name).font(.caption2).foregroundStyle(m.accent == c.hex ? Color.primary : Color.secondary).lineLimit(1)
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
            Section(header: SectionTitle("Shape and text")) {
                Picker("Edge", selection: Binding(get: { store.active.edge }, set: { v in store.update { $0.edge = v } })) {
                    Text("None").tag("none")
                    Text("Subtle").tag("subtle")
                    Text("Neon glow").tag("neon")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Corner roundness")
                    HStack(spacing: 10) {
                        Text("Square").font(.caption).foregroundStyle(.secondary).frame(width: 48, alignment: .leading)
                        Slider(value: Binding(get: { store.active.corner }, set: { v in store.update { $0.corner = v } }), in: 8...34)
                        Text("Round").font(.caption).foregroundStyle(.secondary).frame(width: 48, alignment: .trailing)
                    }
                }
                Toggle(isOn: Binding(get: { earsOn() }, set: { UserDefaults.standard.set($0, forKey: "look.ears"); store.objectWillChange.send() })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Curved top corners")
                        Text("Little curves where the notch meets the menu bar. Off, it goes straight down, flush with the camera.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Picker("Font", selection: Binding(get: { store.active.font }, set: { v in store.update { $0.font = v } })) {
                    Text("Mac (SF Pro)").tag("default")
                    Text("Rounded").tag("rounded")
                    Text("Monospaced").tag("mono")
                    Text("Serif").tag("serif")
                }
            }
            Section {
                AppIconPicker()
            } header: {
                SectionTitle("App icon")
            } footer: {
                Text("Changes the icon in Settings, the welcome tour and Cmd-Tab. Two are secret: hover a locked one to see how to unlock it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ThemeSections(m: m, part: "yours")
        }
        .formStyle(.grouped)
    }
}
