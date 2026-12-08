import Foundation

/// Generates BellHop's built-in sound set as 16-bit mono WAV files.
/// All sounds are synthesized in code so the app ships no third-party audio.
public enum ToneSynth {
    public static let sampleRate = 44_100.0

    /// A single partial: frequency (Hz), start offset (s), duration (s), amplitude, decay rate.
    public struct Note {
        var freq: Double, start: Double, dur: Double, amp: Double, decay: Double
        var harmonics: [Double] = [1.0]
        var sweepTo: Double? = nil
    }

    public struct Preset {
        public let name: String
        let notes: [Note]
    }

    public static let presets: [Preset] = [
        Preset(name: "Chime", notes: [
            Note(freq: 1318.5, start: 0, dur: 1.2, amp: 0.5, decay: 4, harmonics: [1, 0.3, 0.1]),
            Note(freq: 1975.5, start: 0.12, dur: 1.2, amp: 0.4, decay: 4, harmonics: [1, 0.2]),
        ]),
        Preset(name: "Ding", notes: [
            Note(freq: 1760, start: 0, dur: 1.0, amp: 0.6, decay: 5, harmonics: [1, 0.5, 0.25, 0.12]),
        ]),
        Preset(name: "Double Ping", notes: [
            Note(freq: 2093, start: 0, dur: 0.25, amp: 0.5, decay: 14),
            Note(freq: 2093, start: 0.16, dur: 0.35, amp: 0.5, decay: 12),
        ]),
        Preset(name: "Rise", notes: [
            Note(freq: 784, start: 0, dur: 0.3, amp: 0.45, decay: 8, harmonics: [1, 0.2]),
            Note(freq: 988, start: 0.09, dur: 0.3, amp: 0.45, decay: 8, harmonics: [1, 0.2]),
            Note(freq: 1175, start: 0.18, dur: 0.5, amp: 0.45, decay: 6, harmonics: [1, 0.2]),
        ]),
        Preset(name: "Fall", notes: [
            Note(freq: 1175, start: 0, dur: 0.3, amp: 0.45, decay: 8, harmonics: [1, 0.2]),
            Note(freq: 988, start: 0.09, dur: 0.3, amp: 0.45, decay: 8, harmonics: [1, 0.2]),
            Note(freq: 784, start: 0.18, dur: 0.5, amp: 0.45, decay: 6, harmonics: [1, 0.2]),
        ]),
        Preset(name: "Marimba", notes: [
            Note(freq: 523.25, start: 0, dur: 0.6, amp: 0.6, decay: 10, harmonics: [1, 0, 0, 0.35]),
            Note(freq: 659.25, start: 0.11, dur: 0.6, amp: 0.6, decay: 10, harmonics: [1, 0, 0, 0.35]),
        ]),
        Preset(name: "Pop", notes: [
            Note(freq: 300, start: 0, dur: 0.12, amp: 0.7, decay: 30, sweepTo: 900),
        ]),
        Preset(name: "Blip", notes: [
            Note(freq: 1500, start: 0, dur: 0.09, amp: 0.5, decay: 20),
        ]),
        Preset(name: "Boing", notes: [
            Note(freq: 180, start: 0, dur: 0.6, amp: 0.6, decay: 4, harmonics: [1, 0.3], sweepTo: 520),
        ]),
        Preset(name: "Alarm", notes: [
            Note(freq: 880, start: 0.00, dur: 0.14, amp: 0.4, decay: 2, harmonics: [1, 0.5, 0.3]),
            Note(freq: 660, start: 0.16, dur: 0.14, amp: 0.4, decay: 2, harmonics: [1, 0.5, 0.3]),
            Note(freq: 880, start: 0.32, dur: 0.14, amp: 0.4, decay: 2, harmonics: [1, 0.5, 0.3]),
            Note(freq: 660, start: 0.48, dur: 0.14, amp: 0.4, decay: 2, harmonics: [1, 0.5, 0.3]),
        ]),
        Preset(name: "Glassy", notes: [
            Note(freq: 2637, start: 0, dur: 1.5, amp: 0.35, decay: 3, harmonics: [1, 0.15]),
            Note(freq: 3136, start: 0.05, dur: 1.5, amp: 0.25, decay: 3.5),
            Note(freq: 3951, start: 0.10, dur: 1.5, amp: 0.2, decay: 4),
        ]),
        Preset(name: "Knock", notes: [
            Note(freq: 160, start: 0, dur: 0.12, amp: 0.8, decay: 35, harmonics: [1, 0.6, 0.4]),
            Note(freq: 160, start: 0.18, dur: 0.12, amp: 0.8, decay: 35, harmonics: [1, 0.6, 0.4]),
        ]),
    ]

    public static func render(_ preset: Preset) -> [Float] {
        let total = preset.notes.map { $0.start + $0.dur }.max() ?? 0
        let count = Int(total * sampleRate) + 1
        var out = [Float](repeating: 0, count: count)
        for n in preset.notes {
            let startIdx = Int(n.start * sampleRate)
            let len = Int(n.dur * sampleRate)
            var phase = [Double](repeating: 0, count: n.harmonics.count)
            for i in 0..<len where startIdx + i < count {
                let t = Double(i) / sampleRate
                let progress = Double(i) / Double(max(len, 1))
                let f = n.sweepTo.map { n.freq + ($0 - n.freq) * progress } ?? n.freq
                let attack = min(1.0, t / 0.004)            // 4ms attack avoids clicks
                let release = min(1.0, (n.dur - t) / 0.02)  // 20ms fade-out
                let env = attack * release * exp(-n.decay * t)
                var s = 0.0
                for (h, a) in n.harmonics.enumerated() where a > 0 {
                    phase[h] += 2 * .pi * f * Double(h + 1) / sampleRate
                    s += a * sin(phase[h])
                }
                out[startIdx + i] += Float(s * n.amp * env)
            }
        }
        // Normalize to -1 dBFS peak.
        let peak = out.map(abs).max() ?? 0
        if peak > 0 { let g = Float(0.89) / peak; for i in out.indices { out[i] *= g } }
        return out
    }

    public static func wavData(_ samples: [Float]) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let rate = UInt32(sampleRate)
        let dataSize = UInt32(samples.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataSize)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(dataSize)
        for s in samples {
            let v = Int16(max(-1, min(1, s)) * Float(Int16.max))
            u16(UInt16(bitPattern: v))
        }
        return d
    }

    /// Writes any missing preset WAVs into `dir`. Returns the file URLs keyed by preset name.
    @discardableResult
    public static func ensurePresets(in dir: URL) throws -> [String: URL] {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var result: [String: URL] = [:]
        for p in presets {
            let url = dir.appendingPathComponent("\(p.name).wav")
            if !FileManager.default.fileExists(atPath: url.path) {
                try wavData(render(p)).write(to: url, options: .atomic)
            }
            result[p.name] = url
        }
        return result
    }
}
