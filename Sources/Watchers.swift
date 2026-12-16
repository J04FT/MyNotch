import AppKit
import IOKit.ps
import IOBluetooth

func dbg(_ msg: String) {
    let path = NSHomeDirectory() + "/Library/Logs/MyNotch.log"
    let line = "\(Date()) \(msg)\n"
    if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile() }
    else { try? line.write(toFile: path, atomically: true, encoding: .utf8) }
}

// ---- macOS Focus (needs Full Disk Access; without it this quietly does nothing) ----
func currentFocus() -> String? {
    let dir = NSString(string: "~/Library/DoNotDisturb/DB").expandingTildeInPath
    let raw = FileManager.default.contents(atPath: dir + "/Assertions.json")
    guard let a = raw,
          let aj = try? JSONSerialization.jsonObject(with: a) as? [String: Any] else { return nil }   // nil = can't read
    var modeID = ""
    for entry in (aj["data"] as? [[String: Any]]) ?? [] {
        for rec in (entry["storeAssertionRecords"] as? [[String: Any]]) ?? [] {
            if let d = rec["assertionDetails"] as? [String: Any], let id = d["assertionDetailsModeIdentifier"] as? String { modeID = id }
        }
    }
    if modeID.isEmpty { return "" }
    // turn the identifier into the Focus's name (e.g. "Study")
    if let c = FileManager.default.contents(atPath: dir + "/ModeConfigurations.json"),
       let cj = try? JSONSerialization.jsonObject(with: c) as? [String: Any] {
        for entry in (cj["data"] as? [[String: Any]]) ?? [] {
            if let confs = entry["modeConfigurations"] as? [String: Any],
               let conf = confs[modeID] as? [String: Any],
               let mode = conf["mode"] as? [String: Any],
               let name = mode["name"] as? String { return name.lowercased() }
        }
    }
    return modeID.contains("donotdisturb") ? "dnd" : "focus"
}

// ---- volume keys ----
func handleVolumeKey(_ code: Int, fine: Bool) {
    guard let (v, mute, dev) = macVolume() else { dbg("volume: can't read this output's volume"); return }
    let step: Float = fine ? 1.0 / 128.0 : 1.0 / 32.0
    if code == 7 {
        setMacMute(dev, v < 0.005 || !mute)        // at 0 it stays muted
    } else {
        setMacLevel(dev, v + (code == 0 ? step : -step))
    }
    model.checkVolume()
}

// ---- screenshots ----
func screenshotFolder() -> String {
    let v = CFPreferencesCopyAppValue("location" as CFString, "com.apple.screencapture" as CFString) as? String
    let p = (v?.isEmpty == false ? v! : "~/Desktop")
    // macOS normally stores a path, but accept a file URL too.
    if let u = URL(string: p), u.isFileURL { return u.path }
    return (p as NSString).expandingTildeInPath
}
var shotSource: DispatchSourceFileSystemObject? = nil
var shotFolderPath = ""
var shotSeen: Set<String> = []
func scanScreenshots() {
    let dir = screenshotFolder()
    let fm = FileManager.default
    guard let items = try? fm.contentsOfDirectory(atPath: dir) else { return }
    for name in items where !name.hasPrefix(".") && (name.hasPrefix("Screenshot") || name.hasPrefix("Screen Shot")) {
        let path = dir + "/" + name
        if shotSeen.contains(path) { continue }
        shotSeen.insert(path)
        let made = (try? fm.attributesOfItem(atPath: path))?[.creationDate] as? Date ?? .distantPast
        if Date().timeIntervalSince(made) < 20 && model.islandOn && feature("screenshots") {
            model.addToShelf(URL(fileURLWithPath: path))
            model.toast("camera.viewfinder", "Screenshot", "on the shelf", sound: "none")
        }
    }
}
func watchScreenshots() {
    let folder = screenshotFolder()
    let fd = open(folder, O_EVTONLY)
    if fd < 0 { return }
    shotFolderPath = folder
    if let items = try? FileManager.default.contentsOfDirectory(atPath: folder) {
        shotSeen = Set(items.map { folder + "/" + $0 })      // old ones don't count
    }
    let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
    src.setEventHandler { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { scanScreenshots() } }
    src.setCancelHandler { close(fd) }
    src.resume()
    shotSource = src
}

func stopWatchingScreenshots() {
    shotSource?.cancel()
    shotSource = nil
    shotFolderPath = ""
}

// ---- Caps Lock ----
var capsOn = NSEvent.modifierFlags.contains(.capsLock)
func capsChanged(_ e: NSEvent) {
    let on = e.modifierFlags.contains(.capsLock)
    if on == capsOn { return }
    capsOn = on
    if model.islandOn && feature("caps") { model.toast(on ? "capslock.fill" : "capslock", on ? "Caps Lock on" : "Caps Lock off") }
}

// ---- charging / low battery ----
var lastAC: Bool? = nil
var warnedLow = false
func powerNow() -> (ac: Bool, pct: Int)? {
    guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
    for ps in list {
        if let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] {
            let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            let mx = d[kIOPSMaxCapacityKey] as? Int ?? 100
            let ac = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            return (ac, mx > 0 ? cur * 100 / mx : cur)
        }
    }
    return nil
}
func powerChanged() {
    guard let p = powerNow() else { return }
    lowBatteryCheck(p)
    Saver.check()
    if !feature("battery") { lastAC = p.ac; return }
    if let was = lastAC, was != p.ac {
        if p.ac { model.toast("bolt.fill", "Charging", "\(p.pct)%") }
        else { model.toast("battery.75", "On battery", "\(p.pct)%") }
    }
    lastAC = p.ac        // low battery warnings: Extras.swift
}

// ---- Bluetooth devices connecting and disconnecting (AirPods also show their battery) ----
func btIcon(_ name: String, _ d: IOBluetoothDevice) -> String {
    let low = name.lowercased()
    if low.contains("airpods") { return low.contains("max") ? "airpodsmax" : (low.contains("pro") ? "airpodspro" : "airpods") }
    if low.contains("mouse") || low.contains("mchose") { return "computermouse.fill" }
    if low.contains("keyboard") { return "keyboard.fill" }
    if low.contains("trackpad") { return "hand.point.up.left.fill" }
    if low.contains("controller") || low.contains("dualsense") || low.contains("xbox") { return "gamecontroller.fill" }
    if d.deviceClassMajor == 0x04 || ["beats", "headphone", "buds"].contains(where: { low.contains($0) }) { return "headphones" }
    return "dot.radiowaves.left.and.right"
}

final class BTWatcher: NSObject {
    var note: IOBluetoothUserNotification? = nil
    var leaving: [IOBluetoothUserNotification] = []      // waiting to hear about disconnects
    var started = Date()
    func start() {
        if note != nil { return }
        started = Date()
        note = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
    }
    func stop() {
        note?.unregister()
        note = nil
        for n in leaving { n.unregister() }
        leaving = []
    }
    @objc func connected(_ n: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        if let d = device.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:))) { leaving.append(d) }
        // skip the ones already connected when MyNotch starts
        guard Date().timeIntervalSince(started) > 5, let name = device.name, model.islandOn else { return }
        let icon = btIcon(name, device)
        let headphones = icon.hasPrefix("airpods") || icon == "headphones"
        if headphones && feature("airpods") {
            DispatchQueue.global().asyncAfter(deadline: .now() + 4) {      // give them a moment to report their battery
                let info = headphoneInfo(name)
                DispatchQueue.main.async {
                    if !model.islandOn { return }
                    dbg("apple-art: headphones connected, model number \(info.product.map(String.init) ?? "not found")")
                    if let id = info.product {
                        UserDefaults.standard.set(id, forKey: "icons.lastProduct")
                        if PopupIcons.choice("headphones") == "apple" { AppleArt.shared.load(id) }
                    }
                    model.toast(icon, name, info.detail ?? "Connected", sound: "connect", product: info.product, seconds: info.product != nil && PopupIcons.choice("headphones") == "apple" ? 4 : 2.6)
                }
            }
        } else if feature("btPopups") {
            model.toast(icon, name, "Connected", sound: "connect")
        }
    }
    @objc func disconnected(_ n: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        n.unregister()
        leaving.removeAll { $0 === n }
        guard feature("btPopups"), model.islandOn, let name = device.name else { return }
        model.toast(btIcon(name, device), name, "Disconnected")
    }
}

// "L 80%  R 75%  Case 60%" from macOS's own Bluetooth report
func headphoneInfo(_ name: String) -> (detail: String?, product: Int?) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
    p.arguments = ["SPBluetoothDataType", "-json"]
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return (nil, nil) }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let top = (j["SPBluetoothDataType"] as? [[String: Any]])?.first,
          let list = top["device_connected"] as? [[String: Any]] else { return (nil, nil) }
    for entry in list {
        guard let info = entry[name] as? [String: Any] else { continue }
        var parts: [String] = []
        for (key, label) in [("device_batteryLevelLeft", "L"), ("device_batteryLevelRight", "R"), ("device_batteryLevelCase", "Case")] {
            if let v = info[key] as? String { parts.append(label + " " + v) }
        }
        if parts.isEmpty, let v = info["device_batteryLevelMain"] as? String { parts.append(v) }
        // the model number ("0x2014"), which picks Apple's picture
        let product = (info["device_productID"] as? String).flatMap { Int($0.replacingOccurrences(of: "0x", with: ""), radix: 16) }
        return (parts.isEmpty ? nil : parts.joined(separator: "  "), product)
    }
    return (nil, nil)
}
