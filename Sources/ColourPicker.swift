import SwiftUI
import AppKit

// ---- MyNotch's own colour picker (opens inside Settings, no separate window) ----
final class PickerUI: ObservableObject {
    static let shared = PickerUI()
    @Published var open: String? = nil       // which picker is open
}

func nsColour(_ hex: String) -> NSColor {
    let v = UInt32(hex, radix: 16) ?? 0xFFB833
    return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
}
func hsb(_ hex: String) -> (Double, Double, Double) {
    var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    nsColour(hex).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
    return (Double(h), Double(s), Double(b))
}
func hexFromHSB(_ h: Double, _ s: Double, _ b: Double) -> String {
    let c = NSColor(hue: CGFloat(h), saturation: CGFloat(s), brightness: CGFloat(b), alpha: 1).usingColorSpace(.sRGB) ?? .white
    return String(format: "%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
}
func clamp01(_ x: CGFloat) -> Double { return Double(min(max(x, 0), 1)) }

struct NotchColourPicker: View {
    let title: String
    let id: String
    @Binding var hex: String
    @ObservedObject var ui = PickerUI.shared
    var body: some View {
        let open = ui.open == id
        VStack(alignment: .leading, spacing: 12) {
            Button(action: { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { ui.open = open ? nil : id } }) {
                HStack {
                    Text(title).foregroundColor(.primary)
                    Spacer()
                    Text("#" + hex).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                    Circle().fill(hexColor(hex))
                        .frame(width: 24, height: 24)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1))
                        .shadow(color: hexColor(hex).opacity(0.5), radius: open ? 6 : 0)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if open {
                let (h, s, b) = hsb(hex)
                // shade (left to right) and brightness (top to bottom)
                GeometryReader { g in
                    ZStack {
                        Rectangle().fill(Color(hue: h, saturation: 1, brightness: 1))
                        LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                        LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                        Circle().strokeBorder(Color.white, lineWidth: 2.5)
                            .background(Circle().fill(hexColor(hex)))
                            .frame(width: 18, height: 18)
                            .shadow(color: .black.opacity(0.4), radius: 2)
                            .position(x: CGFloat(s) * g.size.width, y: CGFloat(1 - b) * g.size.height)
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                        hex = hexFromHSB(h, clamp01(v.location.x / g.size.width), 1 - clamp01(v.location.y / g.size.height))
                    })
                }
                .frame(height: 140)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                // rainbow: which colour
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(LinearGradient(colors: stride(from: 0.0, through: 1.0, by: 1.0 / 12).map { Color(hue: $0, saturation: 1, brightness: 1) },
                                                      startPoint: .leading, endPoint: .trailing))
                        Circle().fill(Color(hue: h, saturation: 1, brightness: 1))
                            .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.5))
                            .shadow(color: .black.opacity(0.4), radius: 2)
                            .frame(width: 20, height: 20)
                            .offset(x: CGFloat(h) * (g.size.width - 20))
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                        // a grey or black colour has no shade yet: give it some so the change shows
                        hex = hexFromHSB(min(clamp01(v.location.x / g.size.width), 0.999), max(s, 0.6), max(b, 0.7))
                    })
                }
                .frame(height: 20)

                // quick colours, eyedropper and hex code
                HStack(spacing: 8) {
                    ForEach(accentColours) { c in
                        Button(action: { hex = c.hex }) {
                            Circle().fill(hexColor(c.hex)).frame(width: 20, height: 20)
                                .overlay(Circle().stroke(Color.primary, lineWidth: hex == c.hex ? 2 : 0).padding(-3))
                        }
                        .buttonStyle(.plain)
                        .help(c.name)
                    }
                    Spacer(minLength: 4)
                    Button(action: {
                        NSColorSampler().show { picked in
                            if let p = picked?.usingColorSpace(.sRGB) {
                                hex = String(format: "%02X%02X%02X", Int((p.redComponent * 255).rounded()), Int((p.greenComponent * 255).rounded()), Int((p.blueComponent * 255).rounded()))
                            }
                        }
                    }) {
                        Image(systemName: "eyedropper").frame(width: 26, height: 26)
                    }
                    .buttonStyle(.borderless)
                    .help("Pick a colour from anywhere on the screen")
                    HStack(spacing: 2) {
                        Text("#").foregroundStyle(.secondary)
                        TextField("Hex", text: Binding(get: { hex }, set: { v in
                            let clean = v.uppercased().filter { "0123456789ABCDEF".contains($0) }
                            if clean.count == 6 { hex = clean }
                        }))
                        .labelsHidden()                 // inside Settings a text box gets an empty label space, which pushed the text down
                        .textFieldStyle(.plain)
                        .font(.system(.body, design: .monospaced))
                        .frame(width: 70, height: 20, alignment: .leading)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 26, alignment: .center)
                    .fixedSize()
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.07)))
                }
            }
        }
        .padding(.vertical, 2)
    }
}
