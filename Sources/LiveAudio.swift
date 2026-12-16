import AppKit
import ScreenCaptureKit
import CoreMedia

// ---- waveform that moves with the real music (Settings > Features, off to start with) ----
// Listens to what your Mac is playing (needs Screen & System Audio Recording permission).
// Nothing is recorded or saved: only how loud it is right now.
final class AudioViz: NSObject, SCStreamOutput {
    static let shared = AudioViz()
    var stream: SCStream? = nil
    var starting = false
    let queue = DispatchQueue(label: "mynotch.audio")
    let lock = NSLock()
    private var _bands: [Float] = [0, 0, 0, 0]
    var bands: [Float] {
        lock.lock(); defer { lock.unlock() }
        return _bands
    }
    var running: Bool { return stream != nil }

    func start() {
        if stream != nil || starting { return }
        starting = true
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, _ in
            DispatchQueue.main.async {
                self.starting = false
                guard let d = content?.displays.first else {
                    UserDefaults.standard.set(false, forKey: "feat.liveWave")
                    model.toast("waveform", "Live waveform needs permission", "Screen Recording")
                    return
                }
                let cfg = SCStreamConfiguration()
                cfg.capturesAudio = true
                cfg.excludesCurrentProcessAudio = true
                cfg.sampleRate = 12000
                cfg.channelCount = 1
                cfg.width = 2
                cfg.height = 2
                cfg.minimumFrameInterval = CMTime(value: 1, timescale: 1)
                let s = SCStream(filter: SCContentFilter(display: d, excludingWindows: []), configuration: cfg, delegate: nil)
                do { try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: self.queue) } catch { return }
                s.startCapture { err in if err != nil { DispatchQueue.main.async { self.stream = nil } } }
                self.stream = s
            }
        }
    }

    func stop() {
        stream?.stopCapture { _ in }
        stream = nil
        lock.lock(); _bands = [0, 0, 0, 0]; lock.unlock()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio else { return }
        var abl = AudioBufferList()
        var block: CMBlockBuffer? = nil
        let st = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sb, bufferListSizeNeededOut: nil, bufferListOut: &abl,
                                                                         bufferListSize: MemoryLayout<AudioBufferList>.size,
                                                                         blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
                                                                         flags: 0, blockBufferOut: &block)
        guard st == noErr, let data = abl.mBuffers.mData else { return }
        let n = Int(abl.mBuffers.mDataByteSize) / MemoryLayout<Float>.size
        if n < 8 { return }
        let p = data.assumingMemoryBound(to: Float.self)
        // loudness of four slices of this moment, smoothed so the bars rise fast and fall gently
        var out: [Float] = []
        let part = n / 4
        for b in 0..<4 {
            var sum: Float = 0
            for i in (b * part)..<((b + 1) * part) { sum += p[i] * p[i] }
            out.append(min(1, sqrt(sum / Float(part)) * 7))
        }
        lock.lock()
        for i in 0..<4 { _bands[i] = out[i] > _bands[i] ? out[i] : _bands[i] * 0.8 + out[i] * 0.2 }
        lock.unlock()
    }
}

// The bars, driven by the real sound
final class LiveWaveView: NSView {
    var timer: Timer? = nil
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate()
        timer = nil
        guard window != nil else { return }
        let t = Timer(timeInterval: 1.0 / 12.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    func tick() {
        let b = AudioViz.shared.bands
        let order = [1, 0, 2, 3]
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.09)
        for (i, bar) in (layer?.sublayers ?? []).enumerated() where i < 4 {
            bar.transform = CATransform3DMakeScale(1, CGFloat(max(0.18, b[order[i]])), 1)
        }
        CATransaction.commit()
    }
}
