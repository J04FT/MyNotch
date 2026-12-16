import SwiftUI
import AppKit
import QuartzCore

// ======================= the notch pet =======================
// A little creature that lives beside the camera. Off to start with (Settings > Toys).
func petOn() -> Bool { return UserDefaults.standard.bool(forKey: "pet.on") }

struct PetView: View {
    @ObservedObject var m: Model
    var size: CGFloat = 18
    @AppStorage("pet.style") var style = "blob"
    @AppStorage("pet.colour") var colourHex = ""
    @AppStorage("pet.dance") var dance = true
    @AppStorage("pet.sleep") var sleepAtNight = true
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: m.saving || m.paused)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let hour = Calendar.current.component(.hour, from: ctx.date)
            let asleep = sleepAtNight && (hour >= 23 || hour < 7) && m.np.state != "playing"
            let blink = !asleep && t.truncatingRemainder(dividingBy: 4.3) < 0.14
            let dancing = dance && m.np.state == "playing"
            let bob = dancing ? sin(t * 2 * .pi * 1.9) * 1.6 : sin(t * 1.7) * 0.5
            let happy = !m.toastText.isEmpty || dancing
            // eyes look towards the pointer
            let mx = NSEvent.mouseLocation.x
            let mid = (island.screen ?? NSScreen.main)?.frame.midX ?? mx
            let look = CGFloat(max(-1, min(1, (mx - mid) / 500)))
            ZStack {
                PetBody(style: style, colour: colourHex.isEmpty ? amber : hexColor(colourHex), size: size,
                        blink: blink, asleep: asleep, look: look, happy: happy)
                    .rotationEffect(.degrees(dancing ? sin(t * 2 * .pi * 0.95) * 8 : 0))
                    .offset(y: -CGFloat(bob) - (m.toastText.isEmpty ? 0 : 2))
                if asleep {
                    Text("z").font(.system(size: 7, weight: .bold, design: .rounded)).foregroundColor(.white)
                        .offset(x: size * 0.6, y: -size * 0.45 - CGFloat(t.truncatingRemainder(dividingBy: 2)) * 3)
                        .opacity(1 - t.truncatingRemainder(dividingBy: 2) / 2)
                }
            }
            .frame(width: size + 3, height: size)
        }
    }
}


struct PetBody: View {
    let style: String
    let colour: Color
    let size: CGFloat
    let blink: Bool
    let asleep: Bool
    let look: CGFloat
    let happy: Bool
    var body: some View {
        let s = size
        let eyeH: CGFloat = (blink || asleep) ? 1.4 : s * 0.2
        ZStack {
            // body
            switch style {
            case "bot":
                RoundedRectangle(cornerRadius: s * 0.2, style: .continuous).fill(colour).frame(width: s * 0.95, height: s * 0.8)
                Rectangle().fill(colour).frame(width: 1.5, height: s * 0.22).offset(y: -s * 0.5)
                Circle().fill(colour).frame(width: s * 0.18).offset(y: -s * 0.62)
            case "ghost":
                RoundedRectangle(cornerRadius: s * 0.45, style: .continuous).fill(colour).frame(width: s * 0.9, height: s * 0.95)
                HStack(spacing: s * 0.08) {          // the wavy bottom
                    ForEach(0..<3, id: \.self) { _ in Circle().fill(Color.black).frame(width: s * 0.22) }
                }
                .offset(y: s * 0.48)
            case "cat":
                Path { p in                      // ears
                    p.move(to: CGPoint(x: s * 0.12, y: s * 0.32)); p.addLine(to: CGPoint(x: s * 0.2, y: 0)); p.addLine(to: CGPoint(x: s * 0.42, y: s * 0.2))
                    p.move(to: CGPoint(x: s * 0.88, y: s * 0.32)); p.addLine(to: CGPoint(x: s * 0.8, y: 0)); p.addLine(to: CGPoint(x: s * 0.58, y: s * 0.2))
                }
                .fill(colour).frame(width: s, height: s)
                RoundedRectangle(cornerRadius: s * 0.4, style: .continuous).fill(colour).frame(width: s * 0.9, height: s * 0.72).offset(y: s * 0.1)
            case "fox":
                HStack(spacing: s * 0.42) {
                    Triangle().fill(colour).frame(width: s * 0.34, height: s * 0.42)
                    Triangle().fill(colour).frame(width: s * 0.34, height: s * 0.42)
                }.offset(y: -s * 0.28)
                RoundedRectangle(cornerRadius: s * 0.38, style: .continuous).fill(colour)
                    .frame(width: s * 0.92, height: s * 0.72).offset(y: s * 0.12)
                Ellipse().fill(Color.white.opacity(0.78)).frame(width: s * 0.42, height: s * 0.24).offset(y: s * 0.24)
            case "owl":
                Circle().fill(colour).frame(width: s * 0.94, height: s * 0.94)
                HStack(spacing: s * 0.08) {
                    Circle().fill(Color.white.opacity(0.85)).frame(width: s * 0.36, height: s * 0.36)
                    Circle().fill(Color.white.opacity(0.85)).frame(width: s * 0.36, height: s * 0.36)
                }
                Triangle().fill(Color.black.opacity(0.8)).frame(width: s * 0.13, height: s * 0.16).offset(y: s * 0.18)
            case "turtle":
                Ellipse().fill(colour).frame(width: s * 0.94, height: s * 0.76).offset(y: s * 0.08)
                Circle().fill(colour.opacity(0.72)).frame(width: s * 0.34, height: s * 0.34).offset(x: s * 0.34, y: -s * 0.12)
                HStack(spacing: s * 0.08) {
                    Circle().fill(colour.opacity(0.6)).frame(width: s * 0.17, height: s * 0.17)
                    Circle().fill(colour.opacity(0.6)).frame(width: s * 0.17, height: s * 0.17)
                }.offset(y: s * 0.38)
            case "koala":
                HStack(spacing: s * 0.72) {
                    Circle().fill(colour.opacity(0.72)).frame(width: s * 0.34, height: s * 0.34)
                    Circle().fill(colour.opacity(0.72)).frame(width: s * 0.34, height: s * 0.34)
                }.offset(y: -s * 0.22)
                RoundedRectangle(cornerRadius: s * 0.42, style: .continuous).fill(colour)
                    .frame(width: s * 0.88, height: s * 0.76).offset(y: s * 0.1)
                Ellipse().fill(colour.opacity(0.55)).frame(width: s * 0.18, height: s * 0.26).offset(y: s * 0.17)
            case "raccoon":
                RoundedRectangle(cornerRadius: s * 0.4, style: .continuous).fill(colour)
                    .frame(width: s * 0.92, height: s * 0.8).offset(y: s * 0.08)
                Capsule().fill(colour.opacity(0.55)).frame(width: s * 0.8, height: s * 0.2).offset(y: -s * 0.08)
                Circle().stroke(colour.opacity(0.7), lineWidth: max(1, s * 0.07)).frame(width: s * 0.2, height: s * 0.2).offset(x: s * 0.27, y: s * 0.34)
            case "dino":
                RoundedRectangle(cornerRadius: s * 0.32, style: .continuous).fill(colour)
                    .frame(width: s * 0.92, height: s * 0.72).offset(y: s * 0.12)
                HStack(spacing: s * 0.03) {
                    ForEach(0..<3, id: \.self) { _ in Triangle().fill(colour).frame(width: s * 0.18, height: s * 0.22) }
                }.offset(y: -s * 0.38)
                Circle().fill(colour).frame(width: s * 0.38, height: s * 0.38).offset(x: s * 0.28, y: -s * 0.2)
            default:   // blob
                RoundedRectangle(cornerRadius: s * 0.45, style: .continuous).fill(colour).frame(width: s, height: s * 0.82).offset(y: s * 0.06)
            }
            // eyes
            HStack(spacing: s * 0.2) {
                ForEach(0..<2, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: style == "bot" ? 1 : s * 0.1)
                        .fill(Color.black.opacity(0.85))
                        .frame(width: s * 0.17, height: eyeH)
                }
            }
            .offset(x: look * s * 0.1, y: style == "cat" ? s * 0.06 : 0)
            // a smile when happy
            if happy && !asleep {
                Path { p in p.addArc(center: CGPoint(x: s / 2, y: s * 0.62), radius: s * 0.12, startAngle: .degrees(20), endAngle: .degrees(160), clockwise: false) }
                    .stroke(Color.black.opacity(0.8), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                    .frame(width: s, height: s)
                    .offset(x: look * s * 0.06)
            }
        }
        .frame(width: s, height: s)
    }
}

struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

// ======================= confetti =======================
// Shoots out of the notch when a timer ends, or you tick something off (Settings > Toys).
var confettiWindows: [NSWindow] = []

func celebrate(_ key: String) {
    if model.saving { return }       // battery saver
    if UserDefaults.standard.object(forKey: key) as? Bool ?? true { confetti() }
}

func confetti() {
    if !UserDefaults.standard.bool(forKey: "confetti.full") {
        // normal: the notch drops open and the confetti pops inside it
        let start = Date()
        withAnimation(notchAnimation()) { model.party = start }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.3) {
            if model.party == start { withAnimation(notchAnimation()) { model.party = nil } }
        }
        return
    }
    guard let screen = island.screen ?? NSScreen.main else { return }
    // by default it stays in a small box around the notch; Settings > Toys can let it fall down the whole screen
    let full = UserDefaults.standard.bool(forKey: "confetti.full")
    let sf = screen.frame
    let f = full ? sf : NSRect(x: sf.midX - 210, y: sf.maxY - 110, width: 420, height: 110)
    let w = NSWindow(contentRect: f, styleMask: .borderless, backing: .buffered, defer: false)
    w.isOpaque = false
    w.backgroundColor = .clear
    w.hasShadow = false
    w.ignoresMouseEvents = true
    w.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
    w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    let v = NSView(frame: NSRect(origin: .zero, size: f.size))
    v.wantsLayer = true
    v.layer?.masksToBounds = true
    w.contentView = v

    let piece = NSImage(size: NSSize(width: 10, height: 6), flipped: false) { r in
        NSColor.white.setFill(); r.fill(); return true
    }
    var rect = NSRect(x: 0, y: 0, width: 10, height: 6)
    let img = piece.cgImage(forProposedRect: &rect, context: nil, hints: nil)

    let e = CAEmitterLayer()
    e.emitterPosition = CGPoint(x: f.width / 2, y: f.height - 16)       // out of the notch
    e.emitterShape = .line
    e.emitterSize = CGSize(width: full ? 180 : 140, height: 1)
    let colours: [NSColor] = [nsColour(accentHex), .systemPink, .systemYellow, .systemGreen, .systemBlue, .systemPurple, .systemOrange]
    e.emitterCells = colours.map { c in
        let cell = CAEmitterCell()
        cell.contents = img
        cell.birthRate = 28
        cell.lifetime = full ? 4.5 : 1.3
        cell.velocity = full ? 420 : 110
        cell.velocityRange = full ? 180 : 60
        cell.emissionLongitude = -.pi / 2                                   // downwards
        cell.emissionRange = full ? .pi / 2.6 : .pi / 1.6
        cell.yAcceleration = full ? -520 : -140                                           // gravity
        cell.spin = 4
        cell.spinRange = 10
        cell.scale = full ? 0.7 : 0.5
        cell.scaleRange = 0.35
        cell.color = c.cgColor
        cell.alphaSpeed = full ? -0.18 : -0.7
        return cell
    }
    v.layer?.addSublayer(e)
    w.orderFrontRegardless()
    confettiWindows.append(w)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { e.birthRate = 0 }
    DispatchQueue.main.asyncAfter(deadline: .now() + (full ? 5 : 2)) {
        w.orderOut(nil)
        confettiWindows.removeAll { $0 === w }
    }
}

// Confetti drawn inside the notch: bursts out from under the camera and falls to the bottom edge.
struct NotchConfetti: View {
    let start: Date
    let top: CGFloat
    static let colours: [Color] = [.pink, .yellow, .green, .blue, .purple, .orange, .mint]
    func r(_ i: Int, _ k: Double) -> Double {           // the same "random" each frame, so pieces don't jump
        let x = sin(Double(i) * 12.9898 + k * 78.233) * 43758.5453
        return x - x.rounded(.down)
    }
    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSince(start)
            Canvas { g, size in
                for i in 0..<70 {
                    // spelled out step by step (the compiler gives up on one long sum)
                    let delay: Double = r(i, 1) * 0.25
                    let tt: Double = t - delay
                    if tt < 0 { continue }
                    let spread: Double = (r(i, 2) - 0.5) * 2.6
                    let angle: Double = -Double.pi / 2 + spread                // mostly outwards and down
                    let speed: Double = 90 + r(i, 3) * 150
                    let dx: Double = -cos(angle) * speed * tt
                    let rise: Double = -sin(angle) * speed * 0.35 * tt
                    let fall: Double = 160 * tt * tt
                    let x: CGFloat = size.width / 2 + CGFloat(dx)
                    let y: CGFloat = top * 0.55 + CGFloat(rise + fall)
                    let fade: Double = max(0, min(1, (2.0 - t) / 0.5))
                    var p = g
                    p.opacity = fade
                    p.translateBy(x: x, y: min(y, size.height - 3))
                    let spin: Double = tt * (4 + r(i, 4) * 8)
                    p.rotate(by: .radians(spin))
                    let w: CGFloat = 3 + CGFloat(r(i, 5)) * 3
                    let c = i % 5 == 0 ? amber : NotchConfetti.colours[i % NotchConfetti.colours.count]
                    p.fill(Path(CGRect(x: -w / 2, y: -1.5, width: w, height: 3)), with: .color(c))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// ======================= Bubble Pop =======================
// A 30-second game in the notch: click the bubbles before they float away.
struct Bubble: Identifiable {
    let id = UUID()
    var x: CGFloat
    var y: CGFloat
    let r: CGFloat
    let hue: Double
    let speed: CGFloat
}
struct PopMark: Identifiable {
    let id = UUID()
    let x: CGFloat
    let y: CGFloat
    let points: Int
    let at: Date
}

final class BubbleGame: ObservableObject {
    static let shared = BubbleGame()
    @Published var bubbles: [Bubble] = []
    @Published var marks: [PopMark] = []
    @Published var score = 0
    @Published var timeLeft = 30.0
    @Published var running = false
    @Published var best = UserDefaults.standard.integer(forKey: "game.best")
    @Published var newBest = false
    var timer: Timer? = nil
    var spawnAcc = 0.0

    func start() {
        score = 0; timeLeft = 30; bubbles = []; marks = []; newBest = false; spawnAcc = 1
        running = true
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    func tick() {
        let dt = 1.0 / 30.0
        timeLeft -= dt
        if timeLeft <= 0 { end(); return }
        let level = 1 + (30 - timeLeft) / 12                // it speeds up
        spawnAcc += dt * 1.7 * level
        while spawnAcc >= 1 {
            bubbles.append(Bubble(x: .random(in: 0.06...0.94), y: 1.15, r: .random(in: 8...17),
                                  hue: .random(in: 0...1), speed: .random(in: 0.32...0.55)))
            spawnAcc -= 1
        }
        for i in bubbles.indices { bubbles[i].y -= bubbles[i].speed * CGFloat(dt * level) }
        bubbles.removeAll { $0.y < -0.2 }
        marks.removeAll { Date().timeIntervalSince($0.at) > 0.6 }
    }
    func pop(_ b: Bubble) {
        let pts = b.r < 11 ? 3 : (b.r < 14 ? 2 : 1)         // small ones are worth more
        score += pts
        bubbles.removeAll { $0.id == b.id }
        marks.append(PopMark(x: b.x, y: b.y, points: pts, at: Date()))
        playSound("shelf")
    }
    func end() {
        running = false
        timer?.invalidate()
        timer = nil
        bubbles = []
        if score > best {
            best = score
            newBest = true
            UserDefaults.standard.set(score, forKey: "game.best")
            celebrate("confetti.game")
        }
    }
    func stop() {
        running = false
        timer?.invalidate()
        timer = nil
        bubbles = []
    }
}

struct GameView: View {
    @ObservedObject var m: Model
    @ObservedObject var g = BubbleGame.shared
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Button(action: { g.stop(); withAnimation(contentAnimation()) { m.islandTab = "tools" } }) {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left").font(.system(size: 9, weight: .bold))
                        Text("Tools").font(mono(11, .semibold))
                    }
                    .foregroundColor(dim)
                }
                .buttonStyle(Press())
                Spacer()
                Text("Score \(g.score)").font(mono(11.5, .bold)).foregroundColor(.white).monospacedDigit()
                Label("\(Int(max(0, g.timeLeft).rounded(.up)))", systemImage: "timer").font(mono(11, .semibold)).foregroundColor(amber).monospacedDigit()
                Label("\(g.best)", systemImage: "trophy.fill").font(mono(11, .semibold)).foregroundColor(Color.yellow).monospacedDigit()
            }
            .frame(height: 22)
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.04))
                    ForEach(g.bubbles) { b in
                        let c = Color(hue: b.hue, saturation: 0.65, brightness: 1)
                        Circle()
                            .fill(RadialGradient(colors: [Color.white.opacity(0.9), c.opacity(0.85), c.opacity(0.5)],
                                                 center: UnitPoint(x: 0.32, y: 0.28), startRadius: 0, endRadius: b.r * 1.6))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 1))
                            .frame(width: b.r * 2, height: b.r * 2)
                            .contentShape(Circle())
                            .position(x: b.x * geo.size.width, y: b.y * geo.size.height)
                            .onTapGesture { g.pop(b) }
                    }
                    ForEach(g.marks) { p in
                        Text("+\(p.points)").font(mono(12, .bold)).foregroundColor(amber)
                            .position(x: p.x * geo.size.width, y: p.y * geo.size.height - CGFloat(Date().timeIntervalSince(p.at)) * 30)
                            .opacity(1 - Date().timeIntervalSince(p.at) / 0.6)
                    }
                    if !g.running {
                        VStack(spacing: 6) {
                            Text(g.newBest ? "New best: \(g.score)!" : "Bubble Pop").font(mono(15, .bold)).foregroundColor(.white)
                            Text(g.score > 0 && !g.newBest ? "You scored \(g.score). Best is \(g.best)." : "Pop as many bubbles as you can in 30 seconds.")
                                .font(mono(11)).foregroundColor(dim)
                            Button(action: { g.start() }) {
                                Text(g.score > 0 ? "Play again" : "Play").font(mono(12, .semibold)).foregroundColor(.black)
                                    .padding(.horizontal, 16).frame(height: 26).background(Capsule().fill(amber))
                            }
                            .buttonStyle(Press())
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .frame(height: 120)
        }
        .padding(.horizontal, 18)
        .onDisappear { g.stop() }      // closing the notch ends the round
    }
}

// ======================= Settings > Toys =======================
struct ToysPage: View {
    @ObservedObject var m: Model
    @ObservedObject var g = BubbleGame.shared
    @AppStorage("pet.on") var pet = false
    @AppStorage("pet.style") var style = "blob"
    @AppStorage("pet.colour") var colourHex = ""
    @AppStorage("pet.dance") var dance = true
    @AppStorage("pet.sleep") var sleepAtNight = true
    @AppStorage("confetti.timer") var confettiTimer = true
    @AppStorage("confetti.done") var confettiDone = true
    @AppStorage("confetti.game") var confettiGame = true
    @AppStorage("confetti.full") var confettiFull = false
    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    PreviewDesk(height: 80) {
                HStack(spacing: 0) {
                    Color.clear.frame(width: 160)
                    PetView(m: m, size: 26).frame(width: 46)
                }
                .frame(height: 34)
                .padding(.horizontal, 8)
                .background(IslandShape(bottom: 12).fill(Color.black))
                .opacity(pet ? 1 : 0.35)
            }
                }
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Choose a pet").font(.headline)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 82), spacing: 10)], spacing: 10) {
                            ForEach([(id: "blob", name: "Blob"), (id: "cat", name: "Cat"),
                                     (id: "ghost", name: "Ghost"), (id: "bot", name: "Robot"),
                                     (id: "fox", name: "Fox"), (id: "owl", name: "Owl"),
                                     (id: "turtle", name: "Turtle"), (id: "koala", name: "Koala"),
                                     (id: "raccoon", name: "Raccoon"), (id: "dino", name: "Dino")], id: \.id) { item in
                                Button { style = item.id } label: {
                                    VStack(spacing: 5) {
                                        PetBody(style: item.id, colour: colourHex.isEmpty ? amber : hexColor(colourHex), size: 34,
                                                blink: false, asleep: false, look: 0, happy: true)
                                        Text(item.name).font(.caption).foregroundStyle(.primary)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 66)
                                    .padding(6)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(style == item.id ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08)))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(style == item.id ? Color.accentColor : .clear, lineWidth: 1))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                } header: {
                    SectionTitle("Preview")
                } footer: {
                    Text("Click a preview to select that pet.").font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Toggle("A pet beside the camera", isOn: $pet)
                    Picker("Pet", selection: $style) {
                        Text("Blob").tag("blob")
                        Text("Cat").tag("cat")
                        Text("Ghost").tag("ghost")
                        Text("Robot").tag("bot")
                        Text("Fox").tag("fox")
                        Text("Owl").tag("owl")
                        Text("Turtle").tag("turtle")
                        Text("Koala").tag("koala")
                        Text("Raccoon").tag("raccoon")
                        Text("Dino").tag("dino")
                    }
                    .pickerStyle(.segmented)
                    Toggle("Use my accent colour", isOn: Binding(get: { colourHex.isEmpty }, set: { v in colourHex = v ? "" : "7BD88F" }))
                    if !colourHex.isEmpty {
                        NotchColourPicker(title: "Pet colour", id: "pet.colour", hex: $colourHex)
                    }
                    Toggle("Dances while music plays", isOn: $dance)
                    Toggle("Sleeps at night (11pm to 7am)", isOn: $sleepAtNight)
                } header: {
                    SectionTitle("Notch pet")
                } footer: {
                    Text("It blinks, watches your pointer, smiles at pop-ups and dances to your music. It makes the closed notch a little wider.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Toggle("When a timer finishes", isOn: $confettiTimer)
                    Toggle("When you tick off a to-do or reminder", isOn: $confettiDone)
                    Toggle("When you beat your best Bubble Pop score", isOn: $confettiGame)
                    Toggle("Fall down the whole screen", isOn: $confettiFull)
                    HStack { Spacer(); Button("Try It") { confetti() } }
                } header: {
                    SectionTitle("Confetti")
                } footer: {
                    Text("Normally the notch drops open and the confetti pops inside it. Turn on the whole screen for a bigger party.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    LabeledContent("Best score", value: "\(g.best)")
                    if g.best > 0 {
                        HStack { Spacer(); Button("Reset Best Score") { g.best = 0; UserDefaults.standard.set(0, forKey: "game.best") } }
                    }
                } header: {
                    SectionTitle("Bubble Pop")
                } footer: {
                    Text("A 30-second game in the notch: click the bubbles before they float away. Small ones are worth more. Open Tools and click Game.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
    }
}
