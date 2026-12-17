import AppKit
import Carbon
import IOKit.ps
import UniformTypeIdentifiers

// MyNotch: turns the MacBook notch into a small control island.

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

// An Edit menu (never shown) so Cmd+V works in MyNotch's text boxes.
let mainMenu = NSMenu()
// The MyNotch menu (only seen while Settings is open)
let appItem = NSMenuItem()
let appMenu = NSMenu(title: "MyNotch")
appMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
appMenu.addItem(.separator())
appMenu.addItem(withTitle: "Quit MyNotch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
appItem.submenu = appMenu
mainMenu.addItem(appItem)
let editItem = NSMenuItem()
let editMenu = NSMenu(title: "Edit")
editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
editItem.submenu = editMenu
mainMenu.addItem(editItem)
app.mainMenu = mainMenu

let model = Model()
let menuBar = MenuBar()
let island = Island()
let btWatcher = BTWatcher()

// ---- macOS Focus watcher ----
var lastFocusSeen: String? = nil
func focusTick() {
    DispatchQueue.global().async {
        guard let f = currentFocus() else { return }
        DispatchQueue.main.async {
            if !feature("focus") { return }
            if lastFocusSeen != nil && f != model.focusMode { model.setFocusMode(f) }
            else if lastFocusSeen == nil { model.focusMode = f }   // first look: no pop-up
            lastFocusSeen = f
        }
    }
}

// ---- volume keys: handled here so macOS's own pop-up doesn't appear too (needs Accessibility) ----
var volTapPort: CFMachPort? = nil
var volTapSource: CFRunLoopSource? = nil
let volumeTap: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let t = volTapPort { CGEvent.tapEnable(tap: t, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    guard model.islandOn, island.panels.contains(where: { !$0.hiddenFS }), type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else {
        return Unmanaged.passUnretained(event)
    }
    let data = ns.data1
    let code = Int((data & 0xFFFF0000) >> 16)
    let down = (((data & 0xFFFF) & 0xFF00) >> 8) == 0xA
    let mods = ns.modifierFlags
    // brightness keys: MyNotch sets the brightness and shows it in the notch
    if (code == 2 || code == 3) && feature("brightnessHUD") && dsSet != nil && builtInDisplay() != nil {
        let fine = mods.contains(.option) && mods.contains(.shift)
        if down { _ = changeBrightness(by: Float(code == 2 ? 1 : -1) * (fine ? 1.0 / 64.0 : 1.0 / 16.0)) }
        return nil
    }
    // keyboard light keys: macOS changes it, the notch says so
    if (code == 21 || code == 22) && feature("brightnessHUD") {
        if down { DispatchQueue.main.async { model.toast(code == 21 ? "light.max" : "light.min", code == 21 ? "Keyboard light up" : "Keyboard light down") } }
        return Unmanaged.passUnretained(event)
    }
    guard feature("volumeKeys"), code == 0 || code == 1 || code == 7 else { return Unmanaged.passUnretained(event) }
    if mods.contains(.option) && !mods.contains(.shift) { return Unmanaged.passUnretained(event) }   // Option alone: macOS Sound settings
    if down { handleVolumeKey(code, fine: mods.contains(.option) && mods.contains(.shift)) }
    return nil
}
func installVolumeTap() {
    if volTapPort != nil { return }
    guard let t = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                    eventsOfInterest: CGEventMask(1 << 14), callback: volumeTap, userInfo: nil) else { return }
    volTapPort = t
    let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
    CGEvent.tapEnable(tap: t, enable: true)
    volTapSource = src
}
// Volume and Brightness pop-ups both off (or the notch hidden): let go of the keys completely
func removeVolumeTap() {
    guard let t = volTapPort else { return }
    volTapPort = nil                       // first, so the callback doesn't switch it back on
    CGEvent.tapEnable(tap: t, enable: false)
    if let src = volTapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
    CFMachPortInvalidate(t)
    volTapSource = nil
}
// the welcome tour asks for this on first launch; after that, a gentle reminder at launch if it's still off
if UserDefaults.standard.bool(forKey: "welcome.done") {
    _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)   // asks once
}
WelcomeWindow.showIfFirstTime()

// ---- instant song changes ----
// (with the notch hidden, only the mini player and lock screen widgets still need them)
func songsWanted() -> Bool { return model.islandOn || model.miniOn || feature("lockScreen") }
for (name, app) in [("com.spotify.client.PlaybackStateChanged", "Spotify"), ("com.apple.Music.playerInfo", "Music")] {
    DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name(name), object: nil, queue: .main) { n in
        // "Stopped" is also what a player says as it quits: don't ask it anything for a few seconds
        if (n.userInfo?["Player State"] as? String) == "Stopped" {
            Music.hush(app)
            model.np.state = "stopped"
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { if songsWanted() { model.refreshNow() } }
            return
        }
        if songsWanted() { model.refreshNow() }
    }
}
// Also hush a player the moment it starts quitting from the Dock or Cmd-Q
NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { n in
    let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
    for (app, bid) in Music.ids where bid == id { Music.hush(app, for: 3) }
}

// ---- pop-ups from your own scripts or apps: object = "symbol|text|detail" ----
DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("com.j04ft.mynotch.popup"), object: nil, queue: .main) { n in
    let p = (n.object as? String ?? "").components(separatedBy: "|")
    if p.count >= 2 && model.islandOn { model.toast(p[0], p[1], p.count > 2 ? p[2] : "") }
}

// ---- mynotch:// links, for Shortcuts automations ----
//   mynotch://focuson/Study   mynotch://focusoff   (Focus without Full Disk Access)
//   mynotch://timer/25        mynotch://popup/bell.fill/Hello/detail
final class LinkHandler: NSObject {
    @objc func handle(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: text), let cmd = url.host?.lowercased() else { return }
        let extra = url.pathComponents.filter { $0 != "/" }.map { $0.removingPercentEncoding ?? $0 }
        switch cmd {
        case "focuson": if !feature("focus") { return }
            model.setFocusMode(extra.first ?? "focus"); lastFocusSeen = model.focusMode
        case "focusoff": if !feature("focus") { return }
            model.setFocusMode(""); lastFocusSeen = ""
        case "timer": if let n = Int(extra.first ?? ""), n > 0 { model.startTimer(min(n, 1440)) } else { model.cancelTimer() }     // 24 hours at most
        case "popup": if extra.count >= 2 { model.toast(extra[0], extra[1], extra.count > 2 ? extra[2] : "") }
        default: break
        }
    }
}
let linkHandler = LinkHandler()
NSAppleEventManager.shared().setEventHandler(linkHandler, andSelector: #selector(LinkHandler.handle(_:withReplyEvent:)),
                                             forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))

// ---- brightness changed some other way (Control Centre, a slider): show it too ----
var lastBright: Float = screenBrightness() ?? -1
func brightnessTick() {
    guard feature("brightnessHUD"), model.islandOn, let b = screenBrightness() else { return }
    if lastBright >= 0 && abs(b - lastBright) >= 0.02 { model.showLevel("brightness", b) }
    lastBright = b
}

// ---- lock screen widget (experimental) ----
DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
    LockWidget.shared.locked()
}
DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in
    LockWidget.shared.unlocked()
}

var capsMonitors: [Any] = []
func watchCaps(_ on: Bool) {
    if on == !capsMonitors.isEmpty { return }
    if on {
        capsOn = NSEvent.modifierFlags.contains(.capsLock)
        if let g = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: { e in capsChanged(e) }) { capsMonitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { e in capsChanged(e); return e }) { capsMonitors.append(l) }
    } else {
        for m in capsMonitors { NSEvent.removeMonitor(m) }
        capsMonitors = []
    }
}

var powerSource: CFRunLoopSource? = nil
func watchPower(_ on: Bool) {
    if on == (powerSource != nil) { return }
    if on {
        lastAC = powerNow()?.ac
        if let src = IOPSNotificationCreateRunLoopSource({ _ in DispatchQueue.main.async { powerChanged() } }, nil)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
            powerSource = src
        }
    } else if let src = powerSource {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .defaultMode)
        powerSource = nil
    }
}
startExtras()      // battery saver, folder watching

// ---- keyboard shortcuts ----
// Ctrl+Opt+A mutes the mic · Ctrl+Opt+V clipboard · Ctrl+Opt+C actions for the selected text · Ctrl+Opt+Space the Action Ring
var hotkeySpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
InstallEventHandler(GetApplicationEventTarget(), { _, ev, _ in
    var hk = EventHotKeyID()
    GetEventParameter(ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                      MemoryLayout<EventHotKeyID>.size, nil, &hk)
    let id = hk.id
    DispatchQueue.main.async { hotkeyPressed(id) }
    return noErr
}, 1, &hotkeySpec, nil, nil)
Hotkeys.start()       // which keys each one uses (changeable in Settings > Shortcuts): Hotkeys.swift
PermissionCheck.afterLaunch()   // after an update: are the permissions still working? (PermissionCheck.swift)
startBatch2()       // wallpaper brightness, weather, resting while locked
Modules.start()     // starts only the background jobs that are switched on (Modules.swift)

if island.win == nil {
    DispatchQueue.main.async { menuBar.say("No notch found. Turn on \"Draw a notch on screens without one\" in Settings > Layout to use MyNotch on this screen.") }
}

app.run()
