import AppKit
import SwiftUI

// Switching something off really stops it: its timer, watcher or listener is removed, not just hidden.
// Modules.sync() runs at launch and whenever a setting changes, and starts or stops each job to match.

// A repeating timer that only exists while something needs it
final class Job {
    private var timer: Timer? = nil
    private let normalEvery: TimeInterval
    private let reducedEvery: TimeInterval
    private var activeEvery: TimeInterval = 0
    private let work: () -> Void
    init(_ normalEvery: TimeInterval, reduced reducedEvery: TimeInterval? = nil, _ work: @escaping () -> Void) {
        self.normalEvery = normalEvery
        self.reducedEvery = reducedEvery ?? normalEvery
        self.work = work
    }
    private var every: TimeInterval { UserDefaults.standard.bool(forKey: "reducedBackground") ? reducedEvery : normalEvery }
    var running: Bool { return timer != nil }
    // returns true if this call started it or stopped it
    @discardableResult
    func set(_ on: Bool) -> Bool {
        if on == running && (!on || activeEvery == every) { return false }
        if running { timer?.invalidate(); timer = nil }
        if on {
            let t = Timer(timeInterval: every, repeats: true) { [work] _ in work() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
            activeEvery = every
        } else {
            activeEvery = 0
        }
        return true
    }
}

enum Modules {
    static let songs = Job(3, reduced: 5) { model.songTick() }
    static let clipboard = Job(0.6, reduced: 2) { model.checkClipboard() }
    static let system = Job(2, reduced: 5) { model.checkSystem() }              // mic, camera, downloads, live waveform
    // Calls are normally driven by app/microphone notifications. This is only
    // a safety net for apps that do not emit either notification.
    static let calls = Job(2, reduced: 60) { checkCall() }
    static let focus = Job(4, reduced: 10) { focusTick() }
    static let brightness = Job(0.3, reduced: 0.75) { brightnessTick() }
    static let volumeRetry = Job(10) { Modules.retryVolumeTap() }   // picks up the permission later
    static let fullScreen = Job(1.5, reduced: 10) { island.checkFullScreen() }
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
        startMicUsageWatcher()
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { _ in
                if model.islandOn && feature("callTimer") { checkCall() }
            }
        }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.async { Modules.sync() }     // a moment later, so every setting has its new value
        }
    }

    static func sync() {
        let notch = model.islandOn              // the main "MyNotch is on" switch
        let backgroundOn = notch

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
        system.set(backgroundOn && (downloads || micCam || wave))
        let staticOpen = UserDefaults.standard.object(forKey: "openWaveStatic") as? Bool ?? true
        let closedWave = UserDefaults.standard.bool(forKey: "closedWaveAnim")
        if changed("system", "\(notch) \(downloads) \(micCam) \(wave) \(staticOpen) \(closedWave)") {
            if !downloads { model.dlName = ""; model.dlActive = false }
            model.checkSystem()                 // applies the change straight away (and stops the sound listener)
        }

        // call timer (it can only notice a call while "Mic and camera in use" is on)
        let callTimer = feature("callTimer")
        if calls.set(backgroundOn && callTimer && micCam) && !calls.running && notch { checkCall() }     // ends or clears a running call
        if !callTimer && model.callStart != nil { model.callStart = nil }

        // Focus / Do Not Disturb
        let focusOn = feature("focus")
        if focus.set(backgroundOn && focusOn) && focus.running { lastFocusSeen = nil }
        if !focusOn { if !model.focusMode.isEmpty { model.focusMode = "" }; lastFocusSeen = nil }

        // brightness pop-up, and the volume and brightness keys
        let bright = feature("brightnessHUD")
        if brightness.set(backgroundOn && bright) && brightness.running { lastBright = screenBrightness() ?? -1 }
        if backgroundOn && (bright || feature("volumeKeys")) {
            installVolumeTap()
            volumeRetry.set(volTapPort == nil)
        } else {
            volumeRetry.set(false)
            removeVolumeTap()
        }

        // hide in full screen
        let hideFS = feature("hideFullscreen")
        fullScreen.set(backgroundOn && hideFS)
        if changed("fullScreen", "\(notch) \(hideFS)") && notch { island.checkFullScreen() }

        // new screenshots onto the shelf
        if notch && feature("screenshots") {
            // Follow the location set in macOS without requiring a restart.
            if shotSource == nil || shotFolderPath != screenshotFolder() {
                stopWatchingScreenshots()
                watchScreenshots()
            }
        }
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
        meetings.set(backgroundOn && meeting)
        if changed("meeting", "\(notch) \(meeting) \(Meetings.lead)") {
            if notch && meeting { Meetings.shared.tick() } else { Meetings.shared.clear() }
        }

        // weather tab, and the wallpaper check for the glass
        let simpleMode = UserDefaults.standard.bool(forKey: "simpleMode")
        if simpleMode && model.islandTab != "music" && model.islandTab != "shelf" { model.islandTab = "music" }
        let weatherTab = LayoutStore.shared.visible.contains("weather")
        if weather.set(backgroundOn && weatherTab && !simpleMode) && weather.running { WeatherStore.shared.refresh() }
        let adapt = UserDefaults.standard.object(forKey: "look.glassAdapt") as? Bool ?? true
        if wallpaper.set(backgroundOn && adapt && !simpleMode) && wallpaper.running { checkWallpaper() }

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
