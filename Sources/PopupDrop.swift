import SwiftUI
import AppKit

// Medium and large pop-ups: they drop down below the camera instead of spreading sideways.
struct PopupDrop: View {
    @ObservedObject var m: Model
    let large: Bool
    var body: some View {
        let level = m.toastText.isEmpty && m.volShow
        let colour = m.toastTint ?? (feature("colourPopups") ? popupColour(m.toastIcon) : amber)
        Group {
            if level {
                // volume / brightness bar
                HStack(spacing: 10) {
                    Image(systemName: hudIcon(m)).font(.system(size: large ? 16 : 12, weight: .semibold)).foregroundColor(.white).frame(width: 24)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.18))
                            Capsule().fill(amber).frame(width: g.size.width * CGFloat(m.volMuted ? 0 : min(max(m.volLevel, 0), 1)))
                                .animation(.easeOut(duration: 0.18), value: m.volLevel)
                        }
                    }
                    .frame(height: large ? 7 : 5)
                    Text(m.volMuted ? "Mute" : "\(Int((m.volLevel * 100).rounded()))")
                        .font(mono(large ? 14 : 12, .semibold)).foregroundColor(.white).frame(width: 36, alignment: .trailing)
                }
                .padding(.horizontal, 24)
            } else if large {
                HStack(spacing: 12) {
                    icon(colour, 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.toastText).font(mono(15, .semibold)).foregroundColor(.white).lineLimit(1)
                        if !m.toastDetail.isEmpty {
                            Text(m.toastDetail).font(mono(12.5, .medium)).foregroundColor(dim).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    trailing(colour)
                }
                .padding(.horizontal, 18)
            } else {
                HStack(spacing: 8) {
                    icon(colour, 22)
                    Text(m.toastText).font(mono(13, .semibold)).foregroundColor(.white).lineLimit(1)
                    if !m.toastDetail.isEmpty { Text(m.toastDetail).font(mono(12)).foregroundColor(dim).lineLimit(1) }
                }
                .padding(.horizontal, 16)
            }
        }
        .frame(height: large ? 56 : 30)
    }

    @ViewBuilder
    func icon(_ colour: Color, _ s: CGFloat) -> some View {
        if m.toastArt, let img = m.art {
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                .frame(width: s, height: s)
                .clipShape(RoundedRectangle(cornerRadius: s * 0.25, style: .continuous))
        } else if large {
            Image(systemName: m.toastIcon).font(.system(size: 17, weight: .bold)).foregroundColor(colour)
                .frame(width: s, height: s).background(Circle().fill(colour.opacity(0.2)))
        } else {
            Image(systemName: m.toastIcon).font(.system(size: 11, weight: .bold)).foregroundColor(Color.black.opacity(0.85))
                .frame(width: 20, height: 20).background(Circle().fill(colour))
        }
    }

    // On the right of large pop-ups: a ring for anything with a %, a tick or cross for connect / disconnect
    @ViewBuilder
    func trailing(_ colour: Color) -> some View {
        let d = m.toastDetail.lowercased()
        let t = m.toastText.lowercased()
        if let pct = firstPercent(m.toastDetail) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.15), lineWidth: 3)
                Circle().trim(from: 0, to: CGFloat(pct) / 100).stroke(colour, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 26, height: 26)
        } else if d.contains("disconnected") || t.hasSuffix(" off") {
            Image(systemName: "xmark.circle").font(.system(size: 22)).foregroundColor(dim)
        } else if d.contains("connected") || d.contains("copied") || t.hasSuffix(" on") || t == "done" {
            Image(systemName: "checkmark.circle").font(.system(size: 22)).foregroundColor(Color(red: 0.3, green: 0.85, blue: 0.45))
        }
    }
}

func firstPercent(_ s: String) -> Int? {
    var digits = ""
    for ch in s {
        if ch.isNumber { digits.append(ch) }
        else if ch == "%" && !digits.isEmpty { return Int(digits) }
        else { digits = "" }
    }
    return nil
}
