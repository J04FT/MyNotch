import SwiftUI
import AppKit
import AVFoundation

// ---- animation styles (Settings > Animations & Sounds) ----
func animSpeed() -> Double {
    let v = UserDefaults.standard.double(forKey: "anim.speed")
    return v > 0 ? v : 1
}

// How the notch opens, closes and changes size
func notchAnimation() -> Animation {
    let sp = animSpeed()
    switch UserDefaults.standard.string(forKey: "anim.open") ?? "spring" {
    case "bouncy": return .spring(response: 0.45 / sp, dampingFraction: 0.55)
    case "jelly": return .interpolatingSpring(stiffness: 170 * sp * sp, damping: 9 * sp)
    case "smooth": return .easeInOut(duration: 0.32 / sp)
    case "snappy": return .spring(response: 0.24 / sp, dampingFraction: 0.92)
    case "slow": return .spring(response: 0.9 / sp, dampingFraction: 0.8)
    default: return .spring(response: 0.42 / sp, dampingFraction: 0.72)
    }
}

// How things inside it (pop-ups, the open card) appear
func contentAnimation() -> Animation {
    let sp = animSpeed()
    switch UserDefaults.standard.string(forKey: "anim.open") ?? "spring" {
    case "bouncy", "jelly": return .spring(response: 0.32 / sp, dampingFraction: 0.6)
    case "smooth": return .easeInOut(duration: 0.25 / sp)
    case "snappy": return .spring(response: 0.2 / sp, dampingFraction: 0.95)
    case "slow": return .spring(response: 0.7 / sp, dampingFraction: 0.85)
    default: return .spring(response: 0.3 / sp, dampingFraction: 0.8)
    }
}

// How a pop-up arrives
func popupTransition() -> AnyTransition {
    switch UserDefaults.standard.string(forKey: "anim.popup") ?? "pop" {
    case "slide": return .move(edge: .top).combined(with: .opacity)
    case "fade": return .opacity
    case "zoom": return .scale(scale: 0.2).combined(with: .opacity)
    case "spin": return .scale(scale: 0.5).combined(with: .opacity).combined(with: .modifier(active: SpinEffect(angle: -180), identity: SpinEffect(angle: 0)))
    default: return .opacity.combined(with: .scale(scale: 0.6))
    }
}

struct SpinEffect: ViewModifier {
    let angle: Double
    func body(content: Content) -> some View { content.rotationEffect(.degrees(angle)) }
}

// ---- sound effects ----
struct SoundEvent: Identifiable {
    let id: String
    let name: String
    let onToStart: Bool
}
let soundEvents = [SoundEvent(id: "open", name: "Opening the notch", onToStart: true),
                   SoundEvent(id: "close", name: "Closing the notch", onToStart: true),
                   SoundEvent(id: "popup", name: "Pop-ups", onToStart: true),
                   SoundEvent(id: "song", name: "Song changes", onToStart: false),
                   SoundEvent(id: "timer", name: "Timer finished", onToStart: true),
                   SoundEvent(id: "shelf", name: "Files and screenshots on the shelf", onToStart: true),
                   SoundEvent(id: "picker", name: "Colour picked", onToStart: true),
                   SoundEvent(id: "connect", name: "Bluetooth connects", onToStart: true)]

// Each pack uses macOS's own sounds, except 8-bit, which MyNotch makes itself
let soundPacks: [String: [String: String]] = [
    "subtle": ["open": "Tink", "close": "Pop", "popup": "Tink", "song": "Tink", "timer": "Glass", "shelf": "Pop", "picker": "Morse", "connect": "Ping"],
    "bubbly": ["open": "Pop", "close": "Bottle", "popup": "Purr", "song": "Pop", "timer": "Hero", "shelf": "Bottle", "picker": "Pop", "connect": "Blow"],
    "playful": ["open": "Frog", "close": "Submarine", "popup": "Funk", "song": "Purr", "timer": "Hero", "shelf": "Bottle", "picker": "Morse", "connect": "Sosumi"],
]

func soundOn(_ ev: String) -> Bool {
    let def = soundEvents.first { $0.id == ev }?.onToStart ?? true
    return UserDefaults.standard.object(forKey: "sound.ev." + ev) as? Bool ?? def
}

var lastSoundAt: [String: Date] = [:]

// Plays the sound for something that happened. Returns false if sounds are off for it.
@discardableResult
func playSound(_ ev: String, force: Bool = false) -> Bool {
    let pack = UserDefaults.standard.string(forKey: "sound.pack") ?? "off"
    if pack == "off" || (!force && !soundOn(ev)) { return false }
    // don't stutter when the pointer brushes the edge of the notch
    if !force, let last = lastSoundAt[ev], Date().timeIntervalSince(last) < 0.25 { return true }
    lastSoundAt[ev] = Date()
    let v = UserDefaults.standard.object(forKey: "sound.volume") as? Double ?? 0.5
    if pack == "8bit" { Synth.shared.play(ev, volume: v); return true }
    guard let name = soundPacks[pack]?[ev], let s = NSSound(named: NSSound.Name(name))?.copy() as? NSSound else { return false }
    s.volume = Float(v)
    s.play()
    return true
}

// Little 8-bit tunes, made on the fly
final class Synth {
    static let shared = Synth()
    let engine = AVAudioEngine()
    let player = AVAudioPlayerNode()
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    var stopWork: DispatchWorkItem? = nil
    let tunes: [String: [(Double, Double)]] = [
        "open": [(660, 0.05), (880, 0.07)], "close": [(880, 0.05), (660, 0.07)],
        "popup": [(988, 0.06), (1319, 0.1)], "song": [(784, 0.05), (1047, 0.08)],
        "timer": [(784, 0.1), (988, 0.1), (1175, 0.1), (1568, 0.28)], "shelf": [(523, 0.05), (784, 0.09)],
        "picker": [(1047, 0.04), (1568, 0.08)], "connect": [(587, 0.06), (880, 0.1), (1175, 0.12)],
    ]
    init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
    }
    func play(_ ev: String, volume: Double) {
        let notes = tunes[ev] ?? [(880, 0.08)]
        let rate = format.sampleRate
        let total = AVAudioFrameCount(notes.reduce(0) { $0 + $1.1 } * rate)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: total), let data = buf.floatChannelData?[0] else { return }
        buf.frameLength = total
        var i = 0
        for (freq, dur) in notes {
            let n = Int(dur * rate)
            for k in 0..<n {
                let t = Double(k) / rate
                let square: Double = sin(2 * .pi * freq * t) >= 0 ? 1 : -1          // the classic 8-bit sound
                let env = min(1, Double(k) / 200) * max(0, 1 - Double(k) / Double(n))  // no clicks
                if i < Int(total) { data[i] = Float(square * env * 0.18 * volume) }
                i += 1
            }
        }
        if !engine.isRunning { try? engine.start() }
        player.scheduleBuffer(buf, at: nil, options: .interrupts, completionHandler: nil)
        player.play()
        // switch the audio off again when it's quiet, so it costs nothing
        stopWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.player.stop(); self?.engine.stop() }
        stopWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: w)
    }
}

// ---- Settings > Animations & Sounds ----
struct EffectsPage: View {
    @ObservedObject var m: Model
    @AppStorage("anim.open") var openStyle = "spring"
    @AppStorage("anim.popup") var popupStyle = "pop"
    @AppStorage("anim.speed") var speed = 1.0
    @AppStorage("sound.pack") var pack = "off"
    @AppStorage("sound.volume") var volume = 0.5
    @AppStorage("sound.timerAlways") var timerAlways = false
    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Opening and closing", selection: $openStyle) {
                        Text("Spring").tag("spring")
                        Text("Bouncy").tag("bouncy")
                        Text("Jelly").tag("jelly")
                        Text("Smooth").tag("smooth")
                        Text("Snappy").tag("snappy")
                        Text("Slow-mo").tag("slow")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Speed")
                            Spacer()
                            Button(action: { speed = 1 }) { Image(systemName: "arrow.counterclockwise") }
                                .buttonStyle(.borderless).help("Back to normal").opacity(abs(speed - 1) > 0.01 ? 1 : 0)
                        }
                        HStack(spacing: 10) {
                            Text("Slower").font(.caption).foregroundStyle(.secondary).frame(width: 48, alignment: .leading)
                            Slider(value: $speed, in: 0.5...2)
                            Text("Faster").font(.caption).foregroundStyle(.secondary).frame(width: 48, alignment: .trailing)
                        }
                    }
                    Picker("How pop-ups arrive", selection: $popupStyle) {
                        Text("Pop").tag("pop")
                        Text("Slide down").tag("slide")
                        Text("Fade").tag("fade")
                        Text("Zoom").tag("zoom")
                        Text("Spin").tag("spin")
                    }
                    HStack {
                        Spacer()
                        Button("Show Example Pop-up") { m.toast("sparkles", "Looking good", "MyNotch") }
                    }
                } header: {
                    SectionTitle("Animations")
                } footer: {
                    Text("The preview opens and closes in the style you pick. Point at your notch to try it for real.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Picker("Sound effects", selection: $pack) {
                        Text("Off").tag("off")
                        Text("Subtle").tag("subtle")
                        Text("Bubbly").tag("bubbly")
                        Text("Playful").tag("playful")
                        Text("8-bit").tag("8bit")
                    }
                    if pack != "off" {
                        HStack(spacing: 10) {
                            Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                            Slider(value: $volume, in: 0.05...1)
                            Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                        }
                        ForEach(soundEvents) { e in SoundRow(event: e) }
                    }
                    Toggle(isOn: $timerAlways) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Always chime when a timer finishes")
                            Text("Even with sound effects off, or the timer sound switched off, so you never miss the end of a study session.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    SectionTitle("Sounds")
                } footer: {
                    Text(pack == "off" ? "Off to start with. Pick a pack to hear little sounds when things happen."
                                       : "Click a play button to hear one.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
    }
}

struct SoundRow: View {
    let event: SoundEvent
    @AppStorage var on: Bool
    init(event: SoundEvent) {
        self.event = event
        _on = AppStorage(wrappedValue: event.onToStart, "sound.ev." + event.id)
    }
    var body: some View {
        HStack {
            Toggle(event.name, isOn: $on)
            Button(action: { playSound(event.id, force: true) }) { Image(systemName: "play.circle.fill") }
                .buttonStyle(.borderless).help("Play it")
        }
    }
}

// A little notch that opens and closes on its own, in the chosen style
struct AnimationPreview: View {
    @AppStorage("anim.open") var openStyle = "spring"
    @AppStorage("anim.speed") var speed = 1.0
    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1.4 / max(speed, 0.5))) { ctx in
            let open = Int(ctx.date.timeIntervalSinceReferenceDate / (1.4 / max(speed, 0.5))) % 2 == 0
            ZStack(alignment: .top) {
                IslandFill(preview: true, open: open, notchH: 26, corner: open ? CGFloat(ThemeStore.shared.active.corner) * 0.7 : 8)
                    .clipShape(IslandShape(bottom: open ? CGFloat(ThemeStore.shared.active.corner) * 0.7 : 8))
                if open {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 7).fill(amber).frame(width: 34, height: 34)
                        VStack(alignment: .leading, spacing: 4) {
                            Capsule().fill(Color.white.opacity(0.85)).frame(width: 90, height: 5)
                            Capsule().fill(Color.white.opacity(0.4)).frame(width: 60, height: 5)
                        }
                        Spacer()
                        Waveform(hex: accentHex, live: false, follow: false).frame(width: 22, height: 16)
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 36)
                    .transition(.opacity)
                }
            }
            .frame(width: open ? 320 : 170, height: open ? 104 : 26)
            .animation(notchAnimation(), value: open)
            .id(openStyle)
        }
    }
}
