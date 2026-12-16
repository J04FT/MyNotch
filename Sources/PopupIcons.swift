import SwiftUI
import AppKit
import AVFoundation
import UniformTypeIdentifiers

// ---- choose the picture each pop-up uses (Settings > Pop-ups > Customise Icons) ----
// "flat" (the usual symbol), "microsoft" (emoji pictures packed with MyNotch: Fluent Emoji, MIT),
// "emoji" (Apple's emoji, drawn by your Mac),
// "apple" (the spinning AirPods and Beats that macOS already has) or "own" (your picture).
struct IconKind: Identifiable {
    let id: String
    let name: String
    let detail: String
    let symbol: String
    let emoji: String
}

let iconKinds: [IconKind] = [
    IconKind(id: "headphones", name: "AirPods and Beats", detail: "When headphones connect", symbol: "airpodspro", emoji: "🎧"),
    IconKind(id: "mouse", name: "Mouse", detail: "When it connects or disconnects", symbol: "computermouse.fill", emoji: "🖱️"),
    IconKind(id: "keyboard", name: "Keyboard", detail: "When it connects or disconnects", symbol: "keyboard.fill", emoji: "⌨️"),
    IconKind(id: "controller", name: "Controller", detail: "When it connects or disconnects", symbol: "gamecontroller.fill", emoji: "🎮"),
    IconKind(id: "charging", name: "Charging", detail: "Plugged in, and fully charged", symbol: "bolt.fill", emoji: "⚡️"),
    IconKind(id: "lowBattery", name: "Low battery", detail: "The warnings at 20%, 10% and 5%", symbol: "battery.25percent", emoji: "🪫"),
    IconKind(id: "volume", name: "Volume", detail: "The volume bar (mute keeps the flat icon)", symbol: "speaker.wave.3.fill", emoji: "🔊"),
    IconKind(id: "brightness", name: "Brightness", detail: "The brightness bar", symbol: "sun.max.fill", emoji: "☀️"),
    IconKind(id: "capsLock", name: "Caps Lock", detail: "Caps Lock on and off", symbol: "capslock.fill", emoji: "🔠")
]

enum PopupIcons {
    static let folder = NSHomeDirectory() + "/Library/Application Support/MyNotch/icons"
    private static var cache: [String: NSImage] = [:]

    static func kind(_ symbol: String) -> String? {
        if symbol.hasPrefix("airpods") || symbol == "headphones" { return "headphones" }
        if symbol.hasPrefix("capslock") { return "capsLock" }
        switch symbol {
        case "computermouse.fill": return "mouse"
        case "keyboard.fill": return "keyboard"
        case "gamecontroller.fill": return "controller"
        case "bolt.fill", "battery.100percent.bolt": return "charging"
        case "battery.0percent", "battery.25percent", "battery.25": return "lowBattery"
        default: return nil
        }
    }

    static func choice(_ kind: String) -> String { return UserDefaults.standard.string(forKey: "icon." + kind) ?? "flat" }
    static func set(_ kind: String, _ value: String) {
        UserDefaults.standard.set(value, forKey: "icon." + kind)
        IconStore.shared.version += 1
    }

    static func microsoft(_ kind: String) -> NSImage? {
        if let i = cache["ms." + kind] { return i }
        guard let u = Bundle.main.url(forResource: kind, withExtension: "png", subdirectory: "Icons"), let i = NSImage(contentsOf: u) else { return nil }
        cache["ms." + kind] = i
        return i
    }

    static func own(_ kind: String) -> NSImage? {
        if let i = cache["own." + kind] { return i }
        guard let i = NSImage(contentsOfFile: folder + "/" + kind + ".png") else { return nil }
        cache["own." + kind] = i
        return i
    }

    // Apple's emoji, turned into a picture
    static func emoji(_ kind: String) -> NSImage? {
        if let i = cache["emoji." + kind] { return i }
        guard let e = iconKinds.first(where: { $0.id == kind })?.emoji else { return nil }
        let text = NSAttributedString(string: e, attributes: [.font: NSFont.systemFont(ofSize: 96)])
        let size = text.size()
        guard size.width > 0, size.height > 0 else { return nil }
        let side = max(size.width, size.height)
        let i = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            text.draw(at: NSPoint(x: (side - size.width) / 2, y: (side - size.height) / 2))
            return true
        }
        cache["emoji." + kind] = i
        return i
    }

    // The still picture for a choice (Apple's are animations: see ApplePicture)
    static func still(_ kind: String) -> NSImage? {
        switch choice(kind) {
        case "microsoft": return microsoft(kind)
        case "emoji": return emoji(kind)
        case "own": return own(kind)
        default: return nil
        }
    }

    // Does this pop-up have a picture, or should it draw its usual symbol?
    static func hasPicture(_ symbol: String, _ product: Int?) -> Bool {
        guard let k = kind(symbol) else { return false }
        if choice(k) == "apple" { return AppleArt.movie(product) != nil }
        return still(k) != nil
    }

    static func chooseOwn(_ kind: String) {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image]
        p.message = "Choose a picture. A PNG with a see-through background looks best."
        NSApp.activate(ignoringOtherApps: true)
        guard p.runModal() == .OK, let url = p.url, let img = NSImage(contentsOf: url), img.size.width > 0, img.size.height > 0 else { return }
        // keep a small copy of our own, so moving the original doesn't matter
        let k = min(1, 256 / max(img.size.width, img.size.height))
        let w = max(1, Int(img.size.width * k)), h = max(1, Int(img.size.height * k))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        guard (try? data.write(to: URL(fileURLWithPath: folder + "/" + kind + ".png"))) != nil else { return }
        cache["own." + kind] = nil
        set(kind, "own")
    }

    static func reset() {
        for k in iconKinds { UserDefaults.standard.removeObject(forKey: "icon." + k.id) }
        IconStore.shared.version += 1
    }
}

final class IconStore: ObservableObject {
    static let shared = IconStore()
    @Published var version = 0      // bumped to redraw after a change
}

// Apple's spinning AirPods and Beats. They're played straight from macOS on your Mac (nothing of Apple's is
// copied into MyNotch). Their black background is made see-through, so there's no square around them.
final class AppleArt: ObservableObject {
    static let shared = AppleArt()
    @Published private(set) var frames: [Int: [CGImage]] = [:]
    @Published private(set) var failed: Set<Int> = []
    private var loading: Set<Int> = []
    static let base = "/System/Library/CoreServices/BluetoothUIService.app/Contents/Resources"

    // nil = macOS has no picture for this model (or it moved in an update): the flat icon is used
    static func movie(_ product: Int?) -> URL? {
        guard var id = product else { return nil }
        if id == 8228 { id = 8212 }          // AirPods Pro 2 (USB-C) looks like AirPods Pro 2
        if id == 8219 { id = 8217 }          // AirPods 4 with noise cancelling looks like AirPods 4
        if id == 8248 { return nil }         // this one has a grey box behind it
        let path = base + "/Banner-PID-\(id)-mov/Banner-PID-\(id)-Loop.mov"
        if FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
        // macOS sometimes puts the same animation in a variant folder, for example
        // Banner-PID-8217-Case-mov. Keep this lookup tolerant across macOS releases.
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: base) else { return nil }
        let prefix = "Banner-PID-\(id)"
        for name in names where name.hasPrefix(prefix) && name.hasSuffix("-mov") {
            let folder = base + "/" + name
            guard let files = try? FileManager.default.contentsOfDirectory(atPath: folder) else { continue }
            if let file = files.first(where: { $0.hasSuffix("Loop.mov") }) {
                return URL(fileURLWithPath: folder + "/" + file)
            }
        }
        return nil
    }

    func load(_ product: Int) {
        if frames[product] != nil || loading.contains(product) { return }
        guard let url = AppleArt.movie(product) else { return }
        loading.insert(product)
        DispatchQueue.global(qos: .userInitiated).async {
            let list = AppleArt.read(url)
            DispatchQueue.main.async {
                self.loading.remove(product)
                if list.isEmpty { self.failed.insert(product) }
                else { self.frames = [product: list]; self.failed.remove(product) }      // only keep the latest, to save memory
            }
        }
    }

    // every other frame (30 a second), small, with the black around the edges removed
    private static func read(_ url: URL) -> [CGImage] {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first, let reader = try? AVAssetReader(asset: asset) else { dbg("apple-art: couldn't open \(url.lastPathComponent)"); return [] }
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(out)
        guard reader.startReading() else { dbg("apple-art: couldn't start, \(reader.error?.localizedDescription ?? "no error")"); return [] }
        let ci = CIContext()
        var list: [CGImage] = []
        var n = 0
        // "reader" must stay alive until the last frame: the optimised build may otherwise free it straight away
        defer { dbg("apple-art: read \(list.count) frames from \(url.lastPathComponent), status \(reader.status.rawValue), \(reader.error?.localizedDescription ?? "no error")"); withExtendedLifetime((asset, reader)) {} }
        while let sample = out.copyNextSampleBuffer() {
            n += 1
            if n % 2 == 0 { continue }
            autoreleasepool {
                if let buffer = CMSampleBufferGetImageBuffer(sample) {
                    let image = CIImage(cvPixelBuffer: buffer)
                    if let cg = ci.createCGImage(image, from: image.extent), let cut = cutOut(cg, 112) { list.append(cut) }
                }
            }
        }
        return list
    }

    // Shrinks a frame and clears the black that touches its edges (black headphones in the middle stay)
    private static func cutOut(_ image: CGImage, _ side: Int) -> CGImage? {
        guard let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let raw = c.data else { return nil }
        let p = raw.bindMemory(to: UInt8.self, capacity: side * side * 4)
        var seen = [Bool](repeating: false, count: side * side)
        var todo: [Int] = []
        for i in 0..<side { todo += [i, (side - 1) * side + i, i * side, i * side + side - 1] }
        while let at = todo.popLast() {
            if seen[at] { continue }
            seen[at] = true
            let o = at * 4
            if max(p[o], p[o + 1], p[o + 2]) > 10 { continue }      // not background
            p[o] = 0; p[o + 1] = 0; p[o + 2] = 0; p[o + 3] = 0
            let x = at % side, y = at / side
            if x > 0 { todo.append(at - 1) }
            if x < side - 1 { todo.append(at + 1) }
            if y > 0 { todo.append(at - side) }
            if y < side - 1 { todo.append(at + side) }
        }
        return c.makeImage()
    }
}

struct ApplePicture: View {
    let product: Int
    let size: CGFloat
    @ObservedObject var art = AppleArt.shared
    var body: some View {
        Group {
            if let list = art.frames[product], !list.isEmpty {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                    let i = Int(ctx.date.timeIntervalSinceReferenceDate * 30) % list.count
                    Image(decorative: list[i], scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                }
            } else if art.failed.contains(product) {
                Image(systemName: "airpodspro").font(.system(size: size * 0.6, weight: .semibold)).foregroundColor(.white)
            } else {
                Image(systemName: "airpodspro").font(.system(size: size * 0.6, weight: .semibold)).foregroundColor(.white.opacity(0.55))
            }
        }
        .frame(width: size, height: size)
        .onAppear { art.load(product) }
    }
}

// A pop-up's picture, when PopupIcons.hasPicture says there is one
struct PopupPicture: View {
    let symbol: String
    let product: Int?
    let size: CGFloat
    var body: some View {
        if let k = PopupIcons.kind(symbol) {
            if PopupIcons.choice(k) == "apple", let id = product {
                ApplePicture(product: id, size: size)
            } else if let img = PopupIcons.still(k) {
                Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
            }
        }
    }
}

// The volume / brightness bar's icon: your picture if you chose one, otherwise the usual symbol
struct HudPicture<Symbol: View>: View {
    @ObservedObject var m: Model
    let size: CGFloat
    @ViewBuilder let symbol: () -> Symbol
    var body: some View {
        if let img = picture {
            Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            symbol()
        }
    }
    var picture: NSImage? {
        if m.hudKind == "brightness" { return PopupIcons.still("brightness") }
        if m.hudKind == "keyboard" || m.volMuted || m.volLevel < 0.005 { return nil }
        return PopupIcons.still("volume")
    }
}

// ---- the Customise Icons window ----
final class IconsWindow {
    static let shared = IconsWindow()
    var win: NSWindow? = nil
    func open() {
        if win == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: IconsView()))
            w.title = "Customise Icons"
            w.styleMask = [.titled, .closable]
            w.setContentSize(NSSize(width: 700, height: 640))
            w.isReleasedWhenClosed = false
            w.center()
            win = w
        }
        NSApp.activate(ignoringOtherApps: true)
        win?.makeKeyAndOrderFront(nil)
    }
}

struct IconsView: View {
    @ObservedObject var store = IconStore.shared
    @ObservedObject var art = AppleArt.shared
    var body: some View {
        VStack(spacing: 0) {
            Text("Pick a picture for each pop-up. You can mix them. Apple 3D is only for AirPods and Beats.")
                .font(.callout).foregroundStyle(.secondary).padding(12)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(iconKinds) { k in row(k) }
                }
                .padding(.horizontal, 14)
                .id(store.version)
            }
            HStack {
                Text("Emoji column: Microsoft Fluent Emoji.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Reset All to Flat") { PopupIcons.reset() }
            }
            .padding(12)
        }
        .frame(width: 700, height: 640)
    }

    func row(_ k: IconKind) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(k.name).font(.system(size: 13, weight: .semibold))
                Text(k.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            .frame(width: 150, alignment: .leading)
            tile(k, "flat", "Flat", on: true) {
                Image(systemName: k.symbol).font(.system(size: 18, weight: .semibold)).foregroundColor(.white)
            }
            tile(k, "microsoft", "Emoji", on: PopupIcons.microsoft(k.id) != nil) {
                if let img = PopupIcons.microsoft(k.id) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).frame(width: 30, height: 30) }
                else { Text("-").foregroundColor(.gray) }
            }
            tile(k, "emoji", "Apple emoji", on: true) {
                if let img = PopupIcons.emoji(k.id) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).frame(width: 30, height: 30) }
            }
            tile(k, "apple", "Apple 3D", on: k.id == "headphones") {
                if k.id == "headphones" { ApplePicture(product: sampleProduct(), size: 34) }
                else { Text("-").foregroundColor(.gray) }
            }
            tile(k, "own", "Your own", on: true) {
                if let img = PopupIcons.own(k.id) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).frame(width: 30, height: 30) }
                else { Image(systemName: "plus").font(.system(size: 14, weight: .bold)).foregroundColor(.gray) }
            }
            Spacer(minLength: 0)
            Button("Show Example") { example(k) }.controlSize(.small)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
    }

    func tile<V: View>(_ k: IconKind, _ value: String, _ label: String, on: Bool, @ViewBuilder picture: () -> V) -> some View {
        let chosen = PopupIcons.choice(k.id) == value
        let image = picture()
        return Button(action: {
            if value == "own" && (chosen || PopupIcons.own(k.id) == nil) { PopupIcons.chooseOwn(k.id) }
            else { PopupIcons.set(k.id, value) }
        }) {
            VStack(spacing: 2) {
                ZStack { image }
                    .frame(width: 58, height: 40)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.black))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(chosen ? Color.accentColor : Color.clear, lineWidth: 2.5))
                Text(label).font(.caption2).foregroundStyle(chosen ? .primary : .secondary)
            }
            .opacity(on ? 1 : 0.3)
        }
        .buttonStyle(.plain)
        .disabled(!on)
        .help(value == "own" ? "Click again to choose a different picture" : "")
    }

    // the last headphones you connected, or AirPods 4
    func sampleProduct() -> Int {
        let last = UserDefaults.standard.integer(forKey: "icons.lastProduct")
        if AppleArt.movie(last) != nil { return last }
        return [8230, 8231, 8217, 8212].first(where: { AppleArt.movie($0) != nil }) ?? 8217
    }

    func example(_ k: IconKind) {
        switch k.id {
        case "headphones":
            AppleArt.shared.load(sampleProduct())
            model.toast("airpodspro", "AirPods Pro", "L 80%  R 78%", product: sampleProduct(), seconds: 4)
        case "volume": model.showLevel("volume", 0.6)
        case "brightness": model.showLevel("brightness", 0.6)
        case "charging": model.toast(k.symbol, "Charging", "82%")
        case "lowBattery": model.toast(k.symbol, "Low battery", "18% left")
        case "capsLock": model.toast(k.symbol, "Caps Lock on")
        default: model.toast(k.symbol, k.name, "Connected")
        }
    }
}
