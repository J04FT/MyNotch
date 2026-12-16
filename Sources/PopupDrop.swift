import SwiftUI
import AppKit

// Medium and large pop-ups: they drop down below the camera instead of spreading sideways.
struct PopupDrop: View {
    @ObservedObject var m: Model
    let large: Bool
    var body: some View {
        let level = m.toastText.isEmpty && m.volShow
        let colour = popupIconColour(m)
        Group {
            if level {
                // volume / brightness bar
                HStack(spacing: 10) {
                    HudPicture(m: m, size: large ? 24 : 18) {
                        hudImage(m).font(.system(size: large ? 16 : 12, weight: .semibold)).foregroundColor(.white)
                            .modifier(PopupSymbolFX(value: hudIcon(m), bounce: false))
                    }
                    .frame(width: 24)
                    PopupLevelBar(m: m, thick: large ? 7 : 5)
                    Text(m.volMuted ? "Mute" : "\(Int((m.volLevel * 100).rounded()))")
                        .font(pfont(large ? 14 : 12, .semibold)).foregroundColor(.white).frame(width: 36, alignment: .trailing)
                }
                .padding(.horizontal, 24)
            } else if large {
                HStack(spacing: 12) {
                    PopupIcon(m: m, size: 40, large: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(toastTitle(m)).font(pfont(15, .semibold)).foregroundColor(.white).lineLimit(1)
                        if !m.toastDetail.isEmpty {
                            Text(m.toastDetail).font(pfont(12.5, macPopups() ? .regular : .medium)).foregroundColor(popupDetailColour()).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    trailing(colour)
                }
                .padding(.horizontal, 18)
            } else {
                HStack(spacing: 8) {
                    PopupIcon(m: m, size: 22, large: false)
                    Text(toastTitle(m)).font(pfont(13, .semibold)).foregroundColor(.white).lineLimit(1)
                    if !m.toastDetail.isEmpty { Text(m.toastDetail).font(pfont(12)).foregroundColor(popupDetailColour()).lineLimit(1) }
                }
                .padding(.horizontal, 16)
            }
        }
        .frame(height: large ? 56 : 30)
    }

    // On the right of large pop-ups: a ring for anything with a %, a tick or cross for connect / disconnect
    @ViewBuilder
    func trailing(_ colour: Color) -> some View {
        let d = m.toastDetail.lowercased()
        let t = m.toastText.lowercased()
        if m.toastAppIcon != nil || m.toastAppURL != nil || m.toastIcon == "bell.fill" {
            EmptyView()                 // a notification: its text could say anything, so no tick or ring
        } else if let pct = firstPercent(m.toastDetail) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.15), lineWidth: 3)
                Circle().trim(from: 0, to: CGFloat(pct) / 100).stroke(colour, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 26, height: 26)
        } else if d.contains("disconnected") || t.hasSuffix(" off") {
            Image(systemName: "xmark.circle").font(.system(size: 22)).foregroundColor(popupDetailColour())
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
