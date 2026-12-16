import SwiftUI
import AppKit
import CoreAudio
import AudioToolbox

// Volume for each app (Sound panel). macOS 14.2 and later.
// How it works: when you move an app's slider away from 100%, MyNotch asks macOS to hand it that
// app's sound (a "process tap", which mutes the app's own output), turns it up or down, and plays it
// straight out of your speakers. Nothing is recorded or saved. Back at 100%, the tap is removed.

func audioAddr(_ sel: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    return AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
}
func audioUInt32(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector) -> UInt32 {
    var a = audioAddr(sel)
    var v: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    return AudioObjectGetPropertyData(obj, &a, 0, nil, &size, &v) == noErr ? v : 0
}
func audioPID(_ obj: AudioObjectID) -> pid_t {
    var a = audioAddr(kAudioProcessPropertyPID)
    var v: pid_t = 0
    var size = UInt32(MemoryLayout<pid_t>.size)
    return AudioObjectGetPropertyData(obj, &a, 0, nil, &size, &v) == noErr ? v : 0
}
func deviceUID(_ dev: AudioDeviceID) -> String? {
    var a = audioAddr(kAudioDevicePropertyDeviceUID)
    var uid: Unmanaged<CFString>? = nil
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &uid) == noErr, let u = uid else { return nil }
    return u.takeRetainedValue() as String
}

struct AudioApp: Identifiable {
    let id: String              // the app's path, so helpers (like Chrome's) count as the app
    let name: String
    let icon: NSImage
    var objects: [AudioObjectID]
}

@available(macOS 14.2, *)
final class AppTap {
    var tapID = AudioObjectID(kAudioObjectUnknown)
    var aggID = AudioObjectID(kAudioObjectUnknown)
    var procID: AudioDeviceIOProcID? = nil
    var gain: Float = 1
    var current: Float = 1        // the volume being played right now (glides to gain)
    let objects: [AudioObjectID]

    init?(objects: [AudioObjectID], gain: Float) {
        self.objects = objects
        self.gain = gain
        self.current = gain
        let desc = CATapDescription(stereoMixdownOfProcesses: objects)
        desc.uuid = UUID()
        desc.muteBehavior = .mutedWhenTapped
        desc.isPrivate = true
        desc.name = "MyNotch app volume"
        guard AudioHardwareCreateProcessTap(desc, &tapID) == noErr else { return nil }
        guard let uid = deviceUID(defaultDevice(false)) else { destroy(); return nil }
        let dict: [String: Any] = [
            kAudioAggregateDeviceNameKey: "MyNotch App Volume",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: uid,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: desc.uuid.uuidString]]
        ]
        guard AudioHardwareCreateAggregateDevice(dict as CFDictionary, &aggID) == noErr else { destroy(); return nil }
        // small buffers = little delay (about 5 ms at 48 kHz)
        var frames: UInt32 = 256
        var fa = audioAddr(kAudioDevicePropertyBufferFrameSize)
        AudioObjectSetPropertyData(aggID, &fa, 0, nil, UInt32(MemoryLayout<UInt32>.size), &frames)
        // nil queue: the block runs right on Core Audio's real-time thread (a queue added a hop and delay)
        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggID, nil) { [unowned self] _, inData, _, outData, _ in
            let target = self.gain
            let start = self.current
            self.current = target
            let ins = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inData))
            let outs = UnsafeMutableAudioBufferListPointer(outData)
            for i in 0..<outs.count {
                guard let od = outs[i].mData else { continue }
                let n = Int(outs[i].mDataByteSize) / MemoryLayout<Float>.size
                let o = od.assumingMemoryBound(to: Float.self)
                var copied = 0
                if i < ins.count, let idata = ins[i].mData {
                    copied = min(n, Int(ins[i].mDataByteSize) / MemoryLayout<Float>.size)
                    let s = idata.assumingMemoryBound(to: Float.self)
                    let step = copied > 0 ? (target - start) / Float(copied) : 0
                    var g = start
                    for k in 0..<copied {
                        g += step
                        o[k] = max(-1, min(1, s[k] * g))
                    }
                }
                if copied < n { for k in copied..<n { o[k] = 0 } }
            }
        }
        guard status == noErr, let p = procID, AudioDeviceStart(aggID, p) == noErr else { destroy(); return nil }
    }

    func destroy() {
        if aggID != kAudioObjectUnknown {
            if let p = procID {
                AudioDeviceStop(aggID, p)
                AudioDeviceDestroyIOProcID(aggID, p)
            }
            AudioHardwareDestroyAggregateDevice(aggID)
            aggID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
        procID = nil
    }
}

// Kept apart from the app list so dragging a slider only redraws the sliders
final class AppGains: ObservableObject {
    static let shared = AppGains()
    @Published var gains: [String: Float] = [:]
}

final class AppVolumes: ObservableObject {
    static let shared = AppVolumes()
    @Published var apps: [AudioApp] = []
    var gains: [String: Float] {
        get { return AppGains.shared.gains }
        set { AppGains.shared.gains = newValue }
    }
    var taps: [String: AnyObject] = [:]
    var lastOutput = AudioDeviceID(0)
    var timer: Timer? = nil
    var panelOpen = false
    static var supported: Bool {
        if #available(macOS 14.2, *) { return true }
        return false
    }

    func start() {
        guard AppVolumes.supported else { return }
        panelOpen = true
        refresh()
        prepareAll()
        if timer == nil {
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    // apps making sound right now (plus any you've changed)
    func refresh() {
        guard AppVolumes.supported, !model.paused else { return }
        var a = audioAddr(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        let sys = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &size) == noErr, size > 0 else { return }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(sys, &a, 0, nil, &size, &ids)
        let me = ProcessInfo.processInfo.processIdentifier
        let skip = ["com.spotify.client", "com.apple.Music"]          // they have their own sliders
        var groups: [String: AudioApp] = [:]
        var order: [String] = []
        for obj in ids {
            let pid = audioPID(obj)
            if pid <= 0 || pid == me { continue }
            guard let run = NSRunningApplication(processIdentifier: pid), let url = run.bundleURL else { continue }
            // a helper inside an app (…/Google Chrome.app/Contents/Frameworks/…Helper.app) counts as the app
            var path = url.path
            if let r = path.range(of: ".app/") { path = String(path[..<r.lowerBound]) + ".app" }
            let bundle = Bundle(path: path)?.bundleIdentifier ?? run.bundleIdentifier ?? ""
            if skip.contains(bundle) { continue }
            let playing = audioUInt32(obj, kAudioProcessPropertyIsRunningOutput) != 0
            if !playing && gains[path] == nil && taps[path] == nil { continue }
            if groups[path] == nil {
                let name = FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
                groups[path] = AudioApp(id: path, name: name, icon: NSWorkspace.shared.icon(forFile: path), objects: [])
                order.append(path)
            }
            groups[path]?.objects.append(obj)
        }
        let list = order.compactMap { groups[$0] }
        if list.map({ $0.id }) != apps.map({ $0.id }) { withAnimation(.easeOut(duration: 0.2)) { apps = list } }
        else if list.map({ $0.objects }) != apps.map({ $0.objects }) { apps = list }      // only redraw when something changed

        // the speakers changed: rebuild the taps on the new ones
        let out = defaultDevice(false)
        let rebuild = out != lastOutput && lastOutput != 0
        lastOutput = out
        if #available(macOS 14.2, *) {
            for (path, t) in taps {
                guard let tap = t as? AppTap else { continue }
                let objs = groups[path]?.objects ?? []
                if objs.isEmpty { tap.destroy(); taps[path] = nil; continue }          // the app quit
                if rebuild || Set(objs) != Set(tap.objects) { tap.destroy(); taps[path] = nil; apply(path) }
            }
        }
        prepareAll()
    }

    // Get each app's volume control ready at 100% (sound passes straight through),
    // so moving a slider changes the volume straight away
    func prepareAll() {
        guard panelOpen, #available(macOS 14.2, *) else { return }
        for app in apps where taps[app.id] == nil && !app.objects.isEmpty {
            if let t = AppTap(objects: app.objects, gain: gains[app.id] ?? 1) { taps[app.id] = t }
        }
    }
    // The panel closed: remove the ones still at 100%
    func panelClosed() {
        panelOpen = false
        guard #available(macOS 14.2, *) else { return }
        for (path, t) in taps where gains[path] == nil {
            (t as? AppTap)?.destroy()
            taps[path] = nil
        }
        stopIfIdle()
    }
    // Nothing left to look after (panel closed, every app at 100%): stop checking
    func stopIfIdle() {
        if !panelOpen && taps.isEmpty { timer?.invalidate(); timer = nil }
    }
    // "Volume and sound output" switched off: let every app play normally again
    func switchOff() {
        panelOpen = false
        stopAll()
        stopIfIdle()
    }

    func set(_ app: AudioApp, _ g: Float) {
        let v = abs(g - 1) < 0.03 ? 1 : g       // snaps to 100%
        gains[app.id] = v == 1 ? nil : v
        apply(app.id)
    }
    func apply(_ path: String) {
        guard #available(macOS 14.2, *) else { return }
        let g = gains[path] ?? 1
        if g == 1 {
            // back at 100%: keep the tap a few seconds in case you're still dragging
            // (making a new one each time you pass 100% caused gaps and lag), then remove it
            (taps[path] as? AppTap)?.gain = 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                if !self.panelOpen, self.gains[path] == nil, let t = self.taps[path] as? AppTap {
                    t.destroy()
                    self.taps[path] = nil
                    self.stopIfIdle()
                }
            }
            return
        }
        if let t = taps[path] as? AppTap { t.gain = g; return }
        guard let app = apps.first(where: { $0.id == path }), !app.objects.isEmpty else { return }
        if let t = AppTap(objects: app.objects, gain: g) {
            taps[path] = t
        } else {
            gains[path] = nil
            model.toast("speaker.slash.fill", "Can't change that app's volume", "allow System Audio Recording")
        }
    }
    func stopAll() {
        if #available(macOS 14.2, *) { for (_, t) in taps { (t as? AppTap)?.destroy() } }
        taps = [:]
    }
}

// The rows in the Sound panel
struct AppVolumeRows: View {
    @ObservedObject var v = AppVolumes.shared
    @ObservedObject var g2 = AppGains.shared
    var body: some View {
        ForEach(v.apps.prefix(4)) { app in
            let g = Double(g2.gains[app.id] ?? 1)
            HStack(spacing: 8) {
                Image(nsImage: app.icon).resizable().frame(width: 16, height: 16)
                Text(app.name).font(mono(10.5, .medium)).foregroundColor(dim).lineLimit(1).frame(width: 52, alignment: .leading)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.15)).frame(height: 5)
                        Capsule().fill(g > 1 ? Color.orange : model.tint).frame(width: max(5, geo.size.width * CGFloat(g / 1.5)), height: 5)
                        Rectangle().fill(Color.white.opacity(0.35)).frame(width: 1.5, height: 9)        // the 100% mark
                            .offset(x: geo.size.width / 1.5)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                        v.set(app, Float(min(max(d.location.x / max(geo.size.width, 1), 0), 1) * 1.5))
                    })
                }
                Text("\(Int((g * 100).rounded()))%").font(mono(10, .semibold)).foregroundColor(g > 1 ? .orange : dim)
                    .frame(width: 34, alignment: .trailing).monospacedDigit()
                    .onTapGesture { v.set(app, 1) }
                    .help("Click to go back to 100%")
            }
            .frame(height: 20)
        }
    }
}
