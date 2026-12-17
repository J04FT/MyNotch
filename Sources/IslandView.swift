import SwiftUI
import AppKit

// How much room each side of the notch needs so nothing slides under the camera cutout.
func islandSide(_ m: Model, _ open: Bool) -> CGFloat {
    // generous widths: some symbols (like the bed for Sleep focus) are wider than they look
    var items: [CGFloat] = []
    if m.dlActive && !open { items.append(m.dlFrac >= 0 ? 52 : 18) }
    if m.callStart != nil && !open { items.append(54) }            // call timer
    let meeting = Meetings.shared.next != nil && m.timerEnd == nil && !open
    if meeting { items.append(16) }                                         // next meeting
    if m.camOn && !open { items.append(14) }
    if (m.micOn || m.micMuted) && !open { items.append(14) }
    if !m.focusMode.isEmpty && !open { items.append(18) }
    if m.np.state == "playing" && !open && layoutOn("closed.art") { items.append(24) }
    var left = items.reduce(0, +) + CGFloat(max(items.count - 1, 0)) * 5
    var right: CGFloat = 0
    if m.timerEnd != nil && !open { right = 48 }
    else if meeting { right = 34 }
    else if petOn() && !open { right = 17 }       // the notch pet
    else if m.np.state == "playing" && !open && layoutOn("closed.wave") { right = 24 }
    // If a guess above is ever short (some symbols are wider than they look), the real width, measured as it's
    // drawn (+6 for the gap kept by the camera), wins.
    let cam = camGap(), out = outerGap()            // Settings > Layout > Beside the camera
    if !open && m.toastText.isEmpty && !m.volShow {
        if m.sideL > 0 { left = m.sideL + cam }          // the real width, plus the gap by the camera
        if m.sideR > 0 { right = m.sideR + cam }
    }
    if left > 0 { left += out }      // room on the outside, so the icons aren't squashed against the notch's edge
    if right > 0 { right += out }
    // with music the waveform fills the right side, so a bit more room looks balanced; without it, keep it snug
    let pad: CGFloat = m.np.state == "playing" && !open && (layoutOn("closed.art") || layoutOn("closed.wave")) ? 16 : 0
    return max(left, right) + pad   // the busier side decides; both sides match so it stays symmetrical
}

// The spacing beside the camera, in points (Settings > Layout > Beside the camera)
func camGap() -> CGFloat { return sizeSetting("camGap", 6) }        // between the icons and the camera
func outerGap() -> CGFloat { return sizeSetting("outGap", 10) }     // between the icons and the notch's outer edge

// Room each side needs for a pop-up's text (the text sits on the right, the icon on the left)
func toastSide(_ m: Model) -> CGFloat {
    let k: CGFloat = 1
    var t = CGFloat(min(m.toastText.count, 24)) * 7.9 * k
    if !m.toastDetail.isEmpty { t += 8 + CGFloat(min(m.toastDetail.count, 22)) * 7.3 * k }
    // at least 54: room for the biggest icon (24) plus its gaps (10 outside, 6 by the camera) and some spare
    return min(max(t + 34, 54), 250 * k)
}

// How big the island is right now (shared by the drawing and the mouse tracking).
// Settings > Notch Layout > Tab bar
// Settings > Notch Layout > Open notch size: Regular, or Compact (the open notch drawn smaller, like Droppy)
func compactScale() -> CGFloat { return UserDefaults.standard.bool(forKey: "layout.compact") ? 0.84 : 1 }

// Lays the open notch out at its normal size, then draws it smaller, so nothing gets squashed or cut off
struct CompactScale: ViewModifier {
    let k: CGFloat
    func body(content: Content) -> some View {
        if k >= 0.999 {
            content
        } else {
            GeometryReader { g in
                content
                    .frame(width: g.size.width / k, height: g.size.height / k, alignment: .top)
                    .scaleEffect(k, anchor: .topLeading)
            }
        }
    }
}

struct SideWidthL: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
struct SideWidthR: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

let barGap: CGFloat = 46     // tab pill (30) + the gap above it, below the notch
// a Medium or Large pop-up is showing with glass (so the glass should look its best)
func popupDropShowing() -> Bool {
    let style = UserDefaults.standard.string(forKey: "popupStyle") ?? "small"
    let showing = !model.islandHover && (!model.toastText.isEmpty || model.volShow)
    return showing && style != "small" && glassPopups()
}

func tabsAtBottom() -> Bool { return UserDefaults.standard.string(forKey: "layout.tabBar") == "bottom" }
// "notch" or "pill" for a screen; a screen with no choice of its own uses the old shared setting
func notchStyle(_ id: CGDirectDisplayID? = nil) -> String {
    let screen = id ?? activeScreenID
    return UserDefaults.standard.string(forKey: "notch.style.\(screen)")
        ?? UserDefaults.standard.string(forKey: "notch.style") ?? "notch"
}
func popupCorner() -> CGFloat { CGFloat(UserDefaults.standard.object(forKey: "popup.corner") as? Double ?? 10) }
func pillSetting(_ name: String, _ fallback: Double, _ id: CGDirectDisplayID) -> CGFloat {
    return CGFloat(UserDefaults.standard.object(forKey: "pill.\(id).\(name)") as? Double ?? fallback)
}

// How much smaller the closed notch is when there's nothing on it (no music, timer, call, pop-up...). Its curved
// top corners then end right at the camera's edge, so none of the island pokes out beside the real notch.
let restInsetW: CGFloat = 16
let restInsetH: CGFloat = 2

func islandSize(_ m: Model, _ notchW: CGFloat, _ notchH: CGFloat, _ screen: CGDirectDisplayID) -> CGSize {
    let open = m.islandHover && m.openScreen == screen     // is THIS screen's notch the open one?
    let playing = m.np.state == "playing"
    var w = notchW - 24, h = notchH      // idle: exactly the real notch (notchW includes a safety gap)
    if notchStyle(screen) == "pill" && !open {
        w = pillSetting("width", 180, screen)
        h = pillSetting("height", 34, screen)
    }
    if playing || m.timerEnd != nil || m.callStart != nil || petOn() || !m.focusMode.isEmpty || m.micOn || m.micMuted || m.camOn || m.dlActive || Meetings.shared.next != nil { w = notchW - 12 + 2 * islandSide(m, open) }   // hug the camera: 6pt gap, not 12
    // pop-ups stay in the thin strip beside the camera: the notch only gets wider, not taller
    let style = UserDefaults.standard.string(forKey: "popupStyle") ?? "small"
    let level = m.volShow && m.toastText.isEmpty && !open
    let popup = !m.toastText.isEmpty && !open
    if style == "small" {
        if level { w = max(w, notchW + 2 * 128) }
        if popup { w = max(w, notchW + 2 * toastSide(m)) }
    } else if level || popup {
        let large = style == "large"
        var need: CGFloat = large ? 300 : 230                        // width of what drops down
        if popup {
            let title = CGFloat(min(m.toastText.count, 26)) * (large ? 8.6 : 7.9)
            let detail = CGFloat(min(m.toastDetail.count, 26)) * (large ? 7.4 : 7.3)
            need = large ? max(need, 40 + 12 + max(title, detail) + 12 + 30 + 40)
                         : max(need, 20 + 8 + title + (detail > 0 ? 8 + detail : 0) + 40)
        }
        w = max(w, max(notchW + 60, need))
        h = notchH + (large ? 62 : 34)
    }
    if m.prompterOn && !open {             // teleprompter: the script scrolls under the camera
        w = max(w, notchW + 2 * 170)
        h = max(h, notchH + 66)
    }
    if m.party != nil && !open {           // the notch drops open a little for the confetti
        w = max(w, notchW + 2 * 120)
        h = max(h, notchH + 74)
    }
    if open {
        w = max(w, (notchW + 2 * sizeSetting("open", 150)) * compactScale())
        if m.islandTab == "shelf" { h = notchH + 104 + (shelfGrid() ? 76 : 0) + (m.clips.isEmpty ? 0 : 66) }
        else if m.islandTab == "tools" {
            h = notchH + 4 + toolsHeight(m)
        }
        else if m.islandTab == "today" { h = notchH + 4 + agendaHeight() + 12 }
        else if m.islandTab == "notes" { h = notchH + 176 }
        else if m.islandTab == "game" { h = notchH + 4 + 22 + 6 + 120 + 12 }
        else if m.islandTab == "stats" { h = notchH + 4 + 96 + 6 + 24 + 14 }
        else if m.islandTab == "calc" { h = notchH + 4 + 104 + 10 }
        else if m.islandTab == "emoji" { h = notchH + 4 + 22 + 6 + 96 + 12 }
        else if m.islandTab == "prompter" { h = notchH + 4 + 70 + 6 + 30 + 12 }
        else if m.islandTab == "weather" { h = notchH + 4 + weatherHeight() + 12 }
        else if m.islandTab == "menubar" { h = notchH + menuBarHeight() }
        else if m.islandTab == "translate" { h = notchH + 4 + 128 + 12 }
        else if m.islandTab == "textactions" { h = notchH + 4 + 132 + 12 }
        else { h = notchH + (m.np.title.isEmpty ? 112 : 138) + (m.dlActive ? 24 : 0) + (m.soundPanel ? soundPanelHeight(m) : 0) + (m.playlistPanel ? playlistPanelHeight(m) : 0) }
        if m.volShow && m.toastText.isEmpty { h += 34 }   // volume bar sits above the card while scrolling
        if Meetings.shared.next != nil { h += 46 }        // the meeting and its Join button
        if m.islandTab == "music" && m.peekNext && !m.upNext.isEmpty { h += 24 }   // "Up next" line
        h = notchH + (h - notchH) * compactScale()     // Compact: everything below the camera is drawn smaller
        if tabsAtBottom() { h += barGap }      // the floating tab bar, just below the notch
    }
    if !open && w == notchW - 24 && h == notchH { w -= restInsetW; h -= restInsetH }   // at rest: smaller
    return CGSize(width: min(w, notchW + 2 * 270), height: min(h, notchH + 400))
}

struct IslandView: View {
    @ObservedObject var m: Model
    @ObservedObject var agenda = Agenda.shared
    @ObservedObject var theme = ThemeStore.shared
    @ObservedObject var layout = LayoutStore.shared
    @ObservedObject var meetings = Meetings.shared
    @ObservedObject var icons = IconStore.shared
    func tabLabel(_ id: String) -> String {
        return id == "shelf" && !m.shelf.isEmpty ? "Shelf \(m.shelf.count)" : tabName(id)
    }
    @ObservedObject var launcher = Launcher.shared
    @Namespace var tabNS          // the highlight slides from tab to tab
    @ObservedObject var appVolumes = AppVolumes.shared     // the Sound panel grows with the apps playing
    @AppStorage("size.open") var openSize = 150.0
    @AppStorage("size.popup") var popupSize = 1.0
    @AppStorage("popupStyle") var popupStyle = "small"         // small, medium, large
    @AppStorage("feat.artColours") var albumColours = true
    @AppStorage("closedWaveAnim") var closedWave = false   // bounce the bars on the closed notch too
    @AppStorage("feat.liveWave") var liveMode = false      // bars follow the real music
    @AppStorage("openWaveStatic") var openWaveStatic = true // keep the open-notch bars still by default
    @AppStorage("size.camGap") var camGapSetting = 6.0       // redraw when the spacing sliders move
    @AppStorage("size.outGap") var outGapSetting = 10.0
    @AppStorage("debug.white") var testWhite = false
    @AppStorage("look.ears") var earsSetting = true          // redraw the outline when the setting changes         // Settings > Layout: a white closed notch, to check it against the camera
    let screenNumber: CGDirectDisplayID
    let notchW: CGFloat
    let notchH: CGFloat
    var open: Bool { return m.islandHover && m.openScreen == screenNumber }
    var pill: Bool { return notchStyle(screenNumber) == "pill" }
    var body: some View {
        let sz = islandSize(m, notchW, notchH, screenNumber)
        let bar = open && tabsAtBottom()
        VStack(spacing: 0) {
            island
                .frame(width: sz.width + 16, height: bar ? sz.height - barGap : sz.height)   // +16 for the ears
                .shadow(color: Color.black.opacity(open ? 0.55 : 0), radius: 22, y: 10)
            if tabsAtBottom() {
                // Droppy-style: every tab in a small glass pill floating just under the notch.
                // Always there (invisible while closed) so its glass is ready the moment the notch opens.
                HStack(spacing: 2) {
                    ForEach(layout.left + layout.right) { t in IslandTab(m: m, id: t.id, icon: tabIcon(t.id), label: tabLabel(t.id), ns: tabNS) }
                }
                .padding(3)
                .background(ZStack { LiquidGlass(cornerRadius: 15, clear: true); Color.black.opacity(0.35) }.clipShape(Capsule()))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                .padding(.top, 8)
                .opacity(bar ? 1 : 0)
                .offset(y: bar ? 0 : -10)
                .allowsHitTesting(bar)
                .animation(notchAnimation(), value: bar)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(notchAnimation(), value: sz.width)        // style from Settings > Animations & Sounds
        .animation(notchAnimation(), value: sz.height)
    }

    // Light shining out of the album cover, behind the whole open notch.
    // It fades in from the top so there's no edge under the tabs.
    var coverLight: some View {
        GeometryReader { g in
            if open, m.islandTab == "music", feature("artColours"), m.glow > 0.01, !m.np.title.isEmpty, let img = m.cardArt {
                // where the cover sits: ears 8 + card padding 18 + half the 56px cover; below the tabs (and volume bar if shown)
                let cy: CGFloat = notchH + (m.volShow && m.toastText.isEmpty ? 34 : 0) + (meetings.next != nil ? 46 : 0) + 4 + 28
                AlbumLight(img: img, tint: m.tint, glow: m.glow, centre: CGPoint(x: 8 + 18 + 28, y: cy), size: g.size,
                           fadeTo: min(0.9, (notchH + 10) / max(g.size.height, 1)))
            }
        }
        .allowsHitTesting(false)
    }

    var island: some View {
        let playing = m.np.state == "playing"
        let toastC = !m.toastText.isEmpty && !open
        let volC = m.volShow && m.toastText.isEmpty && !open
        let drop = (toastC || volC) && popupStyle != "small"     // medium / large pop-ups drop below the notch
        let hasSong = !m.np.title.isEmpty
        // Each side of the camera gets an exact, fixed width. (Before, the two sides shared the space, so when one
        // side's icons were too wide for it, it took room from the other side and pushed the camera's gap off the
        // real camera, and the icons ended up under it.) Now the gap always sits exactly on the camera, and if
        // the icons are ever wider than their side, they spill outwards, never under the camera.
        let sideW = max(0, (islandSize(m, notchW, notchH, screenNumber).width - (notchW - 12)) / 2)
        return VStack(spacing: 0) {
            // top strip, either side of the notch
            HStack(spacing: 0) {
                HStack(spacing: 5) {
                    if open {
                        if !tabsAtBottom() {
                            ForEach(layout.left) { t in IslandTab(m: m, id: t.id, icon: tabIcon(t.id), label: tabLabel(t.id), ns: tabNS) }   // Settings > Notch Layout
                        }
                    }
                    else if toastC && !drop {
                        // the pop-up's icon, album art or app icon (Settings > Pop-ups > Style)
                        PopupIcon(m: m, size: m.toastArt ? 22 : 20, large: false)
                            .transition(popupTransition())
                    } else if volC && !drop {
                        HudPicture(m: m, size: 18) {
                            hudImage(m)
                                .font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                                .modifier(PopupSymbolFX(value: hudIcon(m), bounce: false))
                        }
                        .transition(.opacity)
                    } else {
                    if let start = m.callStart, !open {
                        // on a call: a green phone and how long it's been going
                        TimelineView(.periodic(from: Date(), by: 1)) { ctx in
                            HStack(spacing: 3) {
                                Image(systemName: "phone.fill").font(.system(size: 10, weight: .bold))
                                Text(mmss(ctx.date.timeIntervalSince(start))).font(mono(11.5, .semibold)).monospacedDigit()
                            }
                            .foregroundColor(Color.green)
                        }
                    }
                    if meetings.next != nil && m.timerEnd == nil && !open {
                        Image(systemName: "video.fill").font(.system(size: 10, weight: .bold)).foregroundColor(Color.blue)
                    }
                    if m.dlActive && !open {
                        Image(systemName: "arrow.down.circle.fill").font(.system(size: 11, weight: .bold)).foregroundColor(amber)
                        if m.dlFrac >= 0 && !open { Text("\(Int((m.dlFrac * 100).rounded()))%").font(mono(11, .semibold)).foregroundColor(amber) }
                    }
                    if m.camOn && !open { Image(systemName: "video.fill").font(.system(size: 10, weight: .bold)).foregroundColor(Color.green) }
                    if m.micMuted && !open { Image(systemName: "mic.slash.fill").font(.system(size: 10, weight: .bold)).foregroundColor(Color.red) }
                    else if m.micOn && !open { Image(systemName: "mic.fill").font(.system(size: 10, weight: .bold)).foregroundColor(Color.orange) }
                    if !m.focusMode.isEmpty && !open {
                        Image(systemName: focusIcon(m.focusMode)).font(.system(size: 11, weight: .bold)).foregroundColor(amber)
                    }
                    if !open && playing && layoutOn("closed.art"), let img = m.art {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                            .frame(width: 22, height: 22)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    } else if !open && playing && layoutOn("closed.art") {
                        Image(systemName: "music.note").font(.system(size: 12, weight: .bold)).foregroundColor(amber)
                    }
                    }
                }
                .background(GeometryReader { g in Color.clear.preference(key: SideWidthL.self, value: g.size.width) })
                .padding(.trailing, open ? 6 : camGap())
                .padding(.leading, ((toastC || volC) && !drop) ? 10 : 0)
                .frame(width: sideW, alignment: !open ? .trailing : .center)      // closed: next to the camera
                // THE CLOSED-NOTCH BUG: this gap was always notchW - 12 wide, but a closed notch with nothing on it is
                // narrower than that. The row stuck out past the island, and the island stretched to fit it, so it was
                // drawn wider than set and poked out beside the camera. Now the gap is never wider than the island.
                Color.clear.frame(width: min(notchW - 12, islandSize(m, notchW, notchH, screenNumber).width))
                // THE BUG: this side used to be a Group. When nothing showed on the right (no music, timer or pet),
                // a Group with nothing in it vanishes from the layout completely, so the gap for the camera slid
                // over to the right and the icons on the left ended up under the real camera. A ZStack with a
                // clear background is always there, so the camera gap stays exactly on the camera.
                ZStack {
                    Color.clear.frame(width: 0, height: 0)
                    if open {
                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            if !tabsAtBottom() {
                                ForEach(layout.right) { t in IslandTab(m: m, id: t.id, icon: tabIcon(t.id), label: tabLabel(t.id), ns: tabNS) }
                            }
                            Spacer(minLength: 0)
                            if layoutOn("cog") { SettingsCog().padding(.trailing, 6) }      // top-right of the open notch, in line with the tabs
                        }
                    } else if toastC && !drop {
                        HStack(spacing: 8) {
                            Text(toastTitle(m)).font(pfont(13, .semibold)).foregroundColor(.white).lineLimit(1).truncationMode(.tail)
                            if !m.toastDetail.isEmpty {
                                Text(m.toastDetail).font(pfont(12)).foregroundColor(popupDetailColour()).lineLimit(1).truncationMode(.tail)
                            }
                        }
                        .transition(.opacity)
                    } else if volC && !drop {
                        HStack(spacing: 6) {
                            PopupLevelBar(m: m, thick: 5).frame(width: 56)
                            Text(m.volMuted ? "Mute" : "\(Int((m.volLevel * 100).rounded()))").font(pfont(12, .semibold)).foregroundColor(.white)
                                .frame(width: 30, alignment: .leading)
                        }
                        .transition(.opacity)
                    } else if let end = m.timerEnd, !open {
                        TimelineView(.periodic(from: Date(), by: 1)) { ctx in
                            HStack(spacing: 3) {
                                Image(systemName: m.pomoOn ? (m.pomoBreak ? "cup.and.saucer.fill" : "leaf.fill") : "timer").font(.system(size: 10, weight: .bold))
                                Text(shortLeft(end.timeIntervalSince(ctx.date))).font(mono(12, .semibold))
                            }
                            .foregroundColor(amber)
                        }
                    } else if let meeting = meetings.next, !open {
                        TimelineView(.periodic(from: Date(), by: 5)) { ctx in
                            Text(meetingLeft(meeting.start, ctx.date)).font(mono(12, .semibold)).foregroundColor(Color.blue)
                        }
                    } else if petOn() && !open {
                        PetView(m: m, size: 13)       // dances while music plays, so it takes the waveform's place
                    } else if playing && !open && layoutOn("closed.wave") {
                        Waveform(hex: m.tintHex, live: closedWave && !m.paused, follow: liveMode && !m.saving && !m.paused).frame(width: 22, height: 16)
                            .id("\(closedWave)-\(liveMode)-\(m.saving)")      // rebuild the bars when the setting changes
                    }
                }
                .background(GeometryReader { g in Color.clear.preference(key: SideWidthR.self, value: g.size.width) })
                .padding(.leading, open ? 6 : camGap())
                .padding(.trailing, ((toastC || volC) && !drop) ? 10 : 0)
                .frame(width: sideW, alignment: !open ? .leading : .center)
            }
            .frame(height: notchH)

            // medium / large pop-ups, below the camera
            if drop {
                PopupDrop(m: m, large: popupStyle == "large")
                    .transition(popupTransition())
            }

            // next meeting, with Join
            if open, let meeting = meetings.next {
                MeetingCard(meeting: meeting).frame(height: 46)
            }

            // Mac volume
            if m.volShow && m.toastText.isEmpty && open {
                HStack(spacing: 10) {
                    HudPicture(m: m, size: 18) {
                        Image(systemName: hudIcon(m))
                            .font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    }
                    .frame(width: 20)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.18))
                            Capsule().fill(amber).frame(width: g.size.width * CGFloat(m.volMuted ? 0 : min(max(m.volLevel, 0), 1)))
                                .animation(.easeOut(duration: 0.18), value: m.volLevel)
                                .animation(.easeOut(duration: 0.18), value: m.volMuted)
                        }
                    }
                    .frame(width: 96, height: 5)
                    Text(m.volMuted ? "Mute" : "\(Int((m.volLevel * 100).rounded()))").font(mono(12, .semibold)).foregroundColor(.white)
                        .frame(width: 32, alignment: .trailing)
                }
                .frame(height: 34)
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
            }

            // hover: song card + controls
            if open {
                VStack(spacing: 10) {
                    if m.islandTab == "shelf" {
                        ShelfView(m: m)
                        if !m.clips.isEmpty { ClipRow(m: m) }
                    } else if m.islandTab == "tools" {
                        ToolsView(m: m)
                    } else if m.islandTab == "today" {
                        TodayView(m: m)
                    } else if m.islandTab == "notes" {
                        NotesView()
                    } else if m.islandTab == "game" {
                        GameView(m: m)
                    } else if m.islandTab == "stats" {
                        StatsView()
                    } else if m.islandTab == "calc" {
                        CalcView(m: m)
                    } else if m.islandTab == "emoji" {
                        EmojiView(m: m)
                    } else if m.islandTab == "prompter" {
                        PrompterView(m: m)
                    } else if m.islandTab == "weather" {
                        WeatherView()
                    } else if m.islandTab == "menubar" {
                        MenuBarView()
                    } else if m.islandTab == "translate" {
                        TranslateView(m: m)
                    } else if m.islandTab == "textactions" {
                        TextActionsView(m: m)
                    } else {
                    if hasSong {
                        HStack(spacing: 12) {
                          ZStack(alignment: .leading) {   // art + title slide sideways when the song changes
                          HStack(spacing: 12) {
                            Group {
                                if let img = m.cardArt {
                                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                                } else {
                                    Image(systemName: "music.note").font(.system(size: 16, weight: .bold))
                                        .foregroundColor(Color.black.opacity(0.8))
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .background(amber)
                                }
                            }
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .modifier(CoverGlow(img: m.cardArt, tint: m.tint, glow: m.glow, on: feature("artColours")))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.cardTitle).font(mono(13, .semibold)).foregroundColor(.white).lineLimit(1)
                                Text(m.cardArtist).font(mono(11.5)).foregroundColor(dim).lineLimit(1)
                                if !m.lyrics.isEmpty {
                                    TimelineView(.periodic(from: Date(), by: 0.5)) { ctx in
                                        let t = m.np.pos + (m.np.state == "playing" ? ctx.date.timeIntervalSince(m.npStamp) : 0)
                                        let line = m.lyricLine(at: t)
                                        Text(line.isEmpty ? "♪" : line)
                                            .font(mono(11, .medium)).foregroundColor(m.tint).lineLimit(1)
                                            .id(line)
                                            .transition(.opacity)
                                            .animation(.easeInOut(duration: 0.25), value: line)
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                          }
                          .id(m.cardTitle + "|" + m.cardArtist)
                          .transition(.asymmetric(
                              insertion: AnyTransition.move(edge: m.songFwd ? .trailing : .leading).combined(with: .opacity),
                              removal: AnyTransition.move(edge: m.songFwd ? .leading : .trailing).combined(with: .opacity)))
                          }
                          .frame(maxWidth: .infinity, alignment: .leading)
                          // Cuts off the song as it slides in and out, but only on the right: a plain .clipped()
                          // also cut the album glow into a hard-edged box round the cover (the "weird lines").
                          .mask(Rectangle().padding(EdgeInsets(top: -80, leading: -60, bottom: -80, trailing: 0)))
                            Spacer(minLength: 6)
                            HStack(spacing: 8) {   // everything from beside the notch moves down here when open
                                if !m.focusMode.isEmpty {
                                    Image(systemName: focusIcon(m.focusMode)).font(.system(size: 12, weight: .bold)).foregroundColor(amber)
                                }
                                if playing {
                                    Waveform(hex: m.tintHex, live: !openWaveStatic,
                                             follow: liveMode && !openWaveStatic && !m.saving)
                                        .frame(width: 22, height: 16)
                                        .id("\(playing)-\(openWaveStatic)-\(liveMode)-\(m.saving)")
                                }
                            }
                        }
                        .padding(.horizontal, 18)
                        if m.np.dur > 0 {
                            SongProgress(m: m).padding(.horizontal, 18)
                        }
                    }
                    if !hasSong {
                        Button(action: openCalendar) {
                            TimelineView(.periodic(from: Date(), by: 1)) { ctx in
                                VStack(spacing: 1) {
                                    Text(clockString(ctx.date, "HH:mm")).font(mono(22, .bold)).foregroundColor(.white)
                                    Text(clockString(ctx.date, "EEE d MMM")).font(mono(11)).foregroundColor(dim)
                                }
                                .contentShape(Rectangle())
                            }
                        }
                        .buttonStyle(Press())
                        .help("Open Calendar")
                    }
                    if m.dlActive {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.down.circle.fill").font(.system(size: 11, weight: .bold)).foregroundColor(amber)
                            Text(m.dlName).font(mono(11)).foregroundColor(.white).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 4)
                            Text(m.dlFrac >= 0 ? "\(Int((m.dlFrac * 100).rounded()))%" : "\(m.dlBytes / 1_000_000) MB")
                                .font(mono(11, .semibold)).foregroundColor(dim)
                        }
                        .padding(.horizontal, 18)
                    }
                    let showLike = m.canLike && layoutOn("music.like")
                    let showList = m.canPlaylist && layoutOn("music.playlist")
                    HStack(spacing: 10) {
                        // playlist on the left, heart on the right; if only one is shown, an empty space on the
                        // other side keeps play/pause in the middle
                        if showList {
                            SmallToggle(icon: "text.badge.plus", on: m.playlistPanel, tint: m.tint, help: "Add to a playlist") { m.togglePlaylistPanel() }
                        } else if showLike {
                            Color.clear.frame(width: 24, height: 24)
                        }
                        if layoutOn("music.shuffle") {
                            SmallToggle(icon: "shuffle", on: m.np.shuffle, tint: m.tint, help: "Shuffle") { m.toggleShuffle() }
                        }
                        IslandButton(icon: "backward.fill", tint: m.tint) { m.media("prev") }
                        IslandButton(icon: playing ? "pause.fill" : "play.fill", big: true, tint: m.tint) {
                            m.media(hasSong ? "playpause" : "resume")
                        }
                        IslandButton(icon: "forward.fill", tint: m.tint) { m.media("next") }
                            .onHover { h in
                                withAnimation(.easeOut(duration: 0.18)) { m.peekNext = h }
                                if h { m.refreshUpNext() }
                            }
                        if layoutOn("music.shuffle") {
                            SmallToggle(icon: m.np.repeatMode == "one" ? "repeat.1" : "repeat", on: m.np.repeatMode != "off", tint: m.tint,
                                        help: "Repeat (click again for one song)") { m.cycleRepeat() }
                        }
                        if showLike {
                            SmallToggle(icon: m.likeIcon, on: m.liked, tint: m.tint, help: m.likeHelp) { m.toggleLike() }
                        } else if showList {
                            Color.clear.frame(width: 24, height: 24)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .overlay(
                        Group {
                            if hasSong && layoutOn("music.date") {
                                Button(action: openCalendar) {
                                    TimelineView(.periodic(from: Date(), by: 60)) { ctx in
                                        HStack(spacing: 5) {
                                            Image(systemName: "calendar").font(.system(size: 10, weight: .bold)).foregroundColor(amber)
                                            Text(clockString(ctx.date, "EEE d MMM")).font(mono(11, .semibold)).foregroundColor(dim)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                }
                                .buttonStyle(Press())
                                .help("Open Calendar")
                                .padding(.leading, 18)
                            }
                        },
                        alignment: .leading)
                    .overlay(alignment: .trailing) {
                        if layoutOn("music.sound") {
                            SmallToggle(icon: "hifispeaker.2.fill", on: m.soundPanel, tint: m.tint, help: "Volumes and sound output") {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { m.soundPanel.toggle(); if m.soundPanel { m.playlistPanel = false } }
                                if m.soundPanel { m.refreshSound() }
                            }
                            .padding(.trailing, 18)
                        }
                    }
                    if m.soundPanel {
                        SoundPanel(m: m).transition(.opacity)
                    }
                    if m.playlistPanel {
                        PlaylistPanel(m: m).transition(.opacity)
                    }
                    if m.peekNext && !m.upNext.isEmpty {
                        let parts = m.upNext.components(separatedBy: "|")
                        HStack(spacing: 6) {
                            Text("Up next").font(mono(10.5, .semibold)).foregroundColor(m.tint)
                            Text(parts[0]).font(mono(11, .semibold)).foregroundColor(.white).lineLimit(1)
                            if parts.count > 1 && !parts[1].isEmpty {
                                Text("· " + parts[1]).font(mono(11)).foregroundColor(dim).lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 18)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 12)
                .modifier(CompactScale(k: compactScale()))     // Compact size: the same layout, drawn smaller
                .transition(.asymmetric(
                    insertion: AnyTransition.opacity.combined(with: .scale(scale: 0.94, anchor: .top)).animation(.easeOut(duration: 0.24).delay(0.1)),
                    removal: AnyTransition.opacity.animation(.easeIn(duration: 0.09))))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)   // keep content off the ears
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Group { if testWhite && !open { Color.white } })   // Settings > Layout > Test
        .background(coverLight)       // sits between the content and the black
        .background(IslandFill(open: open || (drop && glassPopups()), hovering: open, pill: pill, notchH: notchH, corner: open ? CGFloat(theme.active.corner) : ((!m.toastText.isEmpty || m.volShow) ? popupCorner() : 10)))   // the theme's background
        .overlay(Group { if let start = m.party, !open { NotchConfetti(start: start, top: notchH) } })
        .overlay(alignment: .top) {
            if m.prompterOn && !open && m.party == nil {
                PrompterStrip(height: 58).padding(.top, notchH + 2).padding(.horizontal, 30)
            }
        }
        .clipShape(IslandShape(pill: pill, bottom: open ? CGFloat(theme.active.corner) : ((!m.toastText.isEmpty || m.volShow) ? popupCorner() : 10)))
        .overlay(IslandEdge(open: open, corner: open ? CGFloat(theme.active.corner) : 10))   // the theme's edge
        .animation(.easeOut(duration: 0.5), value: m.artHex)
        .animation(contentAnimation(), value: m.toastText)
        .animation(contentAnimation(), value: m.volShow)
        .animation(contentAnimation(), value: open)
        .onChange(of: popupDropShowing()) { _, on in setPopupGlass(on) }
        // the real widths beside the camera (only while closed: open, the tab bar fills the space)
        // (pop-ups aren't measured: they have their own sizes, and their text squeezes to fit)
        .onPreferenceChange(SideWidthL.self) { v in
            if !model.islandHover && model.toastText.isEmpty && !model.volShow && abs(model.sideL - v) > 0.5 { model.sideL = v }
        }
        .onPreferenceChange(SideWidthR.self) { v in
            if !model.islandHover && model.toastText.isEmpty && !model.volShow && abs(model.sideR - v) > 0.5 { model.sideR = v }
        }
        .simultaneousGesture(TapGesture().onEnded {
            // Settings > Notch Layout > Opening: "On click"
            if !open && openMode() != "hover" { openNotchNow() }
        })
        .animation(notchAnimation(), value: m.party)
        .animation(notchAnimation(), value: m.prompterOn)
    }
}
