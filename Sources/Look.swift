import SwiftUI
import AppKit

// The main colour of an album cover, made bright enough to read on the black notch.
func mainColourHex(_ img: NSImage) -> String? {
    guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    let n = 24
    var px = [UInt8](repeating: 0, count: n * n * 4)
    let ok: Bool = px.withUnsafeMutableBytes { buf in
        guard let ctx = CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        return true
    }
    if !ok { return nil }
    // Sort the pixels into 12 hue groups and pick the most colourful group
    var weight = [Double](repeating: 0, count: 12)
    var sums = [[Double]](repeating: [0, 0, 0], count: 12)
    for i in stride(from: 0, to: px.count, by: 4) {
        let r = CGFloat(px[i]) / 255, g = CGFloat(px[i + 1]) / 255, b = CGFloat(px[i + 2]) / 255
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        NSColor(red: r, green: g, blue: b, alpha: 1).getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        if s < 0.2 || v < 0.2 { continue }            // greys and near-black don't count
        let bin = min(11, Int(h * 12))
        let w = Double(s * v)
        weight[bin] += w
        sums[bin][0] += Double(r) * w
        sums[bin][1] += Double(g) * w
        sums[bin][2] += Double(b) * w
    }
    guard let best = weight.indices.max(by: { weight[$0] < weight[$1] }), weight[best] > Double(n * n) * 0.03 else {
        return "E6E6E6"                               // black-and-white cover: soft white
    }
    let c = NSColor(red: CGFloat(sums[best][0] / weight[best]), green: CGFloat(sums[best][1] / weight[best]),
                    blue: CGFloat(sums[best][2] / weight[best]), alpha: 1)
    var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
    c.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
    guard let out = NSColor(hue: h, saturation: min(max(s, 0.45), 0.85), brightness: max(v, 0.85), alpha: 1)
            .usingColorSpace(.sRGB) else { return nil }
    return String(format: "%02X%02X%02X", Int(out.redComponent * 255), Int(out.greenComponent * 255), Int(out.blueComponent * 255))
}

// Colour for each kind of pop-up icon.
func popupColour(_ icon: String, fallback: Color = amber) -> Color {
    if icon.hasPrefix("bolt") { return Color(red: 0.25, green: 0.85, blue: 0.45) }                       // charging
    if icon == "battery.25" || icon.hasPrefix("mic.slash") { return Color(red: 1, green: 0.36, blue: 0.36) } // low battery, mic muted
    if icon == "mic.fill" { return Color.orange }
    if ["moon.fill", "book.fill", "bed.double.fill", "briefcase.fill", "person.fill", "gamecontroller.fill"].contains(icon) {
        return Color(red: 0.45, green: 0.58, blue: 1)                                                     // Focus
    }
    if icon.hasPrefix("cloud") { return Color(red: 0.5, green: 0.75, blue: 1) }                          // rain
    if icon.hasPrefix("battery") || icon.hasPrefix("capslock") || icon.hasPrefix("airpods") || icon == "headphones" {
        return Color(white: 0.9)
    }
    return fallback
}
