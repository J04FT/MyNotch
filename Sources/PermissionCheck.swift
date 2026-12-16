import AppKit
import ApplicationServices

// After an update: check the permissions still work, and explain how to fix them if not.
// The downloaded DMG is signed without an Apple developer account, so macOS sees each new version as a
// different app. Its old permission switches can still look ON in System Settings but no longer count:
// the fix is to remove MyNotch from the list (the minus button) and open it again.
// macOS 27.3 split the old Accessibility list in two. Apps like MyNotch, that use the keyboard and control other
// apps, are now listed under "System & App Protection Override"; "Accessibility" is kept for assistive apps.
let accessName: String = ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0))
    ? "System & App Protection Override" : "Accessibility"

enum PermissionCheck {
    static func afterLaunch() {
        let d = UserDefaults.standard
        let last = d.string(forKey: "lastRunVersion") ?? ""
        d.set(appVersion, forKey: "lastRunVersion")
        // only for an update (not a first install, where the welcome tour asks for everything)
        guard !last.isEmpty, last != appVersion, d.bool(forKey: "welcome.done") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { check(from: last) }
    }

    static func check(from old: String) {
        var missing: [(name: String, pane: String)] = []
        if !AXIsProcessTrusted() { missing.append((accessName, "Privacy_Accessibility")) }
        if feature("liveWave") && !CGPreflightScreenCaptureAccess() {
            missing.append(("Screen & System Audio Recording", "Privacy_ScreenCapture"))
        }
        if missing.isEmpty { return }
        let names = missing.map { $0.name }.joined(separator: " and ")
        let a = NSAlert()
        a.messageText = "MyNotch updated to \(appVersion). One more step"
        a.informativeText = """
        macOS treats each new version as a new app, so \(names) needs allowing again. Without it, things like the volume keys and keyboard shortcuts won't work.

        1. Open Settings below.
        2. If MyNotch is already in the list (even switched on), select it and press the minus button (−).
        3. Press plus (+), pick MyNotch from Applications, and switch it on.
        4. Quit and reopen MyNotch.
        """
        a.addButton(withTitle: "Open Settings")
        a.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        a.window.level = .floating
        if a.runModal() == .alertFirstButtonReturn { openPrivacyPane(missing[0].pane) }
    }
}
