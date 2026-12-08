@preconcurrency import AVFoundation
import AppKit

/// Plays sounds with per-play volume (0–200%) and speaks text.
@MainActor
final class AudioPlayer {
    private var engine = AVAudioEngine()
    private var active: [AVAudioNode] = []
    private let speech = AVSpeechSynthesizer()
    private var configObserver: NSObjectProtocol?

    init() {
        observeConfigChanges()
    }

    func play(url: URL, volume: Double) {
        let vol = max(0, min(2, volume))
        guard vol > 0 else { return }
        guard let file = try? AVAudioFile(forReading: url) else {
            // Fallback for formats AVAudioFile can't open.
            let s = NSSound(contentsOf: url, byReference: true)
            s?.volume = Float(min(1, vol))
            s?.play()
            return
        }
        let player = AVAudioPlayerNode()
        let boost = AVAudioUnitEQ(numberOfBands: 0)
        // Up to 100% via node volume, above that via gain (200% ≈ +6 dB).
        player.volume = Float(min(1, vol))
        boost.globalGain = vol > 1 ? Float(20 * log10(vol)) : 0

        engine.attach(player)
        engine.attach(boost)
        engine.connect(player, to: boost, format: file.processingFormat)
        engine.connect(boost, to: engine.mainMixerNode, format: file.processingFormat)
        active += [player, boost]

        do {
            if !engine.isRunning { try engine.start() }
        } catch {
            NSLog("BellHop: audio engine failed to start: \(error)")
            cleanup(player, boost)
            return
        }

        player.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                MainActor.assumeIsolated { self?.cleanup(player, boost) }
            }
        }
        player.play()
    }

    func speak(_ text: String, voiceID: String, volume: Double) {
        let u = AVSpeechUtterance(string: text)
        if !voiceID.isEmpty, let v = AVSpeechSynthesisVoice(identifier: voiceID) { u.voice = v }
        u.volume = Float(max(0, min(1, volume)))
        speech.speak(u)
    }

    func stopAll() {
        speech.stopSpeaking(at: .immediate)
        for n in active { (n as? AVAudioPlayerNode)?.stop() }
    }

    private func cleanup(_ nodes: AVAudioNode...) {
        for n in nodes where n.engine === engine {
            engine.detach(n)
        }
        active.removeAll { a in nodes.contains { $0 === a } }
        if active.isEmpty { engine.pause() }
    }

    /// Output device changes (headphones, AirPods) invalidate the engine graph; rebuild it.
    private func observeConfigChanges() {
        if let o = configObserver { NotificationCenter.default.removeObserver(o) }
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.engine.stop()
                self.active.removeAll()
                self.engine = AVAudioEngine()
                self.observeConfigChanges()
            }
        }
    }
}

enum Shortcuts {
    /// Runs a Shortcuts.app shortcut, passing the notification text as input.
    static func run(name: String, input: String) {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("bellhop-\(UUID().uuidString).txt")
        try? input.write(to: tmp, atomically: true, encoding: .utf8)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        p.arguments = ["run", name, "--input-path", tmp.path]
        p.terminationHandler = { _ in try? FileManager.default.removeItem(at: tmp) }
        do { try p.run() } catch { NSLog("BellHop: failed to run shortcut \(name): \(error)") }
    }

    static func list() -> [String] {
        let p = Process()
        let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        p.arguments = ["list"]
        p.standardOutput = pipe
        p.standardError = Pipe()
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
            .split(separator: "\n").map(String.init).filter { !$0.isEmpty }.sorted()
    }
}
