import AppKit
import SwiftUI

// Switching something off really stops it: its timer, watcher or listener is removed, not just hidden.
// Modules.sync() runs at launch and whenever a setting changes, and starts or stops each job to match.

// A repeating timer that only exists while something needs it
final class Job {
    private var timer: Timer? = nil
    private let every: TimeInterval
    private let work: () -> Void
    init(_ every: TimeInterval, _ work: @escaping () -> Void) { self.every = every; self.work = work }
    var running: Bool { return timer != nil }
    // returns true if this call started it or stopped it
    @discardableResult
    func set(_ on: Bool) -> Bool {
        if on == running { return false }
        if on {
            let t = Timer(timeInterval: every, repeats: true) { [work] _ in work() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else {
            timer?.invalidate()
            timer = nil
        }
        return true
    }
}

enum Modules {
    static let songs = Job(3) { model.songTick() }
    static let clipboard = Job(0.6) { model.checkClipboard() }
    static let system = Job(2) { model.checkSystem() }              // mic, camera, downloads, live waveform
    static let calls = Job(2) { checkCall() }
    static let focus = Job(4) { focusTick() }
    static let brightness = Job(0.3) { brightnessTick() }
    static let volumeRetry = Job(10) { Modules.retryVolumeTap() }   // picks up the permission later
    static let fullScreen = Job(1.5) { island.checkFullScreen() }
    static let weather = Job(600) { WeatherStore.shared.refresh() }
    static let wallpaper = Job(600) { checkWallpaper() }
    static let meetings = Job(20) { Meetings.shared.tick() }

    static func retryVolumeTap() {
        installVolumeTap()
        if volTapPort != nil { volumeRetry.set(false) }
    }

    private static var last: [String: String] = [:]
    // true when the value is different from last time (also the first time)
    private static func changed(_ key: String, _ value: String) -> Bool {
        if last[key] == value { return false }
        last[key] = value
        return true
    }
    // true only at the moment something goes from on to off
    private static func turnedOff(_ key: String, _ on: Bool) -> Bool {
        let was = last[key]
        last[key] = on ? "on" : "off"
        return was == "on" && !on
    }

    static func start() {
        sync()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.async { Modules.sync() }     // a moment later, so every setting has its new value
        }
    }

    static func sync() {
        let notch = model.islandOn              // the main "MyNotch is on" switch

        // the notch itself
        island.watchMouse(notch)
        island.updateVisible()
        if songs.set(notch) && notch { model.refreshNow() }

        // clipboard history (keeps collecting while the notch is hidden, as before)
        if feature("clipboard") {
            if !clipboard.running { model.pbCount = NSPasteboard.general.changeCount }   // don't pick up what you copied while it was off
            clipboard.set(true)
        } else {
            clipboard.set(false)
            model.forgetClips()
        }

        // mic and camera dots, downloads, live waveform
        let downloads = feature("downloads"), micCam = feature("micCam"), wave = feature("liveWave")
        system.set(notch && (downloads || micCam || wave))
        if changed("system", "\(notch) \(downloads) \(micCam) \(wave)") {
            if !downloads { model.dlName = ""; model.dlActive = false }
            model.checkSystem()                 // applies the change straight away (and stops the sound listener)
        }

        // call timer (it can only notice a call while "Mic and camera in use" is on)
        let callTimer = feature("callTimer")
        if calls.set(notch && callTimer && micCam) && !calls.running && notch { checkCall() }     // ends or clears a running call
        if !callTimer && model.callStart != nil { model.callStart = nil }

        // Focus / Do Not Disturb
        let focusOn = feature("focus")
        if focus.set(notch && focusOn) && focus.running { lastFocusSeen = nil }
        if !focusOn { if !model.focusMode.isEmpty { model.focusMode = "" }; lastFocusSeen = nil }

        // brightness pop-up, and the volume and brightness keys
        let bright = feature("brightnessHUD")
        if brightness.set(notch && bright) && brightness.running { lastBright = screenBrightness() ?? -1 }
        if notch && (bright || feature("volumeKeys")) {
            installVolumeTap()
            volumeRetry.set(volTapPort == nil)
        } else {
            volumeRetry.set(false)
            removeVolumeTap()
        }

        // hide in full screen
        let hideFS = feature("hideFullscreen")
        fullScreen.set(notch && hideFS)
        if changed("fullScreen", "\(notch) \(hideFS)") && notch { island.checkFullScreen() }

        // new screenshots onto the shelf
        if notch && feature("screenshots") { if shotSource == nil { watchScreenshots() } }
        else { stopWatchingScreenshots() }

        // Caps Lock
        watchCaps(notch && feature("caps"))

        // Bluetooth devices and AirPods
        if notch && (feature("btPopups") || feature("airpods")) { btWatcher.start() } else { btWatcher.stop() }

        // charging, low battery and battery saver (macOS tells us, nothing is polled)
        let saver = UserDefaults.standard.object(forKey: "saver.auto") as? Bool ?? true
        watchPower(saver || feature("battery") || feature("lowBattery"))
        if changed("saver", "\(saver)") { Saver.check() }

        // next meeting countdown
        let meeting = feature("meeting")
        meetings.set(notch && meeting)
        if changed("meeting", "\(notch) \(meeting) \(Meetings.lead)") {
            if notch && meeting { Meetings.shared.tick() } else { Meetings.shared.clear() }
        }

        // weather tab, and the wallpaper check for the glass
        let weatherTab = LayoutStore.shared.visible.contains("weather")
        if weather.set(notch && weatherTab) && weather.running { WeatherStore.shared.refresh() }
        let adapt = UserDefaults.standard.object(forKey: "look.glassAdapt") as? Bool ?? true
        if wallpaper.set(notch && adapt) && wallpaper.running { checkWallpaper() }

        // update pop-ups
        if feature("updateAlerts") { UpdateAlert.shared.start() } else { UpdateAlert.shared.stop() }

        // lyrics
        if feature("lyrics") {
            if changed("lyrics", "on") { model.loadLyrics(model.np) }
        } else {
            last["lyrics"] = "off"
            if !model.lyricsFor.isEmpty { model.lyricsFor = ""; model.lyrics = [] }
        }

        // lock screen widgets
        if !feature("lockScreen") { LockWidget.shared.switchOff() }

        // Tools buttons you hide, and the sound panel: stop whatever they had running
        let tools = LayoutStore.shared.shownTools
        if turnedOff("tool.awake", tools.contains("awake")) && model.awake { model.toggleAwake() }
        if turnedOff("tool.mirror", tools.contains("mirror")) { model.mirrorOn = false }
        if turnedOff("tool.mini", tools.contains("mini")) && model.miniOn { MiniPlayer.shared.toggle() }
        if turnedOff("tool.pomodoro", tools.contains("pomodoro")) && model.pomoOn { Pomo.shared.stop() }
        if turnedOff("tool.prompter", tools.contains("prompter")) {
            if model.prompterOn { Prompter.shared.stop() }
            if model.islandTab == "prompter" { model.islandTab = "tools" }
        }
        if turnedOff("music.sound", layoutOn("music.sound")) { AppVolumes.shared.switchOff() }
    }
}
