import SwiftUI
import AppKit

// ======================= how pop-ups look (Settings > Pop-ups > Style) =======================
// Every option is separate and starts off, so pop-ups look the same until you change something:
//  - Mac style: Apple's text colours, white Control Center style bars and a cleaner icon, like macOS's own pop-ups
//  - Animated icons: Apple's moving icons (they bounce in, morph when they change, the volume waves fill)
//  - Real battery level: the battery icon fills to the actual charge
//  - Pop-ups' own font: a different font for pop-ups than the rest of the notch

func macPopups() -> Bool { return UserDefaults.standard.bool(forKey: "popup.mac") }
func animatedIcons() -> Bool { return UserDefaults.standard.bool(forKey: "popup.anim") }
func batteryLevelIcons() -> Bool { return UserDefaults.standard.bool(forKey: "popup.battLevel") }

// The pop-up font: the notch's font (Themes & Appearance), or the pop-ups' own
func pfont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    guard UserDefaults.standard.bool(forKey: "popup.ownFont") else { return mono(size, weight) }
    let design: Font.Design
    switch UserDefaults.standard.string(forKey: "popup.font") ?? "default" {
    case "rounded": design = .rounded
    case "mono": design = .monospaced
    case "serif": design = .serif
    default: design = .default          // Apple's own font, SF Pro
    }
    return .system(size: size, weight: weight, design: design)
}

// the second line (the detail): Apple uses a soft white, MyNotch its grey
func popupDetailColour() -> Color { return macPopups() ? Color.white.opacity(0.6) : dim }
func toastTitle(_ m: Model) -> String { m.toastCount > 1 ? "\(m.toastText) ×\(m.toastCount)" : m.toastText }
// the fill of the volume and brightness bar: white like Control Center, or your accent colour
func popupBarColour() -> Color { return macPopups() ? Color.white : amber }

// The icon's colour. In Mac style anything without its own colour is white rather than the accent.
func popupIconColour(_ m: Model) -> Color {
    if let t = m.toastTint { return t }
    if !feature("colourPopups") { return macPopups() ? .white : amber }
    return popupColour(m.toastIcon, fallback: macPopups() ? .white : amber)
}

// A battery icon that fills to the real charge (when the pop-up's detail has a %)
func popupSymbol(_ icon: String, _ detail: String) -> String {
    guard batteryLevelIcons(), icon.hasPrefix("battery") || icon.hasPrefix("bolt"), let p = firstPercent(detail) else { return icon }
    if icon.hasPrefix("bolt") && p >= 88 { return "battery.100percent.bolt" }
    if p < 13 { return "battery.0percent" }
    if p < 38 { return "battery.25percent" }
    if p < 63 { return "battery.50percent" }
    if p < 88 { return "battery.75percent" }
    return "battery.100percent"
}

// Apple's moving icons: a bounce when the pop-up arrives, and a morph when the icon changes
// (the bounce plays when `value` changes, so the model bumps toastBounce just after a pop-up appears)
struct PopupSymbolFX: ViewModifier {
    let value: String
    var bounce = true          // the volume icon only morphs (mute ↔ speaker), it doesn't bounce on every step
    func body(content: Content) -> some View {
        if animatedIcons() && bounce {
            content
                .symbolEffect(.bounce, value: value)
                .contentTransition(.symbolEffect(.replace))
        } else if animatedIcons() {
            content.contentTransition(.symbolEffect(.replace))
        } else {
            content
        }
    }
}

// The volume / brightness icon. With animated icons the speaker's waves fill in as the volume goes up.
func hudImage(_ m: Model) -> Image {
    let volume = m.hudKind != "brightness" && m.hudKind != "keyboard"
    if animatedIcons() && volume && !(m.volMuted || m.volLevel < 0.005) {
        return Image(systemName: "speaker.wave.3.fill", variableValue: Double(m.volLevel))
    }
    return Image(systemName: hudIcon(m))
}

// The pop-up's icon, in every size: beside the camera (20), Medium (22) and Large (40)
struct PopupIcon: View {
    @ObservedObject var m: Model
    let size: CGFloat
    let large: Bool
    var body: some View {
        let colour = popupIconColour(m)
        let sym = popupSymbol(m.toastIcon, m.toastDetail)
        Group {
            if m.toastArt, let img = m.art {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
            } else if let icon = m.toastAppIcon {
                // a notification: the app's own icon
                Image(nsImage: icon).resizable().interpolation(.high)
                    .frame(width: size + (large ? 4 : 2), height: size + (large ? 4 : 2))
            } else if PopupIcons.hasPicture(m.toastIcon, m.toastProduct) {
                // your choice from Settings > Pop-ups > Customise Icons
                PopupPicture(symbol: m.toastIcon, product: m.toastProduct, size: size + 4)
            } else if macPopups() {
                // like macOS: a clean symbol in its colour, no coloured circle behind it
                Image(systemName: sym)
                    .font(.system(size: large ? 22 : 14, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundColor(colour)
                    .frame(width: size, height: size)
                    .background(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                        .fill(Color.white.opacity(large ? 0.1 : 0)))
                    .modifier(PopupSymbolFX(value: "\(m.toastBounce)"))
            } else if large {
                Image(systemName: sym).font(.system(size: 17, weight: .bold)).foregroundColor(colour)
                    .frame(width: size, height: size).background(Circle().fill(colour.opacity(0.2)))
                    .modifier(PopupSymbolFX(value: "\(m.toastBounce)"))
            } else {
                Image(systemName: sym).font(.system(size: 11, weight: .bold)).foregroundColor(Color.black.opacity(0.85))
                    .frame(width: 20, height: 20).background(Circle().fill(colour))
                    .modifier(PopupSymbolFX(value: "\(m.toastBounce)"))
            }
        }
    }
}

// The volume / brightness bar
struct PopupLevelBar: View {
    @ObservedObject var m: Model
    let thick: CGFloat
    var body: some View {
        let mac = macPopups()
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(mac ? 0.22 : 0.18))
                Capsule().fill(popupBarColour())
                    .frame(width: g.size.width * CGFloat(m.volMuted ? 0 : min(max(m.volLevel, 0), 1)))
                    .animation(.easeOut(duration: 0.18), value: m.volLevel)
                    .animation(.easeOut(duration: 0.18), value: m.volMuted)
            }
        }
        .frame(height: mac ? thick + 2 : thick)
    }
}
