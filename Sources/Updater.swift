import AppKit
import SwiftUI

// The Update button: gets the newest code (from GitHub, if your MyNotch folder came from there),
// rebuilds MyNotch with build.sh and reopens it. No Terminal needed.
final class Updater: ObservableObject {
    static let shared = Updater()
    enum Status: Equatable {
        case unknown, checking, upToDate, ready(String), building, failed(String), noFolder
    }
    @Published var status: Status = .unknown
    static let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/MyNotch-update.log")

    // build.sh notes its own folder each time it runs
    var folder: URL? {
        guard let path = UserDefaults.standard.string(forKey: "sourceFolder"),
              FileManager.default.fileExists(atPath: (path as NSString).appendingPathComponent("build.sh")) else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }
    var folderName: String { return folder.map { $0.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") } ?? "Not found" }
    var fromGitHub: Bool { return folder.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent(".git").path) } ?? false }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Where is your MyNotch folder?"
        panel.message = "Pick the folder that has build.sh in it."
        panel.prompt = "Use Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        UserDefaults.standard.set(url.path, forKey: "sourceFolder")
        check()
    }

    // When the running copy was built
    let builtDate: Date = {
        let url = Bundle.main.executableURL ?? Bundle.main.bundleURL
        return (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
    }()

    func newestChange(in folder: URL) -> Date {
        var newest = Date.distantPast
        var files = ["build.sh", "Info.plist", "AppIcon.icns"].map { folder.appendingPathComponent($0) }
        if let list = try? FileManager.default.contentsOfDirectory(at: folder.appendingPathComponent("Sources"), includingPropertiesForKeys: nil) {
            files += list.filter { $0.pathExtension == "swift" }
        }
        for u in files {
            if let d = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, d > newest { newest = d }
        }
        return newest
    }

    static func sh(_ command: String, in dir: URL) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", command]
        p.currentDirectoryURL = dir
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin"
        env["GIT_TERMINAL_PROMPT"] = "0"      // never stop to ask for a password
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    // Looks for new code on GitHub and in the folder.
    func check(_ done: ((Bool) -> Void)? = nil) {
        if status == .building { return }
        guard let folder = folder else { status = .noFolder; done?(false); return }
        status = .checking
        let git = fromGitHub
        DispatchQueue.global().async {
            var behind = 0
            if git {
                _ = Self.sh("git fetch --quiet", in: folder)
                behind = Int(Self.sh("git rev-list --count HEAD..@{u} 2>/dev/null", in: folder).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            }
            let local = self.newestChange(in: folder) > self.builtDate.addingTimeInterval(2)
            DispatchQueue.main.async {
                if behind > 0 { self.status = .ready(behind == 1 ? "1 new change on GitHub" : "\(behind) new changes on GitHub") }
                else if local { self.status = .ready("New code in your MyNotch folder") }
                else { self.status = .upToDate }
                done?(behind > 0 || local)
            }
        }
    }

    func update() {
        guard status != .building, let folder = folder else { if folder == nil { status = .noFolder }; return }
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        fm.createFile(atPath: Self.logURL.path, contents: nil)
        guard let log = FileHandle(forWritingAtPath: Self.logURL.path) else { status = .failed("Couldn't write the update log."); return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", "if [ -d .git ]; then git pull --ff-only || echo \"Couldn't download from GitHub, building what's in the folder.\"; fi; bash build.sh"]
        p.currentDirectoryURL = folder
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin"
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["MYNOTCH_UPDATER"] = "1"           // build.sh just installs; MyNotch reopens itself
        p.environment = env
        p.standardOutput = log
        p.standardError = log
        p.terminationHandler = { proc in
            let code = proc.terminationStatus
            DispatchQueue.main.async {
                try? log.close()
                if code == 0 { self.relaunch(); return }
                let why = Self.lastLines()
                self.status = .failed(why)
                let a = NSAlert()
                a.messageText = "The update didn't work"
                a.informativeText = why + "\n\nMyNotch is still running the version you had. The full details are in Library/Logs/MyNotch-update.log."
                a.alertStyle = .warning
                Self.run(a)
            }
        }
        do { try p.run(); status = .building } catch { status = .failed(error.localizedDescription) }
    }

    func relaunch() {
        let path = UserDefaults.standard.string(forKey: "installedAppPath") ?? Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }

    static func lastLines() -> String {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return "Something went wrong." }
        let lines = text.split(separator: "\n").suffix(4).joined(separator: "\n")
        return lines.isEmpty ? "Something went wrong." : lines
    }

    @discardableResult
    static func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate(ignoringOtherApps: true)
        alert.window.level = .floating
        return alert.runModal()
    }

    // Check for Updates… in the menu bar menu
    func checkFromMenu() {
        if status == .building {
            let a = NSAlert()
            a.messageText = "MyNotch is updating"
            a.informativeText = "It will close and open again by itself in a minute or so."
            Self.run(a)
            return
        }
        check { ready in
            let a = NSAlert()
            if self.status == .noFolder {
                a.messageText = "Couldn't find your MyNotch folder"
                a.informativeText = "Pick the folder that has build.sh in it."
                a.addButton(withTitle: "Choose Folder…")
                a.addButton(withTitle: "Cancel")
                if Self.run(a) == .alertFirstButtonReturn { self.chooseFolder() }
                return
            }
            if ready {
                a.messageText = "An update is ready"
                a.informativeText = "MyNotch will build the new version, then close and open again by itself. This takes about a minute."
                a.addButton(withTitle: "Update Now")
                a.addButton(withTitle: "Later")
            } else {
                a.messageText = "MyNotch is up to date"
                a.informativeText = "You have version \(appVersion)."
                a.addButton(withTitle: "OK")
                a.addButton(withTitle: "Rebuild Anyway")
            }
            let answer = Self.run(a)
            if (ready && answer == .alertFirstButtonReturn) || (!ready && answer == .alertSecondButtonReturn) { self.update() }
        }
    }
}

// Where MyNotch's small diagnostic logs go (sizes and positions only): the build folder next to the code if
// you built it yourself, otherwise Library/Logs, like other Mac apps
func diagnosticLog(_ name: String) -> URL {
    if let f = Updater.shared.folder { return f.appendingPathComponent("build/" + name) }
    return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/MyNotch-" + name)
}

// Settings > General > Updates
struct UpdateSection: View {
    @ObservedObject var u = Updater.shared
    @ObservedObject var ua = UpdateAlert.shared
    var body: some View {
        if u.folder == nil {
            downloaded
        } else {
            built
        }
        Section {
            if !ua.latest.isEmpty {
                HStack {
                    Label("Version \(ua.latest) is out", systemImage: "arrow.down.circle.fill")
                    Spacer()
                    Button("Download") { NSWorkspace.shared.open(ua.pageURL) }
                }
            }
            FeatureToggle("updateAlerts", "Tell me when there's a new version", "Checks MyNotch's GitHub page a few times a day and shows a pop-up (once a day at most)")
        }
    }

    // Downloaded from GitHub Releases: there's no code folder on this Mac, so new versions come from Releases
    var downloaded: some View {
        Section {
            LabeledContent("Version", value: appVersion)
            HStack {
                Text("New versions are on MyNotch's GitHub page.").foregroundStyle(.secondary)
                Spacer()
                Button("Get the Newest Version") {
                    NSWorkspace.shared.open(URL(string: "https://github.com/J04FT/MyNotch/releases/latest")!)
                }
            }
        } header: {
            SectionTitle("Updates")
        } footer: {
            HStack(spacing: 4) {
                Text("Built MyNotch yourself from its code?").font(.caption).foregroundStyle(.secondary)
                Button("Find Your MyNotch Folder…") { u.chooseFolder() }.buttonStyle(.link).font(.caption)
            }
        }
    }

    // Built from the code (build.sh remembers its folder): updates in one click
    var built: some View {
        Section {
            LabeledContent("Version", value: appVersion)
            LabeledContent("MyNotch folder") {
                HStack(spacing: 8) {
                    Text(u.folderName).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    Button("Change…") { u.chooseFolder() }
                }
            }
            HStack(spacing: 10) {
                statusView
                Spacer()
                switch u.status {
                case .ready:
                    Button("Update Now") { u.update() }.buttonStyle(.borderedProminent)
                case .building, .checking:
                    ProgressView().controlSize(.small)
                default:
                    Button("Check for Updates") { u.check() }
                    if u.status == .upToDate { Button("Rebuild Anyway") { u.update() } }
                }
            }
        } header: {
            SectionTitle("Updates")
        } footer: {
            Text("Update Now downloads the newest MyNotch from GitHub (if your folder came from there), builds it and reopens MyNotch. If it goes wrong, the details are in Library/Logs/MyNotch-update.log.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { if u.status == .unknown { u.check() } }
    }

    @ViewBuilder
    var statusView: some View {
        switch u.status {
        case .unknown: Text("Not checked yet").foregroundStyle(.secondary)
        case .checking: Text("Checking…").foregroundStyle(.secondary)
        case .upToDate: Label("Up to date", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .ready(let what): Label(what, systemImage: "arrow.down.circle.fill").foregroundStyle(.blue)
        case .building: Text("Building the new version… MyNotch will reopen by itself.").foregroundStyle(.secondary)
        case .failed(let why):
            VStack(alignment: .leading, spacing: 2) {
                Label("The update didn't work", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(why).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(4)
            }
        case .noFolder: Label("Couldn't find the MyNotch folder", systemImage: "questionmark.folder").foregroundStyle(.orange)
        }
    }
}
