import SwiftUI
import AppKit
import Combine

// ---- your own timer buttons (Settings > Tools Tab) ----
struct TimerPreset: Codable, Identifiable {
    var id = UUID()
    var name: String          // optional, like "Tea" or "Pomodoro"
    var minutes: Int
}

final class TimerPresets: ObservableObject {
    static let shared = TimerPresets()
    @Published var items: [TimerPreset] = {
        if let d = UserDefaults.standard.data(forKey: "timer.presets"),
           let t = try? JSONDecoder().decode([TimerPreset].self, from: d) { return t }
        return [TimerPreset(name: "", minutes: 25), TimerPreset(name: "", minutes: 50), TimerPreset(name: "", minutes: 90)]
    }()
    var subs: [AnyCancellable] = []
    init() {
        subs.append($items.dropFirst().sink { t in
            if let d = try? JSONEncoder().encode(t) { UserDefaults.standard.set(d, forKey: "timer.presets") }
        })
    }
}

func presetLabel(_ p: TimerPreset) -> String {
    return p.name.isEmpty ? "\(p.minutes)m" : "\(p.name) \(p.minutes)m"
}

// Pick any length right in the notch
struct CustomTimerRow: View {
    @ObservedObject var m: Model
    var body: some View {
        HStack(spacing: 6) {
            StepButton(text: "−5") { m.customMins = max(1, m.customMins - 5) }
            StepButton(text: "−1") { m.customMins = max(1, m.customMins - 1) }
            Text("\(m.customMins) min").font(mono(15, .bold)).foregroundColor(.white).monospacedDigit()
                .frame(minWidth: 70)
            StepButton(text: "+1") { m.customMins = min(600, m.customMins + 1) }
            StepButton(text: "+5") { m.customMins = min(600, m.customMins + 5) }
            Spacer(minLength: 4)
            Button(action: {
                UserDefaults.standard.set(m.customMins, forKey: "timer.lastCustom")
                m.startTimer(m.customMins)
                withAnimation(contentAnimation()) { m.customTimer = false }
            }) {
                Text("Start").font(mono(11.5, .semibold)).foregroundColor(.black)
                    .padding(.horizontal, 12).frame(height: 26)
                    .background(Capsule().fill(amber))
            }
            .buttonStyle(Press())
            Button(action: { withAnimation(contentAnimation()) { m.customTimer = false } }) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundColor(dim)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(Press())
            .help("Back")
        }
    }
}

struct StepButton: View {
    let text: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).font(mono(11, .semibold)).foregroundColor(amber)
                .frame(width: 30, height: 24)
                .background(Capsule().fill(amber.opacity(0.15)))
        }
        .buttonStyle(Press())
    }
}

// Settings > Tools Tab > Timer buttons
struct TimerPresetsSection: View {
    @ObservedObject var p = TimerPresets.shared
    var body: some View {
        Section {
            ForEach(p.items) { t in
                HStack(spacing: 10) {
                    Image(systemName: "timer").foregroundStyle(.orange)
                    TextField("Name", text: Binding(get: { t.name }, set: { v in update(t.id) { $0.name = v } }),
                              prompt: Text("Name (optional), like Tea")).labelsHidden()
                    Stepper(value: Binding(get: { t.minutes }, set: { v in update(t.id) { $0.minutes = v } }), in: 1...600) {
                        Text("\(t.minutes) min").monospacedDigit().frame(width: 64, alignment: .trailing)
                    }
                    .fixedSize()
                    Button(action: { p.items.removeAll { $0.id == t.id } }) { Image(systemName: "trash") }
                        .buttonStyle(.borderless).help("Remove")
                }
            }
            if p.items.count < 4 {
                Button(action: { p.items.append(TimerPreset(name: "", minutes: 15)) }) {
                    Label("Add a Timer Button", systemImage: "plus.circle.fill")
                }
                .buttonStyle(.borderless)
            }
        } header: {
            SectionTitle("Timer buttons")
        } footer: {
            Text("Up to 4 buttons in the Tools tab. The + button next to them lets you pick any length in the notch.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    func update(_ id: UUID, _ f: (inout TimerPreset) -> Void) {
        if let i = p.items.firstIndex(where: { $0.id == id }) { f(&p.items[i]) }
    }
}
