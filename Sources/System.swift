import AppKit
import CoreAudio
import CoreMediaIO

// ---- Mac volume, microphone and camera (read straight from the system) ----
func defaultDevice(_ input: Bool) -> AudioDeviceID {
    var id = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var a = AudioObjectPropertyAddress(
        mSelector: input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
    return id
}

// Output volume 0...1 and whether it is muted (nil if this output has no volume, e.g. some HDMI screens)
func macVolume() -> (Float, Bool, AudioDeviceID)? {
    let dev = defaultDevice(false)
    if dev == 0 { return nil }
    var vol = Float32(0)
    var size = UInt32(MemoryLayout<Float32>.size)
    var a = AudioObjectPropertyAddress(mSelector: AudioObjectPropertySelector(0x766D7663),   // 'vmvc' virtual main volume
                                       mScope: kAudioDevicePropertyScopeOutput, mElement: 0)
    if AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &vol) != noErr { return nil }
    var mute = UInt32(0)
    var msize = UInt32(MemoryLayout<UInt32>.size)
    var ma = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: 0)
    if AudioObjectHasProperty(dev, &ma) { AudioObjectGetPropertyData(dev, &ma, 0, nil, &msize, &mute) }
    return (vol, mute != 0, dev)
}

func inputVolume(_ dev: AudioDeviceID) -> Float? {
    for ch in [UInt32(0), 1] {
        var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioDevicePropertyScopeInput, mElement: ch)
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        if AudioObjectHasProperty(dev, &a) && AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &v) == noErr { return v }
    }
    return nil
}
func setInputVolume(_ dev: AudioDeviceID, _ v: Float) {
    var vol = Float32(v)
    for ch in [UInt32(0), 1, 2] {
        var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioDevicePropertyScopeInput, mElement: ch)
        if AudioObjectHasProperty(dev, &a) { AudioObjectSetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &vol) }
    }
}
func setInputMute(_ dev: AudioDeviceID, _ on: Bool) {
    var m = UInt32(on ? 1 : 0)
    var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeInput, mElement: 0)
    if AudioObjectHasProperty(dev, &a) { AudioObjectSetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m) }
}

func micRunning() -> Bool {
    let dev = defaultDevice(true)
    if dev == 0 { return false }
    var run = UInt32(0)
    var size = UInt32(MemoryLayout<UInt32>.size)
    var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                                       mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
    if AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &run) != noErr { return false }
    return run != 0
}

// Call detection is event-driven: microphone state changes wake the app up
// immediately instead of making the call timer poll every few seconds.
private var micWatchDevice: AudioDeviceID = 0
private var micWatchSystemInstalled = false

func startMicUsageWatcher() {
    if !micWatchSystemInstalled {
        micWatchSystemInstalled = true
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, DispatchQueue.main) { _, _ in
            installMicDeviceWatcher()
            if model.islandOn && feature("callTimer") { checkCall() }
        }
    }
    installMicDeviceWatcher()
}

private func installMicDeviceWatcher() {
    let dev = defaultDevice(true)
    guard dev != 0, dev != micWatchDevice else { return }
    micWatchDevice = dev
    var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                                       mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
    AudioObjectAddPropertyListenerBlock(dev, &a, DispatchQueue.main) { _, _ in
        if model.islandOn && feature("callTimer") { checkCall() }
    }
}

func cameraRunning() -> Bool {
    var addr = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                         mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                         mElement: CMIOObjectPropertyElement(0))
    var size: UInt32 = 0
    if CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, &size) != 0 { return false }
    let n = Int(size) / MemoryLayout<CMIODeviceID>.size
    if n == 0 { return false }
    var ids = [CMIODeviceID](repeating: 0, count: n)
    var used: UInt32 = 0
    if CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, size, &used, &ids) != 0 { return false }
    for d in ids {
        var a2 = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                                           mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                           mElement: CMIOObjectPropertyElement(0))
        var run = UInt32(0)
        var sz = UInt32(MemoryLayout<UInt32>.size)
        var u: UInt32 = 0
        if CMIOObjectGetPropertyData(d, &a2, 0, nil, sz, &u, &run) == 0 && run != 0 { return true }
    }
    return false
}

func setMacVolume(_ dev: AudioDeviceID, _ v: Float) {
    var vol = Float32(min(max(v, 0), 1))
    var a = AudioObjectPropertyAddress(mSelector: AudioObjectPropertySelector(0x766D7663),
                                       mScope: kAudioDevicePropertyScopeOutput, mElement: 0)
    let err = AudioObjectSetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &vol)
    if err == noErr { return }
    // fallback: set each channel's own volume
    var done = false
    for ch in [UInt32(0), 1, 2] {
        var c = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioDevicePropertyScopeOutput, mElement: ch)
        if AudioObjectHasProperty(dev, &c) {
            if AudioObjectSetPropertyData(dev, &c, 0, nil, UInt32(MemoryLayout<Float32>.size), &vol) == noErr { done = true }
        }
    }
    dbg("volume set: main err=\(err) channels ok=\(done)")
}

// Set the volume from MyNotch's own controls. At 0 the Mac is really muted (turning the level right down
// isn't always silent), and anything above 0 unmutes it.
func setMacLevel(_ dev: AudioDeviceID, _ v: Float) {
    let level = v < 0.005 ? 0 : min(v, 1)         // 0.005: anything that would show as 0
    setMacVolume(dev, level)
    setMacMute(dev, level == 0)
}

func setMacMute(_ dev: AudioDeviceID, _ on: Bool) {
    var m = UInt32(on ? 1 : 0)
    var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: 0)
    if AudioObjectHasProperty(dev, &a) { AudioObjectSetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m) }
}
