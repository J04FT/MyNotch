import SwiftUI
import AppKit
import Combine

final class Island: NSObject {
    var win: NSPanel? = nil
    var notchW: CGFloat = 0
    var notchH: CGFloat = 0
    var screen: NSScreen? = nil
    var monitors: [Any] = []
    var sub: AnyCancellable? = nil
    var leaveWork: DispatchWorkItem? = nil
    var openWork: DispatchWorkItem? = nil
    var dragCountAtDown = NSPasteboard(name: .drag).changeCount
    var pullAcc: CGFloat = 0
    var lastMouseCheck = Date.distantPast

    // Open the notch (from hovering, a click, a pull down, or a shortcut)
    func openNotch(tab: String? = nil, keep: Bool = false) {
        guard let w = win, model.islandOn, !hiddenFS else { return }
        w.ignoresMouseEvents = false
        if let t = tab { model.islandTab = t } else { LayoutStore.shared.prepareOpen(model) }
        if keep {
            // opened by a keyboard shortcut: stays open until you move into it and out again (or 10 s pass)
            model.keepOpen = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                if model.keepOpen { model.keepOpen = false; withAnimation(notchAnimation()) { model.islandHover = false }; w.ignoresMouseEvents = true }
            }
        }
        withAnimation(notchAnimation()) { model.islandHover = true }
        grabGlassFocus(w)
    }
    var dragOpenWork: DispatchWorkItem? = nil
    let maxW: CGFloat = 2 * 280
    let maxH: CGFloat = 420

    var screenKey = ""
    var hiddenFS = false       // hidden because an app is full screen

    override init() {
        super.init()
        setup()
        sub = model.$islandOn.sink { [weak self] _ in DispatchQueue.main.async { self?.updateVisible() } }
        // Screens plugged in / unplugged / rearranged, or the setting changed: pick the screen again
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.setup() }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.setup() }
        // Full screen apps: checked when you switch desktop (and now and then, by Modules.swift)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { if model.islandOn { self?.checkFullScreen() } }
        }
    }

    // Watching the mouse and trackpad: only while the notch is switched on
    func watchMouse(_ on: Bool) {
        if !on {
            for m in monitors { NSEvent.removeMonitor(m) }
            monitors = []
            openWork?.cancel(); openWork = nil
            leaveWork?.cancel(); leaveWork = nil
            dragOpenWork?.cancel(); dragOpenWork = nil
            win?.ignoresMouseEvents = true
            if model.islandHover { model.islandHover = false }
            return
        }
        if !monitors.isEmpty { return }
        // Watch the mouse (only when it moves, so it costs nothing at rest)
        let handler: (NSEvent) -> Void = { [weak self] _ in self?.mouseMoved() }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: handler) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { e in handler(e); return e }) { monitors.append(l) }
        // Two-finger swipe on the notch: left = next track, right = previous
        // remember the drag clipboard when the mouse goes down, to tell clicks from file drags
        let down: (NSEvent) -> Void = { [weak self] _ in self?.dragCountAtDown = NSPasteboard(name: .drag).changeCount }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown], handler: down) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown], handler: { e in down(e); return e }) { monitors.append(l) }
        if let sw = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel], handler: { [weak self] e in self?.scrolled(e); return e }) { monitors.append(sw) }
    }

    // Which screen gets the notch: the menu bar screen. If that screen has no camera notch
    // (like an external monitor), MyNotch draws its own, unless that's switched off in Settings.
    func setup() {
        let notched = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 })
        let primary = NSScreen.screens.first
        let builtIn = NSScreen.screens.first { screen in
            guard let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return CGDisplayIsBuiltin(CGDirectDisplayID(n.uint32Value)) != 0
        }
        let targetChoice = UserDefaults.standard.string(forKey: "display.target") ?? "automatic"
        var target: NSScreen? = nil
        var fake = false
        if targetChoice == "builtIn" { target = builtIn ?? notched }
        else if targetChoice == "external" { target = NSScreen.screens.first { $0 != builtIn } }
        else if feature("externalNotch"), let p = primary, p.safeAreaInsets.top == 0 { target = p; fake = true }
        else if let n = notched { target = n }
        else if feature("externalNotch"), let p = primary { target = p; fake = true }
        if let t = target, t.safeAreaInsets.top == 0 { fake = true }
        let key = target.map { "\($0.frame)|\(fake)" } ?? "none"
        if key == screenKey { return }
        screenKey = key
        win?.orderOut(nil)
        win = nil
        screen = nil
        model.islandHover = false
        guard let sc = target else { return }
        if !fake, let l = sc.auxiliaryTopLeftArea, let r = sc.auxiliaryTopRightArea {
            notchW = sc.frame.width - l.width - r.width + 24   // + a safety gap each side: the camera cutout has rounded corners
            notchH = sc.safeAreaInsets.top
        } else {
            let bar = sc.frame.maxY - sc.visibleFrame.maxY       // menu bar height on this screen
            notchW = sizeSetting("fake", 180) + 24
            notchH = bar > 0 ? bar : 24
        }
        screen = sc
        let W = notchW + maxW, H = notchH + maxH
        let dx = notchStyle() == "pill" ? CGFloat(UserDefaults.standard.double(forKey: pillSettingKey("offset.x"))) : 0
        let dy = notchStyle() == "pill" ? CGFloat(UserDefaults.standard.double(forKey: pillSettingKey("offset.y"))) : 0
        let w = KeyPanel(contentRect: NSRect(x: sc.frame.midX - W / 2 + dx, y: sc.frame.maxY - H + dy, width: W, height: H),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        w.contentView = nil
        win = w
        updateVisible()
    }

    func reposition() {
        guard let w = win, let sc = screen, notchStyle() == "pill" else { return }
        let dx = CGFloat(UserDefaults.standard.double(forKey: pillSettingKey("offset.x")))
        let dy = CGFloat(UserDefaults.standard.double(forKey: pillSettingKey("offset.y")))
        w.setFrameOrigin(NSPoint(x: sc.frame.midX - w.frame.width / 2 + dx, y: sc.frame.maxY - w.frame.height + dy))
    }

    func refreshPill() {
        screenKey = ""
        setup()
    }

    func pillSettingKey(_ name: String) -> String {
        let id = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        return "pill.\(id).\(name)"
    }

    func updateVisible() {
        guard let w = win else { return }
        // Switched off: throw the drawing away too, so its animations and clocks stop. Made again when it's back on.
        if !model.islandOn { w.contentView = nil }
        else if !(w.contentView is NSHostingView<IslandView>) {
            let host = NSHostingView(rootView: IslandView(m: model, notchW: notchW, notchH: notchH))
            host.sizingOptions = []          // never let the content stretch the window (that pushed the notch off-centre)
            w.contentView = host
        }
        if model.islandOn && !hiddenFS { if !w.isVisible { w.orderFrontRegardless() } } else { w.orderOut(nil) }
    }

    // Is the app in front filling this whole screen (a full screen video or game)?
    func checkFullScreen() {
        var hide = false
        if feature("hideFullscreen"), let sc = screen, let app = NSWorkspace.shared.frontmostApplication,
           app.processIdentifier != ProcessInfo.processInfo.processIdentifier, app.bundleIdentifier != "com.apple.finder",
           let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            let topH = NSScreen.screens.first?.frame.height ?? sc.frame.height
            let want = CGRect(x: sc.frame.minX, y: topH - sc.frame.maxY, width: sc.frame.width, height: sc.frame.height)
            for info in list {
                guard (info[kCGWindowOwnerPID as String] as? Int32) == app.processIdentifier,
                      (info[kCGWindowLayer as String] as? Int) == 0,
                      let b = info[kCGWindowBounds as String] as? [String: Any],
                      let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { continue }
                if abs(r.minX - want.minX) < 1 && abs(r.minY - want.minY) < 1 && r.width >= want.width - 1 && r.height >= want.height - 1 {
                    hide = true
                    break
                }
            }
        }
        if hide != hiddenFS {
            hiddenFS = hide
            if hide { model.islandHover = false }
            updateVisible()
        }
    }

    var swipeAcc: CGFloat = 0
    var swipeDone = false
    var volAcc: CGFloat = 0

    func nudgeVolume(_ dir: Int) {
        guard let (v, _, dev) = macVolume() else { return }
        setMacLevel(dev, v + Float(dir) / 64.0)
        model.checkVolume()
    }
    // Each trackpad gesture picks ONE job: sideways = change song, up/down = volume.
    // It decides from the first bit of movement and sticks with it, so a slightly
    // diagonal swipe never nudges the volume by mistake.
    var axis = 0            // 0 = not decided yet, 1 = sideways, 2 = up/down
    var axisX: CGFloat = 0
    var axisY: CGFloat = 0
    var vDone = false
    func scrolled(_ e: NSEvent) {
        guard model.islandOn, islandRect().insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) else { return }
        // closed and not opening on hover: pull down on the notch to open it
        if !model.islandHover && openMode() != "hover" {
            if e.phase == .began { pullAcc = 0 }
            let down = e.isDirectionInvertedFromDevice ? e.scrollingDeltaY : -e.scrollingDeltaY
            pullAcc += down
            if pullAcc > 25 { pullAcc = 0; openNotch() }
            return
        }
        if e.phase == .began || e.phase == .mayBegin { swipeAcc = 0; swipeDone = false; vDone = false; volAcc = 0; axis = 0; axisX = 0; axisY = 0 }
        if e.phase == .ended || e.phase == .cancelled { swipeAcc = 0; swipeDone = false; vDone = false; axis = 0; axisX = 0; axisY = 0; return }
        if !e.momentumPhase.isEmpty { return }                     // ignore the glide after lifting fingers

        var up = e.isDirectionInvertedFromDevice ? -e.scrollingDeltaY : e.scrollingDeltaY   // + = fingers moved up
        if UserDefaults.standard.bool(forKey: "gest.invert") { up = -up }
        if !e.hasPreciseScrollingDeltas {                          // mouse wheel: one notch = one volume step
            if up != 0 && gestSetting("wheel", "volume") == "volume" { nudgeVolume(up > 0 ? 1 : -1) }
            return
        }
        if axis == 0 {
            axisX += abs(e.scrollingDeltaX)
            axisY += abs(e.scrollingDeltaY)
            if axisX + axisY < 8 { return }                        // wait until it's clear which way
            axis = axisX >= axisY * 0.8 ? 1 : 2                    // lean towards "sideways" for swipes
        }
        let distance = 45 / CGFloat(gestNumber("swipeSens"))       // how far a swipe has to go (Settings > Gestures)
        if axis == 2 {
            let mode = gestSetting("vertical", "volume")
            volAcc += up
            if mode == "volume" {
                let step = 6 / CGFloat(gestNumber("volSpeed"))
                while abs(volAcc) >= step {
                    nudgeVolume(volAcc > 0 ? 1 : -1)
                    volAcc -= volAcc > 0 ? step : -step
                }
            } else if mode == "actions" && !vDone && abs(volAcc) > distance {
                vDone = true
                doGesture(volAcc > 0 ? gestSetting("up", "playpause") : gestSetting("down", "none"))
            }
            return
        }
        let finger = e.isDirectionInvertedFromDevice ? e.scrollingDeltaX : -e.scrollingDeltaX   // + = fingers moved right
        swipeAcc += finger
        if !swipeDone && abs(swipeAcc) > distance {
            swipeDone = true
            doGesture(swipeAcc < 0 ? gestSetting("left", "next") : gestSetting("right", "prev"))
        }
    }

    // The island's current rectangle on screen
    // the real camera notch (plus a little either side), in the menu bar's coordinates: menu bar icons in here are covered
    func notchRect() -> NSRect {
        guard let sc = screen, notchW > 0 else { return .zero }
        let w = notchW - 24 + 40
        return NSRect(x: sc.frame.midX - w / 2, y: 0, width: w, height: notchH)
    }

    func islandRect() -> NSRect {
        guard let sc = screen else { return .zero }
        var sz = islandSize(model, notchW, notchH)
        if !model.islandHover && sz.width == notchW - 24 - restInsetW && sz.height == notchH - restInsetH { sz.width += restInsetW; sz.height += restInsetH }   // resting notch is drawn smaller, but is as easy to hit
        return NSRect(x: sc.frame.midX - sz.width / 2, y: sc.frame.maxY - sz.height, width: sz.width, height: sz.height)
    }

    func mouseMoved() {
        guard model.islandOn, !hiddenFS, let w = win else { return }
        // Global mouse monitors can deliver hundreds of events per second.
        // Hovering the notch does not need that resolution.
        let now = Date()
        guard now.timeIntervalSince(lastMouseCheck) >= (1.0 / 60.0) else { return }
        lastMouseCheck = now
        // SwiftUI context menus are separate pop-up windows. Scrolling one
        // should not look like the pointer leaving the notch.
        if NSApp.windows.contains(where: { $0.isVisible && $0.level == .popUpMenu }) {
            leaveWork?.cancel(); leaveWork = nil
            return
        }
        let p = NSEvent.mouseLocation
        let inside = islandRect().insetBy(dx: -4, dy: -4).contains(p)
        // a real drag only: the drag clipboard changes when you start dragging a file, but not when you just click
        let dragging = (NSEvent.pressedMouseButtons & 1) != 0 && NSPasteboard(name: .drag).changeCount != dragCountAtDown
        if inside {
            leaveWork?.cancel(); leaveWork = nil
            if !model.islandHover {
                if dragging {
                    // Dragging something past the notch (e.g. a fresh screenshot on its way to another app):
                    // only open the shelf if you actually stop on the notch, so a quick pass never gets grabbed.
                    w.ignoresMouseEvents = true
                    if dragOpenWork == nil {
                        let work = DispatchWorkItem { [weak self] in
                            self?.dragOpenWork = nil
                            guard let me = self, me.islandRect().insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) else { return }
                            me.win?.ignoresMouseEvents = false
                            withAnimation(notchAnimation()) {
                                model.islandTab = "shelf"
                                model.islandHover = true
                            }
                        }
                        dragOpenWork = work
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
                    }
                    return
                }
                w.ignoresMouseEvents = false
                // Settings > Notch Layout > Opening: on hover (after a delay you choose), or only on click / pull down
                if openMode() == "click" { return }
                let delay = UserDefaults.standard.double(forKey: "open.delay")
                if delay <= 0.01 { openNotch() }
                else if openWork == nil {
                    let work = DispatchWorkItem { [weak self] in
                        self?.openWork = nil
                        guard let me = self, me.islandRect().insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) else { return }
                        me.openNotch()
                    }
                    openWork = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
                }
            } else {
                w.ignoresMouseEvents = false
            }
        } else {
            dragOpenWork?.cancel(); dragOpenWork = nil
            openWork?.cancel(); openWork = nil
            if !model.keepOpen { w.ignoresMouseEvents = true }
        }
        if inside && model.keepOpen { model.keepOpen = false }      // opened by a shortcut: now it closes normally
        if !inside && model.islandHover && leaveWork == nil && !model.keepOpen {
            // small delay so brushing past the edge doesn't snap it shut
            let work = DispatchWorkItem { [weak self] in
                self?.leaveWork = nil
                guard let me = self else { return }
                if !me.islandRect().insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) {
                    withAnimation(notchAnimation()) { model.islandHover = false }
                    me.win?.ignoresMouseEvents = true
                }
            }
            leaveWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
        }
    }
}

// A panel that can take typing (for the Notes tab) without bringing MyNotch to the front
// Your idea: do what a click does as the notch opens. macOS only draws the glass properly once the
// notch's window is the "focused" one, which normally only happens when you click it. So while it's
// open (with glass on) it becomes focused straight away, and when it closes, focus goes straight
// back to the app you were using.
var glassFocus = false
var glassPrevApp: NSRunningApplication? = nil
func grabGlassFocus(_ w: NSWindow) {
    guard glassActive(), UserDefaults.standard.object(forKey: "look.glassClick") as? Bool ?? true else { return }
    let front = NSWorkspace.shared.frontmostApplication
    if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier { glassPrevApp = front }
    glassFocus = true
    w.makeKey()
}
func releaseGlassFocus() {
    guard glassFocus else { return }
    glassFocus = false
    if let w = island.win, w.isKeyWindow { w.resignKey() }
    glassPrevApp?.activate()            // your typing goes back where it was
    glassPrevApp = nil
}

// (inside the notch's own view, "island" means the drawing, so this reaches the window)
func openNotchNow() { island.openNotch() }

func openMode() -> String { return UserDefaults.standard.string(forKey: "open.mode") ?? "hover" }

// Drop-down pop-ups get the same "click" as the open notch (see grabGlassFocus), because macOS only draws
// the glass properly in the focused window. A pop-up can arrive while you're typing, so if you've pressed a
// key in the last couple of seconds it doesn't take focus (that pop-up's glass is a little flatter instead).
func setPopupGlass(_ on: Bool) {
    guard let w = island.win else { return }
    if on {
        guard UserDefaults.standard.object(forKey: "look.popupWake") as? Bool ?? true, !glassFocus else { return }
        let sinceKey = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        if sinceKey < 2 { return }
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier { glassPrevApp = front }
        glassFocus = true
        w.makeKey()
    } else if !model.islandHover {
        releaseGlassFocus()
    }
}

final class KeyPanel: NSPanel {
    // While the Notes tab or calculator is open (for typing), or briefly for the glass (see above)
    override func mouseDown(with event: NSEvent) {
        if !model.islandHover && openMode() != "hover" { island.openNotch(); return }
        super.mouseDown(with: event)
    }
    override var canBecomeKey: Bool { return ["notes", "calc", "translate"].contains(model.islandTab) || glassFocus }
    override var canBecomeMain: Bool { return false }
}

// Sizes from Settings > Appearance > Size
func sizeSetting(_ key: String, _ def: Double) -> CGFloat {
    let v = UserDefaults.standard.double(forKey: "size." + key)
    return CGFloat(v > 0 ? v : def)
}
