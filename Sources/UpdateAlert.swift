import AppKit
import SwiftUI

// A pop-up in the notch when a newer MyNotch is on GitHub Releases. Checks soon after opening, then every
// 6 hours, and pops up at most once a day. Switch it off in Settings > General > Updates.
// It compares the newest release's tag (like V1.1) with this copy's version (Info.plist), so when you
// publish a release, bump CFBundleShortVersionString in Info.plist to match the tag.
final class UpdateAlert: ObservableObject {
    static let shared = UpdateAlert()
    @Published var latest = ""          // the newer version on GitHub, or "" if this one is the newest
    @Published var pageURL = URL(string: "https://github.com/J04FT/MyNotch/releases/latest")!
    var timer: Timer?

    func stop() { timer?.invalidate(); timer = nil }

    func start() {
        if timer != nil { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { self.check() }
        let t = Timer(timeInterval: 6 * 3600, repeats: true) { _ in self.check() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // "V1.2" vs "1.10" etc: compares number by number
    static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            var t = s.trimmingCharacters(in: .whitespaces)
            if t.lowercased().hasPrefix("v") { t.removeFirst() }
            return t.split(separator: ".").map { Int(String($0.prefix(while: { $0.isNumber }))) ?? 0 }
        }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0
            let q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    func check() {
        if !feature("updateAlerts") { return }
        var r = URLRequest(url: URL(string: "https://api.github.com/repos/J04FT/MyNotch/releases/latest")!)
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        r.timeoutInterval = 10
        URLSession.shared.dataTask(with: r) { data, resp, _ in
            guard (resp as? HTTPURLResponse)?.statusCode == 200, let d = data,
                  let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                  let tag = j["tag_name"] as? String else { return }
            let page = (j["html_url"] as? String).flatMap { URL(string: $0) }
            DispatchQueue.main.async { self.found(tag, page) }
        }.resume()
    }

    func found(_ tag: String, _ page: URL?) {
        guard Self.isNewer(tag, than: appVersion) else { latest = ""; return }
        var v = tag
        if v.lowercased().hasPrefix("v") { v.removeFirst() }
        latest = v
        if let p = page { pageURL = p }
        let now = Date().timeIntervalSince1970
        if now - UserDefaults.standard.double(forKey: "update.lastAlert") < 20 * 3600 { return }   // once a day at most
        UserDefaults.standard.set(now, forKey: "update.lastAlert")
        let how = Updater.shared.folder == nil ? "Download it in Settings > General" : "Press Update Now in Settings > General"
        model.toast("arrow.down.circle.fill", "MyNotch \(v) is out", how, seconds: 8)
    }
}
