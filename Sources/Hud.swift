import SwiftUI
import AppKit
import CoreAudio

// ---- screen brightness (the built-in display) ----
// Uses Apple's DisplayServices, looked up while running so nothing breaks if it's ever missing.
typealias DSGet = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
typealias DSSet = @convention(c) (UInt32, Float) -> Int32
let displayServices = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
let dsGet: DSGet? = dlsym(displayServices, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: DSGet.self) }
let dsSet: DSSet? = dlsym(displayServices, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: DSSet.self) }

func builtInDisplay() -> UInt32? {
    var ids = [CGDirectDisplayID](repeating: 0, count: 8)
    var n: UInt32 = 0
    CGGetActiveDisplayList(8, &ids, &n)
    return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 }
}
func screenBrightness() -> Float? {
    guard let get = dsGet, let d = builtInDisplay() else { return nil }
    var b: Float = 0
    return get(d, &b) == 0 ? b : nil
}
// Returns false if it couldn't (then the key is left for macOS to handle)
func changeBrightness(by step: Float) -> Bool {
    guard let set = dsSet, let d = builtInDisplay(), let b = screenBrightness() else { return false }
    let v = min(max(b + step, 0), 1)
    if set(d, v) != 0 { return false }
    model.showLevel("brightness", v)
    return true
}

// Icon for the level pop-up (volume, brightness or keyboard light)
func hudIcon(_ m: Model) -> String {
    switch m.hudKind {
    case "brightness": return m.volLevel < 0.5 ? "sun.min.fill" : "sun.max.fill"
    case "keyboard": return m.volLevel < 0.5 ? "light.min" : "light.max"
    default:
        if m.volMuted || m.volLevel < 0.005 { return "speaker.slash.fill" }
        return m.volLevel < 0.34 ? "speaker.wave.1.fill" : (m.volLevel < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill")
    }
}

// ---- audio outputs (speakers, headphones, AirPods...) ----
struct AudioOutput: Identifiable {
    let id: AudioDeviceID
    let name: String
}

func audioOutputs() -> [AudioOutput] {
    var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size) == noErr else { return [] }
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids) == noErr else { return [] }
    var out: [AudioOutput] = []
    for id in ids {
        var s = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeOutput, mElement: 0)
        var ss: UInt32 = 0
        if AudioObjectGetPropertyDataSize(id, &s, 0, nil, &ss) != noErr || ss == 0 { continue }     // no outputs
        var n = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var name: Unmanaged<CFString>? = nil
        var ns = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &n, 0, nil, &ns, &name) == noErr, let nm = name?.takeRetainedValue() as String? else { continue }
        if nm.hasPrefix("CADefaultDevice") { continue }
        out.append(AudioOutput(id: id, name: nm))
    }
    return out
}

func setOutput(_ id: AudioDeviceID) {
    var dev = id
    for sel in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] {
        var a = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &dev)
    }
}

// ---- Spotify / Music's own volume (the closest macOS allows to "volume per app") ----
func playerVolume(_ app: String) -> Int? {
    guard Music.isRunning(app) else { return nil }
    return Int(Music.script(["if application \"\(app)\" is running then", "tell application \"\(app)\" to return sound volume", "end if"])
        .trimmingCharacters(in: .whitespacesAndNewlines))
}
func setPlayerVolume(_ app: String, _ v: Int) {
    guard Music.isRunning(app) else { return }
    DispatchQueue.global().async {
        _ = Music.script(["if application \"\(app)\" is running then", "tell application \"\(app)\" to set sound volume to \(max(0, min(100, v)))", "end if"])
    }
}

extension Model {
    // Show the level pop-up for volume, brightness or the keyboard light
    func showLevel(_ kind: String, _ level: Float) {
        hudKind = kind
        volLevel = level
        if kind != "volume" { volMuted = false }
        volShow = true
        volWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.volShow = false }
        volWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: w)
    }

    func refreshSound() {
        DispatchQueue.global().async {
            let outs = audioOutputs()
            let cur = defaultDevice(false)
            let sp = playerVolume("Spotify"), mu = playerVolume("Music")
            DispatchQueue.main.async {
                self.outputs = outs
                self.currentOutput = cur
                self.spotifyVol = sp
                self.musicVol = mu
            }
        }
    }

    func toggleShuffle() {
        let app = np.app.isEmpty ? "Spotify" : np.app
        np.shuffle.toggle()
        Music.send(app == "Spotify" ? "set shuffling to not shuffling" : "set shuffle enabled to not shuffle enabled", to: app)
    }
    func cycleRepeat() {
        let app = np.app.isEmpty ? "Spotify" : np.app
        if app == "Spotify" {
            np.repeatMode = np.repeatMode == "off" ? "all" : "off"
            Music.send("set repeating to not repeating", to: app)
        } else {
            let next = np.repeatMode == "off" ? "all" : (np.repeatMode == "all" ? "one" : "off")
            np.repeatMode = next
            Music.send("set song repeat to \(next)", to: app)
        }
    }

    // Colour picker: pick any colour on screen, its hex code is copied
    func pickColour() {
        islandHover = false
        let sampler = NSColorSampler()
        sampler.show { c in
            guard let c = c?.usingColorSpace(.sRGB) else { return }
            let hex = String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(hex, forType: .string)
            self.pbCount = NSPasteboard.general.changeCount
            self.toast("eyedropper.full", hex, "copied", sound: "picker")
            self.toastTint = Color(nsColor: c)
        }
    }
}

// ---- the sound panel in the music card ----
struct SoundPanel: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VolumeSliderRow(icon: "laptopcomputer", label: "Mac", value: Double(m.volLevelForPanel()),
                            set: { v in
                                if let (_, mute, dev) = macVolume() {
                                    if mute { setMacMute(dev, false) }
                                    setMacVolume(dev, Float(v))
                                    m.checkVolume()
                                }
                            })
            if let s = m.spotifyVol {
                VolumeSliderRow(icon: "music.note", label: "Spotify", value: Double(s) / 100,
                                set: { v in m.spotifyVol = Int(v * 100); setPlayerVolume("Spotify", Int(v * 100)) })
            }
            if let mv = m.musicVol {
                VolumeSliderRow(icon: "music.note.list", label: "Music", value: Double(mv) / 100,
                                set: { v in m.musicVol = Int(v * 100); setPlayerVolume("Music", Int(v * 100)) })
            }
            AppVolumeRows()          // every other app playing sound (AppVolume.swift)
            Divider().background(Color.white.opacity(0.1))
            ForEach(m.outputs.prefix(5)) { o in
                Button(action: { setOutput(o.id); m.currentOutput = o.id; m.toast("hifispeaker.fill", "Sound output", o.name) }) {
                    HStack(spacing: 8) {
                        Image(systemName: o.id == m.currentOutput ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(o.id == m.currentOutput ? m.tint : dim)
                        Text(o.name).font(mono(11.5, o.id == m.currentOutput ? .semibold : .regular)).foregroundColor(.white).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(height: 20)
                    .contentShape(Rectangle())
                }
                .buttonStyle(Press())
            }
        }
        .padding(.horizontal, 22)
        .onAppear { m.refreshSound(); AppVolumes.shared.start() }
        .onDisappear { AppVolumes.shared.panelClosed() }
    }
}

struct VolumeSliderRow: View {
    let icon: String
    let label: String
    let value: Double
    let set: (Double) -> Void
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 10, weight: .semibold)).foregroundColor(dim).frame(width: 16)
            Text(label).font(mono(10.5, .medium)).foregroundColor(dim).frame(width: 52, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.15)).frame(height: 5)
                    Capsule().fill(model.tint).frame(width: max(5, g.size.width * CGFloat(value)), height: 5)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    set(Double(min(max(v.location.x / max(g.size.width, 1), 0), 1)))
                })
            }
            .frame(height: 18)
            Text("\(Int((value * 100).rounded()))").font(mono(10.5, .semibold)).foregroundColor(.white).frame(width: 26, alignment: .trailing)
        }
        .frame(height: 20)
    }
}

// How tall the sound panel is
func soundPanelHeight(_ m: Model) -> CGFloat {
    let sliders = 1 + (m.spotifyVol == nil ? 0 : 1) + (m.musicVol == nil ? 0 : 1) + min(AppVolumes.shared.apps.count, 4)
    return CGFloat(sliders) * 28 + 17 + CGFloat(min(m.outputs.count, 5)) * 28 + 10
}

// Small on/off button for shuffle and repeat
struct SmallToggle: View {
    let icon: String
    let on: Bool
    let tint: Color
    let help: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(on ? tint : dim)
                .frame(width: 24, height: 24)
                .background(Circle().fill(on ? tint.opacity(0.15) : Color.clear))
                .contentShape(Circle())
        }
        .buttonStyle(Press())
        .help(help)
    }
}
