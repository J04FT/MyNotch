import SwiftUI
import AppKit
import Combine

// ---- quick launch: apps, websites and Shortcuts in the Tools tab ----
struct LaunchItem: Codable, Identifiable {
    var id = UUID()
    var kind: String       // "app", "web" or "shortcut"
    var name: String
    var value: String      // app path, web address or shortcut name
}

final class Launcher: ObservableObject {
    static let shared = Launcher()
    @Published var items: [LaunchItem] = {
        guard let d = UserDefaults.standard.data(forKey: "launchItems"),
              let t = try? JSONDecoder().decode([LaunchItem].self, from: d) else { return [] }
        return t
    }()
    var subs: [AnyCancellable] = []
    init() {
        subs.append($items.dropFirst().sink { t in
            if let d = try? JSONEncoder().encode(t) { UserDefaults.standard.set(d, forKey: "launchItems") }
        })
    }
    @Published var webDraft = ""
    @Published var shortcuts: [String] = []

    func open(_ i: LaunchItem) {
        model.islandHover = false
        switch i.kind {
        case "app": NSWorkspace.shared.open(URL(fileURLWithPath: i.value))
        case "web":
            let v = i.value.contains("://") ? i.value : "https://" + i.value
            if let u = URL(string: v) { NSWorkspace.shared.open(u) }
        default:
            DispatchQueue.global().async { _ = runTool("/usr/bin/shortcuts", ["run", i.value]) }
            model.toast("square.2.layers.3d.fill", "Running", i.name)
        }
    }
    func addApp() {
        let p = NSOpenPanel()
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowedContentTypes = [.application]
        p.allowsMultipleSelection = true
        NSApp.activate(ignoringOtherApps: true)
        guard p.runModal() == .OK else { return }
        for u in p.urls { items.append(LaunchItem(kind: "app", name: u.deletingPathExtension().lastPathComponent, value: u.path)) }
    }
    func addWeb() {
        let v = webDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.isEmpty { return }
        let host = URL(string: v.contains("://") ? v : "https://" + v)?.host ?? v
        items.append(LaunchItem(kind: "web", name: host.replacingOccurrences(of: "www.", with: ""), value: v))
        webDraft = ""
    }
    func loadShortcuts() {
        DispatchQueue.global().async {
            let list = runTool("/usr/bin/shortcuts", ["list"]).components(separatedBy: "\n").filter { !$0.isEmpty }.sorted()
            DispatchQueue.main.async { self.shortcuts = list }
        }
    }
}

struct LaunchIcon: View {
    let item: LaunchItem
    var size: CGFloat = 28
    var body: some View {
        Group {
            if item.kind == "app" {
                Image(nsImage: NSWorkspace.shared.icon(forFile: item.value)).resizable()
            } else {
                Image(systemName: item.kind == "web" ? "globe" : "square.2.layers.3d.fill")
                    .font(.system(size: size * 0.46, weight: .semibold)).foregroundColor(.white)
                    .frame(width: size, height: size)
                    .background(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                        .fill(item.kind == "web" ? Color.blue.gradient : Color.pink.gradient))
            }
        }
        .frame(width: size, height: size)
    }
}

// The row in the Tools tab
struct LaunchRow: View {
    @ObservedObject var l = Launcher.shared
    var body: some View {
        HStack(spacing: 10) {
            ForEach(l.items.prefix(9)) { i in
                Button(action: { l.open(i) }) { LaunchIcon(item: i) }
                    .buttonStyle(Press())
                    .help(i.name)
            }
        }
        .frame(height: 34)
    }
}

// Settings > Quick Launch
struct LaunchPage: View {
    @ObservedObject var l = Launcher.shared
    var body: some View {
        VStack(spacing: 0) {
            Form {
                TimerPresetsSection()
                Section {
                    if l.items.isEmpty {
                        Text("Nothing yet. Add apps, websites or Shortcuts below.").foregroundStyle(.secondary)
                    }
                    ForEach(l.items) { i in
                        HStack(spacing: 10) {
                            LaunchIcon(item: i, size: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(i.name)
                                Text(i.kind == "app" ? "App" : (i.kind == "web" ? i.value : "Shortcut")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(action: { move(i, -1) }) { Image(systemName: "chevron.up") }.buttonStyle(.borderless)
                            Button(action: { move(i, 1) }) { Image(systemName: "chevron.down") }.buttonStyle(.borderless)
                            Button(action: { l.items.removeAll { $0.id == i.id } }) { Image(systemName: "trash") }.buttonStyle(.borderless)
                        }
                    }
                } header: {
                    SectionTitle("Quick Launch")
                } footer: {
                    Text("The first 9 show in the notch's Tools tab. Click one to open it.").font(.caption).foregroundStyle(.secondary)
                }
                Section(header: SectionTitle("Add")) {
                    HStack {
                        Text("App")
                        Spacer()
                        Button("Choose App…") { l.addApp() }
                    }
                    HStack {
                        TextField("Website", text: $l.webDraft, prompt: Text("Website, like github.com")).labelsHidden()
                        Button("Add") { l.addWeb() }.disabled(l.webDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    HStack {
                        Text("Shortcut")
                        Spacer()
                        Menu("Choose Shortcut") {
                            if l.shortcuts.isEmpty { Text("No shortcuts found") }
                            ForEach(l.shortcuts, id: \.self) { s in
                                Button(s) { l.items.append(LaunchItem(kind: "shortcut", name: s, value: s)) }
                            }
                        }
                        .frame(width: 180)
                    }
                }
            }
            .formStyle(.grouped)
        }
        .onAppear { l.loadShortcuts() }
    }
    func move(_ i: LaunchItem, _ by: Int) {
        guard let a = l.items.firstIndex(where: { $0.id == i.id }) else { return }
        let b = a + by
        if b < 0 || b >= l.items.count { return }
        l.items.swapAt(a, b)
    }
}
