import AppKit
import Carbon
import SwiftUI

// Keyboard shortcuts you can change: click one in Settings > Shortcuts and press the keys you want.
// Each is saved as "hotkey.<id>" (key code, modifier keys and the label to show). Nothing saved = the default.
// A shortcut that's switched off isn't held at all, so those keys go back to your other apps.
struct HotkeyDef {
    let id: UInt32
    let code: UInt32
    let label: String
    let feature: String     // its on/off switch ("" = always on)
}

enum Hotkeys {
    static let ctrlOpt = UInt32(controlKey | optionKey)
    static let all: [HotkeyDef] = [
        HotkeyDef(id: 1, code: 0, label: "A", feature: ""),               // mute the mic
        HotkeyDef(id: 2, code: 9, label: "V", feature: "clipHotkey"),     // clipboard
        HotkeyDef(id: 3, code: 8, label: "C", feature: "textActions"),    // text actions
        HotkeyDef(id: 4, code: 49, label: "Space", feature: "actionRing"),// Action Ring
        HotkeyDef(id: 5, code: 46, label: "M", feature: ""),              // menu bar icons
        HotkeyDef(id: 6, code: 37, label: "L", feature: "likeHotkey"),    // like the song
        HotkeyDef(id: 7, code: 35, label: "P", feature: "playlistHotkey"),// add to a playlist
    ]
    static var refs: [EventHotKeyRef] = []
    static var signature = ""
    static var failed: Set<UInt32> = []          // couldn't be held (macOS or another app has those keys)
    static var recording = false { didSet { refresh(force: true) } }   // while you're picking keys, none are held

    static func combo(_ id: UInt32) -> (code: UInt32, mods: UInt32, label: String) {
        if let d = UserDefaults.standard.dictionary(forKey: "hotkey.\(id)"),
           let c = d["code"] as? Int, let m = d["mods"] as? Int, let l = d["label"] as? String {
            return (UInt32(c), UInt32(m), l)
        }
        let def = all.first(where: { $0.id == id }) ?? all[0]
        return (def.code, ctrlOpt, def.label)
    }
    static func isOn(_ d: HotkeyDef) -> Bool { return d.feature.isEmpty || feature(d.feature) }
    static func isDefault(_ id: UInt32) -> Bool { return UserDefaults.standard.object(forKey: "hotkey.\(id)") == nil }

    static func start() {
        refresh(force: true)
        // a switch or a shortcut changed: hold the new set (only redone when something actually changed)
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            Hotkeys.refresh()
        }
    }

    static func refresh(force: Bool = false) {
        let sig = recording ? "recording" : all.map { d -> String in
            let c = combo(d.id)
            return "\(d.id):\(isOn(d)):\(c.code):\(c.mods)"
        }.joined(separator: ",")
        if !force && sig == signature { return }
        signature = sig
        for r in refs { UnregisterEventHotKey(r) }
        refs = []
        failed = []
        if recording { return }
        for d in all where isOn(d) {
            let c = combo(d.id)
            var ref: EventHotKeyRef? = nil
            let status = RegisterEventHotKey(c.code, c.mods, EventHotKeyID(signature: OSType(0x4D4E4348), id: d.id),
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let r = ref { refs.append(r) } else { failed.insert(d.id) }
        }
    }

    // "⌃ ⌥ L"
    static func text(_ id: UInt32) -> String {
        let c = combo(id)
        return modsText(c.mods) + " " + c.label
    }
    static func modsText(_ m: UInt32) -> String {
        var parts: [String] = []
        if m & UInt32(controlKey) != 0 { parts.append("⌃") }
        if m & UInt32(optionKey) != 0 { parts.append("⌥") }
        if m & UInt32(shiftKey) != 0 { parts.append("⇧") }
        if m & UInt32(cmdKey) != 0 { parts.append("⌘") }
        return parts.joined(separator: " ")
    }

    static func carbonMods(_ f: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if f.contains(.control) { m |= UInt32(controlKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        if f.contains(.command) { m |= UInt32(cmdKey) }
        return m
    }

    static func keyLabel(_ e: NSEvent) -> String {
        switch e.keyCode {
        case 49: return "Space"
        case 36: return "↩"
        case 48: return "⇥"
        case 51: return "⌫"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default:
            let s = (e.charactersIgnoringModifiers ?? "").uppercased()
            return s.isEmpty ? "Key \(e.keyCode)" : s
        }
    }

    // Save new keys. Returns why not, or nil if saved.
    static func set(_ id: UInt32, code: UInt32, mods: UInt32, label: String) -> String? {
        for d in all where d.id != id {
            let c = combo(d.id)
            if c.code == code && c.mods == mods { return "Another MyNotch shortcut uses that" }
        }
        UserDefaults.standard.set(["code": Int(code), "mods": Int(mods), "label": label], forKey: "hotkey.\(id)")
        return nil
    }
    static func reset(_ id: UInt32) {
        UserDefaults.standard.removeObject(forKey: "hotkey.\(id)")
        refresh()
    }
}

// The key box in Settings > Shortcuts: click it, press the new keys (Esc to cancel).
// (What's being recorded lives in a shared class, because @State doesn't build with Command Line Tools.)
final class HotkeyUI: ObservableObject {
    static let shared = HotkeyUI()
    @Published var listening: UInt32? = nil       // which shortcut is waiting for keys
    @Published var notes: [UInt32: String] = [:]  // a short message under a shortcut
    @Published var tick = 0                       // bumped to redraw after a change
    @Published var held = ""                      // the modifier keys being held right now, shown while recording
    var monitor: Any? = nil

    func listen(_ id: UInt32) {
        stop()
        notes[id] = nil
        held = ""
        listening = id
        Hotkeys.recording = true          // let go of all shortcuts, so the keys you press come here
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] e in
            guard let self = self else { return e }
            if e.type == .flagsChanged {                 // show the modifiers as you hold them, so you can see it's listening
                self.held = Hotkeys.modsText(Hotkeys.carbonMods(e.modifierFlags))
                return e
            }
            if e.keyCode == 53 { self.stop(); return nil }            // Esc: keep the old keys
            let mods = Hotkeys.carbonMods(e.modifierFlags)
            // Since macOS 15, shortcuts with only Option (or Option-Shift) are blocked by macOS for every app
            // (so apps can't secretly read Option-typed characters). Option works together with Control or Command.
            if mods & UInt32(controlKey | cmdKey) == 0 {
                self.notes[id] = mods & UInt32(optionKey) != 0
                    ? "macOS doesn't allow Option on its own. Add Control or Command too"
                    : "Hold Control or Command too"
                NSSound.beep()
                return nil
            }
            if let why = Hotkeys.set(id, code: UInt32(e.keyCode), mods: mods, label: Hotkeys.keyLabel(e)) {
                self.notes[id] = why
                NSSound.beep()
                return nil
            }
            self.stop()
            if Hotkeys.failed.contains(id) {            // macOS or another app already holds those keys
                Hotkeys.reset(id)
                self.notes[id] = "Those keys are taken by macOS or another app"
                NSSound.beep()
            }
            return nil
        }
    }

    func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        if listening != nil {
            listening = nil
            Hotkeys.recording = false      // hold the shortcuts again, with the new keys
        }
        tick += 1
    }

    func reset(_ id: UInt32) {
        Hotkeys.reset(id)
        notes[id] = nil
        tick += 1
    }
}

struct HotkeyRecorder: View {
    let id: UInt32
    @ObservedObject var ui = HotkeyUI.shared
    var body: some View {
        let on = ui.listening == id
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Button(action: { if on { ui.stop() } else { ui.listen(id) } }) {
                    Text(on ? (ui.held.isEmpty ? "Press keys…" : ui.held + " …") : Hotkeys.text(id))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 8).frame(minWidth: 74, minHeight: 24)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(on ? Color.accentColor.opacity(0.3) : Color.primary.opacity(0.08)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Click, then press the keys you want (Esc to cancel)")
                if !on && !Hotkeys.isDefault(id) {
                    Button(action: { ui.reset(id) }) {
                        Image(systemName: "arrow.counterclockwise").font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.borderless)
                    .help("Back to the original keys")
                }
            }
            if on {
                Text("Nothing happening? Another app already uses those keys").font(.caption2).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 140, alignment: .leading)
            }
            if !on && ui.notes[id] == nil && Hotkeys.failed.contains(id) {
                // switched on, but another app got these keys first, so pressing them does nothing in MyNotch
                Text("Another app uses these keys. Click to pick others").font(.caption2).foregroundColor(.orange)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 140, alignment: .leading)
            }
            if let note = ui.notes[id], !note.isEmpty {
                Text(note).font(.caption2).foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 120, alignment: .leading)
            }
        }
        .id("\(id)-\(ui.tick)")
        .onDisappear { if ui.listening == id { ui.stop() } }
    }
}
